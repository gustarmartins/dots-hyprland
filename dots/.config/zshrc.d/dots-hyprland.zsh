# Use the generated color scheme without redefining xterm's 16-255 indexes.
ii_terminal_dir="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/user/generated/terminal"
if [[ -r "$ii_terminal_dir/enabled" && "$(<"$ii_terminal_dir/enabled")" == "true" ]]; then
    [[ -t 1 && ${TERM:-dumb} != dumb && -r "$ii_terminal_dir/sequences.txt" ]] && cat "$ii_terminal_dir/sequences.txt"
    [[ -r "$ii_terminal_dir/starship.toml" ]] && export STARSHIP_CONFIG="$ii_terminal_dir/starship.toml"
elif [[ "${STARSHIP_CONFIG:-}" == "$ii_terminal_dir/starship.toml" ]]; then
    unset STARSHIP_CONFIG
fi
unset ii_terminal_dir

# Unified wireless ADB shortcuts & alias resolver (laptop + desktop).
alias adb-all='adb-connect-all'
alias adba='adb-connect-all'
alias adb-reconnect='adb-connect-all'
alias adb-fast='adb-connect-all'

adb-resolve() {
    local target="${1:-}"
    [[ -n "$target" ]] || return 2
    if [[ -x "$HOME/.local/bin/adb-connect-all" ]]; then
        "$HOME/.local/bin/adb-connect-all" --resolve "$target"
    else
        echo "$target"
    fi
}

adb() {
    local args=("$@")
    local cfg="${ADBC_DEVICES_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/adbc/devices.json}"
    local i
    if [[ -r "$cfg" && -x "$HOME/.local/bin/adb-connect-all" ]]; then
        for (( i=1; i<=${#args[@]}; i++ )); do
            if [[ "${args[$i]}" == "-s" ]] && (( i+1 <= ${#args[@]} )); then
                local next="${args[$((i+1))]}"
                if [[ "$next" != *:* && "$next" != emulator-* ]] && jq -e --arg a "${next:l}" '
                    to_entries | any(
                        (.key | ascii_downcase) == $a
                        or ((.value.aliases // []) | map(ascii_downcase) | index($a) != null)
                        or ((.value.devices // []) | map(ascii_downcase) | index($a) != null)
                    )
                ' "$cfg" >/dev/null 2>&1; then
                    local resolved
                    resolved=$(adb-resolve "$next") || { command adb "$@"; return $?; }
                    args[$((i+1))]="$resolved"
                fi
                break
            fi
        done
    fi
    command adb "${args[@]}"
}
