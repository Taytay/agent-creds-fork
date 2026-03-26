# Minimal hardened app container with one-shot-token and CA trust
#
# Build context must be the repo root (../..) so we can access
# examples/lib/ and generated/certs/

FROM ubuntu:24.04

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        gcc libc-dev ca-certificates curl && \
    rm -rf /var/lib/apt/lists/*

# Build one-shot-token LD_PRELOAD library
COPY examples/lib/one-shot-token/one-shot-token.c /tmp/one-shot-token.c
RUN gcc -shared -fPIC -fvisibility=hidden -O2 -s \
        -o /usr/local/lib/one-shot-token.so \
        /tmp/one-shot-token.c -ldl -lpthread && \
    rm /tmp/one-shot-token.c && \
    apt-get purge -y gcc libc-dev && apt-get autoremove -y

# Trust the agent-creds CA certificate
COPY examples/docker-compose-hardened/generated/certs/ca.crt \
     /usr/local/share/ca-certificates/agent-creds-ca.crt
RUN update-ca-certificates

# Run as non-root user
RUN useradd -m user
USER user
WORKDIR /home/user
CMD ["bash"]
