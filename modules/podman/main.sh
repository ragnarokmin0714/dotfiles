#!/usr/bin/env bash
# @desc   Rootless Podman from the distro's own repos, no daemon, run by DEPLOY_USER
# @order  60
#
# Podman rather than Docker: no daemon to keep running, no third-party repo that installs
# packages as root, and the same isolation (user namespaces plus runc).
#
# Rootless only: root's API socket and timers, which the apt package starts, never run,
# and DEPLOY_USER needs no group and no sudo. No linger either, so containers end with
# the user's last session. Ubuntu 24.04+ forbids unprivileged user namespaces unless an
# AppArmor profile allows them; its apparmor package brings the one podman needs.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start
df_need_root

if [[ "$DEPLOY_USER" == root ]]; then
    df_is_dry || die "Rootless Podman needs a non-root DEPLOY_USER (config.local.sh)"
    log_warn "DEPLOY_USER is root -- a real run would stop here"
fi
if ! grep -qs "^${DEPLOY_USER}:" "$(df_path /etc/subuid)" || ! grep -qs "^${DEPLOY_USER}:" "$(df_path /etc/subgid)"; then
    df_is_dry || die "${DEPLOY_USER} has no range in /etc/subuid or /etc/subgid -- add one (usermod --add-subuids/--add-subgids, 65536 ids)"
    log_warn "${DEPLOY_USER} has no /etc/subuid or /etc/subgid range -- a real run would stop here"
fi

case "$OS_FAMILY" in
    debian)
        # apt installs no recommended packages here, so what rootless needs is named.
        # runc by name, or apt picks crun, which on Ubuntu is in universe: its security
        # fixes need Ubuntu Pro, while runc's come to everyone.
        PACKAGES=(podman runc uidmap catatonit dbus-user-session)
        # Podman 5 reaches the network through passt, older ones through slirp4netns.
        # netavark stands in for the CNI plugins (45 MB) wherever it is packaged.
        case "${OS_ID}:${OS_MAJOR}" in
            ubuntu:20)
                df_is_dry || die "Ubuntu 20.04 has no podman package -- upgrade the release first (os_upgrade)"
                log_warn "Ubuntu 20.04 has no podman package -- a real run would stop here"
                PACKAGES+=(slirp4netns) ;;
            ubuntu:22 | debian:11) PACKAGES+=(slirp4netns) ;;
            ubuntu:24 | debian:12) PACKAGES+=(slirp4netns netavark) ;;
            *)                     PACKAGES+=(passt netavark) ;;
        esac
        ;;
    # The rpm requires its own network and id-mapping tools, and Red Hat maintains crun
    rhel) PACKAGES=(podman) ;;
esac

# Masked before the packages arrive: on apt they enable and start as they install.
df_run systemctl mask --now podman.socket podman.service podman-restart.service \
    podman-auto-update.timer podman-auto-update.service podman-clean-transient.service

pkg_install "${DF_N[@]}" "${PACKAGES[@]}"

# --memory/--cpus/--pids-limit need cgroup v2 controllers delegated to user sessions;
# older systemd leaves cpu out.
printf '[Service]\nDelegate=cpu memory pids\n' \
    | df_write /etc/systemd/system/user@.service.d/dotfiles-delegate.conf
df_run systemctl daemon-reload
[[ -f /sys/fs/cgroup/cgroup.controllers ]] \
    || log_warn "cgroup v1 host: rootless containers run, but resource limits are not enforced"

# Only from a session of the user's own: without its runtime dir, podman would record a
# fallback one in its database on first use.
df_as_user '
set -euo pipefail
cd
export XDG_RUNTIME_DIR=/run/user/$(id -u)
[ -d "$XDG_RUNTIME_DIR" ] || { echo "not logged in -- check later with: podman info"; exit 0; }
podman info --format "podman {{.Version.Version}}: rootless={{.Host.Security.Rootless}} runtime={{.Host.OCIRuntime.Name}} limits={{.Host.CgroupControllers}} storage={{.Store.GraphDriverName}}"
'
log_ok "Rootless Podman ready for ${DEPLOY_USER}"
