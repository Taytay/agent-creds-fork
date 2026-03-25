# Alternative Deployment Modes

This guide covers two deployment modes beyond the default `adev` sandbox workflow:

1. **Docker Compose sidecar** -- run envoy + vault alongside your own application containers
2. **Standalone Mac proxy** -- route traffic from your Mac through envoy for local development

Both modes give you the same credential-injection behavior: your code hits `https://api.stripe.com` normally, and envoy + vault transparently swap in real API keys.

---

## Prerequisites (both modes)

Before either mode works, you need the generated config files that `adev` normally creates. Generate them without launching a full sandbox:

```bash
# Build the adev binary
make binaries

# Create agent-creds.toml with your upstreams (copy from example)
cp agent-creds.example.toml agent-creds.toml
# Edit agent-creds.toml to list your upstream domains

# Generate configs (CA cert, envoy.json, domains.json)
# adev generates these on startup. Run it briefly or generate manually:
bin/adev generate   # if supported, otherwise start/stop adev once
```

This produces:
- `generated/certs/ca.crt` and `generated/certs/ca.key` -- the CA used to sign per-domain TLS certs
- `generated/envoy.json` -- envoy listener/cluster config with one filter chain per upstream
- `generated/domains.json` -- list of upstream hosts (used by `envoy-entrypoint.sh` to generate domain certs at startup)

---

## Mode 1: Docker Compose Sidecar

In this mode, envoy runs as a sidecar container alongside your application in a shared Docker Compose setup. Your app container trusts the agent-creds CA and routes HTTPS traffic through envoy.

### Architecture

```
┌─────────────────────────────────────────────────┐
│  Docker Compose network: "myapp"                │
│                                                 │
│  ┌──────────┐    ┌─────────┐    ┌─────────┐    │
│  │ your-app │───>│  envoy  │───>│  vault  │    │
│  │          │443 │  :10443 │grpc│  :9001  │    │
│  └──────────┘    └────┬────┘    └─────────┘    │
│                       │                         │
└───────────────────────┼─────────────────────────┘
                        │ HTTPS (real creds injected)
                        v
                  api.stripe.com
```

### docker-compose.yml

```yaml
services:
  # --- agent-creds services ---
  vault:
    build: ./path/to/agent-creds/vault
    environment:
      - MACAROON_SIGNING_KEY=${MACAROON_SIGNING_KEY}
      - MACAROON_ENCRYPTION_KEY=${MACAROON_ENCRYPTION_KEY}
      - STRIPE_API_KEY=${STRIPE_API_KEY}
      # Add env vars for each upstream's credentials
    volumes:
      - vault-data:/data
      - ./path/to/agent-creds/generated/vault.yaml:/app/vault.yaml:ro
    networks:
      - myapp

  envoy:
    image: envoyproxy/envoy:v1.28-latest
    entrypoint: /entrypoint.sh
    command: ["-c", "/etc/envoy/envoy.json"]
    volumes:
      - ./path/to/agent-creds/generated/certs/ca.crt:/certs/ca.crt:ro
      - ./path/to/agent-creds/generated/certs/ca.key:/certs/ca.key:ro
      - ./path/to/agent-creds/generated/envoy.json:/etc/envoy/envoy.json:ro
      - ./path/to/agent-creds/generated/domains.json:/etc/envoy/domains.json:ro
      - ./path/to/agent-creds/envoy-entrypoint.sh:/entrypoint.sh:ro
    depends_on:
      - vault
    networks:
      - myapp

  # --- your application ---
  your-app:
    build: .
    # Mount the CA cert and trust it (see below)
    volumes:
      - ./path/to/agent-creds/generated/certs/ca.crt:/usr/local/share/ca-certificates/agent-creds-ca.crt:ro
    environment:
      # Point language runtimes at the CA cert
      - NODE_EXTRA_CA_CERTS=/usr/local/share/ca-certificates/agent-creds-ca.crt
      - REQUESTS_CA_BUNDLE=/usr/local/share/ca-certificates/agent-creds-ca.crt
      - SSL_CERT_FILE=/usr/local/share/ca-certificates/agent-creds-ca.crt
      - CURL_CA_BUNDLE=/usr/local/share/ca-certificates/agent-creds-ca.crt
      # Tell your app where envoy is (see routing options below)
      - HTTPS_PROXY=https://envoy:443
    depends_on:
      - envoy
    networks:
      - myapp

volumes:
  vault-data:

networks:
  myapp:
```

### Routing traffic to envoy

Your app needs to send its HTTPS requests to envoy instead of the real upstream. There are two approaches:

#### Option A: DNS aliasing (simplest)

Add network aliases so upstream hostnames resolve to the envoy container:

```yaml
  envoy:
    # ... (same as above)
    networks:
      myapp:
        aliases:
          - api.stripe.com
          - api.github.com
          # Add an alias for each upstream in your agent-creds.toml
```

With this approach, when your app resolves `api.stripe.com` inside the Docker network, it gets the envoy container's IP. Envoy uses the TLS SNI header to route to the correct upstream. Your app code needs zero changes.

#### Option B: HTTPS_PROXY environment variable

If your HTTP client supports proxy environment variables:

```yaml
  your-app:
    environment:
      - HTTPS_PROXY=https://envoy:443
```

This works for clients that honor `HTTPS_PROXY` (curl, Python requests, Node.js with global-agent, etc.). Note that many HTTP clients do NOT automatically use proxy env vars, so **Option A is generally easier**.

#### Option C: iptables DNAT (full transparency)

For complete transparency (matching the `adev` sandbox behavior), add a sidecar network container that redirects all port-443 traffic to envoy via iptables:

```yaml
  sandbox-net:
    image: alpine
    cap_add:
      - NET_ADMIN
    command: >
      sh -c "
        ENVOY_IP=$$(getent hosts envoy | awk '{print $$1}') &&
        iptables -t nat -A OUTPUT -p tcp --dport 443 ! -d $$ENVOY_IP -j DNAT --to-destination $$ENVOY_IP:443 &&
        iptables -t nat -A POSTROUTING -j MASQUERADE &&
        sleep infinity
      "
    networks:
      - myapp
    depends_on:
      - envoy

  your-app:
    # Share the network namespace with sandbox-net
    network_mode: "service:sandbox-net"
    depends_on:
      - sandbox-net
```

This is the most transparent option -- your app's outbound port 443 traffic is silently redirected to envoy. No code changes or proxy config needed. The tradeoff is that your app container loses its own network identity (it shares sandbox-net's).

### CA trust in your app container

Your app must trust the agent-creds CA or TLS verification will fail. The method depends on your base image:

**Debian/Ubuntu:**
```dockerfile
COPY generated/certs/ca.crt /usr/local/share/ca-certificates/agent-creds-ca.crt
RUN update-ca-certificates
```

**Alpine:**
```dockerfile
COPY generated/certs/ca.crt /usr/local/share/ca-certificates/agent-creds-ca.crt
RUN cat /usr/local/share/ca-certificates/agent-creds-ca.crt >> /etc/ssl/certs/ca-certificates.crt
```

**Runtime-only (no Dockerfile change):** Mount the cert and set env vars:
```yaml
volumes:
  - ./generated/certs/ca.crt:/usr/local/share/ca-certificates/agent-creds-ca.crt:ro
environment:
  - NODE_EXTRA_CA_CERTS=/usr/local/share/ca-certificates/agent-creds-ca.crt
  - REQUESTS_CA_BUNDLE=/usr/local/share/ca-certificates/agent-creds-ca.crt
  - SSL_CERT_FILE=/usr/local/share/ca-certificates/agent-creds-ca.crt
```

### Minting tokens

Your app still needs a macaroon token to authenticate with the vault. Use the `mint` CLI:

```bash
# Build mint
cd vault && go build -o ../bin/mint ./cmd/mint/

# Mint a token (from host, while vault is running)
bin/mint --hosts api.stripe.com --valid-for 24h
```

Pass the resulting token to your app as an environment variable. Your app sends it as `Authorization: Bearer acm_...` on every request.

---

## Mode 2: Standalone Mac Proxy

In this mode, envoy runs on your Mac (via Docker) and you configure your Mac to route specific HTTPS traffic through it. This is useful for local development where you want credential injection without running inside a sandbox.

### Architecture

```
┌─────────────────────────────────────────────────┐
│  Your Mac                                       │
│                                                 │
│  ┌──────────┐    ┌──────────────────────┐       │
│  │ your app │──> │ Docker               │       │
│  │ (native) │    │  ┌───────┐ ┌───────┐ │       │
│  └──────────┘    │  │ envoy │ │ vault │ │       │
│       |          │  │:10443 │ │ :9001 │ │       │
│    (proxy or     │  └───┬───┘ └───────┘ │       │
│     /etc/hosts)  │      │               │       │
│                  └──────┼───────────────┘       │
└─────────────────────────┼───────────────────────┘
                          │ HTTPS (real creds)
                          v
                    api.stripe.com
```

### Step 1: Start vault + envoy via Docker Compose

Create a `docker-compose.mac-proxy.yml` (or extend the existing one):

```yaml
services:
  vault:
    build: ./vault
    environment:
      - MACAROON_SIGNING_KEY=${MACAROON_SIGNING_KEY}
      - MACAROON_ENCRYPTION_KEY=${MACAROON_ENCRYPTION_KEY}
      - STRIPE_API_KEY=${STRIPE_API_KEY}
    volumes:
      - vault-data:/data
      - ./generated/vault.yaml:/app/vault.yaml:ro
    networks:
      - proxy

  envoy:
    image: envoyproxy/envoy:v1.28-latest
    entrypoint: /entrypoint.sh
    command: ["-c", "/etc/envoy/envoy.json"]
    ports:
      - "10443:443"   # Expose envoy's port 443 as 10443 on the host
    volumes:
      - ./generated/certs/ca.crt:/certs/ca.crt:ro
      - ./generated/certs/ca.key:/certs/ca.key:ro
      - ./generated/envoy.json:/etc/envoy/envoy.json:ro
      - ./generated/domains.json:/etc/envoy/domains.json:ro
      - ./envoy-entrypoint.sh:/entrypoint.sh:ro
    depends_on:
      - vault
    networks:
      - proxy

volumes:
  vault-data:

networks:
  proxy:
```

```bash
docker compose -f docker-compose.mac-proxy.yml up -d
```

Envoy is now listening on `localhost:10443`.

### Step 2: Trust the CA on your Mac

```bash
# Add the CA to your Mac's system trust store
sudo security add-trusted-cert -d -r trustRoot \
  -k /Library/Keychains/System.keychain \
  generated/certs/ca.crt
```

After this, all apps that use the system trust store (Safari, curl, Python, etc.) will trust certs signed by the agent-creds CA.

To remove it later:
```bash
sudo security remove-trusted-cert -d generated/certs/ca.crt
```

> **Note:** Some runtimes maintain their own trust stores. For those, also set environment variables:
> ```bash
> export NODE_EXTRA_CA_CERTS=$(pwd)/generated/certs/ca.crt
> export REQUESTS_CA_BUNDLE=$(pwd)/generated/certs/ca.crt
> export SSL_CERT_FILE=$(pwd)/generated/certs/ca.crt
> ```

### Step 3: Route traffic to envoy

You need API hostnames to resolve to `127.0.0.1` so traffic hits envoy on `localhost:10443`. There are two approaches:

#### Option A: /etc/hosts + port mapping (simplest, limited)

Since envoy listens on port 10443 (not 443), and `/etc/hosts` can't do port remapping, you'd need envoy to listen on port 443 directly. This requires running Docker with the privileged port:

```yaml
  envoy:
    ports:
      - "443:443"   # Requires no other process on port 443
```

Then add entries to `/etc/hosts`:
```
127.0.0.1  api.stripe.com
127.0.0.1  api.github.com
# Add each upstream host
```

Your traffic to `https://api.stripe.com` now hits envoy on localhost:443. Envoy terminates TLS, calls vault for credential injection, and forwards to the real upstream.

**Drawbacks:** Monopolizes port 443, affects all apps on your Mac, must manually update `/etc/hosts`.

#### Option B: Local DNS + pfctl port forwarding (transparent)

Use a local DNS resolver to point upstream domains at 127.0.0.1, and use macOS `pfctl` to redirect port 443 to 10443:

```bash
# 1. Create a local DNS resolver for each upstream domain
sudo mkdir -p /etc/resolver
echo "nameserver 127.0.0.1" | sudo tee /etc/resolver/api.stripe.com
echo "nameserver 127.0.0.1" | sudo tee /etc/resolver/api.github.com

# 2. Run a lightweight DNS server that returns 127.0.0.1
#    (you can use dnsmasq, or the dns-responder binary from this repo)
bin/dns-responder -ip 127.0.0.1 -domains generated/domains.json &

# 3. Redirect port 443 -> 10443 with pfctl
echo "rdr pass on lo0 proto tcp from any to 127.0.0.1 port 443 -> 127.0.0.1 port 10443" | \
  sudo pfctl -ef -
```

To undo:
```bash
sudo pfctl -F all -f /etc/pf.conf
sudo rm /etc/resolver/api.stripe.com /etc/resolver/api.github.com
```

#### Option C: HTTPS_PROXY (app-level, no system changes)

If your app honors proxy environment variables, just point it at envoy:

```bash
export HTTPS_PROXY=https://localhost:10443

# Now requests go through envoy
curl https://api.stripe.com/v1/customers
```

This doesn't require `/etc/hosts` changes or port 443 access. The limitation is that your HTTP client must support CONNECT-style HTTPS proxying, and envoy must be configured as a forward proxy (which the default config is NOT -- it uses SNI-based routing). For this to work, you'd need to modify the envoy config to add an HTTP CONNECT listener, which is more complex.

**For most Mac use cases, Option A (port 443 + /etc/hosts) is the most straightforward.**

### Step 4: Mint a token and use it

```bash
# Mint a token
bin/mint --hosts api.stripe.com --valid-for 24h
# Output: acm_v1_...

# Use it in requests
curl -H "Authorization: Bearer acm_v1_..." https://api.stripe.com/v1/customers
```

Envoy intercepts the request, vault validates the macaroon token, swaps in the real Stripe API key, and forwards the request to the real `api.stripe.com`.

---

## Vault Configuration

Both modes require vault to know about your API credentials. The vault reads credentials from either environment variables or `generated/vault.yaml`.

Environment variable naming convention (see `docker-compose.yml`):
- `STRIPE_API_KEY` for api.stripe.com
- `CF_API_TOKEN` for Cloudflare
- etc.

For vault.yaml-based configuration, see the vault documentation.

---

## Troubleshooting

**Certificate errors (TLS verification failed):**
- Ensure the CA cert is trusted (system keychain on Mac, `update-ca-certificates` in Docker)
- Check language-specific env vars (`NODE_EXTRA_CA_CERTS`, `SSL_CERT_FILE`, etc.)

**Connection refused on envoy:**
- Check `docker compose logs envoy` -- cert generation may have failed
- Ensure `generated/envoy.json` and `generated/domains.json` exist and are non-empty

**403 Forbidden from vault:**
- Check `docker compose logs vault`
- Token may be expired, or missing required host/method caveats
- Ensure vault has the correct API key environment variables set

**DNS not resolving to envoy (Mac standalone):**
- Verify `/etc/resolver/` files exist and point to your DNS server
- Test with `dscacheutil -q host -a name api.stripe.com`
- Flush DNS cache: `sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder`
