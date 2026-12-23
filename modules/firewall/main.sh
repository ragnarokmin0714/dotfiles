#!/usr/bin/env bash
# @desc   Firewall: inbound TCP allowed on exactly FIREWALL_ALLOW_PORTS, the rest denied
# @order  81
# @manual
#
# Declarative: existing port rules are replaced by FIREWALL_ALLOW_PORTS (config.sh), so
# re-running converges instead of piling up rules. ufw on debian, firewalld on rhel --
# where a service opens ports too: the public zone starts with cockpit (9090) allowed.
# Only dhcpv6-client is left (UDP; the host's own address may depend on it).
# Refuses a list without 22, and asks before resetting the rules.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start
df_need_root

# [*]: a config.local.sh from before 2026-12-23 may still hold an array
read -ra ports <<< "${FIREWALL_ALLOW_PORTS[*]}"
[[ " ${ports[*]} " == *" 22 "* ]] || die "Port 22 (SSH) is not in FIREWALL_ALLOW_PORTS -- refusing to lock you out"
log_info "Allowed inbound TCP after this: ${ports[*]}"
if ! df_is_dry; then
    confirm "Replace the current firewall rules?" || { log_info "Cancelled"; exit 0; }
fi

case "$OS_FAMILY" in
    debian)
        pkg_install "${DF_N[@]}" ufw
        df_run ufw --force reset
        df_run ufw default deny incoming
        df_run ufw default allow outgoing
        for port in "${ports[@]}"; do df_run ufw allow "${port}/tcp"; done
        df_run ufw --force enable
        df_is_dry || ufw status verbose
        ;;
    rhel)
        pkg_install "${DF_N[@]}" firewalld
        df_run systemctl enable --now firewalld
        df_run firewall-cmd --set-default-zone=public
        if df_is_dry; then
            log_info "[dry-run] remove every other port and service from the public zone, except dhcpv6-client"
        else
            for existing in $(firewall-cmd --permanent --list-ports); do
                firewall-cmd --permanent --remove-port="$existing" >/dev/null
            done
            for existing in $(firewall-cmd --permanent --list-services); do
                [[ "$existing" == dhcpv6-client ]] || firewall-cmd --permanent --remove-service="$existing" >/dev/null
            done
            rich=$(firewall-cmd --permanent --list-rich-rules)
            [[ -z "$rich" ]] || log_warn "Rich rules are left as they are -- review them: ${rich}"
        fi
        for port in "${ports[@]}"; do df_run firewall-cmd --permanent --add-port="${port}/tcp"; done
        df_run firewall-cmd --reload
        df_is_dry || firewall-cmd --list-all
        ;;
esac
log_ok "Firewall allows TCP ${ports[*]}"
