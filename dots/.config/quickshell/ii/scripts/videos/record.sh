#!/usr/bin/env bash
set -eu

controller="$HOME/.local/bin/recordctl"
arguments=()
geometry=false
audio=false
while (($#)); do
    case "$1" in
        --region)
            if (($# < 2)); then
                echo 'record.sh requires geometry after --region' >&2
                exit 2
            fi
            arguments+=("--region=$2")
            geometry=true
            shift 2
            ;;
        --region=*|--fullscreen)
            arguments+=("$1")
            geometry=true
            shift
            ;;
        --sound|--no-sound)
            arguments+=("$1")
            audio=true
            shift
            ;;
        *)
            arguments+=("$1")
            shift
            ;;
    esac
done
if [[ $geometry == false ]]; then
    arguments+=(--pick-region)
elif [[ $audio == false ]]; then
    # The existing silent shortcuts pass only a fullscreen or a region target.
    arguments+=(--no-sound)
fi
exec "$controller" toggle "${arguments[@]}"
