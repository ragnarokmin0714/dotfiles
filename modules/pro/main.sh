#!/usr/bin/env bash
# @desc   Ubuntu Pro: attach this host and enable esm-apps + esm-infra (Ubuntu only)
# @order  15
# @manual
#
# Packages from universe (ffmpeg, calibre, ...) get no free security fixes; esm-apps
# carries them. Opt-in: each host takes one of the account's machines (5 on the free
# personal plan), and attaching needs a person. Without a token, `pro attach` shows a
# code to confirm in a browser, so no token is stored here, in config.local.sh or in
# the log. Nothing else of Pro is enabled (--no-auto-enable). This only opens the
# source: the daily sys-maint installs the fixes, and sys_patch_status reports the rest.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start

SERVICES=(esm-apps esm-infra)

if [[ "$OS_ID" != ubuntu ]]; then
    log_info "Ubuntu Pro is only for Ubuntu -- nothing to do on ${OS_ID}"
    exit 0
fi
df_need_root
pkg_install "${DF_N[@]}" ubuntu-pro-client jq

# Asking pro changes nothing, so a dry run shows this host's real state. A --root sandbox
# is not this host, and a dry run may lack the tools: both plan the whole setup.
attached=false enabled=""
if [[ -z "$DF_ROOT" ]] && command -v pro &>/dev/null && command -v jq &>/dev/null; then
    attached=$(pro api u.pro.status.is_attached.v1 | jq -r '.data.attributes.is_attached')
    enabled=$(pro_services)
fi

if [[ "$attached" == true ]]; then
    log_ok "Already attached to Ubuntu Pro"
else
    df_is_dry || ui_tty || die "Attaching needs a person to confirm a code in a browser -- run it from a terminal: dotfiles pro"
    # pro prints the address in plain text between its other lines, where it is easy to miss.
    df_is_dry || log_banner "Open https://ubuntu.com/pro/attach in a browser and enter the code below"
    df_run pro attach --no-auto-enable
fi

for s in "${SERVICES[@]}"; do
    if grep -qx "$s" <<< "$enabled"; then
        log_ok "${s} already enabled"
    else
        df_run pro enable --assume-yes "$s"
    fi
done
df_is_dry && exit 0

enabled=$(pro_services)
for s in "${SERVICES[@]}"; do
    grep -qx "$s" <<< "$enabled" || die "${s} is still off -- see: pro status"
done
log_ok "${SERVICES[*]} enabled -- the daily sys-maint installs the fixes (now: sup)"
