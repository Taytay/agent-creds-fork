#!/bin/bash
# Install the one-shot-token LD_PRELOAD library and configure credential protection
set -e

FEATURE_DIR="$(cd "$(dirname "$0")" && pwd)"
PROTECTED_TOKENS="${PROTECTEDTOKENS:-GITHUB_TOKEN,OPENAI_API_KEY,ANTHROPIC_API_KEY}"
HIDDEN_FILES="${HIDDENCREDENTIALFILES:-.ssh/id_rsa,.ssh/id_ed25519,.aws/credentials,.docker/config.json}"

echo "[agent-creds-hardening] Installing one-shot-token library..."

# Install build dependencies
apt-get update -y
apt-get install -y --no-install-recommends gcc libc-dev

# Compile one-shot-token.so from source
gcc -shared -fPIC -fvisibility=hidden -O2 -s \
    -o /usr/local/lib/one-shot-token.so \
    "${FEATURE_DIR}/src/one-shot-token.c" \
    -ldl -lpthread

echo "[agent-creds-hardening] one-shot-token.so installed to /usr/local/lib/"

# Configure which tokens to protect
cat > /etc/profile.d/agent-creds-hardening.sh << EOF
# Set by agent-creds-hardening devcontainer feature
export AGENT_CREDS_PROTECTED_TOKENS="${PROTECTED_TOKENS}"
EOF

# Create a login check for credential files that should be hidden
cat > /etc/profile.d/agent-creds-credential-check.sh << 'SCRIPT'
# Warn if credential files are accessible (they should be mounted as /dev/null)
_check_files="HIDDEN_FILES_PLACEHOLDER"
IFS=',' read -ra _files <<< "$_check_files"
for _f in "${_files[@]}"; do
    _target="$HOME/$_f"
    if [ -f "$_target" ] && [ -s "$_target" ]; then
        echo "WARNING: $_target is accessible. Mount it as /dev/null in docker-compose.yml for security."
    fi
done
unset _check_files _files _f _target
SCRIPT

# Replace placeholder with actual file list
sed -i "s|HIDDEN_FILES_PLACEHOLDER|${HIDDEN_FILES}|g" /etc/profile.d/agent-creds-credential-check.sh

# Clean up build dependencies
apt-get purge -y gcc libc-dev
apt-get autoremove -y
rm -rf /var/lib/apt/lists/*

echo "[agent-creds-hardening] Installation complete"
