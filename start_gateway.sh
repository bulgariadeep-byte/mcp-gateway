#!/usr/bin/env bash
set -e

REPO_DIR="/workspaces/mcp-gateway"
[ -f "$HOME/.env" ] && source "$HOME/.env"

if ! pgrep -x "tailscaled" > /dev/null; then
  sudo nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --outbound-http-proxy-listen=localhost:1055 > /tmp/tailscaled.log 2>&1 &
  sleep 3
fi

if ! tailscale status >/dev/null 2>&1; then
  if [ -n "${TS_AUTHKEY:-}" ]; then
    sudo tailscale up --authkey="$TS_AUTHKEY" --ssh >/dev/null 2>&1 || true
  else
    sudo tailscale up >/dev/null 2>&1 || true
  fi
fi

tailscale funnel --bg 8000 2>/dev/null || sudo tailscale funnel --bg 8000 2>/dev/null || true

if ! pgrep -f "termux_mcp.py" > /dev/null; then
  nohup python3 "$REPO_DIR/termux_mcp.py" > /tmp/mcp.log 2>&1 &
  sleep 2
fi

if [ -f "$REPO_DIR/watchdog.sh" ] && ! pgrep -f "watchdog.sh" > /dev/null; then
  nohup "$REPO_DIR/watchdog.sh" > /tmp/watchdog.log 2>&1 </dev/null >/dev/null &
fi

if [ -f "$REPO_DIR/github_auto_sync.sh" ] && ! pgrep -f "github_auto_sync.sh" > /dev/null; then
  nohup "$REPO_DIR/github_auto_sync.sh" > /tmp/github_auto_sync.log 2>&1 </dev/null >/dev/null &
fi

if [ -x "$REPO_DIR/phone_exit_node.sh" ]; then
  "$REPO_DIR/phone_exit_node.sh" start >/dev/null 2>&1 || true
fi

echo "Gateway startup check completed."
