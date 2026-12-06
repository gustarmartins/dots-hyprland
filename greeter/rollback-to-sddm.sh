#!/usr/bin/env bash
# Instant rollback from ii-greeter (greetd) back to SDDM (untouched config).
set -euo pipefail

echo "[ii-greeter] Rolling back display-manager: greetd -> sddm"
sudo systemctl disable --now greetd.service || true
sudo systemctl enable --now sddm.service
echo "[ii-greeter] Restored SDDM successfully."
