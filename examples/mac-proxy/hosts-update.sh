#!/bin/bash
# Add or remove /etc/hosts entries for agent-creds proxy domains
#
# Usage: ./hosts-update.sh add    # Add entries
#        ./hosts-update.sh remove # Remove entries
set -e
cd "$(dirname "$0")"

HOSTS_TAG="# agent-creds-proxy"
DOMAINS_FILE="generated/domains.json"

if [ ! -f "$DOMAINS_FILE" ]; then
    echo "ERROR: $DOMAINS_FILE not found. Run setup.sh first."
    exit 1
fi

# Extract host list from domains.json
# Format: [{"host": "api.stripe.com"}, {"host": "api.github.com"}]
if command -v jq >/dev/null 2>&1; then
    HOSTS=$(jq -r '.[].host' "$DOMAINS_FILE")
elif command -v python3 >/dev/null 2>&1; then
    HOSTS=$(python3 -c "import json,sys; [print(d['host']) for d in json.load(open('$DOMAINS_FILE'))]")
else
    echo "ERROR: jq or python3 required to parse domains.json"
    exit 1
fi

case "${1:-}" in
    add)
        echo "Adding /etc/hosts entries (requires sudo)..."
        for host in $HOSTS; do
            if grep -q "$host.*$HOSTS_TAG" /etc/hosts 2>/dev/null; then
                echo "  $host (already present)"
            else
                echo "127.0.0.1 $host $HOSTS_TAG" | sudo tee -a /etc/hosts >/dev/null
                echo "  $host -> 127.0.0.1"
            fi
        done
        # Flush DNS cache
        sudo dscacheutil -flushcache 2>/dev/null || true
        sudo killall -HUP mDNSResponder 2>/dev/null || true
        echo "DNS cache flushed."
        ;;
    remove)
        echo "Removing /etc/hosts entries (requires sudo)..."
        if grep -q "$HOSTS_TAG" /etc/hosts 2>/dev/null; then
            sudo sed -i '' "/$HOSTS_TAG/d" /etc/hosts
            echo "  Removed all agent-creds-proxy entries"
            sudo dscacheutil -flushcache 2>/dev/null || true
            sudo killall -HUP mDNSResponder 2>/dev/null || true
            echo "  DNS cache flushed."
        else
            echo "  No entries found."
        fi
        ;;
    *)
        echo "Usage: $0 {add|remove}"
        exit 1
        ;;
esac
