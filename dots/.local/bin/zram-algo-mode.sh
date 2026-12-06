#!/bin/bash
# kate: mode syntax Bash;
# zram-algo-mode.sh {status|live|staged|next|set <zstd|lz4|lz4hc>}
# User-level driver for the QS "ZRAM Algo" toggle.
set -euo pipefail

STAGE=/usr/local/bin/zram-profile-stage
LIVE=/usr/local/bin/zram-algo-live
if [ -r /etc/systemd/zram-generator.conf ]; then CONF=/etc/systemd/zram-generator.conf; else CONF=/etc/systemd/zram-generator.conf.d/90-vmatlas-zram.conf; fi
LEVELS=/run/vmatlas-tier/levels
READ_LOCK=/run/lock/vmatlas-zram-tier.lock
CYCLE=(zstd lz4 lz4hc)

read_locked() (
    # Status must share the actuator's lease before touching ZRAM sysfs. A
    # userspace timeout cannot release a reader blocked inside the kernel.
    { exec 9<"$READ_LOCK"; } 2>/dev/null || return 74
    flock --shared --nonblock 9 || return 75
    "$@"
)

selected_read() {
    awk '{
        for (i = 1; i <= NF; i++) {
            if ($i ~ /^\[/ && $i ~ /\]$/) {
                gsub(/[\[\]]/, "", $i)
                print $i
                exit
            }
        }
    }' /sys/block/zram0/comp_algorithm 2>/dev/null
}

selected() { read_locked selected_read; }

staged() {
    awk -F= '/^[[:space:]]*compression-algorithm[[:space:]]*=/ {
        v=$2
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
        split(v, a, /[[:space:]]+/)
        print a[1]
        exit
    }' "$CONF" 2>/dev/null
}

tiers() {
    awk -F= '/^tier[123]=/ {v[++n]=$2} END {for(i=1;i<=n;i++) printf "%s%s", (i>1?"/":""), v[i]}' "$LEVELS" 2>/dev/null
}

status_read() {
    local live next chain backing
    live=$(selected_read) || live=unknown
    next=$(staged) || next=unknown
    [ -n "$live" ] || live=unknown
    [ -n "$next" ] || next=unknown
    chain=$(tiers) || chain=""
    [ -z "$chain" ] || chain=" + $chain"
    backing=$(cat /sys/block/zram0/backing_dev 2>/dev/null || echo none)
    [ "$backing" = none ] || chain="$chain + NVMe"
    if [ "$live" = "$next" ]; then
        echo "$live$chain"
    else
        echo "$live->$next$chain"
    fi
}

notify_result() {
    local title=$1
    shift
    local out rc
    set +e
    out=$("$@" 2>&1)
    rc=$?
    set -e
    printf '%s\n' "$out"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -t 8000 "$title" "$out" >/dev/null 2>&1 || true
    fi
    return "$rc"
}

next_algo() {
    local cur i
    cur=$(staged)
    [ -n "$cur" ] || cur=$(selected)
    for i in "${!CYCLE[@]}"; do
        if [ "${CYCLE[$i]}" = "$cur" ]; then
            echo "${CYCLE[$(( (i + 1) % ${#CYCLE[@]} ))]}"
            return
        fi
    done
    echo zstd
}

case "${1:-}" in
    live)
        target=$(staged)
        [ -n "$target" ] || target=zstd
        notify_result "ZRAM live algorithm" sudo -n "$LIVE" "$target"
        ;;
    staged)
        staged
        ;;
    status|get_state)
        if state=$(read_locked status_read); then
            printf '%s\n' "$state"
        else
            case "$?" in
                75) echo busy ;;
                *) echo unknown ;;
            esac
        fi
        ;;
    next|toggle)
        target=$(next_algo)
        notify_result "ZRAM staged algorithm" sudo -n "$STAGE" algo "$target"
        ;;
    set)
        case "${2:-}" in
            zstd|lz4|lz4hc) notify_result "ZRAM staged algorithm" sudo -n "$STAGE" algo "$2" ;;
            *) echo "usage: $0 set <zstd|lz4|lz4hc>" >&2; exit 2 ;;
        esac
        ;;
    *)
        echo "usage: $0 {status|live|staged|next|set <zstd|lz4|lz4hc>}" >&2
        exit 1
        ;;
esac
