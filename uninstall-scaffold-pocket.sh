#!/bin/bash
# ABOUTME: Full uninstaller for scaffold-pocket.
# ABOUTME: Removes binaries, config, and cleans up legacy artifacts from older versions.

set -e

echo "=== Uninstalling scaffold-pocket ==="

# --- Step 1: Remove MCP binary and symlinks ---

echo ""
echo "--- MCP binary ---"

# Remove symlinks from Homebrew bin directories (no sudo needed)
rm -f "/opt/homebrew/bin/scaffold-pocket" 2>/dev/null || true

# Also clean up legacy /usr/local/bin installs (may need sudo)
if [ -L "/usr/local/bin/scaffold-pocket" ]; then
    sudo rm -f "/usr/local/bin/scaffold-pocket"
fi

echo "MCP binary and symlinks removed."

# --- Step 2: Clean up legacy helper daemon (from pre-CGEvent versions) ---

echo ""
echo "--- Legacy helper daemon cleanup ---"

PLIST_NAME="com.jfarcand.pocket-helper"

if sudo launchctl list "$PLIST_NAME" >/dev/null 2>&1; then
    echo "Stopping legacy helper daemon..."
    sudo launchctl bootout system/"$PLIST_NAME" 2>/dev/null || true
    sleep 1
fi

# Stop pre-rename daemon if still running
sudo launchctl bootout system/com.jfarcand.iphone-pocket-helper 2>/dev/null || true

sudo rm -f "/usr/local/bin/pocket-helper"
sudo rm -f "/Library/LaunchDaemons/$PLIST_NAME.plist"
sudo rm -f "/var/run/pocket-helper.sock"
sudo rm -f "/var/log/pocket-helper.log"
rm -f "$HOME/.scaffold-pocket/debug.log" "$HOME/.scaffold-pocket/debug.log.1"

# Clean up pre-rename artifacts
sudo rm -f "/usr/local/bin/scaffold-pocket"
sudo rm -f "/usr/local/bin/iphone-pocket-helper"
sudo rm -f "/Library/LaunchDaemons/com.jfarcand.iphone-pocket-helper.plist"
sudo rm -f "/var/run/iphone-pocket-helper.sock"
rm -rf "$HOME/.scaffold-pocket"

echo "Legacy artifacts removed."

# --- Step 3: Remove the agent skill (scaffold-pocket skill --install) ---

echo ""
echo "--- Agent skill ---"

# The three directories `scaffold-pocket skill --install` writes: Claude Code, Codex, OpenClaw.
for skill_dir in "$HOME/.claude/skills/scaffold-pocket" \
                 "${CODEX_HOME:-$HOME/.codex}/skills/scaffold-pocket" \
                 "${OPENCLAW_STATE_DIR:-$HOME/.openclaw}/skills/scaffold-pocket"; do
    # Only the manual Scaffold Pocket wrote: its heading identifies it.
    if grep -q "^# Driving an iPhone with Scaffold Pocket" "$skill_dir/SKILL.md" 2>/dev/null; then
        rm -rf "$skill_dir"
        echo "Removed $skill_dir"
    fi
done

# --- Step 4: Remove the serve agent (scaffold-pocket install-agent) ---

echo ""
echo "--- Serve agent ---"

SERVE_LABEL="tech.scaffold-ai.pocket.serve"
SERVE_PLIST="$HOME/Library/LaunchAgents/$SERVE_LABEL.plist"

# Stop it first: a running agent keeps the port open and restarts at login.
launchctl bootout "gui/$(id -u)/$SERVE_LABEL" 2>/dev/null || true
if [ -f "$SERVE_PLIST" ]; then
    rm -f "$SERVE_PLIST"
    echo "Removed $SERVE_PLIST"
fi
# The token grants control of the phone; it does not outlive the agent.
rm -f "$HOME/.scaffold-pocket/serve-token" "$HOME/.scaffold-pocket/serve.log"
# The app bundle the agent ran from, holding its own copy of the binary.
SERVE_BUNDLE="$HOME/.scaffold-pocket/scaffold-pocket serve.app"
if [ -d "$SERVE_BUNDLE" ]; then
    rm -rf "$SERVE_BUNDLE"
    echo "Removed $SERVE_BUNDLE"
fi
# Its Accessibility and Screen Recording grants outlive the bundle.
if tccutil reset All "$SERVE_LABEL" >/dev/null 2>&1; then
    echo "Removed the privacy grants of $SERVE_LABEL"
fi
# The certificate install-agent signed the bundle with, found by its name only.
SERVE_CERT="scaffold-pocket serve local signing"
LOGIN_KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
while security find-certificate -c "$SERVE_CERT" "$LOGIN_KEYCHAIN" >/dev/null 2>&1; do
    security delete-identity -c "$SERVE_CERT" "$LOGIN_KEYCHAIN" >/dev/null 2>&1 || break
    echo "Removed the certificate '$SERVE_CERT' from the login keychain"
done

# --- Step 5: Remove public mode's OAuth state (serve --public-url) ---

echo ""
echo "--- Public mode ---"

# Public mode's OAuth state: the clients and their grants.
SERVE_OAUTH="$HOME/.scaffold-pocket/oauth"
if [ -d "$SERVE_OAUTH" ]; then
    rm -rf "$SERVE_OAUTH"
    echo "Removed $SERVE_OAUTH"
fi
# The certificate and key copies are the owner's own: named, not removed here.
SERVE_TLS="$HOME/.scaffold-pocket/tls"
if [ -d "$SERVE_TLS" ]; then
    echo "Kept $SERVE_TLS (your certificate and key); the config prompt below removes it with the rest."
    echo "Also remove the certbot or acme.sh deploy hook that copies into it."
fi

# --- Step 6: Remove the relay enrolment (relay enroll, serve --relay) ---

echo ""
echo "--- Relay ---"

# The enrolment record, the device key files and the tunnel's last state.
SERVE_RELAY="$HOME/.scaffold-pocket/relay"
if [ -d "$SERVE_RELAY" ]; then
    rm -rf "$SERVE_RELAY"
    echo "Removed $SERVE_RELAY"
    echo "Ask the relay's operator to revoke this Mac: its hostname stays assigned until then."
fi
# A device key an earlier build kept in the login keychain. One delete removes
# one item, so repeat until none is left.
RELAY_KEYCHAIN_SERVICE="tech.scaffold-ai.pocket.relay"
while security find-generic-password -s "$RELAY_KEYCHAIN_SERVICE" >/dev/null 2>&1; do
    security delete-generic-password -s "$RELAY_KEYCHAIN_SERVICE" >/dev/null 2>&1 || break
    echo "Removed the relay device key '$RELAY_KEYCHAIN_SERVICE' from the login keychain"
done

# --- Step 7: Remove config directory ---

echo ""
echo "--- Config ---"

MCP_CONFIG_DIR="$HOME/.scaffold-pocket"
if [ -d "$MCP_CONFIG_DIR" ]; then
    read -p "Remove config directory ($MCP_CONFIG_DIR)? [y/N] " remove_config
    case "$remove_config" in
        [yY]*)
            rm -rf "$MCP_CONFIG_DIR"
            echo "Config removed."
            ;;
        *)
            echo "Keeping config."
            ;;
    esac
else
    echo "No config directory found."
fi

echo ""
echo "=== Uninstall complete ==="
