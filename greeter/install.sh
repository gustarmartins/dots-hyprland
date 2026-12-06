#!/usr/bin/env bash
# Install ii-greeter (native Wayland Material 3 Quickshell login screen for greetd).
# Keeps SDDM installed and its configuration untouched for 1-command rollback.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${SUDO_USER:-$USER}"
TARGET_GROUP="$(id -gn "$TARGET_USER")"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"

ACTIVATE=0
for arg in "$@"; do
    case "$arg" in
        --activate) ACTIVATE=1 ;;
        -h|--help)
            echo "Usage: $0 [--activate]"
            echo "  Installs ii-greeter files, cache permissions, PAM parity, polkit rule, and user sync unit."
            echo "  Pass --activate to switch display-manager from sddm to greetd immediately."
            exit 0
            ;;
    esac
done

echo "[ii-greeter] Installing shell assets -> /usr/share/ii-greeter/"
sudo install -d -m 0755 /usr/share/ii-greeter
sudo install -m 0644 "$SCRIPT_DIR/shell.qml" /usr/share/ii-greeter/shell.qml
sudo install -m 0644 "$SCRIPT_DIR/PinShapeGlyph.qml" /usr/share/ii-greeter/PinShapeGlyph.qml

echo "[ii-greeter] Installing launch helpers -> /usr/local/libexec/ & /usr/local/bin/"
sudo install -d -m 0755 /usr/local/libexec /usr/local/bin
sudo install -m 0755 "$SCRIPT_DIR/ii-greeter-launch" /usr/local/libexec/ii-greeter-launch
sudo install -m 0755 "$SCRIPT_DIR/ii-greeter-session" /usr/local/libexec/ii-greeter-session
sudo install -m 0755 "$SCRIPT_DIR/ii-greeter-sync" /usr/local/bin/ii-greeter-sync
sudo install -m 0755 "$SCRIPT_DIR/pc-unlock" /usr/local/bin/pc-unlock

echo "[ii-greeter] Installing greetd config & Hyprland Lua greeter config -> /etc/greetd/"
sudo install -d -m 0755 /etc/greetd
if [ -f /etc/greetd/config.toml ] && [ ! -f /etc/greetd/config.toml.pacorig-bak ]; then
    sudo cp -a /etc/greetd/config.toml /etc/greetd/config.toml.pacorig-bak
fi
sudo install -m 0644 "$SCRIPT_DIR/config.toml" /etc/greetd/config.toml
sudo install -m 0644 "$SCRIPT_DIR/hyprland-greeter.lua" /etc/greetd/hyprland-greeter.lua

echo "[ii-greeter] Installing PAM parity (system-local-login + gnome-keyring + kwallet5) -> /etc/pam.d/greetd"
if [ -f /etc/pam.d/greetd ] && [ ! -f /etc/pam.d/greetd.pacorig-bak ]; then
    sudo cp -a /etc/pam.d/greetd /etc/pam.d/greetd.pacorig-bak
fi
sudo install -m 0644 "$SCRIPT_DIR/pam-greetd" /etc/pam.d/greetd

echo "[ii-greeter] Installing polkit power rule -> /etc/polkit-1/rules.d/49-ii-greeter-power.rules"
sudo install -d -m 0755 /etc/polkit-1/rules.d
sudo install -m 0644 "$SCRIPT_DIR/49-ii-greeter-power.rules" /etc/polkit-1/rules.d/49-ii-greeter-power.rules

echo "[ii-greeter] Provisioning /var/cache/ii-greeter (read-only to greeter; state/ writable by greeter)"
sudo install -d -m 0755 -o "$TARGET_USER" -g greeter /var/cache/ii-greeter
sudo install -d -m 0755 -o greeter -g greeter /var/cache/ii-greeter/state
sudo install -d -m 0750 -o greeter -g greeter /var/lib/greeter
if [ ! -f /var/cache/ii-greeter/state/last-session.json ]; then
    printf '{"user":"%s","sessionId":"hyprland"}\n' "$TARGET_USER" | sudo tee /var/cache/ii-greeter/state/last-session.json >/dev/null
fi
sudo chown greeter:greeter /var/cache/ii-greeter/state/last-session.json
sudo chmod 0644 /var/cache/ii-greeter/state/last-session.json

echo "[ii-greeter] Installing user auto-sync systemd path unit"
mkdir -p "$TARGET_HOME/.config/systemd/user"
install -m 0644 "$SCRIPT_DIR/ii-greeter-sync.path" "$TARGET_HOME/.config/systemd/user/ii-greeter-sync.path"
install -m 0644 "$SCRIPT_DIR/ii-greeter-sync.service" "$TARGET_HOME/.config/systemd/user/ii-greeter-sync.service"
systemctl --user daemon-reload || true
systemctl --user enable --now ii-greeter-sync.path || true

echo "[ii-greeter] Running initial theme/wallpaper/monitor sync"
/usr/local/bin/ii-greeter-sync

if [ "$ACTIVATE" = "1" ]; then
    echo "[ii-greeter] Switching display-manager: sddm -> greetd"
    sudo systemctl disable sddm.service || true
    sudo systemctl stop sddm.service || true
    sudo systemctl enable --now greetd.service
    echo "[ii-greeter] greetd is now active on VT 1. Rollback: $SCRIPT_DIR/rollback-to-sddm.sh"
else
    echo "[ii-greeter] Installed (SDDM still active). Run with --activate or:"
    echo "  sudo systemctl disable --now sddm && sudo systemctl enable --now greetd"
fi
