#!/usr/bin/env bash
# @desc   Game development: Blender, ffmpeg, gettext, clang + mold; Rust links through mold
# @order  66
# @manual
#
# Opt-in: only the machine games are built on needs it (chonkGene: 3D models scripted in
# Blender, sound clips cut with ffmpeg, translations checked with msgfmt). Everything
# comes from the distro's own repositories; none of it runs as a service or opens a port.
# The RHEL family carries none of blender, ffmpeg or mold in its own repositories (only
# third-party ones such as RPM Fusion): PKG_NAME_MAP skips them there with a warning,
# and adding such a repository is left to the admin.
# Rust: once clang and mold are on the host, DEPLOY_USER's ~/.cargo/config.toml gets a
# managed block linking this machine's own target through mold (much quicker relinks).
# A [target.<triple>] table the user already has there is never overridden -- TOML
# forbids the same table twice, so the block is skipped with a warning instead.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start
df_need_root

GAMEDEV_PACKAGES=(blender ffmpeg gettext clang mold)

case "$PKG_MGR" in
    apt) df_run apt-get update -qq ;;
    dnf) df_run dnf makecache -q ;;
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
# The user's own table for this target, outside our block (spaces and quotes aside)
if [[ -f "$target" ]] && awk -v want="[target.${triple}]" '
        $0 == "# >>> dotfiles:cargo-mold >>>" { skip = 1; next }
        $0 == "# <<< dotfiles:cargo-mold <<<" { skip = 0; next }
        !skip { line = $0; gsub(/[ \t"]/, "", line); if (line == want) found = 1 }
        END { exit !found }' "$target"; then
    log_warn "${cfg} already has its own [target.${triple}] -- mold not added; to use it, put there:"
    log_warn "  linker = \"clang\"  and  rustflags = [\"-C\", \"link-arg=-fuse-ld=mold\"]"
    exit 0
fi

df_block "$cfg" cargo-mold "[target.${triple}]
linker = \"clang\"
rustflags = [\"-C\", \"link-arg=-fuse-ld=mold\"]"

# df_block creates a missing file and directory as the caller: under sudo that is root,
# inside the user's home. Hand them back.
if (( EUID == 0 )) && ! df_is_dry; then
    owner="${DEPLOY_USER}:$(id -gn "$DEPLOY_USER" 2>/dev/null || echo "$DEPLOY_USER")"
    chown "$owner" "$DEPLOY_HOME/.cargo" "$cfg"
fi
log_ok "Game development tools in place; Rust links ${triple} through mold"
