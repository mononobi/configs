#!/usr/bin/env bash
# Description: Install and configure Google Drive mount via Rclone
# Note: Modernized for Ubuntu with best practices.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../../utils.sh"

SKIP_UPDATE="${SKIP_UPDATE:-false}"
FORCE=false

show_help() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Description:
  Configures a Google Drive remote in Rclone and sets up a user systemd
  service to mount Google Drive automatically at ~/Google-Drive.

Options:
  --force       Reconfigure Google Drive remote and recreate systemd service
  --no-update   Skip apt update before installation
  -h, --help    Show this help message and exit
EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            show_help
            exit 0
            ;;
        --force)
            FORCE=true
            shift
            ;;
        --no-update|--skip-update)
            SKIP_UPDATE=true
            shift
            ;;
        *)
            echo "Unknown option: $1"
            echo "Use -h or --help for usage information."
            exit 1
            ;;
    esac
done

echo "[+] Starting installation/setup for Google Drive mount..."

# Ensure Rclone is installed
require_app rclone

has_valid_gdrive_remote() {
    rclone listremotes 2>/dev/null | grep -q '^gdrive:$' && \
        rclone config show gdrive 2>/dev/null | grep -q '^token = .'
}

SERVICE_SRC="$SCRIPT_DIR/files/rclone-gdrive.service"
SERVICE_DEST="$HOME/.config/systemd/user/rclone-gdrive.service"

# Check if already configured, active, and up-to-date
if [[ "$FORCE" != "true" ]]; then
    if has_valid_gdrive_remote && systemctl --user is-active --quiet rclone-gdrive.service 2>/dev/null && cmp -s "$SERVICE_SRC" "$SERVICE_DEST"; then
        echo "[i] Google Drive remote 'gdrive:' is already configured and rclone-gdrive.service is active and up-to-date, skipping..."
        exit 0
    fi
fi

# Configure Google Drive remote
remote_updated=false
if has_valid_gdrive_remote && [[ "$FORCE" != "true" ]]; then
    echo "[i] Rclone remote 'gdrive:' is already configured."
else
    remote_updated=true
    echo ""
    echo "[+] Configuring 'gdrive' remote..."
    echo "[i] Prerequisites (from install.google.drive.mount.md Step 1):"
    echo "    1. Go to https://console.cloud.google.com"
    echo "    2. Create OAuth 2.0 Desktop App credentials for Google Drive API"
    echo ""

    existing_client_id="$(rclone config show gdrive 2>/dev/null | awk -F ' = ' '$1=="client_id"{print $2}' || true)"
    existing_client_secret="$(rclone config show gdrive 2>/dev/null | awk -F ' = ' '$1=="client_secret"{print $2}' || true)"

    reconnect_success=false
    if [[ -n "$existing_client_id" && -n "$existing_client_secret" && "$FORCE" != "true" ]]; then
        echo "[i] Found existing Google Drive credentials from a previous setup attempt:"
        echo "    Client ID: ${existing_client_id:0:20}... (truncated)"
        read -rp "Do you want to reconnect and authenticate using these credentials? [Y/n]: " use_existing
        use_existing="${use_existing:-y}"
        if [[ "$use_existing" =~ ^[Yy]$ ]]; then
            echo "[+] Reconnecting 'gdrive' remote and opening browser for authorization..."
            if rclone config reconnect gdrive:; then
                if has_valid_gdrive_remote; then
                    reconnect_success=true
                fi
            fi
            if [[ "$reconnect_success" != "true" ]]; then
                echo "[!] Reconnection did not complete."
            fi
        fi
    fi

    if [[ "$reconnect_success" != "true" ]]; then
        read -rp "Enter your Google Drive Client ID: " client_id
        if [[ -z "$client_id" ]]; then
            echo "[!] Error: Client ID cannot be empty." >&2
            exit 1
        fi

        read -rp "Enter your Google Drive Client Secret: " client_secret
        if [[ -z "$client_secret" ]]; then
            echo "[!] Error: Client Secret cannot be empty." >&2
            exit 1
        fi

        echo "[+] Creating remote 'gdrive' and opening browser for authorization..."
        rclone config create gdrive drive \
            client_id "$client_id" \
            client_secret "$client_secret" \
            scope "drive" \
            team_drive ""
    fi

    if ! has_valid_gdrive_remote; then
        echo "[!] Error: Google Drive remote 'gdrive:' authorization was not completed (missing OAuth token)." >&2
        echo "[!] Please run '$(basename "$0")' again when you are ready to complete authorization." >&2
        exit 1
    fi
    echo "[✓] Google Drive remote 'gdrive:' configured successfully!"
fi

# Verify Google Drive connection when newly configured or forced
if [[ "$remote_updated" == "true" ]]; then
    echo "[+] Verifying Google Drive access..."
    if ! rclone lsd gdrive: >/dev/null 2>&1; then
        echo "[!] Error: Unable to access Google Drive with remote 'gdrive:'." >&2
        rclone lsd gdrive: 2>&1 | head -n 20 >&2 || true
        echo "" >&2
        echo "[!] If the Google Drive API is disabled, please visit:" >&2
        echo "    https://console.developers.google.com/apis/api/drive.googleapis.com/overview" >&2
        echo "    Enable the Google Drive API in your project, wait a minute, and re-run this script." >&2
        exit 1
    fi
fi

# Create mount directory
echo "[+] Creating mount directory at $HOME/Google-Drive..."
mkdir -p "$HOME/Google-Drive"

# Copy systemd service file and enable/start it
mkdir -p "$HOME/.config/systemd/user"

if [[ -f "$SERVICE_SRC" ]]; then
    echo "[+] Installing and starting rclone-gdrive.service..."
    cp "$SERVICE_SRC" "$SERVICE_DEST"
    systemctl --user daemon-reload
    systemctl --user enable rclone-gdrive.service
    systemctl --user restart rclone-gdrive.service
    echo "[✓] rclone-gdrive.service is enabled and started."
fi

echo "[✓] Google Drive mount setup completed successfully!"
