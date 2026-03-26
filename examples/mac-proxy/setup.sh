#!/bin/bash
# Set up the Mac proxy: generate configs, start services, install CA, update /etc/hosts
set -e
cd "$(dirname "$0")"

REPO_ROOT="../.."

# Check for agent-creds.toml
if [ ! -f agent-creds.toml ]; then
    echo "ERROR: agent-creds.toml not found in $(pwd)"
    exit 1
fi

# Check for .env
if [ ! -f .env ]; then
    echo "No .env file found. Create one with your API keys:"
    echo "  MACAROON_SIGNING_KEY=..."
    echo "  STRIPE_API_KEY=..."
    echo "  etc."
    exit 1
fi

# Generate configs
echo "Generating configs..."
(cd "$REPO_ROOT" && bin/adev generate)

mkdir -p generated/certs
cp "$REPO_ROOT/generated/certs/ca.crt" generated/certs/
cp "$REPO_ROOT/generated/certs/ca.key" generated/certs/
cp "$REPO_ROOT/generated/envoy.json" generated/
cp "$REPO_ROOT/generated/domains.json" generated/
[ -f "$REPO_ROOT/generated/vault.yaml" ] && cp "$REPO_ROOT/generated/vault.yaml" generated/
echo "# Auto-generated minimal vault config" > generated/vault.yaml 2>/dev/null || true

# Start services
echo "Starting envoy + vault..."
docker compose up -d

# Install CA into Mac keychain
echo ""
echo "Installing CA certificate into system keychain (requires sudo)..."
sudo security add-trusted-cert -d -r trustRoot \
    -k /Library/Keychains/System.keychain \
    generated/certs/ca.crt

# Update /etc/hosts
echo "Updating /etc/hosts..."
./hosts-update.sh add

echo ""
echo "Mac proxy is running."
echo "  - Upstream domains now resolve to 127.0.0.1"
echo "  - Envoy is listening on port 443"
echo "  - CA certificate is trusted in system keychain"
echo ""
echo "Test with:"
echo "  curl -v https://api.stripe.com"
echo ""
echo "To stop and clean up:"
echo "  ./cleanup.sh"
