#!/usr/bin/env bash
# @desc   Maintenance: daily update + cleanup, clock check (systemd timers), logs, rotation
# @order  30
#
#   configs/sbin/        -> SBIN_DIR       (0750)  sys-maint.sh, ntp-sync.sh
#   configs/logrotate.d/ -> LOGROTATE_DIR  (0644)  rotation for DOTFILES_LOG_DIR/*.log (0640 root:adm)
#   configs/systemd/     -> SYSTEMD_UNIT_DIR (0644) the schedule: dotfiles-*.timer + .service
# The scripts source the deployed alias library (sys_maintain, ntp_sync, log_*), so the
# shell module must have run. Each file is validated before it lands: bash -n,
# logrotate's own parser, systemd-analyze verify.
# Timers, not cron: cron drops a run that falls while the machine sleeps or its VM is
# paused; a timer catches up on resume (and Persistent=true at the next boot).
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start
df_need_root

if [[ ! -f "$(df_path "$ALIAS_DIR/.bash_aliases")" ]] && ! (( DF_DRY_RUN )); then
    die "The maintenance scripts load ${ALIAS_DIR} -- deploy it first: install.sh shell maint"
fi

pkg_install "${DF_N[@]}" logrotate
df_mkdir -m 0755 "$DOTFILES_LOG_DIR"
# Logs are 0640 root:adm, so an adm member reads them without sudo. logrotate creates
# each new file that way; this creates them before the first run's append would (0644),
# and brings files and archives from before that rule into line.
for log in sys-maint.log ntp-sync.log; do
    [[ -e "$(df_path "$DOTFILES_LOG_DIR/$log")" ]] ||
        df_run install -m 0640 -g adm /dev/null "$DOTFILES_LOG_DIR/$log"
done
df_run find "$DOTFILES_LOG_DIR" -maxdepth 1 -type f -name '*.log*' \
    \( ! -group adm -o ! -perm 0640 \) -exec chgrp adm {} + -exec chmod 0640 {} +
df_install_dir -m 0750 -v df_check_bash      "$DOTFILES_ROOT/configs/sbin"        "$SBIN_DIR"
df_install_dir -m 0644 -v df_check_logrotate "$DOTFILES_ROOT/configs/logrotate.d" "$LOGROTATE_DIR"
# The unit directory is the distro's and the admin's too: a manifest, so only units
# dotfiles installed are ever removed.
df_install_dir -m 0644 -v df_check_systemd -M "$DOTFILES_ROOT/configs/systemd"     "$SYSTEMD_UNIT_DIR"
# The cron schedule these timers replace; left in place, every job would run twice.
df_remove "$CRON_DIR/dotfiles-maint" "replaced by the dotfiles-* systemd timers"

# The same scripts scheduled somewhere else -- /etc/crontab, another drop-in, a user
# crontab, e.g. from the old hand-installed docs/cron/crontab -- would run twice.
# Other people's crontabs are not ours to edit: name them, so a person removes them.
warn_duplicate_schedules() {
    local f
    local -a hits=()
    for f in "$(df_path /etc/crontab)" "$(df_path "$CRON_DIR")"/* \
             "$(df_path /var/spool/cron/crontabs)"/* "$(df_path /var/spool/cron)"/*; do
        [[ -f "$f" && -r "$f" ]] || continue
        # Removed above -- except in a dry run, which only says it would.
        [[ "$f" == "$(df_path "$CRON_DIR/dotfiles-maint")" ]] && continue
        grep -qE '^[^#]*(sys-maint|ntp-sync)\.sh' "$f" 2>/dev/null && hits+=("${f#"$DF_ROOT"}")
    done
    (( ${#hits[@]} )) || return 0
    log_warn "sys-maint.sh / ntp-sync.sh are also scheduled in: ${hits[*]}"
    log_warn "They would run twice -- remove those lines by hand (the dotfiles-* systemd timers now schedule both)"
}
warn_duplicate_schedules

# Enabling a timer for the first time runs it at once (OnBootSec is long past): the
# first maintenance run starts with this deploy.
df_run systemctl daemon-reload
df_run systemctl enable --now dotfiles-sys-maint.timer dotfiles-ntp-sync.timer
log_ok "Maintenance scheduled -- logs in ${DOTFILES_LOG_DIR}"
