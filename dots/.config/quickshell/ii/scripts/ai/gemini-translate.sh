#!/usr/bin/env bash

set -eo pipefail

if [[ -z "$1" ]]; then
    echo "Usage: $0 <target_locale> [model]"
    exit 1
fi

# Variables
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
SHELL_CONFIG_DIR="$XDG_CONFIG_HOME/illogical-impulse"
SHELL_CONFIG_FILE="${SHELL_CONFIG_DIR}/config.json"
TRANSLATIONS_DIR="${SCRIPT_DIR}/../../translations"
TRANSLATIONS_TARGET_DIR="${SHELL_CONFIG_DIR}/translations"
SOURCE_LOCALE="en_US"
NOTIFICATION_APP_NAME="Shell"
TARGET_LOCALE="$1"
[[ "$TARGET_LOCALE" =~ ^[A-Za-z0-9_-]+$ ]] || { echo "Invalid locale" >&2; exit 1; }
MODEL="${2:-${GEMINI_MODEL:-gemini-4-hydrogen}}"

if [[ -e "$SHELL_CONFIG_FILE" ]] && ! jq -e '(.policies.ai // 1) == 1' "$SHELL_CONFIG_FILE" >/dev/null; then
    echo "Online AI is disabled in Super+I." >&2
    exit 1
fi

# Update the source keys for translation
"${TRANSLATIONS_DIR}/tools/manage-translations.sh" update -l "$SOURCE_LOCALE" --yes
mkdir -p "$TRANSLATIONS_TARGET_DIR"

# Construct the prompt string
instruction='You are to translate the user interface of a **desktop shell**. Given a JSON object of key-value pairs, return a JSON with the same structure, with keys unchanged and values translated to '"$TARGET_LOCALE"'. Be as **concise** as possible to save screen space, and make sure terminology is relevant (e.g. "discharging" refers to the battery status).'


work_dir=$(mktemp -d "$TRANSLATIONS_TARGET_DIR/.translation-XXXXXXXX")
trap 'rm -rf -- "$work_dir"' EXIT
jq -n --arg instruction "$instruction" --rawfile content "$TRANSLATIONS_DIR/en_US.json" '{
    contents: [{parts: [{text: ($instruction + "\n" + $content)}]}],
    generationConfig: {responseMimeType: "application/json"}
}' > "$work_dir/request.json"

# Get API key
API_KEY=$(secret-tool lookup 'application' 'illogical-impulse' | jq -er '.apiKeys.gemini | strings | select(length > 0)')

# Notify start
notify-send "Translation started" "Will take 2 minutes, and you'll be notified when it's done, so feel free to do something else in the meantime." -a "$NOTIFICATION_APP_NAME"

# Make the request
printf 'x-goog-api-key: %s\n' "$API_KEY" | curl -fsS --max-time 900 \
    -H @- -H 'Content-Type: application/json' --data-binary "@$work_dir/request.json" \
    "https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent" |
    jq -e --slurpfile source "$TRANSLATIONS_DIR/en_US.json" '
        [.candidates[0].content.parts[] | select(.thought != true) | .text // empty] |
        join("") | fromjson | select(type == "object" and keys == ($source[0] | keys) and all(.[]; type == "string"))
    ' > "$work_dir/translation.json"
mv -- "$work_dir/translation.json" "$TRANSLATIONS_TARGET_DIR/$TARGET_LOCALE.json"
jq --arg locale "$TARGET_LOCALE" '.language.ui = $locale' "$SHELL_CONFIG_FILE" > "${SHELL_CONFIG_FILE}.tmp" && mv "${SHELL_CONFIG_FILE}.tmp" "$SHELL_CONFIG_FILE"
notify-send "Translation complete" "Enjoy! In case you wanna refine it, the file is in ${TRANSLATIONS_TARGET_DIR}/${TARGET_LOCALE}.json" -a "$NOTIFICATION_APP_NAME"
