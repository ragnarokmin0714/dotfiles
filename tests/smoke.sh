#!/usr/bin/env bash
# =============================================================================
# tests/smoke.sh — the runtime library (configs/alias), sourced like its users do
# =============================================================================
# Each check runs in a CLEAN bash (env -i, no rc files) that sources the entry point
# the way one of its three consumers does:
#   - strict mode (set -euo pipefail), as lib/core.sh and the maintenance scripts do -- a
#     module whose last line returns non-zero kills such a caller silently;
#   - with no terminal, which is what cron and pipes look like: confirm must say no,
#     menus must cancel, nothing may wait for input;
#   - on both distro families (OS_FAMILY preset): the platform globals must agree.
# HOME and the git repository are throwaway ones holding something to lose (a cache, a
# stash): these commands delete things, and the day one breaks, it must fail a check
# here, not empty the home of whoever runs the suite.
#
# USAGE: bash tests/smoke.sh        (no root needed)
# EXIT:  0 all passed, 1 any failed
# Standalone: it only sources the library under test, never lib/.
# =============================================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENTRY="$ROOT/configs/alias/.bash_aliases"
pass=0 fail=0 skip=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
TEST_HOME="$TMP/home" REPO="$TMP/repo" BIN="$TMP/bin"
CACHE="$TEST_HOME/proj/target/debug/incremental"
mkdir -p "$CACHE" "$BIN"
echo '[package]' > "$TEST_HOME/proj/Cargo.toml"
echo 'compiled' > "$CACHE/unit.o"
tgit() { git -C "$REPO" -c user.name=t -c user.email=t@example.com "$@"; }
git init -q "$REPO" && tgit commit -q --allow-empty -m first && tgit branch other
for i in 1 2 3 4; do echo "$i" > "$REPO/f"; tgit add f; tgit stash push -q -m "work $i"; done

# run <label> <family|-> <script>: the script runs after sourcing the library in a
# clean, strict, terminal-less bash; it passes when it exits 0.
run() {
    local label="$1" family="$2" script="$3" out
    local -a env=(HOME="$TEST_HOME" TMPDIR="$TMP" USER="${USER:-$(id -un)}" TERM=dumb
                  PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin)
    local -a preset=()
    [[ "$family" != - ]] && read -ra preset <<< "$family"
    env+=("${preset[@]}")
    if out=$(env -i "${env[@]}" bash --noprofile --norc -c "set -euo pipefail; source '$ENTRY'; $script" </dev/null 2>&1); then
        printf '  ok    %s\n' "$label"; pass=$((pass + 1))
    else
        printf '  FAIL  %s\n%s\n' "$label" "$(sed 's/^/        /' <<< "$out" | tail -8)"; fail=$((fail + 1))
    fi
}

echo "== loading =="
run "sources under set -euo pipefail" - 'true'
run "sources twice (re-source from rs)" - 'source "'"$ENTRY"'"'
run "every module present" - '(( ${#ALIAS_MODULES[@]} >= 10 ))'
# scp, rsync and `ssh host cmd` read a non-interactive shell's output as their protocol
run "sourcing outside an interactive shell prints nothing" - '[[ -z "$(source "'"$ENTRY"'" 2>&1)" ]]'

echo ""
echo "== platform globals =="
run "this host is detected and supported" - '[[ $OS_FAMILY == debian || $OS_FAMILY == rhel ]] && os_supported && [[ -n $PKG_MGR ]]'
run "debian family: apt, /etc/bash.bashrc" "OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=20.04" \
    '[[ $PKG_MGR == apt && $SYS_BASHRC == /etc/bash.bashrc ]] && os_supported'
run "rhel family: dnf, /etc/bashrc" "OS_FAMILY=rhel OS_ID=rocky OS_VERSION=9.4" \
    '[[ $PKG_MGR == dnf && $SYS_BASHRC == /etc/bashrc && $OS_MAJOR == 9 ]] && os_supported'
run "RHEL 8 / Ubuntu 18.04 are refused" - \
    '! OS_FAMILY=rhel OS_ID=rhel OS_MAJOR=8 os_supported && ! OS_FAMILY=debian OS_ID=ubuntu OS_MAJOR=18 os_supported'
run "SUDO is empty only for root" - '[[ $EUID -eq 0 && -z $SUDO ]] || [[ $EUID -ne 0 && $SUDO == sudo ]]'
run "git is in the toolkit" - '[[ " ${SYS_TOOLKIT[*]} " == *" git "* ]]'

echo ""
echo "== package names =="
run "dnf: build-essential -> gcc gcc-c++ make" - '[[ "$(_pkg_name dnf build-essential)" == "gcc gcc-c++ make" ]]'
run "apt: ShellCheck -> shellcheck" - '[[ "$(_pkg_name apt ShellCheck)" == shellcheck ]]'
run "unmapped names pass through" - '[[ "$(_pkg_name apt jq)" == jq ]]'
# A probe package nothing has installed and a map entry of our own: the expected line is
# the same on any host (a real RHEL host already has git, and rightly leaves it out).
run "rhel dry run: EPEL first, then mapped names" "OS_FAMILY=rhel OS_ID=rocky OS_VERSION=9.4" \
    'PKG_NAME_MAP[dnf:dotfiles-probe]="probe-a probe-b"
     out=$(pkg_enable_epel -n; pkg_install -n dotfiles-probe)
     grep -qE "epel-release|EPEL already enabled" <<< "$out" && grep -q "dnf install -y probe-a probe-b" <<< "$out"'
run "the toolkit dry run succeeds" - 'sys_toolkit -n >/dev/null'
run "RHEL itself enables CRB through subscription-manager" "OS_FAMILY=rhel OS_ID=rhel OS_VERSION=9.4" \
    'pkg_enable_epel -n | grep -q "subscription-manager repos --enable codeready-builder-for-rhel-9"'

echo ""
echo "== no terminal: nothing waits, nothing destructive =="
run "confirm says no" - '! confirm "Delete everything?"'
run "UI_ASSUME_YES=1 makes confirm say yes" - 'UI_ASSUME_YES=1 confirm "Proceed?"'
run "ask fails instead of waiting" - '! ask v "Name"'
run "radioselect cancels at end of input" - '! radioselect v "Pick" 0 a b c && [[ -z $v ]]'
run "multiselect cancels at end of input" - '! multiselect v "Pick" a b c 2>/dev/null && [[ -z $v ]]'
# A menu row that wraps, or a list longer than the screen, hides the title and the cursor:
# the choice is then made blind. Keys come from a pipe; each frame starts at `clear`,
# and so does the end of input, after the last one.
WIDE='labels=(); for i in $(seq 1 30); do labels+=("$i 一個很長的中文標籤，比終端機的寬度還要長很多很多 and then some more"); done
     export LINES=12 COLUMNS=40 LC_ALL=C.UTF-8; clear() { echo FRAME; }'
run "multiselect keeps the title and the cursor on a small screen" - \
    "$WIDE"'; out=$(printf "jjjjjjjjjjjjjjj " | { multiselect v "Pick some" "${labels[@]}" || :; })
     last=$(awk "/^FRAME/ { shown = frame; frame = \"\"; next } { frame = frame \$0 \"\n\" } END { print shown }" <<< "$out")
     (( $(wc -l <<< "$last") <= 12 )); grep -q "Pick some" <<< "$last"
     grep -q "\[✔\] 16 " <<< "$last"; grep -q -- "-- 16/30, 1 selected --" <<< "$last"'
run "menu rows are cut to the terminal's columns, wide characters counted as two" - \
    "$WIDE"'; _ui_fit a 10 "短標籤"; [[ "$a" == "短標籤" ]]; _ui_fit a 9 "一二三四五"; [[ "$a" == "一二三四…" ]]
     _ui_fit a 10 "一二三四五"; [[ "$a" == "一二三四五" ]]; _ui_fit a 5 "abcdef"; [[ "$a" == "abcd…" ]]
     _ui_fit a 5 "abcde"; [[ "$a" == abcde ]]; _ui_fit a 9 "$(printf "a\tb\e[31m")"; [[ "$a" == "a b [31m" ]]'
run "a git menu command fails with usage" - 'cd "'"$REPO"'"; out=$(git_switch_and_pull 2>&1) && exit 1; grep -q usage <<< "$out"'
run "gds without indices fails with usage and drops nothing" - \
    'cd "'"$REPO"'"; [[ $(git stash list | wc -l) == 4 ]]; out=$(git_drop_stashes 2>&1) && exit 1
     grep -q usage <<< "$out"; [[ $(git stash list | wc -l) == 4 ]]'

echo ""
echo "== commands =="
run "every public command has its alias" - 'for a in pi pe prm toolkit sup sps sys-alerts clock-skew os-upgrade cud chc dut ds dg gfm gpcb gswp gcr gds gcmb gdel grd gfl amend rs fp fm ngs nvm-i nvm-up devtest headless win-clippy; do alias "$a" >/dev/null; done'
# Every function an alias points at is a command. One that ignores -h does its work
# instead: free_mem dropped the caches, ntp_sync restarted the service. Left out are the
# menus and the prompt's segment: parts for other code, not commands.
run "every command answers -h with its usage, and only that" - \
    'curl() { echo "ran curl"; }; sudo() { echo "ran sudo"; }; SUDO=sudo; n=0; bad=""
     for f in $(alias -p | sed -nE "s/^alias [^=]+=.([a-z][a-z0-9_]*).*/\1/p" | sort -u) mdb tz; do
         case "$f" in multiselect | radioselect | git_prompt) continue ;; esac
         declare -F "$f" >/dev/null || continue
         n=$((n + 1)); out=$("$f" -h 2>&1) && [[ "$out" == "usage: $f"* && "$out" != *"ran "* ]] || bad+=" $f"
     done; echo "of $n, without usage:$bad"; (( n > 50 )) && [[ -z "$bad" ]]'
run "unknown options are refused" - '! sys_update --bogus 2>/dev/null && ! sys_patch_status --bogus 2>/dev/null && ! clean_up_disk --bogus 2>/dev/null && ! os_upgrade --bogus 2>/dev/null'
# A kernel security fix is a new package (linux-image-<next ABI>): plain upgrade keeps it back
run "apt upgrade installs new packages, removes none" "OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=24.04" \
    'out=$(sys_update -n); grep -q "apt-get upgrade --with-new-pkgs" <<< "$out" && ! grep -q full-upgrade <<< "$out"'
# unattended-upgrades holds the dpkg lock for minutes; failing on it cost a whole day's
# run (2026-12-12). Every apt-get of the daily run waits for it instead.
run "every apt-get of the daily run waits for a busy lock" "OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=24.04" \
    'out=$(sys_update -n; sys_update -n -y; clean_up_disk -n)
     (( $(grep -c "apt-get" <<< "$out") == 6 && $(grep -c "DPkg::Lock::Timeout=600" <<< "$out") == 6 ))'
# Stand-ins on PATH (so `env apt-get` finds them too) for sudo, apt-get and dpkg, logging
# each call to $STUB/calls. Like the real one, apt-get refuses to upgrade while dpkg's
# journal holds an entry; dpkg (--configure -a) empties it.
printf '%s\n' '#!/bin/sh' 'exec "$@"' > "$BIN/sudo"
printf '%s\n' '#!/bin/sh' 'echo "apt-get $*" >> "$STUB/calls"' \
    'case " $* " in *" upgrade "*) [ -z "$(ls "$DPKG_ADMIN_DIR/updates")" ] || exit 100; exit "${UPGRADE_RC:-0}" ;; esac' > "$BIN/apt-get"
printf '%s\n' '#!/bin/sh' 'echo "dpkg $*" >> "$STUB/calls"' 'rm -f "$DPKG_ADMIN_DIR"/updates/*' > "$BIN/dpkg"
chmod +x "$BIN"/*
APT_HOST="OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=24.04"
STUBS='STUB=$(mktemp -d -p '"$BIN"'); mkdir "$STUB/updates"; export STUB DPKG_ADMIN_DIR=$STUB PATH='"$BIN"':$PATH'
run "-n of the maintenance commands runs neither apt-get nor dpkg" "$APT_HOST" \
    "$STUBS"'; sys_patch_status() { :; }; out=$(sys_update -n; clean_up_disk -n; sys_maintain -n 2>&1)
     grep -q upgrade <<< "$out"; grep -q autoremove <<< "$out"; [[ ! -e "$STUB/calls" ]]'
# A disk that filled up half way through an upgrade leaves dpkg's journal behind, and apt
# then refuses every later run until a person finishes it. Unattended, so no conffile
# question may stop it either.
run "a dpkg run cut off half way is finished, then the upgrade runs once more" "$APT_HOST" \
    "$STUBS"'; touch "$STUB/updates/0001"; sys_update -y >/dev/null 2>&1
     grep -qx "dpkg --force-confdef --force-confold --configure -a" "$STUB/calls" &&
     (( $(grep -c " upgrade " "$STUB/calls") == 2 ))'
run "any other failed upgrade is neither repaired nor retried, and its exit code stands" "$APT_HOST" \
    "$STUBS"'; export UPGRADE_RC=7; rc=0; sys_update -y >/dev/null 2>&1 || rc=$?
     (( rc == 7 )) && ! grep -q "^dpkg" "$STUB/calls" && (( $(grep -c " upgrade " "$STUB/calls") == 1 ))'
# What is left unpatched matters most when the upgrade failed, and the timer must still see the failure
run "sys_maintain reports patch status even after a failed update" - \
    '_disk_room() { :; }; sys_update() { return 3; }; sys_patch_status() { echo reported; }; rc=0; out=$(sys_maintain -y) || rc=$?; (( rc == 3 )) && grep -q reported <<< "$out"'
# A disk that fills half way through an upgrade leaves packages half installed: short of
# room, the daily run cleans up first, and upgrades only if that freed enough -- else it
# fails, so the timer shows it (and still reports what stays unpatched).
MAINT_STUBS='clean_up_disk() { echo cleaned; }; sys_update() { echo "updated $*"; }; sys_patch_status() { echo reported; }'
run "short of room even after cleanup, the upgrade is skipped and the run fails" - \
    "$MAINT_STUBS"'; _disk_room() { return 1; }; rc=0; out=$(sys_maintain -y 2>&1) || rc=$?
     (( rc == 1 )) && grep -q cleaned <<< "$out" && ! grep -q updated <<< "$out" &&
     grep -q "Upgrade skipped" <<< "$out" && grep -q reported <<< "$out"'
run "a cleanup that frees enough lets the upgrade run" - \
    "$MAINT_STUBS"'; n=0; _disk_room() { (( ++n > 1 )); }; out=$(sys_maintain -y 2>&1)
     grep -q cleaned <<< "$out" && grep -q "updated -y" <<< "$out"'
run "a dry run short of room still shows the upgrade" - \
    "$MAINT_STUBS"'; _disk_room() { return 1; }; out=$(sys_maintain -n 2>&1); grep -q "updated -n" <<< "$out"'
run "_disk_room names each filesystem short of room once" - \
    'out=$(_disk_room 999999 / / 2>&1) && exit 1; (( $(grep -c "free on /" <<< "$out") == 1 )) && [[ -z "$(_disk_room 0 / 2>&1)" ]]'
# A VM resumed from a pause keeps "NTP synchronized" with its clock hours behind: only an
# outside reference shows it, and an empty answer must never read as a skew (date -d "" is
# midnight today).
run "clock_skew reads hours off from the Date header" - \
    'curl() { printf "HTTP/1.1 204 No Content\r\nDate: %s\r\n\r\n" "$(date -u -d "-2 hours" "+%a, %d %b %Y %H:%M:%S GMT")"; }
     s=$(clock_skew); (( s >= 7195 && s <= 7205 ))'
run "clock_skew fails when no Date header comes back" - 'curl() { return 7; }; ! clock_skew 2>/dev/null'
# Nobody reads the daily log, so what needs a person is shown at every new shell: once per
# finding, nothing when all is well (or every terminal would cry wolf).
QUIET='d=$(mktemp -d); DOTFILES_RUN_DIR=$d SYSTEMD_UNIT_DIR=$d PKG_MGR=dnf DISK_ALERT_PCT=101; systemctl() { :; }'
run "sys_alerts is silent when nothing waits" - "$QUIET"'; [[ -z "$(sys_alerts 2>&1)" ]]'
run "sys_alerts names a reboot the daily run found (dnf)" - "$QUIET"'; touch "$d/reboot-required"; out=$(sys_alerts); grep -q "Reboot pending" <<< "$out"'
run "sys_alerts names a nearly full filesystem" - "$QUIET"'; DISK_ALERT_PCT=0; out=$(sys_alerts); grep -q "% full" <<< "$out"'
run "sys_alerts names a failed unit and points at its log" - "$QUIET"'; _systemd_booted() { :; }
     systemctl() { [[ $1 == list-units ]] && echo "dotfiles-ntp-sync.service loaded failed failed x"; return 0; }
     out=$(sys_alerts); grep -q "dotfiles-ntp-sync.service failed .*/ntp-sync.log" <<< "$out"'
run "sys_alerts names a timer that is not running" - "$QUIET"'; _systemd_booted() { :; }; touch "$d/dotfiles-sys-maint.timer"
     systemctl() { [[ $1 == is-active ]] && echo inactive; return 0; }
     out=$(sys_alerts); grep -q "dotfiles-sys-maint.timer is not running" <<< "$out"'
# "Needs Ubuntu Pro" on a host that has it sends its owner to attach again, when all that
# is missing is the next upgrade. PKG_MGR=- and the curl stub keep the other checks quiet.
PRO='PKG_MGR=-; curl() { return 7; }
     pro() { case "$2" in
         *cves*) echo "{\"result\":\"success\",\"data\":{\"attributes\":{\"packages\":{\"ffmpeg\":{\"cves\":[{\"name\":\"CVE-1\",\"fix_origin\":\"esm-apps\"}]}}}}}" ;;
         *)      echo "{\"data\":{\"attributes\":{\"enabled_services\":[$ON]}}}" ;;
     esac; }'
if command -v jq >/dev/null; then
    run "sps: an esm fix without Pro says how to get it" - \
        "$PRO"'; ON=""; out=$(sys_patch_status); grep -q "1 CVE(s) fixed in esm-apps.*needs Ubuntu Pro: dotfiles pro" <<< "$out"'
    run "sps: with esm-apps on, the same fix is just not installed yet" - \
        "$PRO"'; ON="{\"name\":\"esm-apps\"}"; out=$(sys_patch_status)
         grep -q "1 CVE(s) fixed in esm-apps, not installed" <<< "$out" && ! grep -q "needs Ubuntu Pro" <<< "$out"'
else
    echo "  SKIP  sps and Ubuntu Pro: needs jq"; skip=$((skip + 1))
fi
# No package manager updates these, so nobody hears of a fix unless this report says so
run "sps: rclone, nvm and Node behind their releases are named, each with its command" - \
    'PKG_MGR=-; pro() { return 1; }; rclone() { printf "rclone v1.70.0\n- os: x\n"; }
     nvm() { case "$1" in --version) echo 0.40.1 ;; current) echo v24.21.0 ;; esac; }
     curl() { case "$*" in
         *rclone.org*) echo "rclone v1.76.0" ;;
         *nvm-sh*)     echo "https://github.com/nvm-sh/nvm/releases/tag/v0.42.0" ;;
         *latest-v24*) printf "aa  node-v24.24.0-aix-ppc64.tar.gz\nbb  node-v24.24.0-linux-arm64.tar.xz\n" ;;
         *) return 22 ;; esac; }
     out=$(sys_patch_status)
     grep -q "rclone v1.70.0 installed, v1.76.0 released.*dotfiles rclone" <<< "$out"
     grep -q "nvm v0.40.1 installed, v0.42.0 released.*NODE_VERSION=24 bash" <<< "$out"
     grep -q "Node v24.21.0 installed, v24.24.0 released -- update: nvm-up 24" <<< "$out"'
run "sps: a site that does not answer is reported, and stops nothing" - \
    'PKG_MGR=-; pro() { return 1; }; rclone() { echo "rclone v1.70.0"; }; curl() { return 7; }
     nvm() { case "$1" in --version) echo 0.42.0 ;; current) echo v24.21.0 ;; esac; }
     out=$(sys_patch_status); (( $(grep -c "did not answer" <<< "$out") >= 3 ))'
# nvm.sh takes some 60 ms to find what these files say; asking it is the fallback
NVM_FIXTURE='export NVM_DIR=$(mktemp -d); mkdir -p "$NVM_DIR/alias/lts"
     for v in v22.9.0 v24.9.0 v24.21.0; do mkdir -p "$NVM_DIR/versions/node/$v/bin"; printf "#!/bin/sh\n" > "$NVM_DIR/versions/node/$v/bin/node"; done
     chmod +x "$NVM_DIR"/versions/node/*/bin/node
     echo lts/krypton > "$NVM_DIR/alias/lts/*"; echo v24.21.0 > "$NVM_DIR/alias/lts/krypton"
     echo "nvm() { echo \"nvm \$*\" >> \"$NVM_DIR/asked\"; }" > "$NVM_DIR/nvm.sh"
     load() { unset -f nvm; PATH=/usr/bin:/bin; echo "$1" > "$NVM_DIR/alias/default"; source "$ALIAS_DIR/.bash_nvm"; REPLY=$(type -P node || :); }'
run "the default Node is found from nvm's alias files, without asking nvm" - \
    "ALIAS_DIR='$ROOT/configs/alias'; $NVM_FIXTURE"'
     load "lts/*";   [[ "$REPLY" == */v24.21.0/bin/node && "$NVM_BIN" == */v24.21.0/bin ]]
     load 24;        [[ "$REPLY" == */v24.21.0/bin/node ]]
     load v22.9.0;   [[ "$REPLY" == */v22.9.0/bin/node ]]
     [[ ! -e "$NVM_DIR/asked" ]]
     load node;      grep -q "nvm use --silent default" "$NVM_DIR/asked"'
run "a shell inside one where another version is active keeps it" - \
    "ALIAS_DIR='$ROOT/configs/alias'; $NVM_FIXTURE"'
     echo 24 > "$NVM_DIR/alias/default"; PATH="$NVM_DIR/versions/node/v22.9.0/bin:/usr/bin:/bin"
     unset -f nvm; source "$ALIAS_DIR/.bash_nvm"; [[ "$(type -P node)" == */v22.9.0/bin/node ]]'
run "clean_home_caches -n lists a cache and deletes nothing" - \
    'out=$(clean_home_caches -n); grep -q "proj/target/debug/incremental" <<< "$out"; [[ -f "'"$CACHE"'/unit.o" ]]'
run "...with no terminal and no -y it deletes nothing either" - \
    '! clean_home_caches >/dev/null 2>&1; [[ -f "'"$CACHE"'/unit.o" ]]'
run "...and -y deletes the cache, not the project around it" - \
    'clean_home_caches -y >/dev/null; [[ ! -e "'"$CACHE"'" && -f "$HOME/proj/Cargo.toml" ]]'
# A member's own manifest makes cargo clean the workspace's target, not the one listed;
# the stand-in resolves it the way cargo does.
run "chc -d empties the build dir it listed, even inside a workspace" - \
    'w=$HOME/ws; mkdir -p "$w/target/debug" "$w/member/target/debug"; echo x > "$w/member/target/debug/bin"
     echo "[workspace]" > "$w/Cargo.toml"; echo "[package]" > "$w/member/Cargo.toml"
     cargo() { local t=""; while (( $# )); do [[ $1 == --target-dir ]] && t=$2; shift; done; rm -rf -- "${t:-$HOME/ws/target}"; }
     clean_home_caches -d -y -r "$w" >/dev/null; [[ ! -e "$w/member/target" && -f "$w/member/Cargo.toml" ]]; rm -rf "$w"'
run "log helpers write the DOTFILES_LOG_FILE sink" - 'f=$(mktemp); DOTFILES_LOG_FILE=$f log_ok probe >/dev/null; grep -q "\[OK\] probe" "$f"; rm -f "$f"'
run "prompt hook is added once and keeps PROMPT_COMMAND" - 'PROMPT_COMMAND=title; prompt_enable; prompt_enable; [[ $PROMPT_COMMAND == "build_ps1;title" ]]'
run "build_ps1 sets a prompt" - 'build_ps1; [[ $PS1 == *"\\W"* ]]'
# $(...) and `...` are legal in a branch name, and a clone checks the remote's branch out
# by itself: entering a stranger's repository must not run what it is called.
run "a password with @ : / % or a space reaches the server whole" - \
    'MONGO_PROJECT_DIR=$(mktemp -d) MONGO_DB_NAME=app MONGO_DB_USER="a@b" MONGO_SHELL=echo
     echo "MONGO_DB_KEY=\"p@s:s/w%r dé\"" > "$MONGO_PROJECT_DIR/.env.local"
     [[ "$(mdb --quiet)" == "mongodb://a%40b:p%40s%3As%2Fw%25r%20d%C3%A9@127.0.0.1:27017/app --quiet" ]]'
run "stop_dev signals every process on the port, and no other" - \
    'ss() { echo "LISTEN 0 511 *:3001 *:* users:((\"node\",pid=71,fd=3),(\"node\",pid=72,fd=3))"
            echo "LISTEN 0 511 127.0.0.1:3001 *:* users:((\"vite\",pid=73,fd=9))"
            echo "LISTEN 0 511 [::1]:3001 *:* users:((\"vite\",pid=73,fd=8))"
            echo "LISTEN 0 511 *:80 *:* users:((\"nginx\",pid=9,fd=6))"; }
     kill() { echo "kill $*"; }; out=$(stop_dev 3001); grep -qx "kill -s TERM 71 72 73" <<< "$out"'
run "serve_dir names each page and serves the folder to this machine only" - \
    'd=$(mktemp -d); touch "$d/index.html" "$d/reports.html"; ss() { :; }; python3() { echo "python3 $*"; }
     out=$(serve_dir "$d" 9000); grep -q "http://localhost:9000/index.html" <<< "$out"; grep -q "9000/reports.html" <<< "$out"
     grep -qx "python3 -I -m http.server 9000 --bind 127.0.0.1 -d $d" <<< "$out"'
run "...and starts nothing on a taken port, a bad port or a missing folder" - \
    'ss() { echo "LISTEN 0 5 127.0.0.1:8765 *:* users:((\"python3\",pid=71,fd=3))"; }; python3() { echo STARTED; }
     out=$(serve_dir "$HOME" 2>&1) && exit 1; [[ "$out" == *"taken by python3 (pid 71)"* && "$out" != *STARTED* ]]
     for bad in "$HOME 80a" "$HOME/none 9000" "" "-x"; do out=$(serve_dir $bad 2>&1) && exit 1; [[ "$out" != *STARTED* ]]; done'
run "gds ,2 drops stash 2 only" - \
    'cp -r "'"$REPO"'" "$TMPDIR/gds" && cd "$TMPDIR/gds"; git_drop_stashes -y ,2
     [[ "$(git stash list | sed "s/.*work //" | paste -sd" ")" == "4 3 1" ]]'
# A clone with a remote of its own: main, one merged and one unmerged branch, two tags,
# all of them pushed. `left` lists what is still there, on both sides.
GDEL='d=$(mktemp -d); git init -q --bare "$d/hub"; cp -r "'"$REPO"'" "$d/work"; cd "$d/work"
      export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@e GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@e
      git branch -D -q other; git branch -M main; git branch merged; git switch -q -c wip
      git commit -q --allow-empty -m wip; git switch -q main; git tag v1; git tag -a v2 -m two
      git remote add origin "$d/hub"; git push -q origin main merged wip v1 v2
      left() { { git for-each-ref --format="%(refname:lstrip=1)" refs/heads refs/tags
                 git ls-remote --heads --tags --refs origin | sed "s|.*refs/|origin/|"; } | sort | paste -sd" "; }
      all="heads/main heads/merged heads/wip origin/heads/main origin/heads/merged origin/heads/wip"
      all+=" origin/tags/v1 origin/tags/v2 tags/v1 tags/v2"; [[ "$(left)" == "$all" ]];'
run "gdel without names, or a yes, deletes nothing" - \
    "$GDEL"' out=$(git_delete_refs 2>&1) && exit 1; grep -q usage <<< "$out"
     git_delete_refs wip origin/wip; git_delete_refs -n -y "*" "origin/*"; [[ "$(left)" == "$all" ]]'
run "gdel deletes what it is told, here and on the remote" - \
    "$GDEL"' git_delete_refs -y wip origin/merged "tags/*" origin/tags/v2
     [[ "$(left)" == "heads/main heads/merged origin/heads/main origin/heads/wip origin/tags/v1" ]]'
run "a gdel glob keeps off the remote, main and the current branch" - \
    "$GDEL"' git switch -q wip; out=$(git_delete_refs -n "*" origin/tags/v1); grep -q "To delete (4)" <<< "$out"; git_delete_refs -y "*"
     [[ "$(left)" == "heads/main heads/wip origin/heads/main origin/heads/merged origin/heads/wip origin/tags/v1 origin/tags/v2" ]]
     git_delete_refs -y "origin/*" "tag*" 2>/dev/null && exit 1; git_delete_refs -y "origin/*"; [[ "$(left)" == "heads/main heads/wip origin/heads/main" ]]'
run "a name gdel cannot find stops it before it deletes anything" - \
    "$GDEL"' ! git_delete_refs -y wip origin/nope && ! git_delete_refs -y wip main; [[ "$(left)" == "$all" ]]'
run "gdel marks what is not merged, and each undo it prints works" - \
    "$GDEL"' before=$(git show-ref; git ls-remote --refs origin)
     out=$(git_delete_refs -y wip merged tags/v1 tags/v2 origin/wip origin/tags/v2 2>&1)
     [[ $(grep -c "NOT merged into main" <<< "$out") == 2 && $(grep -c "undo: git" <<< "$out") == 6 ]]
     [[ "$(git show-ref; git ls-remote --refs origin)" != "$before" ]]
     while read -r undo; do $undo 2>/dev/null; done < <(sed -n "s/.*(undo: \(.*\)).*/\1/p" <<< "$out")
     [[ "$(git show-ref; git ls-remote --refs origin)" == "$before" ]]'
# The keys a person would press: j moves, SPACE marks, ENTER confirms the menu, then y
run "the gdel menu deletes the marked ones after a yes, and none after a no" - \
    "$GDEL"' ui_tty() { :; }; printf " jj \n\n" | git_delete_refs; [[ "$(left)" == "$all" ]]
     printf " jj \ny\n" | git_delete_refs
     [[ "$(left)" == "heads/main heads/wip origin/heads/main origin/heads/merged origin/heads/wip origin/tags/v1 origin/tags/v2 tags/v2" ]]'
run "a remote that refuses is reported, and the rest still goes" - \
    "$GDEL"' git -C "$d/hub" config receive.denyDeletes true
     out=$(git_delete_refs -y merged origin/merged 2>&1) && exit 1; grep -q "Not deleted: origin/merged" <<< "$out"
     [[ "$(left)" == "${all/heads\/merged /}" ]]'
run "gcmb deletes the merged branches here and nothing else" - \
    "$GDEL"' git_clean_merged -n; [[ "$(left)" == "$all" ]]; git_clean_merged -y; [[ "$(left)" == "${all/heads\/merged /}" ]]'
run "a download is kept only with the published checksum" - \
    'd=$(mktemp -d); curl() { local o; while (( $# )); do [[ $1 == -o ]] && o=$2; shift; done; echo payload > "$o"; }
     good=$(echo payload | sha256sum | cut -d" " -f1)
     fetch_verified https://x.example/f "$good" "$d/f"; [[ -s "$d/f" ]]
     ! fetch_verified https://x.example/f "${good//[0-9]/0}" "$d/f"; [[ ! -e "$d/f" ]]
     out=$(fetch_verified https://x.example/f "" "$d/g" 2>&1) && exit 1; grep -q "No checksum published for f" <<< "$out"; [[ ! -e "$d/g" ]]'
# shfmt stopped shipping sha256sums.txt at v3.13.0; the digest is in the release JSON,
# one line, other assets around it. Anything but these two URLs is a 404.
run "shfmt installs with the digest GitHub lists for its own asset, never another" - \
    'd=$(mktemp -d); SUDO=""; release_arch() { echo arm64; }
     pay=$(echo shfmt-bin | sha256sum | cut -d" " -f1)
     json() { printf "{\"tag_name\":\"v9.1.0\",\"name\":\"\",\"assets\":[{\"name\":\"shfmt_v9.1.0_linux_amd64\",\"uploader\":{\"login\":\"m\"},\"digest\":\"sha256:%s\",\"browser_download_url\":\"x\"},{\"name\":\"shfmt_v9.1.0_linux_arm64\",\"uploader\":{\"login\":\"m\"},\"digest\":\"sha256:%s\",\"browser_download_url\":\"x\"}]}" "$pay" "$1"; }
     curl() { local o="" u=""; while (( $# )); do case $1 in -o) o=$2; shift ;; http*) u=$1 ;; esac; shift; done
              case $u in */releases/latest) json "$digest" ;; */download/v9.1.0/shfmt_v9.1.0_linux_arm64) echo shfmt-bin > "$o" ;; *) return 22 ;; esac; }
     install() { cp "${@: -2:1}" "$d/installed"; }
     digest=$pay; ensure_shfmt -f; [[ "$(cat "$d/installed")" == shfmt-bin ]]
     rm "$d/installed"; digest=${pay//[0-9]/0}; ! ensure_shfmt -f; [[ ! -e "$d/installed" ]]'
# White or bright yellow text disappears on a light terminal
run "the prompt has no text that a light or a dark terminal would swallow" - \
    'cd "'"$REPO"'"; build_ps1; ! grep -qE "\[(37|93|97)m" <<< "$PS1"; [[ "$PS1" == *$'"'\\e[39m'"'* ]]'
run "a branch name is shown, never run" - \
    'cd "$(mktemp -d)"; git init -q
     for name in "\$(touch\${IFS}PWNED)" "x\`touch\${IFS}PWNED\`" "a\$HOME"; do
         git symbolic-ref HEAD "refs/heads/$name"; build_ps1; shown="${PS1@P}"
         [[ ! -e PWNED && "$shown" == *"$name"* ]] || exit 1
     done'
# Minimal RHEL-family images have no `hostname`; neither may break the prompt
run "the prompt survives without ip and hostname" - 'ip() { return 1; }; hostname() { return 127; }; build_ps1; [[ -z "$(get_ip)" ]]'

echo ""
echo "== development and test tools =="
# Each dev tool is attack surface, so none may slip into the everyday toolkit.
run "dev tools are opt-in, never in the toolkit" - \
    '[[ " ${SYS_DEVTEST[*]} " == *" xvfb "* ]] && [[ " ${SYS_TOOLKIT[*]} ${SYS_TOOLKIT_OPTIONAL[*]} " != *" xvfb "* ]]'
run "rhel: xvfb and xauth have their Xorg names" - \
    '[[ "$(_pkg_name dnf xvfb)" == xorg-x11-server-Xvfb && "$(_pkg_name dnf xauth)" == xorg-x11-xauth ]]'
run "the dev toolkit dry run succeeds" - 'sys_devtest -n >/dev/null'
# Xvfb has a long CVE history; run_headless is the only way it starts, so its
# lock-down must not erode: no TCP listener, a cookie for every client, no GLX.
run "headless keeps Xvfb locked down: no TCP, a cookie, no GLX" - \
    'out=$(run_headless -n true 2>&1)
     grep -q -- "-nolisten tcp" <<< "$out" && grep -q -- "-auth " <<< "$out" && grep -q -- "-extension GLX" <<< "$out"'
run "headless with nothing to run and no terminal fails with usage" - \
    'out=$(run_headless 2>&1) && exit 1; grep -q usage <<< "$out"'
run "headless refuses a malformed --screen" - '! run_headless -n --screen 1920x1080 true 2>/dev/null'
# With no arguments win_clippy must be as strict as CI, or it would pass code CI rejects.
run "win_clippy defaults to the CI lint level" - \
    'win_clippy -n | grep -q -- "--workspace --all-targets -- -D warnings"'

echo ""
echo "== release upgrades (dry runs only) =="
UBUNTU="OS_FAMILY=debian OS_ID=ubuntu OS_VERSION=22.04"
ROCKY="OS_FAMILY=rhel OS_ID=rocky OS_VERSION=9.6"
run "with no action and no terminal it fails with usage" - \
    'out=$(os_upgrade 2>&1) && exit 1; grep -q usage <<< "$out"'
run "ubuntu: run = full update (do-release-upgrade refuses kept-back updates), backup, upgrade" "$UBUNTU" \
    'out=$(os_upgrade -n run 2>&1)
     grep -q "apt-get full-upgrade" <<< "$out" && grep -q "etc.tar.gz" <<< "$out" &&
     grep -q "apt-mark showmanual" <<< "$out" && grep -q "would run: .*do-release-upgrade$" <<< "$out"'
run "ubuntu: -y makes the upgrade non-interactive" "$UBUNTU" \
    'os_upgrade -n -y run 2>&1 | grep -q "do-release-upgrade -f DistUpgradeViewNonInteractive"'
run "rocky: run refuses before touching anything" "$ROCKY" \
    'out=$(os_upgrade -n run 2>&1) && exit 1
     grep -q "No in-place upgrade for rocky" <<< "$out" && ! grep -q "would run" <<< "$out"'
run "rocky: backup saves what a reinstall needs" "$ROCKY" \
    'out=$(os_upgrade -n backup); grep -q "repoquery --userinstalled" <<< "$out" && grep -q "etc.tar.gz" <<< "$out"'
run "ubuntu: cleanup ends in clean_up_disk" "$UBUNTU" 'out=$(os_upgrade -n cleanup 2>&1); grep -q "apt-get autoremove" <<< "$out"'
# apt stubs: oldlib/oldmeta are the old release's (logged obsolete), mydeb is a local
# .deb (obsolete, not logged), user-dev still depends on oldlib. Purging the old
# release must never take user-dev or mydeb along.
APT_STUBS='log=$(mktemp); echo "x DEBUG Obsolete: oldlib oldmeta" > "$log"; OS_UPGRADE_UBUNTU_LOG=$log
     apt() { printf "%s\n" Listing... "oldlib/now 1 arm64 [installed,local]" "oldmeta/now 1 arm64 [installed,local]" "mydeb/now 1 arm64 [installed,local]"; }'
run "ubuntu: cleanup purges the old release, keeping what depends on it via its replacement" "$UBUNTU" \
    "$APT_STUBS"'
     apt-get() { case " $* " in
         *" user-dev+ "*) printf "%s\n" "Purg oldlib [1]" "Purg oldmeta [1]" "Inst newlib (2 x)" ;;
         *" -s "*)        printf "%s\n" "Purg oldlib [1]" "Purg oldmeta [1]" "Purg user-dev [1]" ;;
     esac; }
     out=$(os_upgrade -n cleanup 2>&1)
     grep -q "would run: .*apt-get purge -y oldlib oldmeta user-dev+$" <<< "$out" &&
     grep -q "install  newlib" <<< "$out" && ! grep -q "remove   user-dev" <<< "$out" &&
     grep -A1 "not from the old release" <<< "$out" | grep -q mydeb'
run "ubuntu: cleanup purges nothing when apt cannot keep the dependents" "$UBUNTU" \
    "$APT_STUBS"'
     apt-get() { printf "%s\n" "Purg oldlib [1]" "Purg oldmeta [1]" "Purg user-dev [1]"; }
     out=$(os_upgrade -n cleanup 2>&1)
     ! grep -q "apt-get purge -y oldlib" <<< "$out" && grep -q "apt finds no way to keep" <<< "$out"'
run "rocky: cleanup ends in clean_up_disk" "$ROCKY" 'out=$(os_upgrade -n cleanup 2>&1); grep -q "dnf autoremove" <<< "$out"'
run "a distro is added by its hooks alone" "OS_FAMILY=debian OS_ID=testos OS_VERSION=1" \
    '_os_upgrade_testos_run() { echo HOOKED; }
     os_upgrade -n run 2>&1 | grep -q HOOKED && ! OS_ID=debian os_upgrade -n run >/dev/null 2>&1'

echo ""
echo "== one name, several packages =="
# Stand-ins for a RHEL host: rpm knows what has a file in $RPMDB, dnf adds and removes
# them. Like the real ones, neither takes two names in one argument.
RPMBIN="$TMP/rpmbin"
mkdir -p "$RPMBIN"
cp "$BIN/sudo" "$RPMBIN/sudo"
printf '%s\n' '#!/bin/sh' '[ -e "$RPMDB/$2" ]' > "$RPMBIN/rpm"
printf '%s\n' '#!/bin/sh' 'for a; do case "$a" in *" "*) exit 1 ;; esac; done' \
    'case "$1" in install) shift 2; cd "$RPMDB" && touch "$@" ;; remove) shift 2; cd "$RPMDB" && rm -f "$@" ;; esac' > "$RPMBIN/dnf"
chmod +x "$RPMBIN"/*
RHEL_HOST="OS_FAMILY=rhel OS_ID=rocky OS_VERSION=9.4"
RPM_STUBS='RPMDB=$(mktemp -d); export RPMDB PATH='"$RPMBIN"':$PATH'
run "rhel: pe build-essential installs gcc, gcc-c++ and make, and pi then sees it" "$RHEL_HOST" \
    "$RPM_STUBS"'; ! pkg_installed build-essential >/dev/null 2>&1; pkg_ensure -y build-essential >/dev/null
     [[ "$(ls "$RPMDB" | paste -sd " ")" == "gcc gcc-c++ make" ]]; pkg_installed build-essential >/dev/null'
run "rhel: one of the three missing is not installed" "$RHEL_HOST" \
    "$RPM_STUBS"'; touch "$RPMDB/gcc" "$RPMDB/make"; ! pkg_installed build-essential >/dev/null 2>&1'
run "rhel: prm removes those that are there" "$RHEL_HOST" \
    "$RPM_STUBS"'; touch "$RPMDB/gcc" "$RPMDB/other"; pkg_remove -y build-essential >/dev/null; [[ "$(ls "$RPMDB")" == other ]]'
run "rhel: a package that is not needed there is no error" "$RHEL_HOST" \
    "$RPM_STUBS"'; out=$(pkg_ensure -y python3-venv); grep -q "not needed on dnf" <<< "$out"'

echo ""
echo "Assertions: ${pass} passed, ${fail} failed, ${skip} skipped"
(( fail == 0 )) || { echo "SMOKE: FAIL"; exit 1; }
echo "SMOKE: PASS"
