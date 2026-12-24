#!/usr/bin/env bash
# @file .bash_functions
# @brief Everyday system helpers: shell, listing, services, time, files, memory,
#        updates, and project dev servers.
# @description
#   Depends on .bash_env (globals, log_*) and .bash_ui (menus, confirm, ask).
#   Package handling lives in .bash_pkg, disks in .bash_disk, git in .bash_git.

# =========================
# --- Shell ---
# =========================

HISTCONTROL=ignoreboth          # skip duplicates and lines starting with a space
HISTSIZE=10000
HISTFILESIZE=20000
shopt -s histappend checkwinsize 2>/dev/null

alias ls='ls --color=auto'
alias grep='grep --color=auto'
alias diff='diff --color=auto'
alias less='less -R'            # pass ANSI colors through instead of showing escapes
alias ..='cd ..'
alias ...='cd ../..'
alias ll='ls -alF'
alias la='ls -A'

# Jump to where the dotfiles live on this host
alias cdaliases='cd "$ALIAS_DIR"'
alias cdsbin='cd "$SBIN_DIR"'
alias cddotfiles='cd "${DOTFILES_ROOT:-$HOME/dotfiles}"'

# @name dotfiles
# @description Run the dotfiles installer from the checkout this host was deployed
#              from (DOTFILES_ROOT, written into the bashrc hook at deploy time), as
#              root. Arguments pass straight through; none opens the module menu.
# @param $@ string  install.sh arguments: modules, -n, -y, --list, -h
# @example dotfiles              # module menu
# @example dotfiles shell        # redeploy this library after editing the checkout
# @example dotfiles -n --all     # what a full run would do, changing nothing
dotfiles() {
    local root="${DOTFILES_ROOT:-}"
    if [[ -z "$root" || ! -f "$root/install.sh" ]]; then
        log_err "DOTFILES_ROOT is unset or has no install.sh -- run install.sh from your checkout once"
        return 1
    fi
    # Help needs no root, so it asks for no password
    if [[ "${1:-}" == -h || "${1:-}" == --help ]]; then bash "$root/install.sh" -h; return; fi
    $SUDO bash "$root/install.sh" "$@"
}

# @name reload_shell
# @description Re-source the system bashrc (SYS_BASHRC), which reloads this library
#              through the dotfiles hook.
# @example rs
reload_shell() {
    ui_help "usage: reload_shell   re-source ${SYS_BASHRC}, which reloads this library" "$@" && return 0
    if [[ -f "$SYS_BASHRC" ]]; then
        # shellcheck disable=SC1090
        source "$SYS_BASHRC" && log_ok "Reloaded ${SYS_BASHRC}"
    else
        log_warn "${SYS_BASHRC} not found -- try: source ~/.bashrc"
        return 1
    fi
}
alias reload-shell='reload_shell'
alias rs='reload_shell'

# =========================
# --- Listing / network / services ---
# =========================

alias lh='ls -lah'
alias lhu='lh -u'               # by access time
alias lhc='lh -c'               # by change time
alias lhs='lh -S'               # by size
alias lhx='lh -X'               # by extension
alias lht='lh -t'               # newest first
alias lhtr='lh -tr'             # newest last

alias netstats='netstat -tulpn'
alias sss='ss -tulpn'

# @name get_ip
# @description Primary IPv4 address: the source address of the default route (iproute,
#              present on every target), else the first of `hostname -I` -- which minimal
#              RHEL-family images do not ship, and whose first address can be a docker
#              bridge. Empty when there is none; never fails, since the prompt calls it.
# @example get_ip
get_ip() {
    ui_help "usage: get_ip   this host's address on its default route" "$@" && return 0
    local ip=""
    if command -v ip &>/dev/null; then
        ip=$(ip -4 route get 1.1.1.1 2>/dev/null \
            | awk '{ for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit } }') || ip=""
    fi
    if [[ -z "$ip" ]]; then
        ip=$(hostname -I 2>/dev/null | awk '{print $1}') || ip=""
    fi
    echo "$ip"
}
alias get-ip='get_ip'

alias svc-running='systemctl list-units --type=service --state=running'
alias svc-failed='systemctl list-units --type=service --state=failed'
alias svc-all='systemctl list-units --type=service --all'
alias svc-count='systemctl list-units --type=service --all | grep -c .service'
alias svc-status='systemctl status'

# =========================
# --- Date / time ---
# =========================

alias now='date "$NOW_FMT"'
alias today='date +"%Y-%m-%d"'
alias time-now='date +"%H:%M:%S"'

# @name _ntp_service
# @description Internal: echo the active NTP daemon -- chronyd (RHEL family default)
#              or systemd-timesyncd (Ubuntu default); return 1 when neither runs.
_ntp_service() {
    local svc
    for svc in chronyd systemd-timesyncd; do
        systemctl is-active --quiet "$svc" 2>/dev/null && { echo "$svc"; return 0; }
    done
    return 1
}

# @name ntp_sync
# @description Re-sync the clock by restarting whichever NTP daemon is active, then
#              show its tracking state. Non-interactive: safe unattended (ntp-sync.sh).
# @example ntp-sync
ntp_sync() {
    ui_help "usage: ntp_sync   restart the NTP daemon and show its state" "$@" && return 0
    local svc
    svc=$(_ntp_service) || { log_err "No active NTP service found (chronyd / systemd-timesyncd)"; return 1; }
    log_warn "Restarting ${svc}..."
    $SUDO systemctl restart "$svc" || { log_err "Failed to restart ${svc}"; return 1; }
    sleep 2
    log_ok "${svc} restarted"
    if [[ "$svc" == chronyd ]]; then chronyc tracking; else timedatectl timesync-status 2>/dev/null; fi
    timedatectl status
}
alias ntp-sync='ntp_sync'

# @name ntp_status
# @description Clock and NTP state: timedatectl, plus the active daemon's own view.
# @example ntp-status
ntp_status() {
    ui_help "usage: ntp_status   clock and NTP daemon state" "$@" && return 0
    timedatectl status
    echo ""
    case "$(_ntp_service)" in
        chronyd)           chronyc tracking ;;
        systemd-timesyncd) timedatectl timesync-status ;;
        *)                 log_warn "No active NTP service (chronyd / systemd-timesyncd)" ;;
    esac
}
alias ntp-status='ntp_status'

# @name ntp_fix
# @description Turn NTP on (timedatectl set-ntp true), restart the active daemon and
#              show the result. For a clock that drifted because NTP was off.
# @example ntp-fix
ntp_fix() {
    ui_help "usage: ntp_fix   turn NTP on and restart its daemon" "$@" && return 0
    $SUDO timedatectl set-ntp true || { log_err "timedatectl set-ntp true failed"; return 1; }
    local svc
    svc=$(_ntp_service) || { log_err "NTP enabled, but no NTP daemon is running"; return 1; }
    $SUDO systemctl restart "$svc" && sleep 3
    timedatectl status
}
alias ntp-fix='ntp_fix'

# @name clock_skew
# @description Seconds between the local clock and a web server's (CLOCK_CHECK_URL), read
#              from its HTTP Date header; positive when the local clock is ahead. A check
#              independent of the NTP daemon: after a VM is paused and resumed, timedatectl
#              can still say "synchronized" with the clock hours behind. Resolution is a
#              second plus the round trip -- it catches jumps, not drift.
# @param $1  string  Optional URL (default CLOCK_CHECK_URL)
# @returns 0 with the seconds on stdout; 1 when no Date header came back (offline?)
# @example clock-skew
# @example clock-skew http://example.com/
clock_skew() {
    local url="" usage="usage: clock_skew [url]"
    while (( $# )); do
        case "$1" in
            -h | --help) echo "$usage"; return 0 ;;
            -*) log_err "Unknown option: $1 -- ${usage}"; return 1 ;;
            *)  url="$1" ;;
        esac
        shift
    done
    url="${url:-$CLOCK_CHECK_URL}"
    local header ref
    header=$(curl -sI --max-time 10 "$url" 2>/dev/null | tr -d '\r' |
        awk 'tolower($1) == "date:" { sub(/^[^:]*: */, ""); print; exit }')
    # date -d "" is midnight today, not an error: an empty header must stop here.
    if [[ -z "$header" ]] || ! ref=$(date -d "$header" +%s 2>/dev/null); then
        log_err "No Date header from ${url} -- offline?"
        return 1
    fi
    echo $(( $(date +%s) - ref ))
}
alias clock-skew='clock_skew'

# @name tz
# @description Show or set the timezone. An exact zone is set at once; a partial one
#              opens a menu of matches; none opens a menu of common zones (plus
#              manual entry). -l lists every zone matching the argument and stops.
# @param -l | --list  flag    List matching zones only, change nothing
# @param $1           string  Optional exact zone or keyword (Asia/Taipei, Asia, tokyo)
# @example tz                 # menu of common zones
# @example tz Asia/Taipei     # set directly
# @example tz tokyo           # menu of matches
# @example tz -l europe       # list only
tz() {
    local list=0 query="" usage="usage: tz [-l] [zone-or-keyword]"
    while (( $# )); do
        case "$1" in
            -l | --list) list=1 ;;
            -h | --help) echo "$usage"; return 0 ;;
            -*) log_err "Unknown option: $1 -- ${usage}"; return 1 ;;
            *)  query="$1" ;;
        esac
        shift
    done
    local -a zones=() common=(
        Asia/Taipei Asia/Tokyo Asia/Shanghai Asia/Singapore Asia/Seoul UTC
        Europe/London Europe/Paris America/New_York America/Los_Angeles
    )
    mapfile -t zones < <(timedatectl list-timezones 2>/dev/null)

    if (( list )); then
        printf '%s\n' "${zones[@]}" | grep -i -- "${query:-.}"
        return 0
    fi

    local pick zone=""
    if [[ -n "$query" ]]; then
        if printf '%s\n' "${zones[@]}" | grep -qx -- "$query"; then
            zone="$query"
        else
            local -a matches
            mapfile -t matches < <(printf '%s\n' "${zones[@]}" | grep -i -- "$query")
            (( ${#matches[@]} )) || { log_err "No timezone matches: ${query}"; return 1; }
            ui_tty || { printf '%s\n' "${matches[@]}"; log_err "Several zones match -- give one exactly"; return 1; }
            radioselect pick "Zones matching '${query}':" -1 "${matches[@]}" || { log_info "Cancelled"; return 0; }
            zone="${matches[$pick]}"
        fi
    else
        log_step "Current timezone:"
        timedatectl | grep -E "Local time|Time zone"
        ui_tty || return 0
        echo ""
        radioselect pick "Set timezone:" -1 "${common[@]}" "Enter manually..." || { log_info "Cancelled"; return 0; }
        if (( pick == ${#common[@]} )); then
            ask zone "Timezone (e.g. Asia/Taipei)" || return 1
            [[ -n "$zone" ]] || { log_info "Cancelled"; return 0; }
            printf '%s\n' "${zones[@]}" | grep -qx -- "$zone" || { log_err "Unknown timezone: ${zone}"; return 1; }
        else
            zone="${common[$pick]}"
        fi
    fi

    $SUDO timedatectl set-timezone "$zone" || { log_err "Failed to set ${zone}"; return 1; }
    log_ok "Timezone set to: ${zone}"
    timedatectl | grep -E "Local time|Time zone"
}

# =========================
# --- Files ---
# =========================

# @name find_path
# @description Find files or directories by name (like fd). $1 may hold several
#              whitespace-separated patterns (spaces, tabs or newlines), OR'd in one
#              find pass -- quote it, or the shell expands the globs first. A single
#              pattern containing / is split into directory + name.
# @param $1 string One or more patterns, or a full path ("*.log", "a* b*", ~/x/y.json)
# @param $2 string Optional directory to search (default: .)
# @param $3 string Optional type: f (file), d (directory), l (symlink)
# @param $4 int    Optional max depth
# @example fp "*.log" /var/log
# @example fp "fileA* fileB*" . f 2
# @example fp ~/.claude/.claude.json
find_path() {
    ui_help "usage: find_path \"<pattern> [pattern...]\" [path] [type] [depth]" "$@" && return 0
    local pattern="${1:-}" path="${2:-.}" type="${3:-}" depth="${4:-}"

    if [[ $# -gt 1 && "$2" != /* && "$2" != "." && "$2" != ".." && ! "$2" =~ ^[fdle]$ ]]; then
        log_warn "Use quotes to prevent glob expansion: fp \"${pattern}-*\""
    fi

    # read -a splits on IFS without globbing; -d '' reads to EOF so a multi-line
    # pattern list works too (it returns 1 at EOF, hence || true).
    local -a patterns
    read -r -d '' -a patterns <<< "$pattern" || true
    if [[ ${#patterns[@]} -eq 0 ]]; then
        log_err "usage: find_path \"<pattern> [pattern...]\" [path] [type] [depth]"
        return 1
    fi

    if [[ ${#patterns[@]} -eq 1 && "${patterns[0]}" == */* ]]; then
        path=$(dirname "${patterns[0]}")
        patterns[0]=$(basename "${patterns[0]}")
    fi

    local -a name_expr=() args=()
    local p
    for p in "${patterns[@]}"; do
        [[ ${#name_expr[@]} -gt 0 ]] && name_expr+=(-o)
        name_expr+=(-name "$p")
    done
    # -maxdepth is an option, so it must precede any test
    [[ -n "$depth" ]] && args+=(-maxdepth "$depth")
    [[ -n "$type" ]]  && args+=(-type "$type")

    local results
    results=$(find "$path" "${args[@]}" \( "${name_expr[@]}" \) 2>/dev/null)
    if [[ -z "$results" ]]; then
        log_err "No matches found for: ${patterns[*]}"
        return 1
    fi
    log_ok "Found the following matches:"
    echo -e "${STYLE[fg_bright_green]}${results}${STYLE[reset]}"

    # Patterns that contributed nothing: classify the one find pass rather than
    # re-running find per pattern ($p unquoted = glob match, as find -name does).
    if [[ ${#patterns[@]} -gt 1 ]]; then
        local -a missing=()
        local line hit
        for p in "${patterns[@]}"; do
            hit=""
            while IFS= read -r line; do
                # shellcheck disable=SC2053
                [[ "${line##*/}" == $p ]] && { hit=1; break; }
            done <<< "$results"
            [[ -z "$hit" ]] && missing+=("$p")
        done
        (( ${#missing[@]} )) && log_warn "No matches for: ${missing[*]}"
    fi
    return 0
}
alias find-path='find_path'
alias fp='find_path'

# =========================
# --- Memory ---
# =========================

# @name free_mem
# @description Flush dirty pages and drop the kernel's page/dentry/inode caches, then
#              report what was reclaimed. Cached memory is not wasted -- the kernel
#              reuses it on demand -- and a forced drop briefly slows I/O while the
#              caches warm up again. Standard kernel interface, any distro.
# @example fm
free_mem() {
    ui_help "usage: free_mem   sync, then drop the page cache (needs root)" "$@" && return 0
    local before after
    before=$(free -m | awk '/^Mem:/ {print $7}')
    log_step "Memory before release:"
    free -h
    log_warn "Syncing and dropping caches..."
    sync
    echo 3 | $SUDO tee /proc/sys/vm/drop_caches >/dev/null || { log_err "Failed to drop caches (needs root)"; return 1; }
    after=$(free -m | awk '/^Mem:/ {print $7}')
    echo ""
    log_step "Memory after release:"
    free -h
    echo ""
    log_ok "Reclaimed $(( after - before )) MB (available: ${before} MB -> ${after} MB)"
}
alias free-mem='free_mem'
alias fm='free_mem'

# =========================
# --- System updates ---
# =========================

# @name _dpkg_interrupted
# @description Internal: succeed when dpkg's journal holds an entry. After a failed apt
#              run that means a dpkg run stopped half way, and apt refuses everything
#              until `dpkg --configure -a` finishes it. A dpkg still running has one
#              too, so ask only after apt has failed: apt waited for the lock first.
_dpkg_interrupted() { compgen -G "$DPKG_ADMIN_DIR/updates/[0-9]*" >/dev/null; }

# @name sys_update
# @description Refresh the package index and upgrade every package (PKG_MGR). Without
#              -y the package manager asks its own question; with -y nothing asks --
#              on apt that includes keeping the current version of a changed config
#              file, which is what an unattended cron run needs (an interactive dpkg
#              conffile prompt would hang it). On apt the default is
#              `upgrade --with-new-pkgs`: a kernel security fix arrives as a new
#              package (linux-image-<next ABI>), which a plain upgrade keeps back.
#              It still removes nothing -- that takes -f. apt-get waits up to
#              APT_LOCK_TIMEOUT seconds for another apt or dpkg run to finish
#              (unattended-upgrades), instead of failing at once on its lock. When the
#              upgrade fails because an earlier dpkg run stopped half way, it runs
#              `dpkg --configure -a` to finish that one and upgrades once more.
# @param -y | --yes      flag  Fully non-interactive
# @param -n | --dry-run  flag  Print the commands, run nothing
# @param -f | --full     flag  apt: full-upgrade, which may also remove packages to
#                              finish an upgrade (os_upgrade needs that)
# @example sup           # asks before upgrading
# @example sup -y        # unattended (sys-maint.sh)
sys_update() {
    local yes=0 dry=0 full=0 usage="usage: sys_update [-y] [-n] [-f]"
    while (( $# )); do
        case "$1" in
            -y | --yes)     yes=1 ;;
            -n | --dry-run) dry=1 ;;
            -f | --full)    full=1 ;;
            -h | --help)    echo "$usage"; return 0 ;;
            *) log_err "Unknown option: $1 -- ${usage}"; return 1 ;;
        esac
        shift
    done

    local -a refresh upgrade recover=()
    case "$PKG_MGR" in
        apt)
            local -a verb=(upgrade --with-new-pkgs) lock_wait=(-o "DPkg::Lock::Timeout=${APT_LOCK_TIMEOUT}")
            (( full )) && verb=(full-upgrade)
            refresh=(apt-get update "${lock_wait[@]}")
            upgrade=(apt-get "${verb[@]}" "${lock_wait[@]}")
            recover=(dpkg --configure -a)
            if (( yes )); then
                upgrade=(env DEBIAN_FRONTEND=noninteractive apt-get -y
                    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "${verb[@]}" "${lock_wait[@]}")
                recover=(env DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold --configure -a)
            fi
            ;;
        dnf)
            refresh=(dnf makecache)
            upgrade=(dnf upgrade)
            (( yes )) && upgrade=(dnf -y upgrade)
            ;;
        *) log_err "No supported package manager (OS family: ${OS_FAMILY})"; return 1 ;;
    esac

    if (( dry )); then
        log_info "Dry run -- would run:"
        printf '  %s\n' "${SUDO:+$SUDO }${refresh[*]}" "${SUDO:+$SUDO }${upgrade[*]}"
        if (( ${#recover[@]} )) && _dpkg_interrupted; then
            log_info "dpkg's journal is not empty; if the upgrade fails on it, then:"
            printf '  %s\n' "${SUDO:+$SUDO }${recover[*]}" "${SUDO:+$SUDO }${upgrade[*]}"
        fi
        return 0
    fi
    log_info "Updating via ${PKG_MGR}..."
    $SUDO "${refresh[@]}" || return
    local rc=0
    $SUDO "${upgrade[@]}" || rc=$?
    if (( rc && ${#recover[@]} )) && _dpkg_interrupted; then
        log_warn "An earlier dpkg run stopped half way -- finishing it, then upgrading again"
        rc=0
        { $SUDO "${recover[@]}" && $SUDO "${upgrade[@]}"; } || rc=$?
    fi
    return "$rc"
}
alias sys-update='sys_update'
alias sup='sys_update'

# @name pro_services
# @description The Ubuntu Pro services enabled on this host, one per line; nothing when
#              it is not attached. Needs pro and jq, no root and no network.
# @returns 0, or 1 when pro does not answer
# @example pro_services | grep -qx esm-apps
pro_services() {
    local json
    json=$(pro api u.pro.status.enabled_services.v1 2>/dev/null) || return 1
    jq -r '.data.attributes.enabled_services[].name' <<< "$json"
}

# @name _patch_upstream
# @description Internal: report one tool that no package manager updates.
# @param $1 string  Tool
# @param $2 string  Installed version
# @param $3 string  Newest release; empty = the site did not answer
# @param $4 string  The site
# @param $5 string  How to update
_patch_upstream() {
    if [[ -z $3 ]]; then
        log_warn "$4 did not answer -- $1 not checked"
    elif [[ $2 == "$3" ]]; then
        log_ok "$1 $2 is the current release"
    else
        log_warn "$1 ${2:-?} installed, $3 released -- update: $5"
    fi
}

# @name _patch_upstreams
# @description Internal: _patch_upstream for each tool the deploy modules install from
#              its own site. nvm and Node are the calling user's; Node is compared
#              within its major version, since a new major is a choice, not a fix.
_patch_upstreams() {
    local have want major nvm_have nvm_want keep=""
    local -a get=(curl -fsS --max-time 10)
    if command -v rclone &>/dev/null; then
        have=$(rclone version 2>/dev/null) || have=""
        want=$("${get[@]}" https://downloads.rclone.org/version.txt 2>/dev/null) || want=""
        have="${have%%$'\n'*}"
        _patch_upstream rclone "${have#rclone }" "${want#rclone }" downloads.rclone.org "dotfiles rclone"
    fi
    if [[ -r /usr/local/go/VERSION ]]; then
        read -r have < /usr/local/go/VERSION || :
        want=$("${get[@]}" 'https://go.dev/VERSION?m=text' 2>/dev/null) || want=""
        _patch_upstream Go "$have" "${want%%$'\n'*}" go.dev "dotfiles go"
    fi
    declare -F nvm >/dev/null || return 0
    nvm_have=$(nvm --version 2>/dev/null) || nvm_have=""
    # The page redirects to the newest release: .../tag/v0.42.0
    nvm_want=$("${get[@]}" -o /dev/null -w '%{redirect_url}' https://github.com/nvm-sh/nvm/releases/latest 2>/dev/null) || nvm_want=""
    have=$(nvm current 2>/dev/null) || have=""
    if [[ $have =~ ^v([0-9]+)\. ]]; then major="${BASH_REMATCH[1]}"; else major=""; fi
    # The module also installs NODE_VERSION, the newest LTS unless told otherwise
    [[ -z $major ]] || keep="NODE_VERSION=${major} "
    _patch_upstream nvm "v${nvm_have}" "${nvm_want##*/}" github.com \
        "set NVM_VERSION and NVM_COMMIT in config.sh, then ${keep}bash ${DOTFILES_ROOT:-~/dotfiles}/install.sh node"
    [[ -n $major ]] || return 0
    want=$("${get[@]}" "https://nodejs.org/dist/latest-v${major}.x/SHASUMS256.txt" 2>/dev/null) || want=""
    if [[ $want =~ node-(v[0-9]+\.[0-9]+\.[0-9]+) ]]; then want="${BASH_REMATCH[1]}"; else want=""; fi
    _patch_upstream Node "$have" "$want" nodejs.org "nvm-up ${major}"
}

# @name sys_patch_status
# @description What installing updates has not finished yet: a pending reboot (new
#              kernel or core libraries not running), services still running
#              replaced libraries, tools behind their upstream release that no package
#              manager updates (rclone, Go, and this user's nvm and Node), and on
#              Ubuntu the CVEs whose fix is out but not
#              installed here (pro). CVEs nobody has fixed yet are left out -- this
#              host can do nothing about them. Read-only; sys_maintain ends with it,
#              so the daily log answers "is CVE-x patched here?".
# @param -y | --yes      flag  Accepted for symmetry with sys_maintain (nothing asks)
# @param -n | --dry-run  flag  Accepted for symmetry with sys_maintain (nothing changes)
# @returns 0 whatever it finds (it reports; the upgrade's status is the caller's); 1 bad option
# @example sps
sys_patch_status() {
    local usage="usage: sys_patch_status [-y] [-n]"
    while (( $# )); do
        case "$1" in
            -y | --yes | -n | --dry-run) ;;
            -h | --help) echo "$usage"; return 0 ;;
            *) log_err "Unknown option: $1 -- ${usage}"; return 1 ;;
        esac
        shift
    done
    log_head "Patch status"

    if _osu_reboot_pending; then
        log_warn "Reboot required -- installed fixes to the kernel or core libraries are not running yet"
        if [[ -r /var/run/reboot-required.pkgs ]]; then sort -u /var/run/reboot-required.pkgs | sed 's/^/  /'; fi
    else
        log_ok "No reboot pending"
    fi

    # Each lists the services still mapping a library or binary that was replaced.
    local -a check=() services=()
    case "$PKG_MGR" in
        apt) check=(needrestart -b -r l) ;;
        dnf) check=(needs-restarting -s) ;;
    esac
    if (( ${#check[@]} )) && command -v "${check[0]}" &>/dev/null; then
        local out
        if out=$($SUDO "${check[@]}" 2>/dev/null); then
            if [[ $PKG_MGR == apt ]]; then
                mapfile -t services < <(sed -n 's/^NEEDRESTART-SVC: //p' <<< "$out")
            else
                mapfile -t services < <(grep . <<< "$out")
            fi
            if (( ${#services[@]} )); then
                log_warn "${#services[@]} service(s) still run replaced libraries -- restart them:"
                printf '  %s\n' "${services[@]}"
            else
                log_ok "No service runs a replaced library"
            fi
        else
            log_warn "${check[0]} failed -- services not checked"
        fi
    else
        log_info "${check[0]:-No restart checker} not installed -- services not checked"
    fi

    # These come from upstream, so their fixes arrive only by installing them again.
    _patch_upstreams

    if ! command -v pro &>/dev/null; then
        log_info "No CVE source on ${OS_ID} (pro is Ubuntu's) -- CVEs not checked"
        return 0
    fi
    if ! command -v jq &>/dev/null; then
        log_info "jq not installed (sys_toolkit) -- CVEs not checked"
        return 0
    fi
    local json rows err
    json=$(pro api u.pro.security.cves.v1 --data '{"fixable": true, "unfixable": false}' 2>/dev/null)
    if [[ $(jq -r '.result' <<< "$json" 2>/dev/null) != success ]]; then
        err=$(jq -r '.errors[0].title // empty' <<< "$json" 2>/dev/null)
        log_warn "pro could not list CVEs: ${err:-no answer (offline?)}"
        return 0
    fi
    # One line per fix origin: origin, CVEs, packages.
    rows=$(jq -r '.data.attributes.packages | to_entries
        | [.[] | .key as $p | .value.cves[] | {p: $p, o: (.fix_origin // "the archive"), c: .name}]
        | group_by(.o)[] | "\(.[0].o)\t\(map(.c) | unique | length)\t\(map(.p) | unique | length)"' <<< "$json")
    if [[ -z $rows ]]; then
        log_ok "Every CVE with a released fix is patched"
        return 0
    fi
    # With the service on, an esm fix is an ordinary pending update, not a missing source.
    local origin cves pkgs enabled
    enabled=$(pro_services) || enabled=""
    while IFS=$'\t' read -r origin cves pkgs; do
        if [[ $origin == esm-* ]] && ! grep -qx "$origin" <<< "$enabled"; then
            log_warn "${cves} CVE(s) fixed in ${origin}, not installed (${pkgs} packages) -- needs Ubuntu Pro: dotfiles pro"
        else
            log_warn "${cves} CVE(s) fixed in ${origin}, not installed (${pkgs} packages)"
        fi
    done <<< "$rows"
    log_info "Details: pro cves --fixable"
}
alias sys-patch='sys_patch_status'
alias sps='sys_patch_status'

# @name sys_maintain
# @description sys_update, then clean_up_disk (.bash_disk), with the same flags, then
#              sys_patch_status -- even after a failure, since what is left unpatched
#              matters most then. Exit status is the update's and cleanup's.
#              With less than SYS_UPDATE_MIN_FREE_GB free on / or /var it cleans up
#              first, and if that is not enough it skips the upgrade and fails: a disk
#              that fills half way through leaves packages half installed.
#              /usr/local/sbin/sys-maint.sh runs `sys_maintain -y` from a daily timer.
# @param -y | --yes      flag  Fully non-interactive
# @param -n | --dry-run  flag  Show what would run, change nothing
# @example sys-maint -n
sys_maintain() {
    ui_help "usage: sys_maintain [-y] [-n]   sys_update, clean_up_disk, sys_patch_status" "$@" && return 0
    local rc=0 dry=0 arg
    for arg in "$@"; do
        if [[ "$arg" == -n || "$arg" == --dry-run ]]; then dry=1; fi
    done
    if ! _disk_room "$SYS_UPDATE_MIN_FREE_GB" / /var; then
        log_warn "Low on space -- cleaning up before the upgrade"
        clean_up_disk "$@" || :   # logs its own failures; the room is what counts
        # A dry run frees nothing: a second look would only repeat the first
        if (( ! dry )) && ! _disk_room "$SYS_UPDATE_MIN_FREE_GB" / /var; then
            log_err "Upgrade skipped: not enough room to finish it -- free some (disk_usage_top /, clean_home_caches) or grow the disk (disk_grow)"
            rc=1
        fi
    fi
    if (( ! rc )); then
        sys_update "$@" && clean_up_disk "$@" || rc=$?
    fi
    sys_patch_status "$@"
    return "$rc"
}

# @name _systemd_booted
# @description Internal: succeed when systemd runs this host. In a container systemctl
#              exists but only complains.
_systemd_booted() { [[ -d /run/systemd/system ]]; }

# @name sys_alerts
# @description One line for each thing on this host that waits on a person: a reboot
#              due, a dotfiles maintenance unit whose last run failed or whose timer is
#              not running, a local filesystem at DISK_ALERT_PCT or fuller. Silent when
#              there is none. Interactive shells run it at startup -- the daily run's log
#              is read by nobody -- so it stays quick: no network, no root, no package
#              manager. dnf's reboot check takes seconds, so there the finding the daily
#              run left in DOTFILES_RUN_DIR stands in for it.
# @returns 0 whatever it finds; 1 bad option
# @example sys-alerts
sys_alerts() {
    local usage="usage: sys_alerts"
    case "${1:-}" in
        "") ;;
        -h | --help) echo "$usage"; return 0 ;;
        *) log_err "Unknown option: $1 -- ${usage}"; return 1 ;;
    esac

    # apt's own flag is as cheap, and also sees what unattended-upgrades installed since.
    if [[ -e "$DOTFILES_RUN_DIR/reboot-required" ]] || { [[ $PKG_MGR == apt ]] && _osu_reboot_pending; }; then
        local pkgs=""
        if [[ -r /var/run/reboot-required.pkgs ]]; then
            pkgs=" ($(sort -u /var/run/reboot-required.pkgs | paste -sd ' '))"
        fi
        log_warn "Reboot pending -- installed updates are not running yet${pkgs}"
    fi

    if _systemd_booted; then
        local unit name f i
        while read -r unit _; do
            name="${unit%.service}"
            log_warn "${unit} failed on its last run -- see ${DOTFILES_LOG_DIR}/${name#dotfiles-}.log"
        done < <(systemctl list-units --failed --plain --no-legend 'dotfiles-*.service' 2>/dev/null)
        local -a timers=() state=()
        for f in "$SYSTEMD_UNIT_DIR"/dotfiles-*.timer; do
            if [[ -f "$f" ]]; then timers+=("${f##*/}"); fi
        done
        if (( ${#timers[@]} )); then
            mapfile -t state < <(systemctl is-active "${timers[@]}" 2>/dev/null)
            for i in "${!timers[@]}"; do
                if [[ "${state[i]:-}" != active ]]; then
                    log_warn "${timers[i]} is not running, so nothing starts it -- re-enable: dotfiles maint"
                fi
            done
        fi
    fi

    # -l: a hung network mount must not hang every new shell.
    local pct avail mount
    while read -r pct avail mount; do
        if (( pct >= DISK_ALERT_PCT )); then log_warn "${mount} is ${pct}% full (${avail} free)"; fi
    done < <(df -lhP -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null |
        awk 'NR > 1 { sub(/%/, "", $5); print $5, $4, $6 }')
    return 0
}
alias sys-alerts='sys_alerts'
alias sys-maint='sys_maintain'

# =========================
# --- Release upgrades ---
# =========================
# os_upgrade is generic; what differs per distro lives in hooks named
#   _os_upgrade_<OS_ID>_<phase>       e.g. _os_upgrade_ubuntu_run
#   _os_upgrade_<OS_FAMILY>_<phase>   the fallback for a whole family
# with phases check (notes and blockers), run (the upgrade itself) and cleanup
# (after the reboot). A distro without a run hook has no in-place upgrade: os_upgrade
# refuses, and `os_upgrade backup` keeps what a reinstall needs. Adding a distro is
# adding its hooks here; os_upgrade itself does not change. Hooks see the caller's
# `dry` and `yes` and run root commands through _osu_do, so -n stays truthful.

# @name _osu_do
# @description Internal: run one command as root, or under os_upgrade -n only print it.
_osu_do() {
    if (( ${dry:-0} )); then
        printf '  would run: %s\n' "${SUDO:+$SUDO }$*"
        return 0
    fi
    log_step "Running: $*"
    $SUDO "$@"
}

# @name _osu_hook
# @description Internal: echo the hook for a phase -- the distro's own, else its
#              family's. Fails when there is none.
# @param $1 string  Phase: check | run | cleanup
_osu_hook() {
    local f
    for f in "_os_upgrade_${OS_ID//[^a-zA-Z0-9_]/_}_$1" "_os_upgrade_${OS_FAMILY}_$1"; do
        declare -F "$f" >/dev/null && { echo "$f"; return 0; }
    done
    return 1
}

# @name _osu_list
# @description Internal: print a heading and the lines from stdin, if there are any.
# @param $1 string  Heading, for log_warn
_osu_list() {
    local -a lines
    mapfile -t lines
    (( ${#lines[@]} )) || return 0
    log_warn "$1"
    printf '  %s\n' "${lines[@]}"
}

# @name _osu_reboot_pending
# @description Internal: succeed when the running kernel or libraries are older than
#              the installed ones, i.e. a reboot is due.
_osu_reboot_pending() {
    case "$PKG_MGR" in
        apt) [[ -e /var/run/reboot-required ]] ;;
        # needs-restarting (dnf-utils) exits 1 when a reboot is needed.
        dnf) command -v needs-restarting &>/dev/null && ! needs-restarting -r &>/dev/null ;;
        *)   return 1 ;;
    esac
}

# @name _osu_check
# @description Internal: what would stop a release upgrade, then the distro's notes.
# @returns 0 nothing in the way; 1 something to fix first
_osu_check() {
    local rc=0 hook
    log_head "Release upgrade: ${OS_ID} ${OS_VERSION}"
    if _osu_reboot_pending; then
        log_err "A reboot is pending -- reboot first, so the upgrade starts from the running system"
        rc=1
    fi
    if _disk_room "$OS_UPGRADE_MIN_FREE_GB" / /var; then
        log_ok "At least ${OS_UPGRADE_MIN_FREE_GB}G free on / and /var"
    else
        log_err "Not enough room for a release upgrade -- clean_up_disk or disk_grow first"
        rc=1
    fi
    if [[ -n "${SSH_CONNECTION:-}" && -z "${TMUX:-}${STY:-}" ]]; then
        log_warn "Over SSH without tmux/screen: a dropped connection can stop the upgrade half way"
    fi
    if hook=$(_osu_hook check); then
        "$hook" || rc=1
    fi
    _osu_hook run >/dev/null || log_warn "No in-place upgrade for ${OS_ID}: reinstall, keeping 'os_upgrade backup'"
    return "$rc"
}

# @name _osu_backup
# @description Internal: save /etc and the hand-installed package list under
#              OS_UPGRADE_BACKUP_DIR/<id>-<version>-<time>, root-only.
_osu_backup() {
    local dest
    dest="${OS_UPGRADE_BACKUP_DIR}/${OS_ID}-${OS_VERSION}-$(date +%Y%m%d-%H%M%S)"
    local -a list
    case "$PKG_MGR" in
        apt) list=(apt-mark showmanual) ;;
        dnf) list=(dnf -q repoquery --userinstalled --qf '%{name}\n') ;;
        *)   log_err "No supported package manager (OS family: ${OS_FAMILY})"; return 1 ;;
    esac
    log_step "Backing up to ${dest}"
    _osu_do mkdir -p -m 700 "$dest" || return 1
    if (( dry )); then
        printf '  would run: %s > %s\n' "${list[*]}" "$dest/packages.txt"
    else
        "${list[@]}" | $SUDO tee "$dest/packages.txt" >/dev/null \
            || { log_err "Could not write the package list"; return 1; }
    fi
    _osu_do tar -czf "$dest/etc.tar.gz" -C / etc || { log_err "Could not archive /etc"; return 1; }
    (( dry )) && return 0
    log_ok "Backup in ${dest}: etc.tar.gz, packages.txt"
    log_info "/home, databases and service data are not in it -- copy them off this machine yourself"
}

# @name _osu_cleanup
# @description Internal: after the upgrade and its reboot -- the distro's own checks,
#              then clean_up_disk (autoremove, caches, old kernels).
_osu_cleanup() {
    if _osu_reboot_pending; then
        (( dry )) || { log_err "Reboot into the new release first, then run cleanup"; return 1; }
        log_warn "A reboot is pending (ignored for the dry run)"
    fi
    log_head "After the upgrade: ${OS_ID} ${OS_VERSION}"
    local hook
    if hook=$(_osu_hook cleanup); then
        "$hook" || return 1
    fi
    local -a flags=()
    (( dry )) && flags+=(-n)
    (( yes )) && flags+=(-y)
    clean_up_disk "${flags[@]}" || return 1
    if [[ -d "$OS_UPGRADE_BACKUP_DIR" ]]; then
        log_info "Pre-upgrade backups are in ${OS_UPGRADE_BACKUP_DIR} -- remove them once the new release has proven itself"
    fi
}

# ── Ubuntu: LTS to the next LTS with do-release-upgrade ─────────────────────

_os_upgrade_ubuntu_check() {
    local prompt
    prompt=$(sed -n 's/^Prompt=//p' /etc/update-manager/release-upgrades 2>/dev/null)
    case "${prompt:-lts}" in
        lts)   log_ok "Prompt=lts: goes to the next LTS (one at a time: 22.04 -> 24.04 -> 26.04)" ;;
        never) log_err "Prompt=never in /etc/update-manager/release-upgrades: upgrades are switched off"; return 1 ;;
        *)     log_warn "Prompt=${prompt}: goes to the next release, which may not be an LTS" ;;
    esac
    if (( dry )); then
        log_info "Would ask Ubuntu for a new release: do-release-upgrade -c"
    elif command -v do-release-upgrade &>/dev/null; then
        do-release-upgrade -c || log_warn "No new release offered to this machine yet"
    fi
    return 0
}

_os_upgrade_ubuntu_run() {
    local -a n=() cmd=(do-release-upgrade)
    (( dry )) && n=(-n)
    pkg_install "${n[@]}" update-manager-core || return 1
    # Without -y it asks its own questions (config files, restarts); over SSH it opens
    # a spare sshd on port 1022 and runs inside screen.
    (( yes )) && cmd+=(-f DistUpgradeViewNonInteractive)
    _osu_do "${cmd[@]}" || { log_err "do-release-upgrade failed -- see its message above, and /var/log/dist-upgrade/ if it got that far"; return 1; }
    (( dry )) || log_ok "Done. Reboot, then: os_upgrade cleanup"
}

# @name _osu_ubuntu_obsolete
# @description Internal: purge what the old release left installed -- packages in no
#              enabled source that do-release-upgrade itself logged as obsolete. The
#              rest of ?obsolete (a local .deb, a source the upgrade switched off) is
#              only listed. A package that still depends on an old one is kept: apt is
#              asked for a plan that keeps it ("name+"), which pulls in the new
#              release's replacement (libsysprof-4-dev -> libsysprof-capture-4-dev).
#              Without such a plan nothing is purged.
# @param $1 int  1 when the upgrade switched sources off: their packages are among
#                the obsolete ones, so everything is only listed
_osu_ubuntu_obsolete() {
    local switched_off="$1" logged p plan
    local -a obsolete old=() other=() extra=() keep=()
    mapfile -t obsolete < <(apt list '?obsolete' 2>/dev/null | awk -F/ 'NF > 1 { print $1 }')
    (( ${#obsolete[@]} )) || return 0
    if (( switched_off )); then
        printf '%s\n' "${obsolete[@]}" \
            | _osu_list "Installed, but in no enabled source -- re-enable the sources above first, then review each and apt purge <name>:"
        return 0
    fi
    # One "Obsolete:" line per upgrade run; the last is the upgrade just done.
    logged=$(grep -hs ' Obsolete: ' "$OS_UPGRADE_UBUNTU_LOG" | tail -1 | sed 's/.* Obsolete: //')
    for p in "${obsolete[@]}"; do
        if [[ " $logged " == *" $p "* ]]; then old+=("$p"); else other+=("$p"); fi
    done
    if (( ${#other[@]} )); then
        printf '%s\n' "${other[@]}" \
            | _osu_list "Installed, but in no enabled source and not from the old release -- review each, then apt purge <name>:"
    fi
    (( ${#old[@]} )) || return 0

    # Simulate, then ask whatever else the purge would take along to stay.
    plan=$(LC_ALL=C apt-get -s purge "${old[@]}" 2>&1)
    mapfile -t extra < <(awk '$1 == "Purg" || $1 == "Remv" { print $2 }' <<< "$plan" \
        | grep -vxF -f <(printf '%s\n' "${old[@]}"))
    if (( ${#extra[@]} )); then
        keep=("${extra[@]/%/+}")
        if plan=$(LC_ALL=C apt-get -s purge "${old[@]}" "${keep[@]}" 2>&1); then
            mapfile -t extra < <(awk '$1 == "Purg" || $1 == "Remv" { print $2 }' <<< "$plan" \
                | grep -vxF -f <(printf '%s\n' "${old[@]}"))
        fi
        if (( ${#extra[@]} )) || grep -q '^E:' <<< "$plan"; then
            log_warn "Purging the old release's packages would also remove packages still in use, and apt finds no way to keep them:"
            printf '  %s\n' "${keep[@]%+}"
            printf '%s\n' "${old[@]}" \
                | _osu_list "Left over from the old release -- review each, then apt purge <name>:"
            return 0
        fi
    fi
    log_info "${#old[@]} package(s) left over from the old release -- simulated purge:"
    awk '$1 == "Purg" || $1 == "Remv" { print "  remove   " $2 }
         $1 == "Inst" { print "  install  " $2 }' <<< "$plan"
    if (( dry )) || confirm "Purge them?"; then
        _osu_do env DEBIAN_FRONTEND=noninteractive apt-get purge -y "${old[@]}" "${keep[@]}"
    fi
    return 0
}

_os_upgrade_ubuntu_cleanup() {
    # The upgrade switches third-party sources off rather than guess whether they
    # have a build for the new release.
    local switched_off=0
    grep -lsE 'disabled on upgrade|^Enabled: *no' /etc/apt/sources.list.d/* \
        | _osu_list "Sources the upgrade switched off -- re-enable each once it supports the new release:"
    grep -qsE 'disabled on upgrade|^Enabled: *no' /etc/apt/sources.list.d/* && switched_off=1
    if command -v apt &>/dev/null; then
        _osu_ubuntu_obsolete "$switched_off"
    fi
    find /etc \( -name '*.dpkg-dist' -o -name '*.dpkg-old' -o -name '*.ucf-dist' \
        -o -name '*.ucf-old' -o -name '*.distUpgrade' \) 2>/dev/null \
        | _osu_list "Config files set aside by the upgrade -- merge or delete each:"
    local -a leftover
    mapfile -t leftover < <(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 2>/dev/null | awk '$1 == "rc" { print $2 }')
    (( ${#leftover[@]} )) || return 0
    log_info "${#leftover[@]} removed package(s) left config files behind:"
    printf '%s ' "${leftover[@]}" | fmt -w 96 | sed 's/^/  /'
    if (( dry )) || confirm "Purge those config files?"; then
        _osu_do env DEBIAN_FRONTEND=noninteractive apt-get purge -y "${leftover[@]}"
    fi
    return 0
}

# ── RHEL family: no run hook -- Rocky and Alma do not support it, RHEL uses leapp ──

_os_upgrade_rhel_check() {
    local next=$(( OS_MAJOR + 1 )) rc=0
    if [[ "$(uname -m)" == x86_64 ]] && (( next >= 10 )); then
        if /lib64/ld-linux-x86-64.so.2 --help 2>/dev/null | grep -q 'x86-64-v3 (supported'; then
            log_ok "The CPU has x86-64-v3, which EL${next} needs"
        else
            log_err "No x86-64-v3 on this CPU (or VM CPU model): RHEL/Rocky ${next} will not run here; AlmaLinux ${next} has an x86-64-v2 build"
            rc=1
        fi
    fi
    if [[ "$OS_ID" == rhel ]]; then
        log_info "Red Hat upgrades in place with leapp (dnf install leapp-upgrade; leapp preupgrade) -- not automated here"
    fi
    return "$rc"
}

_os_upgrade_rhel_cleanup() {
    # After a leapp or ELevate upgrade, or a restore onto a fresh install.
    local prev=$(( OS_MAJOR - 1 ))
    rpm -qa 2>/dev/null | grep -E "\.el${prev}([._]|$)" | sort \
        | _osu_list "Packages still from EL${prev} -- update or remove each:"
    find /etc \( -name '*.rpmnew' -o -name '*.rpmsave' \) 2>/dev/null \
        | _osu_list "Config files set aside by rpm -- merge or delete each:"
    return 0
}

# @name os_upgrade
# @description Upgrade to the next major release of the distro, in steps:
#                check    what would stop it (pending reboot, disk space, distro
#                         notes such as Ubuntu's Prompt= or EL10's CPU level)
#                backup   /etc and the hand-installed package list, root-only, in
#                         OS_UPGRADE_BACKUP_DIR
#                run      check, sys_update, backup, then the distro's upgrade
#                cleanup  after the reboot: what the upgrade set aside or switched
#                         off, the old release's packages (Ubuntu), leftover config
#                         files, then clean_up_disk
#              Ubuntu upgrades in place (do-release-upgrade, LTS to LTS). Rocky and
#              Alma have no supported in-place path: run refuses, and backup is
#              what the reinstall needs. Other distros: add hooks (see above).
# @param -n | --dry-run  flag    Show what would run, change nothing
# @param -y | --yes      flag    Answer yes; on Ubuntu, a non-interactive upgrade
# @param $1              string  check | backup | run | cleanup (default: a menu)
# @example os-upgrade check
# @example os-upgrade -n run      # the whole plan, nothing changed
# @example os-upgrade cleanup     # after the reboot
os_upgrade() {
    local dry=0 yes=0 action="" usage="usage: os_upgrade [-n] [-y] check|backup|run|cleanup"
    while (( $# )); do
        case "$1" in
            -n | --dry-run) dry=1 ;;
            -y | --yes)     yes=1 ;;
            -h | --help)    echo "$usage"; return 0 ;;
            check | backup | run | cleanup) action="$1" ;;
            *) log_err "Unknown argument: $1 -- ${usage}"; return 1 ;;
        esac
        shift
    done
    if [[ -z "$action" ]]; then
        ui_tty || { log_err "$usage"; return 1; }
        local -a actions=(check backup run cleanup)
        local pick
        radioselect pick "Release upgrade (${OS_ID} ${OS_VERSION}):" -1 \
            "check    what would stop an upgrade" \
            "backup   save /etc and the package list" \
            "run      upgrade to the next release" \
            "cleanup  after the upgrade and its reboot" || return 1
        action="${actions[$pick]}"
    fi
    local UI_ASSUME_YES="$UI_ASSUME_YES"
    (( yes )) && UI_ASSUME_YES=1

    case "$action" in
        check)   _osu_check ;;
        backup)  _osu_backup ;;
        cleanup) _osu_cleanup ;;
        run)
            if ! _osu_check; then
                (( dry )) || { log_err "Fix the above first"; return 1; }
                log_warn "Continuing the dry run despite the above"
            fi
            local hook
            hook=$(_osu_hook run) || {
                log_err "No in-place upgrade for ${OS_ID} ${OS_VERSION} -- 'os_upgrade backup' keeps what a reinstall needs"
                return 1
            }
            (( dry )) || confirm "Upgrade ${OS_ID} ${OS_VERSION} to the next release now?" \
                || { log_step "Cancelled"; return 1; }
            local -a flags=()
            (( dry )) && flags+=(-n)
            (( yes )) && flags+=(-y)
            # --full: do-release-upgrade refuses while any update is kept back.
            sys_update --full "${flags[@]}" || return 1
            _osu_backup || return 1
            "$hook"
            ;;
    esac
}
alias os-upgrade='os_upgrade'

# =========================
# --- Project dev servers ---
# =========================

# @name run_project
# @description Run a package.json script with pnpm in a project directory, from
#              anywhere. Directory: -d, else the second argument, else
#              RUN_PROJECT_DIR (set it in .bash_local), else the current directory.
#              With no script given, pick one from the project's package.json.
# @param -d | --dir  string  Project directory
# @param $1          string  pnpm script name (default: pick from a menu)
# @param $2          string  Project directory (same as -d)
# @example run_project dev
# @example run_project start:prod /srv/app
# @example run-prj            # menu of the project's scripts
run_project() {
    local script="" dir="" usage="usage: run_project [-d dir] [script] [dir]"
    while (( $# )); do
        case "$1" in
            -d | --dir)  dir="${2:-}"; shift ;;
            -h | --help) echo "$usage"; return 0 ;;
            -*) log_err "Unknown option: $1 -- ${usage}"; return 1 ;;
            *)  if [[ -z "$script" ]]; then script="$1"; else dir="$1"; fi ;;
        esac
        shift
    done
    dir="${dir:-${RUN_PROJECT_DIR:-$PWD}}"
    [[ -f "$dir/package.json" ]] || { log_err "No package.json in ${dir} -- pass -d <dir> or set RUN_PROJECT_DIR"; return 1; }

    if [[ -z "$script" ]]; then
        ui_tty || { log_err "$usage"; return 1; }
        command -v jq &>/dev/null || { log_err "Need a script name (or jq, to list them): ${usage}"; return 1; }
        local -a scripts
        local pick
        mapfile -t scripts < <(jq -r '.scripts // {} | keys[]' "$dir/package.json")
        (( ${#scripts[@]} )) || { log_err "No scripts in ${dir}/package.json"; return 1; }
        radioselect pick "Run which script in ${dir}?" -1 "${scripts[@]}" || { log_info "Cancelled"; return 0; }
        script="${scripts[$pick]}"
    fi
    log_info "Running pnpm ${script} in ${dir}"
    ( cd "$dir" && pnpm "$script" )
}
alias run-prj='run_project'
alias run-dev='run_project dev'
alias run-prod='run_project start:prod'

# @name _listening_ports
# @description Internal: one "<port>\t<pid>\t<command>" line per TCP listener whose
#              process is visible (your own, or everyone's as root).
_listening_ports() {
    ss -tlnpH 2>/dev/null | awk '{
        n = split($4, a, ":"); port = a[n]
        rest = $0                       # users:(("node",pid=7,fd=3),("node",pid=8,fd=3))
        while (match(rest, /"[^"]*",pid=[0-9]+/)) {
            split(substr(rest, RSTART + 1, RLENGTH - 1), who, "\",pid=")
            print port "\t" who[2] "\t" who[1]
            rest = substr(rest, RSTART + RLENGTH)
        }
    }' | sort -u -k1,1n -k2,2n
}

# @name stop_dev
# @description Stop the process listening on a TCP port: SIGTERM, or SIGKILL with -9.
#              With no port, pick from the listening processes (3001 highlighted when
#              present); with no terminal, port 3001.
# @param $1          int   Optional port (default: menu, or 3001 without a terminal)
# @param -9          flag  SIGKILL instead of SIGTERM
# @example stop-dev            # menu of listening processes
# @example stop-dev 3002 -9
stop_dev() {
    local port="" sig="TERM" usage="usage: stop_dev [port] [-9]"
    while (( $# )); do
        case "$1" in
            -9)          sig="KILL" ;;
            -h | --help) echo "$usage"; return 0 ;;
            *[!0-9]*)    log_err "Not a port: $1 -- ${usage}"; return 1 ;;
            *)           port="$1" ;;
        esac
        shift
    done

    local -a rows
    local picked=""
    mapfile -t rows < <(_listening_ports)
    if [[ -z "$port" ]]; then
        if ui_tty && (( ${#rows[@]} )); then
            local -a labels=()
            local row p pid cmd cur=-1 pick i=0
            for row in "${rows[@]}"; do
                IFS=$'\t' read -r p pid cmd <<< "$row"
                [[ "$p" == 3001 ]] && cur=$i
                labels+=("$(printf '%-6s %s (pid %s)' "$p" "$cmd" "$pid")")
                (( i++ ))
            done
            radioselect pick "Stop which listener?" "$cur" "${labels[@]}" || { log_info "Cancelled"; return 0; }
            IFS=$'\t' read -r port picked cmd <<< "${rows[$pick]}"
        else
            port=3001
        fi
    fi

    if [[ -z "$picked" ]]; then
        picked=$(printf '%s\n' "${rows[@]}" | awk -F'\t' -v p="$port" '$1 == p {print $2}')
    fi
    if [[ -z "$picked" ]]; then
        log_info "No visible process listening on port ${port}"
        return 1
    fi
    local -a pids
    mapfile -t pids <<< "$picked"
    log_info "Sending SIG${sig} to pid ${pids[*]} (port ${port})"
    kill -s "$sig" "${pids[@]}"
}
alias stop-dev='stop_dev'

# @name serve_dir
# @description Show a folder of web pages in a browser: prints each page's address and
#              serves the folder until Ctrl+C. Only this machine can reach it
#              (127.0.0.1); VS Code forwards the port to the computer it runs on.
# @param $1          string  Folder to show
# @param $2          int     Port (default: 8765)
# @example serve_dir ~/site
# @example serve_dir ~/site 9000
# @example finweb              # financer's dashboard and reports
serve_dir() {
    local usage="usage: serve_dir <folder> [port]"
    ui_help "$usage" "${!#}" && return 0  # the last one: finweb already gives the folder
    [[ "${1:--}" != -* ]] || { log_err "$usage"; return 1; }
    local dir="$1" port="${2:-8765}" page user
    [[ -d "$dir" ]] || { log_err "No such folder: ${dir}"; return 1; }
    [[ "$port" != *[!0-9]* ]] || { log_err "Not a port: ${port} -- ${usage}"; return 1; }

    for page in "$dir"/*.html; do
        [[ -e "$page" ]] && log_info "http://localhost:${port}/${page##*/}"
    done
    user=$(_listening_ports | awk -F'\t' -v p="$port" '$1 == p && !n++ {print $3 " (pid " $2 ")"}')
    if [[ -n "$user" ]]; then
        log_warn "Port ${port} is taken by ${user}: already open? Else 'stop-dev ${port}', or give another port"
        return 1
    fi
    log_step "Ctrl+C stops it"
    python3 -I -m http.server "$port" --bind 127.0.0.1 -d "$dir"
}
alias finweb='serve_dir "$HOME/financer/data/dashboard"'
