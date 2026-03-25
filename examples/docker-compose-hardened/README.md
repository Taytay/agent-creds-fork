# Docker Compose Hardened Sidecar

Run agent-creds (envoy + vault) as a Docker Compose sidecar alongside your application container, with container hardening techniques borrowed from [GitHub's Agentic Workflow Firewall](https://github.com/github/gh-aw-firewall).

## Architecture

```
Docker network: proxy
  vault     (gRPC :9001 - credential store)
  envoy     (HTTPS :443, DNS :53 - TLS-terminating proxy)
  net       (holds shared network namespace)
  net-init  (NET_ADMIN - sets up iptables, then exits)
  app       (your container - fully hardened, no NET_ADMIN)
```

All traffic from the `app` container is DNAT'd to envoy at the kernel level. The app cannot bypass the proxy, access dangerous ports, or exfiltrate data via DNS.

## Security layers

| Layer | Mechanism | What it prevents |
|---|---|---|
| iptables DNAT | `redirect-to-proxy.sh` | Direct outbound connections bypassing the proxy |
| Dangerous port blocking | `lockdown.sh` | Access to SSH, databases, SMTP, etc. |
| DNS restriction | `lockdown.sh` | DNS exfiltration to attacker-controlled servers |
| Capability drop | `cap_drop: [ALL]` | Modifying firewall rules, mounting filesystems |
| One-shot token | `LD_PRELOAD` library | Reading API keys from `/proc/self/environ` |
| Credential file hiding | `/dev/null` mounts | Reading `~/.ssh/id_rsa`, `~/.aws/credentials`, etc. |
| No new privileges | `security_opt` | Privilege escalation via setuid binaries |

## Quick start

```bash
# 1. Build adev if not already built
(cd ../.. && make binaries)

# 2. Run setup (generates certs, envoy config, domains config)
./setup.sh

# 3. Fill in your API keys
$EDITOR .env

# 4. Start everything
docker compose up -d

# 5. Exec into the hardened container
docker compose exec app bash
```

## Verification

From inside the app container:

```bash
# Traffic routes through envoy (should succeed for allowed domains)
curl https://api.stripe.com/v1/customers -H "Authorization: Bearer <macaroon-token>"

# Credential files are hidden
cat ~/.ssh/id_rsa          # empty (mounted from /dev/null)
cat ~/.aws/credentials     # empty

# API keys are scrubbed from /proc after first read
cat /proc/self/environ | tr '\0' '\n' | grep STRIPE  # nothing

# Cannot modify firewall rules
iptables -L               # "Operation not permitted"

# Cannot reach dangerous ports
curl http://evil.com:22    # connection dropped
```

## Customization

- **Add upstream APIs**: Edit `agent-creds.toml` and re-run `./setup.sh`
- **Protect additional tokens**: Set `AGENT_CREDS_PROTECTED_TOKENS` in docker-compose.yml
- **Hide additional files**: Add more `/dev/null` mounts in docker-compose.yml
- **Use your own Dockerfile**: Replace `Dockerfile.app` (keep the one-shot-token build and CA trust steps)
