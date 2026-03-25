# Examples

These examples show how to use agent-creds in different deployment contexts, with optional container hardening techniques adapted from [GitHub's Agentic Workflow Firewall](https://github.com/github/gh-aw-firewall) (MIT License).

## Prerequisites

All examples require generated configs (CA cert, envoy.json, domains.json). Build `adev` and generate them:

```bash
make binaries
bin/adev generate
```

## Examples

### [Docker Compose Hardened Sidecar](docker-compose-hardened/)

Run envoy + vault as Docker Compose sidecars alongside your application container, with full network lockdown:

- iptables DNAT redirects all HTTPS traffic to envoy (kernel-level, can't be bypassed)
- Dangerous ports blocked (SSH, databases, SMTP, etc.)
- DNS restricted to whitelisted servers
- One-shot token library scrubs API keys from `/proc/self/environ`
- Credential files hidden via `/dev/null` mounts
- All capabilities dropped from the app container

### [Devcontainer](devcontainer/)

A VS Code / GitHub Codespaces devcontainer setup with the same hardening as above, plus a devcontainer feature that installs the one-shot-token library. The feature accepts options for which tokens to protect and which credential files to check.

### [Mac Proxy](mac-proxy/)

Run envoy + vault in Docker and route your Mac's traffic through it. Includes scripts to install the CA cert in your system keychain and update `/etc/hosts`. No container hardening -- this is for local development on the host.

## Shared Library (`lib/`)

Reusable security primitives used by the examples:

| File | Description |
|---|---|
| `redirect-to-proxy.sh` | DNAT traffic to a configurable proxy (proxy-agnostic) |
| `lockdown.sh` | Block dangerous ports, restrict DNS, log blocked traffic |
| `one-shot-token/` | LD_PRELOAD library that scrubs tokens from `/proc/self/environ` |
| `seccomp-profile.json` | Syscall whitelist (blocks ptrace, kexec, module loading, etc.) |

These scripts are proxy-agnostic -- they work with envoy, squid, mitmproxy, or any other proxy. Configure via environment variables (`PROXY_HOST`, `PROXY_PORT`, etc.).
