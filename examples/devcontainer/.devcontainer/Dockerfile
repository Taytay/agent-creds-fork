# Dev container with agent-creds CA trust
#
# Build context is the repo root (set in docker-compose.yml)

FROM mcr.microsoft.com/devcontainers/base:ubuntu-24.04

# Trust the agent-creds CA certificate
COPY examples/devcontainer/generated/certs/ca.crt \
     /usr/local/share/ca-certificates/agent-creds-ca.crt
RUN update-ca-certificates
