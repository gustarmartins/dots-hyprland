#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
    get_state)
        if [[ -f /run/focus-mode/enabled-$UID ]]; then echo on; else echo off; fi
        exit ;;
    on|off|toggle|status|hardware-on|hardware-off) [[ $# == 1 ]] || exit 2 ;;
    panel) [[ $# == 2 ]] || exit 2 ;;
    *) echo 'usage: focus-mode.sh {on|off|toggle|status|hardware-on|hardware-off|get_state|panel JSON}' >&2; exit 2 ;;
esac
helper=/usr/bin/focus-mode-apply
[[ -x $helper ]] || helper=/usr/local/bin/focus-mode-apply
exec /usr/bin/sudo -n "$helper" "$@"
