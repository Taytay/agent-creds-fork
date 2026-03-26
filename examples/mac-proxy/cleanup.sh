#!/bin/bash
# Remove Mac proxy: restore /etc/hosts, remove CA from keychain, stop services
set -e
cd "$(dirname "$0")"

echo "Cleaning up Mac proxy..."

# Remove /etc/hosts entries
if [ -f generated/domains.json ]; then
    echo "Restoring /etc/hosts..."
    ./hosts-update.sh remove
fi

# Remove CA from keychain
if [ -f generated/certs/ca.crt ]; then
    echo "Removing CA certificate from system keychain (requires sudo)..."
    sudo security remove-trusted-cert -d generated/certs/ca.crt 2>/dev/null || true
fi

# Stop services
echo "Stopping services..."
docker compose down

echo "Cleanup complete."
