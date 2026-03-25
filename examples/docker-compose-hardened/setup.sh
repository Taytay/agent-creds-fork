#!/bin/bash
# Generate configs and prepare the hardened Docker Compose example
set -e
cd "$(dirname "$0")"

REPO_ROOT="../.."

# Check for agent-creds.toml
if [ ! -f agent-creds.toml ]; then
    echo "ERROR: agent-creds.toml not found in $(pwd)"
    echo "Copy agent-creds.toml from the example and customize it."
    exit 1
fi

# Generate configs (CA cert, envoy.json, domains.json)
echo "Generating configs..."
(cd "$REPO_ROOT" && bin/adev generate)

# Copy generated files locally so docker-compose volumes resolve correctly
mkdir -p generated/certs
cp "$REPO_ROOT/generated/certs/ca.crt" generated/certs/
cp "$REPO_ROOT/generated/certs/ca.key" generated/certs/
cp "$REPO_ROOT/generated/envoy.json" generated/
cp "$REPO_ROOT/generated/domains.json" generated/

# Copy vault.yaml if it exists
if [ -f "$REPO_ROOT/generated/vault.yaml" ]; then
    cp "$REPO_ROOT/generated/vault.yaml" generated/
else
    # Create a minimal vault.yaml
    echo "# Auto-generated minimal vault config" > generated/vault.yaml
fi

# Check for .env
if [ ! -f .env ]; then
    echo ""
    echo "No .env file found. Creating from .env.example..."
    cp .env.example .env
    echo "Edit .env with your API keys before running docker compose up."
    exit 0
fi

echo ""
echo "Setup complete. Run:"
echo "  docker compose up -d"
echo "  docker compose exec app bash"
