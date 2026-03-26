# Devcontainer with Hardened agent-creds Proxy

A VS Code / GitHub Codespaces devcontainer that runs agent-creds (envoy + vault) as a sidecar, with a devcontainer feature that installs the one-shot-token library for credential protection.

## Architecture

Same multi-container architecture as the [docker-compose-hardened](../docker-compose-hardened/) example, but configured as a devcontainer:

- **vault** + **envoy** -- credential injection proxy
- **net** + **net-init** -- network namespace with iptables lockdown
- **app** -- your dev container (hardened, shares net's network)
- **agent-creds-hardening feature** -- compiles and installs one-shot-token.so

## What the feature does

The `agent-creds-hardening` devcontainer feature:
- Compiles the one-shot-token `LD_PRELOAD` library from C source
- Sets `LD_PRELOAD` to load it automatically
- Configures which env vars to protect (via `protectedTokens` option)
- Warns on login if credential files are still accessible

## What docker-compose handles

These security measures can't be applied by a feature (they're runtime config):
- iptables DNAT to envoy (via `net-init` container with `NET_ADMIN`)
- `/dev/null` mounts over credential files
- `cap_drop: [ALL]` on the app container
- `no-new-privileges` security option

## Quick start

```bash
# 1. Build adev
(cd ../.. && make binaries)

# 2. Generate configs
(cd ../.. && bin/adev generate)

# 3. Copy generated files
mkdir -p generated/certs
cp ../../generated/certs/ca.crt generated/certs/
cp ../../generated/certs/ca.key generated/certs/
cp ../../generated/envoy.json generated/
cp ../../generated/domains.json generated/

# 4. Create .env with API keys
cat > .env << 'EOF'
MACAROON_SIGNING_KEY=...
STRIPE_API_KEY=...
EOF

# 5. Open in VS Code and "Reopen in Container"
code .
```

## Customization

### Feature options

In `.devcontainer/devcontainer.json`:

```jsonc
"features": {
  "../../features/agent-creds-hardening": {
    // Comma-separated env var names to protect
    "protectedTokens": "GITHUB_TOKEN,STRIPE_API_KEY,OPENAI_API_KEY",
    // Comma-separated paths (relative to $HOME) to warn about
    "hiddenCredentialFiles": ".ssh/id_rsa,.aws/credentials,.docker/config.json"
  }
}
```

### Adding upstream APIs

Edit `agent-creds.toml`, regenerate configs, and rebuild the container.
