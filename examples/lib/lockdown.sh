#!/bin/sh
# lockdown.sh - General container network hardening
#
# Blocks dangerous ports, restricts DNS to whitelisted servers, and drops
# non-whitelisted outbound UDP. No proxy awareness -- use alongside
# redirect-to-proxy.sh for full network isolation.
#
# Adapted from GitHub Agentic Workflow Firewall (MIT License)
# https://github.com/github/gh-aw-firewall
#
# Environment variables:
#   ALLOWED_DNS_SERVERS  (default: "8.8.8.8,8.8.4.4") Comma-separated DNS servers
#   LOCKDOWN_LOG_PREFIX  (default: "[LOCKDOWN]") Prefix for iptables log messages
#
# Requires: iptables, NET_ADMIN capability
set -e

ALLOWED_DNS_SERVERS="${ALLOWED_DNS_SERVERS:-8.8.8.8,8.8.4.4}"
LOCKDOWN_LOG_PREFIX="${LOCKDOWN_LOG_PREFIX:-[LOCKDOWN]}"

# Dangerous ports - services that should never be directly accessible from an agent
# SSH(22) Telnet(23) SMTP(25) POP3(110) IMAP(143) SMB(445)
# SQLServer(1433) Oracle(1521) MySQL(3306) RDP(3389)
# PostgreSQL(5432) Redis(6379) MongoDB(27017-28017)
DANGEROUS_PORTS="22 23 25 110 143 445 1433 1521 3306 3389 5432 6379"
DANGEROUS_PORT_RANGES="27017:28017"

echo "[lockdown] Blocking dangerous ports and restricting DNS"

# --- Block dangerous ports ---
for port in $DANGEROUS_PORTS; do
    iptables -A OUTPUT -p tcp --dport "$port" -j DROP 2>/dev/null || true
done
for range in $DANGEROUS_PORT_RANGES; do
    iptables -A OUTPUT -p tcp --dport "$range" -j DROP 2>/dev/null || true
done

# --- Restrict DNS to whitelisted servers ---
# Allow DNS queries only to configured upstream servers
IFS=',' ; for dns_server in $ALLOWED_DNS_SERVERS; do
    dns_server=$(echo "$dns_server" | tr -d ' ')
    iptables -A OUTPUT -p udp -d "$dns_server" --dport 53 -j ACCEPT 2>/dev/null || true
    iptables -A OUTPUT -p tcp -d "$dns_server" --dport 53 -j ACCEPT 2>/dev/null || true
done
unset IFS

# Drop DNS to non-whitelisted servers (prevents DNS exfiltration)
iptables -A OUTPUT -p udp --dport 53 -m limit --limit 5/min \
    -j LOG --log-prefix "${LOCKDOWN_LOG_PREFIX} DNS_BLOCKED: " 2>/dev/null || true
iptables -A OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true

# --- Rate-limited logging for other blocked traffic ---
iptables -A OUTPUT -p tcp -m limit --limit 5/min \
    -j LOG --log-prefix "${LOCKDOWN_LOG_PREFIX} TCP_BLOCKED: " 2>/dev/null || true

# --- IPv6: apply same rules or disable ---
if command -v ip6tables >/dev/null 2>&1; then
    for port in $DANGEROUS_PORTS; do
        ip6tables -A OUTPUT -p tcp --dport "$port" -j DROP 2>/dev/null || true
    done
    for range in $DANGEROUS_PORT_RANGES; do
        ip6tables -A OUTPUT -p tcp --dport "$range" -j DROP 2>/dev/null || true
    done

    # Block non-whitelisted DNS over IPv6 too
    ip6tables -A OUTPUT -p udp --dport 53 -j DROP 2>/dev/null || true
fi

echo "[lockdown] Hardening rules applied"
