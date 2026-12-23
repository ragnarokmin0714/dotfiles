#!/usr/bin/env bash
# @desc   Claude Code: agents, commands, skills, hooks, settings -> ~/.claude of DEPLOY_USER
# @order  50
#
# User-level: run it as the user, or with sudo for DEPLOY_USER. ~/.claude also holds
# live state (sessions, projects, history) and skills/agents from plugins and syncs, so
# the four directories are shared: each keeps a .dotfiles-manifest of what dotfiles put
# there, and only those files are ever removed when the repo drops them -- everything
# else in ~/.claude is left alone. Replaced files are backed up first (DF_BACKUP_DIR).
# settings.json is the one file Claude Code also writes (/config, "always allow"): when it
# differs from what the last run installed, the changes are shown before they are replaced.
# Not deployed:
# settings.local.example.json and CLAUDE.example.md -- templates to copy by hand.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start

if (( EUID != 0 )) && [[ "$(id -un)" != "$DEPLOY_USER" ]] && ! df_is_dry; then
    die "Run as ${DEPLOY_USER}, or with sudo"
fi

src="$DOTFILES_ROOT/configs/claude"
dst="$DEPLOY_HOME/.claude"
owner="${DEPLOY_USER}:$(id -gn "$DEPLOY_USER" 2>/dev/null || echo "$DEPLOY_USER")"

for dir in agents commands skills; do
    df_install_dir -M -o "$owner" "$src/$dir" "$dst/$dir"
done
df_install_dir -M -m 0755 -o "$owner" -v df_check_bash "$src/hooks" "$dst/hooks"

live=$(df_path "$dst/settings.json")
last=$(df_path "$dst/.dotfiles-settings.json")      # what the last run installed
replace=1
if [[ -f "$live" ]] && ! df_same "$live" "$src/settings.json" && ! df_same "$live" "$last"; then
    base="$last"
    [[ -f "$base" ]] || base="$src/settings.json"
    log_warn "${dst}/settings.json was changed here. These changes go, unless they are added to the repo's copy:"
    if command -v diff >/dev/null; then
        diff -U1 --label "from dotfiles" --label "on this host" "$base" "$live" || :   # 1 = they differ
    else                                            # minimal RHEL-family images have no diffutils
        { grep -vxFf "$live" "$base" || :; } | sed 's/^/-/'
        { grep -vxFf "$base" "$live" || :; } | sed 's/^/+/'
    fi
    if ! (( DF_DRY_RUN )); then
        confirm "Replace it with the repo's copy? (a backup is kept)" || replace=0
    fi
fi
if (( replace )); then
    df_install -o "$owner" "$src/settings.json" "$dst/settings.json"
    df_install -o "$owner" "$src/settings.json" "$dst/.dotfiles-settings.json"
else
    log_warn "Kept ${dst}/settings.json as it is -- the repo's copy was not installed"
fi
df_install -o "$owner" "$src/CLAUDE.md" "$dst/CLAUDE.md"

# install -D creates missing parent directories as the caller: under sudo that is
# root, inside the user's home. Hand them back.
if (( EUID == 0 )) && ! df_is_dry; then
    chown "$owner" "$dst"
    chown -R "$owner" "$dst/agents" "$dst/commands" "$dst/skills" "$dst/hooks"
fi
log_ok "Claude Code config deployed to ${dst} -- start a new session to pick it up"
