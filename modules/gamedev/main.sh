#!/usr/bin/env bash
# @desc   Game development: Blender, ffmpeg, gettext, clang + mold; Rust links through mold
# @order  66
# @manual
#
# Opt-in: only the machine games are built on needs it (3D models scripted in Blender,
# sound clips cut with ffmpeg, translations checked with msgfmt). Everything comes from
# the distro's own repositories, on the RHEL family with EPEL, where ffmpeg is
# ffmpeg-free; none of it runs as a service or opens a port.
# Rust: once clang and mold are on the host, DEPLOY_USER's ~/.cargo/config.toml gets a
# managed block linking this machine's own target through mold (much quicker relinks).
# Settings the user already has there for that target are never overridden -- TOML
# forbids the same table twice, and cargo then refuses to run at all, so the block is
# skipped with a warning instead.
# The price: cargo takes rustflags from one place only, and a target's come before
# [build]'s. A project that sets [build] rustflags has to move them to its own
# [target.<triple>], which cargo adds to these.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start
df_need_root

GAMEDEV_PACKAGES=(blender ffmpeg gettext clang mold)

case "$PKG_MGR" in
    apt) df_run apt-get update -qq ;;
    dnf) pkg_enable_epel "${DF_N[@]}"; df_run dnf makecache -q ;;
esac
pkg_install "${DF_N[@]}" "${GAMEDEV_PACKAGES[@]}"

cfg="$DEPLOY_HOME/.cargo/config.toml"
case "$(uname -m)" in
    x86_64 | aarch64) triple="$(uname -m)-unknown-linux-gnu" ;;
    *) log_warn "No mold setup for $(uname -m) -- ${cfg} left alone"; exit 0 ;;
esac
if ! df_is_dry && ! { command -v clang && command -v mold; } &>/dev/null; then
    log_warn "clang or mold is missing -- Rust keeps its default linker (${cfg} left alone)"
    exit 0
fi

df_block_check "$cfg" cargo-mold
target=$(df_path "$cfg")
# The user's own settings for this target, outside our block, in any way TOML can write
# them: [target.X], target.X.linker = ..., or X.linker = ... / X = {...} under [target]
if [[ -f "$target" ]] && awk -v x="$triple" '
        $0 == "# >>> dotfiles:cargo-mold >>>" { skip = 1; next }
        $0 == "# <<< dotfiles:cargo-mold <<<" { skip = 0; next }
        !skip {
            line = $0; sub(/#.*/, "", line); gsub(/[ \t"\047]/, "", line)
            if (line == "[target." x "]") found = 1
            sub(/^target\./, "", line)
            if (index(line, x ".") == 1 || index(line, x "=") == 1) found = 1
        }
        END { exit !found }' "$target"; then
    log_warn "${cfg} already has its own settings for ${triple} -- mold not added; to use it, put there:"
    log_warn "  linker = \"clang\"  and  rustflags = [\"-C\", \"link-arg=-fuse-ld=mold\"]"
    exit 0
fi

df_block "$cfg" cargo-mold "# While these rustflags are here, cargo ignores a project's [build] rustflags
[target.${triple}]
linker = \"clang\"
rustflags = [\"-C\", \"link-arg=-fuse-ld=mold\"]"

# df_block creates a missing file and directory as the caller: under sudo that is root,
# inside the user's home. Hand them back.
if (( EUID == 0 )) && ! df_is_dry; then
    owner="${DEPLOY_USER}:$(id -gn "$DEPLOY_USER" 2>/dev/null || echo "$DEPLOY_USER")"
    chown "$owner" "$DEPLOY_HOME/.cargo" "$cfg"
fi
log_ok "Game development tools in place; Rust links ${triple} through mold"
