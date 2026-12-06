#!/usr/bin/env bash

set -eo pipefail

if [[ -z "$1" ]]; then
    echo "Usage: $0 <image_path> [model] [prompt]"
    echo "Tip: set GEMINI_WALLPAPER_MODEL and/or GEMINI_WALLPAPER_PROMPT to provide defaults."
    exit 1
fi

# Variables
SOURCE_IMG_PATH="$1"
MODEL="${2:-${GEMINI_WALLPAPER_MODEL:-gemini-4-hydrogen}}"
WALLPAPER_NAME="$(basename "$SOURCE_IMG_PATH")"
PROMPT="${3:-${GEMINI_WALLPAPER_PROMPT:-Categorize the wallpaper. Its file name is $WALLPAPER_NAME}}"
policy_file="${XDG_CONFIG_HOME:-$HOME/.config}/illogical-impulse/config.json"
if [[ -e "$policy_file" ]] && ! jq -e '(.policies.ai // 1) == 1' "$policy_file" >/dev/null; then
    echo "Online AI is disabled in Super+I." >&2
    exit 1
fi

work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT
RESIZED_IMG_PATH="$work_dir/wallpaper.jpg"

# Resize image for speed
mkdir -p "$(dirname "$RESIZED_IMG_PATH")"
magick "$SOURCE_IMG_PATH" -resize 200x -quality 50 "$RESIZED_IMG_PATH"

# Get API key
API_KEY=$(secret-tool lookup 'application' 'illogical-impulse' | jq -er '.apiKeys.gemini | strings | select(length > 0)')

# Stream the encoded image so its size is independent of the OS argument limit.
base64 < "$RESIZED_IMG_PATH" | tr -d '\n' | jq -Rs --arg prompt "$PROMPT" '{
    contents: [{parts: [{inlineData: {mimeType: "image/jpeg", data: .}}, {text: $prompt}]}],
    generationConfig: {
        responseMimeType: "text/x.enum",
        responseSchema: {type: "STRING", enum: ["abstract","anime","city","minimalist","landscape","plants","person","space"]}
    }
}' > "$work_dir/request.json"
printf 'x-goog-api-key: %s\n' "$API_KEY" | curl -fsS --max-time 900 \
    -H @- -H 'Content-Type: application/json' --data-binary "@$work_dir/request.json" \
    "https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent" |
    jq -er '[.candidates[0].content.parts[] | select(.thought != true) | .text // empty] | join("") |
        select(IN("abstract","anime","city","minimalist","landscape","plants","person","space"))'
