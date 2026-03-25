#!/bin/sh
# redirect-to-proxy.sh - DNAT outbound traffic to a configurable proxy
#
# Redirects specified ports to a proxy host/port via iptables DNAT.
# Proxy-agnostic: works with envoy, squid, mitmproxy, or any other proxy.
#
# Adapted from agent-creds sandbox-net/entrypoint.sh
#
# Environment variables:
#   PROXY_HOST       (required) Hostname or IP of the proxy
#   PROXY_PORT       (default: 443) Port on the proxy for HTTPS traffic
#   PROXY_DNS_PORT   (optional) If set, also redirect DNS (port 53) to proxy
#   REDIRECT_PORTS   (default: "443") Comma-separated TCP ports to redirect
#
# Requires: iptables, ip6tables (optional), NET_ADMIN capability
set -e

if [ -z "$PROXY_HOST" ]; then
    echo "ERROR: PROXY_HOST is required"
    exit 1
fi

PROXY_PORT="${PROXY_PORT:-443}"
REDIRECT_PORTS="${REDIRECT_PORTS:-443}"

# Resolve proxy IP addresses
PROXY_IP4=$(getent ahostsv4 "$PROXY_HOST" 2>/dev/null | awk '{print $1; exit}')
PROXY_IP6=$(getent ahostsv6 "$PROXY_HOST" 2>/dev/null | awk '{print $1; exit}')

if [ -z "$PROXY_IP4" ] && [ -z "$PROXY_IP6" ]; then
    echo "ERROR: Could not resolve proxy host '$PROXY_HOST'"
    exit 1
fi

echo "[redirect-to-proxy] Redirecting ports ($REDIRECT_PORTS) -> $PROXY_HOST:$PROXY_PORT (v4=$PROXY_IP4 v6=$PROXY_IP6)"

# --- IPv4 rules ---
if [ -n "$PROXY_IP4" ]; then
    # Redirect configured TCP ports to proxy
    IFS=',' ; for port in $REDIRECT_PORTS; do
        iptables -t nat -A OUTPUT -p tcp --dport "$port" -d "$PROXY_IP4" -j ACCEPT
        iptables -t nat -A OUTPUT -p tcp --dport "$port" -j DNAT --to-destination "$PROXY_IP4:$PROXY_PORT"
    done
    unset IFS

    # Optionally redirect DNS to proxy
    if [ -n "$PROXY_DNS_PORT" ]; then
        iptables -t nat -A OUTPUT -p udp --dport 53 -d "$PROXY_IP4" -j ACCEPT
        iptables -t nat -A OUTPUT -p udp --dport 53 -j DNAT --to-destination "$PROXY_IP4:$PROXY_DNS_PORT"
        iptables -t nat -A OUTPUT -p tcp --dport 53 -d "$PROXY_IP4" -j ACCEPT
        iptables -t nat -A OUTPUT -p tcp --dport 53 -j DNAT --to-destination "$PROXY_IP4:$PROXY_DNS_PORT"
    fi
fi

# Allow localhost and established connections, allow proxy, drop rest
iptables -A OUTPUT -o lo -j ACCEPT
iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
[ -n "$PROXY_IP4" ] && iptables -A OUTPUT -d "$PROXY_IP4" -j ACCEPT
iptables -A OUTPUT -j DROP

# --- IPv6 rules ---
if command -v ip6tables >/dev/null 2>&1; then
    if [ -n "$PROXY_IP6" ]; then
        IFS=',' ; for port in $REDIRECT_PORTS; do
            ip6tables -t nat -A OUTPUT -p tcp --dport "$port" -d "$PROXY_IP6" -j ACCEPT
            ip6tables -t nat -A OUTPUT -p tcp --dport "$port" -j DNAT --to-destination "[$PROXY_IP6]:$PROXY_PORT"
        done
        unset IFS

        if [ -n "$PROXY_DNS_PORT" ]; then
            ip6tables -t nat -A OUTPUT -p udp --dport 53 -d "$PROXY_IP6" -j ACCEPT
            ip6tables -t nat -A OUTPUT -p udp --dport 53 -j DNAT --to-destination "[$PROXY_IP6]:$PROXY_DNS_PORT"
            ip6tables -t nat -A OUTPUT -p tcp --dport 53 -d "$PROXY_IP6" -j ACCEPT
            ip6tables -t nat -A OUTPUT -p tcp --dport 53 -j DNAT --to-destination "[$PROXY_IP6]:$PROXY_DNS_PORT"
        fi
    fi

    ip6tables -A OUTPUT -o lo -j ACCEPT
    ip6tables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
    [ -n "$PROXY_IP6" ] && ip6tables -A OUTPUT -d "$PROXY_IP6" -j ACCEPT
    ip6tables -A OUTPUT -j DROP
else
    # Disable IPv6 if ip6tables unavailable (prevents unfiltered bypass)
    if [ -w /proc/sys/net/ipv6/conf/all/disable_ipv6 ]; then
        echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6
        echo "[redirect-to-proxy] IPv6 disabled (ip6tables not available)"
    fi
fi

echo "[redirect-to-proxy] Traffic redirection configured"
