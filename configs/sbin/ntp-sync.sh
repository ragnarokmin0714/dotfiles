#!/usr/bin/env bash
# @file ntp-sync.sh
# @brief Re-sync the clock when it is unsynchronized or far off. Unattended.
# @description
#   Deployed to /usr/local/sbin by the maint module; systemd runs it a minute after boot
#   and every 10 minutes after that (dotfiles-ntp-sync.timer). Two tests, because the
#   NTP daemon's own flag is not enough: a VM paused while its host sleeps resumes with
#   the clock hours behind and timedatectl still saying "synchronized". So the clock is
#   also compared with a web server's (clock_skew). Silent while both agree, so
#   /var/log/dotfiles/ntp-sync.log only grows when something was wrong. Exits 1 when the
#   clock is still wrong after the re-sync, which marks the unit failed (sys_alerts).
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# shellcheck source=/dev/null
source /etc/profile.d/.alias/.bash_aliases || { echo "ntp-sync: alias library missing (run: dotfiles shell)" >&2; exit 1; }

# Succeed when NTP reports sync and the reference agrees -- or cannot be reached: then
# the flag is all there is to go on. Sets skew ("" when unknown).
clock_ok() {
    skew=$(clock_skew 2>/dev/null) || skew=""
    [[ "$(timedatectl show --property=NTPSynchronized --value 2>/dev/null)" == yes ]] &&
        { [[ -z "$skew" ]] || (( ${skew#-} <= CLOCK_MAX_SKEW )); }
}

skew=""
clock_ok && exit 0

log_banner "NTP Sync"
if [[ -n "$skew" ]] && (( ${skew#-} > CLOCK_MAX_SKEW )); then
    log_warn "System clock is ${skew}s off ${CLOCK_CHECK_URL} -- re-syncing"
else
    log_warn "System clock is not synchronized -- re-syncing"
fi
ntp_sync || { log_err "NTP sync failed"; exit 1; }

# The daemon steps the clock on its first answer after the restart: seconds, longer while
# the network comes back after a resume.
for _ in 1 2 3 4 5 6; do
    sleep 5
    if clock_ok; then
        log_ok "Clock in sync${skew:+ (${skew}s off ${CLOCK_CHECK_URL})}"
        exit 0
    fi
done
log_err "Clock still wrong 30s after the re-sync${skew:+ (${skew}s off ${CLOCK_CHECK_URL})} -- check: ntp-status"
exit 1
