#!/usr/bin/env bash
# =============================================================================
# tests/deploy.sh — the deploy framework, end to end, in --root sandboxes
# =============================================================================
# Runs the real install.sh and modules against temporary roots seeded with what a host
# already has (a distro bashrc carrying the old alias loader, an /etc/gitconfig), then
# checks the result on disk. What it guards, and why:
#   - files land where and how the rest of the system expects (modes 0644/0750/0440,
#     timers that catch up missed runs, configs systemd, logrotate and visudo accept);
#   - a second run changes nothing -- deploys are re-run all the time;
#   - shared files keep everything that is not ours (bashrc, gitconfig, ~/.claude);
#   - host-owned files survive (.bash_local) and dropped files are removed;
#   - a hand-broken managed block stops the deploy instead of eating the file;
#   - a file failing validation is never installed;
#   - the Claude Bash guard answers from any project, not only from the home directory;
#   - a module refuses settings that would lock the owner out or leave a database open;
#   - every module's plan runs on both families (dry run, OS_FAMILY preset);
#   - the pro module attaches only with a person there, and never claims a fix source
#     that is not on.
# Works as root (CI containers) or not: --root runs no commands either way, and the pro
# checks, which do run, find stand-ins for pro and apt first on PATH.
#
# USAGE: bash tests/deploy.sh
# EXIT:  0 all passed, 1 any failed
# Standalone: drives install.sh as a user would; sources neither lib/ nor configs/alias.
# =============================================================================
set -uo pipefail
# The SSH session the suite runs in must not decide which firewall lists pass
unset SSH_CONNECTION
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
pass=0 fail=0 skip=0
ok()   { printf '  ok    %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  FAIL  %s\n' "$1"; fail=$((fail + 1)); }
skip() { printf '  SKIP  %s\n' "$1"; skip=$((skip + 1)); }
check() { local label="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$label"; else bad "$label"; fi; }
mode()  { stat -c %a "$1" 2>/dev/null; }

# The person being set up: ourselves -- or, as root (CI containers), nobody: the sudo
# module rightly refuses to grant rules to root.
DEPLOY_USER="$(id -un)"
[[ "$DEPLOY_USER" == root ]] && DEPLOY_USER=nobody
export DEPLOY_USER DEPLOY_HOME=/home/tester NO_COLOR=1
export XDG_STATE_HOME="$TMP/state"           # keep test logs and backups out of ~
deploy() { local root="$1"; shift; bash "$ROOT/install.sh" --root "$root" -y "$@" 2>&1; }
changes() { grep -cE '\] (installed|updated|removed) ' <<< "$1"; }

seed() {
    mkdir -p "$1/etc"
    printf '%s\n' '# distro bashrc' 'alias ll="ls -l"' '' \
        '# --- Shell alias modules (/etc/profile.d/.alias) ---' \
        '[ -f /etc/profile.d/.alias/.bash_aliases ] && source /etc/profile.d/.alias/.bash_aliases' '' \
        'PROMPT_COMMAND=build_ps1' > "$1/etc/bash.bashrc"
    cp "$1/etc/bash.bashrc" "$1/etc/bashrc"
    printf '[http]\n\tproxy = http://proxy.example:3128\n' > "$1/etc/gitconfig"
}

# --- 1. A first deploy --------------------------------------------------------------
echo "== first deploy: shell maint sudo claude =="
S="$TMP/host"
seed "$S"
# A host deployed before the timers: the old cron schedule, and a unit of someone else's
mkdir -p "$S/etc/cron.d" "$S/etc/systemd/system"
printf '45 8 * * * root /usr/local/sbin/sys-maint.sh\n' > "$S/etc/cron.d/dotfiles-maint"
printf '[Unit]\nDescription=not ours\n' > "$S/etc/systemd/system/other-app.service"
out=$(deploy "$S" shell maint sudo claude)
check "install.sh exits 0" grep -q 'Done: shell maint sudo claude' <<< "$out"
[[ "$(grep -c '' <<< "$out")" -gt 0 ]] || bad "no output"

A="$S/etc/profile.d/.alias"
check "library deployed, 0644" test "$(mode "$A/.bash_env")" = 644
check "every module the entry point lists is there" bash -c "for m in env ui prompt functions pkg disk git nginx mongo nvm; do test -f '$A'/.bash_\$m || exit 1; done"
check "templates stay behind (.bash_local.example)" test ! -e "$A/.bash_local.example"

BRC="$S/etc/bash.bashrc"
[[ -f /etc/redhat-release ]] && BRC="$S/etc/bashrc"
check "hook block written once" test "$(grep -c '^# >>> dotfiles:hook >>>$' "$BRC")" = 1
check "hook records the checkout" grep -q "DOTFILES_ROOT=\"$ROOT\"" "$BRC"
check "legacy loader removed" bash -c "! grep -q -e 'Shell alias modules' -e 'PROMPT_COMMAND=build_ps1' '$BRC'"
check "distro content kept" grep -q 'alias ll="ls -l"' "$BRC"
check "gitconfig: existing setting kept" test "$(git config -f "$S/etc/gitconfig" http.proxy)" = http://proxy.example:3128
check "gitconfig: defaults added" test "$(git config -f "$S/etc/gitconfig" init.defaultBranch)" = main

check "sbin scripts 0750" test "$(mode "$S/usr/local/sbin/sys-maint.sh")" = 750
check "logrotate config 0644" test "$(mode "$S/etc/logrotate.d/dotfiles")" = 644
U="$S/etc/systemd/system"
check "timers and services 0644" bash -c "for f in '$U'/dotfiles-{sys-maint,ntp-sync}.{service,timer}; do test \"\$(stat -c %a \"\$f\")\" = 644 || exit 1; done"
# The reason for timers: cron silently drops a run that falls while the host sleeps
check "the daily run catches up on runs missed while asleep or off" grep -qx 'Persistent=true' "$U/dotfiles-sys-maint.timer"
# systemd sets HOME only for a unit with User=, and the scripts' library stops without it
# (set -u): both services died on their first line from 2026-11-26 to 12-02
check "each service sets User=, so systemd gives it a HOME" bash -c "for f in '$U'/dotfiles-*.service; do grep -qx 'User=root' \"\$f\" || exit 1; done"
check "the old cron schedule is removed, so nothing runs twice" test ! -e "$S/etc/cron.d/dotfiles-maint"
check "...and backed up first" bash -c "ls '$S'/var/backups/dotfiles/*/etc/cron.d/dotfiles-maint"
check "another unit in the shared unit directory is left alone" test -f "$U/other-app.service"
check "log directory created" test -d "$S/var/log/dotfiles"
if command -v logrotate >/dev/null; then
    check "logrotate accepts the deployed config" logrotate -d -s "$TMP/lr.state" "$S/etc/logrotate.d/dotfiles"
else
    skip "logrotate not installed"
fi

SUDOERS="$S/etc/sudoers.d/dotfiles-${DEPLOY_USER//[^A-Za-z0-9_-]/_}"
check "sudoers rendered for the user, 0440" bash -c "test \"\$(stat -c %a '$SUDOERS')\" = 440 && grep -q '^$DEPLOY_USER ALL' '$SUDOERS' && ! grep -q __DEPLOY_USER__ '$SUDOERS'"
# A wildcard argument is root: `systemctl enable *` takes the path of any unit file
check "...and grants no command with a wildcard" bash -c "! grep -v '^#' '$SUDOERS' | grep -qF '*'"
if command -v visudo >/dev/null; then
    check "visudo accepts it" visudo -cqf "$SUDOERS"
else
    skip "visudo not installed"
fi

C="$S/home/tester/.claude"
check "claude config deployed" test -f "$C/CLAUDE.md" -a -f "$C/skills/shadcn-refactor/SKILL.md"
check "claude hooks executable" test -x "$C/hooks/block-bash-bypass.sh"
# A hook that cannot be found does not block: Claude Code only reports it. So the command
# written in settings.json is run as Claude Code runs it, from a project that has no
# .claude of its own. guard <Bash command>: succeeds when the guard refuses it.
if command -v jq >/dev/null; then
    HOOK=$(jq -r '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[].command' "$C/settings.json")
    mkdir -p "$TMP/project"
    guard() {
        jq -n --rawfile c <(printf '%s' "$1") '{tool_name: "Bash", tool_input: {command: $c}}' > "$TMP/event.json"
        (cd "$TMP/project" && HOME="$S/home/tester" CLAUDE_PROJECT_DIR="$TMP/project" bash -c "$HOOK" < "$TMP/event.json") \
            | jq -r '.hookSpecificOutput.permissionDecision' | grep -x deny    # jq 1.6 -e accepts no input at all
    }
    check "the Bash guard refuses a wrapped command, from any project" guard "bash -c 'rm -rf x'"
    check "...find -delete" guard "find . -name x -delete"
    check "...xargs rm" guard "ls | xargs rm"
    check "...and one with 200 KB behind it" guard "bash -c x; : $(printf '%200000s' '')"
    if guard "git status" >/dev/null 2>&1; then bad "an ordinary command passes the guard"; else ok "an ordinary command passes the guard"; fi
else
    skip "the Claude Bash guard: needs jq"
fi
check "claude dirs keep a manifest" test -s "$C/skills/.dotfiles-manifest"

check "the deployed library loads in a strict shell" env -i PATH=/usr/bin:/bin HOME="$TMP" bash --norc --noprofile -c "set -euo pipefail; source '$A/.bash_aliases'; declare -F sys_maintain ntp_sync"
check "the maintenance scripts parse" bash -n "$S/usr/local/sbin/sys-maint.sh"

# --- 2. Idempotent ------------------------------------------------------------------------
echo ""
echo "== second deploy =="
out=$(deploy "$S" shell maint sudo claude)
n=$(changes "$out")
check "changes nothing (${n} changes)" test "$n" = 0

# Minimal RHEL-family images (UBI, Rocky's container) have no cmp (diffutils). Without
# it every redeploy used to rewrite and back up every file, so CI failed there alone.
NOCMP="$TMP/nocmp-bin"
mkdir -p "$NOCMP"
for d in /usr/local/bin /usr/bin /bin; do
    for f in "$d"/*; do
        [[ -x "$f" && "${f##*/}" != cmp && ! -e "$NOCMP/${f##*/}" ]] && ln -s "$f" "$NOCMP/${f##*/}"
    done
done
out=$(PATH="$NOCMP:/usr/local/sbin:/usr/sbin:/sbin" deploy "$S" shell maint sudo claude)
n=$(changes "$out")
check "...and without cmp too (${n} changes)" test "$n" = 0

# --- 3. Host files and dropped files ---------------------------------------------------------
# Other cron jobs on the host: never touched, and a duplicate schedule is named
echo '0 3 * * * root /usr/local/bin/backup.sh' > "$S/etc/cron.d/other-app"
printf '45 8 * * * root /usr/local/sbin/sys-maint.sh\n' > "$S/etc/crontab"
out=$(deploy "$S" maint)
check "another tool's cron file is left alone" grep -q backup.sh "$S/etc/cron.d/other-app"
check "the same script scheduled elsewhere is named" grep -q 'also scheduled in: /etc/crontab' <<< "$out"
check "...and that crontab is not edited" grep -q sys-maint.sh "$S/etc/crontab"
check "a redeploy brings no dotfiles cron file back" test -z "$(find "$S/etc/cron.d" -name "dotfiles*")"

echo ""
echo "== host-owned and dropped files =="
echo 'MY_SETTING=1' > "$A/.bash_local"
echo '# a module the repo dropped' > "$A/.bash_retired"
mkdir -p "$C/skills/from-a-plugin" && echo x > "$C/skills/from-a-plugin/SKILL.md"
echo old > "$C/agents/retired.md" && echo retired.md >> "$C/agents/.dotfiles-manifest"
out=$(deploy "$S" shell claude)
check ".bash_local survives a redeploy" grep -q MY_SETTING "$A/.bash_local"
check "a dropped module is removed" test ! -e "$A/.bash_retired"
check "...and backed up first" bash -c "ls '$S'/var/backups/dotfiles/*/etc/profile.d/.alias/.bash_retired"
check "another tool's skill is left alone" test -f "$C/skills/from-a-plugin/SKILL.md"
check "a dotfiles file dropped from the repo is removed" test ! -e "$C/agents/retired.md"

# Game development: Rust told to link through mold inside a cargo config the user also
# edits -- their settings must survive, and a table of their own for the same target must
# win (TOML refuses the table twice: cargo would stop working altogether).
echo ""
echo "== gamedev: Rust links through mold =="
GD="$TMP/gamedev"
seed "$GD"
CARGO_CFG="$GD/home/tester/.cargo/config.toml"
TABLE="[target.$(uname -m)-unknown-linux-gnu]"
out=$(deploy "$GD" gamedev)
check "gamedev deploys" grep -q 'Done: gamedev' <<< "$out"
check "the cargo config links through mold" grep -q 'link-arg=-fuse-ld=mold' "$CARGO_CFG"
check "...for this machine's own target" grep -qxF "$TABLE" "$CARGO_CFG"
printf '[build]\njobs = 4\n' >> "$CARGO_CFG"
out=$(deploy "$GD" gamedev)
check "the user's own cargo settings survive a redeploy" grep -qx 'jobs = 4' "$CARGO_CFG"
check "...and the mold table is there once" test "$(grep -cxF "$TABLE" "$CARGO_CFG")" = 1
out=$(deploy "$GD" gamedev)
check "a second gamedev run changes nothing" test "$(changes "$out")" = 0
# Every way of writing it: the first one with a comment behind it was missed at first,
# and the table was then there twice
GO="$TMP/gamedev-own"
seed "$GO"
mkdir -p "$GO/home/tester/.cargo"
X="$(uname -m)-unknown-linux-gnu" n=0
for own in "$TABLE # mine"$'\nlinker = "gcc"' "[ target.\"$X\" ]"$'\nlinker = "gcc"' \
    "target.$X.linker = \"gcc\"" "[target]"$'\n'"$X = { linker = \"gcc\" }"; do
    n=$((n + 1))
    printf '%s\n' "$own" > "$GO/home/tester/.cargo/config.toml"
    out=$(deploy "$GO" gamedev)
    check "a target of the user's own is not doubled ($n)" test "$(< "$GO/home/tester/.cargo/config.toml")" = "$own"
    check "...and they are told how to add mold themselves" grep -q 'already has its own' <<< "$out"
done
printf '%s\n' "# $TABLE" '[build]' "target = \"$X\"" > "$GO/home/tester/.cargo/config.toml"
out=$(deploy "$GO" gamedev)
check "one only named in a comment or as the build target does not stop it" grep -qxF "$TABLE" "$GO/home/tester/.cargo/config.toml"

# --- 4. Refusals ----------------------------------------------------------------------------
echo ""
echo "== refusals =="
B="$TMP/broken-block"
seed "$B"
for f in "$B/etc/bash.bashrc" "$B/etc/bashrc"; do printf '# >>> dotfiles:hook >>>\nhand edit, end marker lost\nalias keep=me\n' >> "$f"; done
before=$(md5sum "$B/etc/bash.bashrc" "$B/etc/bashrc")
if deploy "$B" shell >/dev/null; then bad "a begin marker without an end marker stops the deploy"; else ok "a begin marker without an end marker stops the deploy"; fi
check "...and leaves the file as it was" test "$(md5sum "$B/etc/bash.bashrc" "$B/etc/bashrc")" = "$before"

# A copy of the repo whose timer misspells Persistent=: systemd would only warn, ignore
# the key, and quietly stop catching up missed runs
R="$TMP/repo"
mkdir -p "$R" && (cd "$ROOT" && tar --exclude=.git -cf - .) | (cd "$R" && tar -xf -)
sed -i 's/^Persistent=/Persistant=/' "$R/configs/systemd/dotfiles-sys-maint.timer"
V="$TMP/validate"
seed "$V"
bash "$R/install.sh" --root "$V" -y shell >/dev/null 2>&1
echo "# DB_PASSWORD='x'" > "$R/config.local.sh"
chmod 644 "$R/config.local.sh"
check "a config.local.sh that others can read is reported" grep -q 'chmod 600' <<< "$(bash "$R/install.sh" --list 2>&1)"
chmod 600 "$R/config.local.sh"
check "...and one they cannot read is not" test "$(bash "$R/install.sh" --list 2>&1 | grep -c 'chmod 600')" = 0
if command -v systemd-analyze >/dev/null; then
    if bash "$R/install.sh" --root "$V" -y maint >/dev/null 2>&1; then bad "a misspelt unit key stops the deploy"; else ok "a misspelt unit key stops the deploy"; fi
    check "...and that unit is never installed" test ! -e "$V/etc/systemd/system/dotfiles-sys-maint.timer"
else
    skip "systemd-analyze not installed"
fi
# A checkout under umask 002 has 0664 files; as root, logrotate refuses to read a
# group-writable config. The deploy must judge the file as it will be installed (0644).
G="$TMP/umask002"
mkdir -p "$G" && (cd "$ROOT" && tar --exclude=.git -cf - .) | (cd "$G" && tar -xf -)
chmod 0664 "$G/configs/logrotate.d/dotfiles"
GS="$TMP/umask002-host"
seed "$GS"
if bash "$G/install.sh" --root "$GS" -y shell maint >/dev/null 2>&1; then
    ok "a group-writable logrotate file in the checkout still deploys"
else
    bad "a group-writable logrotate file in the checkout still deploys"
fi
check "...installed 0644" test "$(mode "$GS/etc/logrotate.d/dotfiles")" = 644
if bash "$ROOT/install.sh" --root "$TMP/x" nosuchmodule >/dev/null 2>&1; then bad "an unknown module is refused"; else ok "an unknown module is refused"; fi
# A write cut short (disk full, a killed run) must leave the old file whole: half a
# library breaks every new shell. The file-size limit lets the backup (the old file)
# through and stops the new one, 300K bigger.
C="$TMP/cut-repo" CS="$TMP/cut-host"
mkdir -p "$C" && (cd "$ROOT" && tar --exclude=.git -cf - .) | (cd "$C" && tar -xf -)
seed "$CS"
bash "$C/install.sh" --root "$CS" -y shell >/dev/null 2>&1
lib="$CS/etc/profile.d/.alias/.bash_functions"
before=$(md5sum < "$lib")
lim=$(( $(stat -c %s "$C/configs/alias/.bash_functions") / 1024 + 100 ))
for _ in $(seq 3000); do printf '# %0100d\n' 0; done >> "$C/configs/alias/.bash_functions"
if ( trap '' XFSZ; ulimit -f "$lim"; DOTFILES_LOG_FILE="$(mktemp)" bash "$C/install.sh" --root "$CS" -y shell ) >/dev/null 2>&1; then
    bad "a cut-short write fails the deploy"
else
    ok "a cut-short write fails the deploy"
fi
check "...and leaves the old file whole" test "$(md5sum < "$lib")" = "$before"
check "...with no temp file left beside it" test -z "$(find "$(dirname "$lib")" -maxdepth 1 -name '.dotfiles.*')"
# A deploy ships the checkout as it stands: a branch, an uncommitted edit or a linked
# worktree goes live with no merge, so each is said before the run is confirmed
if type -P git >/dev/null; then
    Q="$TMP/checkout" QW="$TMP/checkout-wt"
    # as root, tar hands $Q the owner of the source folder (CI: the runner), so git is told to
    # trust it, both ways install.sh does
    qgit() {
        SUDO_UID="$(stat -c %u "$Q")" git -C "$Q" -c safe.directory="$Q" -c user.name=t -c user.email=t@example.com "$@"
    }
    mkdir -p "$Q" && (cd "$ROOT" && tar --exclude=.git -cf - .) | (cd "$Q" && tar -xf -)
    if ! { qgit init -q && qgit symbolic-ref HEAD refs/heads/main && qgit add -A && qgit commit -q -m base; } >/dev/null 2>&1; then
        bad "a git checkout to deploy from can be made"
    fi
    # As root, the checkout is made someone else's, as when sudo deploys a user's clone.
    # Every file touched since the commit: a git status allowed to would rewrite the
    # index, as root, and the user could no longer commit.
    if (( EUID == 0 )); then
        chown -R nobody "$Q" && find "$Q" -path "$Q/.git" -prune -o -type f -exec touch -d @1000000000 {} +
    fi
    warns() { bash "$1/install.sh" -n shell 2>&1 | grep -cE 'checkout is on|uncommitted changes|linked worktree'; }
    check "main, committed: no warning" test "$(warns "$Q")" = 0
    if (( EUID == 0 )); then
        check "...and root, reading someone else's checkout, leaves its index theirs" test "$(stat -c %U "$Q/.git/index")" = nobody
    fi
    qgit checkout -q -b feature && echo "# edit" >> "$Q/configs/alias/.bash_env"
    check "a branch and an uncommitted edit are both said" test "$(warns "$Q")" = 2
    qgit worktree add -q "$QW" main
    check "...and so is a linked worktree" grep -q "linked worktree -- new shells will take DOTFILES_ROOT=$QW" \
        <<< "$(bash "$QW/install.sh" -n shell 2>&1)"
else
    skip "deploying a branch or a dirty checkout: no git"
fi

# --- 5. Every module's plan, both families ---------------------------------------------------
echo ""
echo "== dry runs =="
D="$TMP/dry"
mkdir -p "$D"
export DB_PASSWORD=test-only STATIC_IP=10.0.0.5 GATEWAY=10.0.0.1 DNS_SERVERS="1.1.1.1 8.8.8.8" NETWORK_INTERFACE=eth0
mapfile -t all < <(bash "$ROOT/install.sh" --list | awk 'NF && $1 !~ /^\[/ {print $1}' | grep -vx iso)
for fam in "debian ubuntu 22.04" "debian ubuntu 20.04" "debian debian 12" "debian debian 13" "rhel rocky 9.4" "rhel rhel 9.4"; do
    read -r f id v <<< "$fam"
    if out=$(OS_FAMILY="$f" OS_ID="$id" OS_VERSION="$v" bash "$ROOT/install.sh" -n --root "$D" "${all[@]}" 2>&1); then
        ok "${id} ${v}: all ${#all[@]} modules plan cleanly"
    else
        bad "${id} ${v}: dry run failed"; tail -5 <<< "$out" | sed 's/^/        /'
    fi
done
# Rootless holds only if root's Podman never listens. On apt its units start while the
# packages install, so masking them afterwards is too late. Also checked is what apt
# would pick or leave out by itself: crun instead of runc, and the network tool this
# Podman uses, without which containers start but reach nothing. The stubs answer "not
# installed", so the plan is the same on a host that has some of them.
mkdir -p "$TMP/bare" && printf '#!/bin/sh\nexit 1\n' | tee "$TMP/bare/dpkg-query" > "$TMP/bare/rpm" && chmod +x "$TMP/bare"/*
for fam in "debian ubuntu 24.04 runc slirp4netns" "debian ubuntu 26.04 runc passt" "rhel rocky 9.4 podman"; do
    read -r f id v need <<< "$fam"
    out=$(PATH="$TMP/bare:$PATH" OS_FAMILY="$f" OS_ID="$id" OS_VERSION="$v" bash "$ROOT/install.sh" -n --root "$D" podman 2>&1)
    mask=$(grep -nm1 "systemctl mask --now podman.socket podman.service" <<< "$out" | cut -d: -f1)
    inst=$(grep -nm1 "install -y" <<< "$out" | cut -d: -f1)
    check "${id} ${v}: root's Podman units are masked before the packages install" \
        test "${mask:-9999}" -lt "${inst:-0}"
    absent=""
    for p in $need; do grep "install -y" <<< "$out" | grep -qw -- "$p" || absent+=" $p"; done
    check "...and the install names: ${need}" test -z "$absent"
done
# Its packages are in EPEL, not in RHEL itself
out=$(OS_FAMILY=rhel OS_ID=rocky OS_VERSION=9.4 PATH="$TMP/bare:$PATH" bash "$ROOT/install.sh" -n --root "$D" gamedev 2>&1)
check "rhel: EPEL comes first, then all five packages" test \
    "$(grep -oE 'epel-release|blender ffmpeg-free gettext clang mold' <<< "$out" | head -1) $(grep -c 'blender ffmpeg-free gettext clang mold' <<< "$out")" = "epel-release 1"
check "a dry run writes nothing, even into its sandbox" test -z "$(find "$D" -type f)"

# --- claude: settings.json is also written by Claude Code, so a deploy may undo a choice
C="$TMP/claude"
claude_run() { DOTFILES_LOG_FILE="$TMP/log" bash "$ROOT/install.sh" "$@" --root "$C" claude 2>&1 </dev/null; }
claude_run -y >/dev/null
live="$C$DEPLOY_HOME/.claude/settings.json"
check "claude: a second run finds settings.json as it left it" test "$(claude_run -y | grep -c 'was changed here')" = 0
sed -i '1a\    "chosenHere": true,' "$live"
out=$(claude_run)
check "claude: a change made on this host is shown" grep -q '^+.*chosenHere' <<< "$out"
check "...and with nobody to ask, kept" grep -q chosenHere "$live"
out=$(claude_run -y)
check "...with -y shown and replaced, a backup kept" test \
    "$(grep -c '^+.*chosenHere' <<< "$out") $(grep -c chosenHere "$live") $(grep -rl chosenHere "$C/var/backups" | wc -l)" = "1 0 1"

# --- https: our certificate is renewed in time, someone else's never touched
if command -v openssl >/dev/null; then
    H="$TMP/https"; mkdir -p "$H/etc/ssl/certs" "$H/etc/ssl/private"
    crt="$H/etc/ssl/certs/dotfiles-localhost.crt" key="$H/etc/ssl/private/dotfiles-localhost.key"
    https_plan() { OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=24.04 bash "$ROOT/install.sh" -y --root "$H" https 2>&1; }
    self_signed() { openssl req -x509 -nodes -newkey rsa:2048 -days "$1" -keyout "$key" -out "$crt" -subj "/O=dotfiles/CN=localhost" 2>/dev/null; }
    self_signed 365
    check "https: a valid certificate is kept" test "$(https_plan | grep -c 'openssl req')" = 0
    self_signed 7
    check "https: one that ends within 30 days is made again" test "$(https_plan | grep -c 'openssl req')" = 1
    # Signed by another key: a CA's
    openssl req -x509 -nodes -newkey rsa:2048 -days 90 -keyout "$H/ca.key" -out "$H/ca.crt" -subj "/CN=Some CA" 2>/dev/null
    openssl req -nodes -newkey rsa:2048 -keyout "$key" -out "$H/csr" -subj "/CN=localhost" 2>/dev/null
    openssl x509 -req -in "$H/csr" -CA "$H/ca.crt" -CAkey "$H/ca.key" -CAcreateserial -days 7 -out "$crt" 2>/dev/null
    out=$(https_plan)
    check "https: a CA-issued one is reported, not replaced" test \
        "$(grep -c 'openssl req' <<< "$out") $(grep -c 'not ours to renew' <<< "$out")" = "0 1"
else
    skip "https certificate checks: no openssl"
fi

# --- 6. Settings a module must refuse ----------------------------------------------------------
echo ""
echo "== refused settings =="
plan() { OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=24.04 bash "$ROOT/install.sh" -n "$@" 2>&1; }
# Without port 22 the rules cut off the SSH session that applies them
if out=$(FIREWALL_ALLOW_PORTS="80 443" plan firewall); then bad "a firewall without SSH is refused"; else ok "a firewall without SSH is refused"; fi
check "...before any rule is touched" test "$(grep -c '\[dry-run\]' <<< "$out")" = 0
# A host whose sshd listens on 2222: 22 in the list does not keep that door open
mkdir -p "$TMP/sshd" && printf '#!/bin/sh\n[ "$1" = -T ] && echo "port 2222"\n' > "$TMP/sshd/sshd" && chmod +x "$TMP/sshd/sshd"
if PATH="$TMP/sshd:$PATH" FIREWALL_ALLOW_PORTS="22 80 443" plan firewall >/dev/null; then
    bad "a firewall without the port sshd listens on is refused"
else
    ok "a firewall without the port sshd listens on is refused"
fi
check "...and one with it goes ahead" grep -q 'ufw allow 2222/tcp' \
    <<< "$(PATH="$TMP/sshd:$PATH" FIREWALL_ALLOW_PORTS="2222 80" plan firewall)"
if SSH_CONNECTION="192.0.2.9 51000 192.0.2.2 2200" FIREWALL_ALLOW_PORTS="22 80 443" plan firewall >/dev/null; then
    bad "...nor without the port this SSH session came in on"
else
    ok "...nor without the port this SSH session came in on"
fi
# These two are spliced into SQL
if DB_PASSWORD="a'b" plan postgres >/dev/null; then bad "a quote in DB_PASSWORD is refused"; else ok "a quote in DB_PASSWORD is refused"; fi
if DB_NAME='a"b' plan postgres >/dev/null; then bad "a quote in DB_NAME is refused"; else ok "a quote in DB_NAME is refused"; fi
check "an empty DB_PASSWORD: the plan says a real run would stop" \
    grep -q 'DB_PASSWORD.*a real run would stop here' <<< "$(DB_PASSWORD="" plan postgres)"
# Stock Debian: ifupdown, no netplan, no resolved. Shown by a PATH that holds every
# command of ours but those two.
nonet="$TMP/no-netplan"; mkdir -p "$nonet"
IFS=: read -ra path_dirs <<< "$PATH"
for d in "${path_dirs[@]}"; do
    for f in "$d"/*; do [[ -x "$f" && ! -e "$nonet/${f##*/}" ]] && ln -s "$f" "$nonet/${f##*/}"; done
done
rm -f "$nonet/netplan" "$nonet/resolvectl"
out=$(PATH="$nonet" OS_FAMILY=debian OS_ID=debian OS_VERSION=12 bash "$ROOT/install.sh" -n network 2>&1)
check "debian without netplan: a static address is refused, not written to no effect" \
    grep -q 'STATIC_IP needs netplan.*a real run would stop here' <<< "$out"
check "...and DNS servers without systemd-resolved too" \
    grep -q 'DNS_SERVERS needs systemd-resolved.*a real run would stop here' <<< "$out"

# Real runs need root: we are it (CI), or fakeroot makes the module think so. Whatever
# they would change is a stand-in on PATH that logs its call to $STAND/calls.
export STAND="$TMP/stand-ins"
mkdir -p "$STAND/bin"
for c in apt-get dnf curl systemctl runuser firewall-cmd; do
    printf '%s\n' '#!/bin/sh' "echo \"$c \$*\" >> \"\$STAND/calls\"" > "$STAND/bin/$c"
done
chmod +x "$STAND/bin"/*
as_root=()
if (( EUID != 0 )); then as_root=(fakeroot); fi
real_run() {
    rm -f "$STAND/calls"
    PATH="$STAND/bin:$PATH" DOTFILES_LOG_FILE="$STAND/log" "${as_root[@]}" bash "$ROOT/install.sh" -y "$@" 2>&1 </dev/null
}
if (( EUID != 0 )) && ! command -v fakeroot >/dev/null; then
    skip "refused settings, real runs: not root, and no fakeroot"
else
    if out=$(DB_PASSWORD="" real_run postgres); then bad "an empty DB_PASSWORD stops a real run"; else ok "an empty DB_PASSWORD stops a real run"; fi
    check "...before anything is installed" test ! -e "$STAND/calls" -a -n "$(grep 'Set DB_PASSWORD' <<< "$out")"

    # firewalld's public zone allows services by name: cockpit would stay open on 9090
    cat > "$STAND/bin/firewall-cmd" <<'EOF'
#!/bin/sh
echo "firewall-cmd $*" >> "$STAND/calls"
case "$*" in *--list-ports) echo "8080/tcp 22/tcp" ;; *--list-services) echo "cockpit dhcpv6-client ssh" ;; esac
EOF
    printf '#!/bin/sh\nexit 0\n' > "$STAND/bin/rpm" && chmod +x "$STAND/bin/rpm"
    if OS_FAMILY=rhel OS_ID=rocky OS_VERSION=9.4 real_run firewall >/dev/null; then
        ok "rhel: the firewall module runs"
    else
        bad "rhel: the firewall module runs"
    fi
    check "...closing the services and ports that are not listed" test \
        "$(grep -oE 'remove-(service|port)=.*' "$STAND/calls" | sort | paste -sd ' ')" = "remove-port=22/tcp remove-port=8080/tcp remove-service=cockpit remove-service=ssh"
    check "...then opening the listed ones, before the reload" test \
        "$(grep -oE 'add-port=.*|--reload' "$STAND/calls" | paste -sd ' ')" = "add-port=22/tcp add-port=80/tcp add-port=443/tcp --reload"
fi

# --- 7. Ubuntu Pro: only what is missing, only with a person there -----------------------------
echo ""
echo "== ubuntu pro =="
# The stand-in pro keeps its state in $PRO: a file "attached", and one per enabled
# service. PRO_BROKEN=1 makes `enable` claim success and enable nothing.
export PRO="$TMP/pro"
mkdir -p "$PRO/bin"
cat > "$PRO/bin/pro" <<'EOF'
#!/bin/sh
case "$*" in
    *is_attached*)      [ -e "$PRO/attached" ] && a=true || a=false
                        echo "{\"data\":{\"attributes\":{\"is_attached\":$a}}}" ;;
    *enabled_services*) l=""; for s in esm-apps esm-infra; do [ -e "$PRO/$s" ] && l="$l${l:+,}{\"name\":\"$s\"}"; done
                        echo "{\"data\":{\"attributes\":{\"enabled_services\":[$l]}}}" ;;
    attach*)            echo "$*" >> "$PRO/calls"; touch "$PRO/attached" ;;
    enable*)            echo "$*" >> "$PRO/calls"; for s; do :; done; [ -n "$PRO_BROKEN" ] || touch "$PRO/$s" ;;
esac
EOF
printf '#!/bin/sh\nexit 0\n' > "$PRO/bin/apt-get"
chmod +x "$PRO/bin"/*
# pro_run <install.sh option...>: the pro module on an "Ubuntu 24.04", no terminal
pro_run() {
    PATH="$PRO/bin:$PATH" DOTFILES_LOG_FILE="$PRO/log" OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=24.04 \
        "${as_root[@]}" bash "$ROOT/install.sh" "$@" pro 2>&1 </dev/null
}
pro_state() { rm -f "$PRO"/{attached,esm-apps,esm-infra,calls}; (( $# == 0 )) || (cd "$PRO" && touch "$@"); }
plain=("${as_root[@]}")
as_root=()          # the plans run as ourselves
if ! command -v jq >/dev/null || ! command -v dpkg-query >/dev/null; then
    skip "ubuntu pro: needs jq and dpkg-query"
else
    pro_state
    out=$(pro_run -n)
    check "a new host: the plan attaches, with none of Pro's default services" grep -q 'pro attach --no-auto-enable$' <<< "$out"
    check "...then enables both esm services" test "$(grep -c 'pro enable --assume-yes esm-' <<< "$out")" = 2
    pro_state attached esm-infra
    out=$(pro_run -n)
    check "an attached host is not attached again (that would fail)" test "$(grep -c 'pro attach' <<< "$out")" = 0
    check "...and only the service that is off is enabled" test "$(grep -o 'pro enable .*' <<< "$out")" = "pro enable --assume-yes esm-apps"

    as_root=("${plain[@]}")
    if (( EUID != 0 )) && ! command -v fakeroot >/dev/null; then
        skip "ubuntu pro, real runs: not root, and no fakeroot"
    else
        # attach waits minutes for a browser; from cron or ssh nobody would ever answer
        pro_state
        if out=$(pro_run -y); then bad "attaching with no terminal is refused"; else ok "attaching with no terminal is refused"; fi
        check "...before pro is asked to attach" test ! -e "$PRO/calls" -a -n "$(grep 'from a terminal' <<< "$out")"
        pro_state attached
        if pro_run -y >/dev/null; then ok "an attached host gets its services without a terminal"; else bad "an attached host gets its services without a terminal"; fi
        check "...both of them" test -e "$PRO/esm-apps" -a -e "$PRO/esm-infra"
        rm -f "$PRO/calls"
        pro_run -y >/dev/null
        check "a second run asks pro for nothing" test ! -e "$PRO/calls"
        # Otherwise the host looks covered while its universe packages stay unpatched
        pro_state attached
        if out=$(PRO_BROKEN=1 pro_run -y); then bad "a service still off afterwards fails the run"; else ok "a service still off afterwards fails the run"; fi
        check "...and is named" grep -q 'esm-apps is still off' <<< "$out"
    fi
fi

echo ""
echo "Assertions: ${pass} passed, ${fail} failed, ${skip} skipped"
(( fail == 0 )) || { echo "DEPLOY: FAIL"; exit 1; }
echo "DEPLOY: PASS"
