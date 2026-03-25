# Mac Proxy

Run envoy + vault on your Mac via Docker and route local traffic through it. Your Mac apps hit `https://api.stripe.com` normally, and the proxy transparently injects credentials.

## How it works

1. Envoy + vault run in Docker with port 443 mapped to the host
2. The agent-creds CA certificate is added to your Mac's system keychain
3. `/etc/hosts` entries point upstream domains at `127.0.0.1`
4. When your app connects to `api.stripe.com:443`, it hits envoy on localhost
5. Envoy terminates TLS, vault injects the real API key, envoy forwards to the real upstream

## Quick start

```bash
# 1. Build adev if not already built
(cd ../.. && make binaries)

# 2. Create .env with your API keys
cat > .env << 'EOF'
MACAROON_SIGNING_KEY=your-base64-key
STRIPE_API_KEY=sk_test_...
GITHUB_TOKEN=ghp_...
EOF

# 3. Run setup (generates configs, starts Docker, installs CA, updates /etc/hosts)
./setup.sh

# 4. Test it
curl -v https://api.stripe.com/v1/customers
```

## Cleanup

```bash
./cleanup.sh
```

This removes the CA from your keychain, restores `/etc/hosts`, and stops Docker services.

## Notes

- Port 443 must be free on your Mac. Docker Desktop can bind to it without root.
- The CA cert is only trusted while installed. `cleanup.sh` removes it.
- If you add new upstream domains to `agent-creds.toml`, re-run `./setup.sh`.
- `/etc/hosts` entries are tagged with `# agent-creds-proxy` for safe removal.
