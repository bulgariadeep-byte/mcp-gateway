#!/usr/bin/env bash
set -e

REPO_DIR="/workspaces/mcp-gateway"
[ -f "$HOME/.env" ] && source "$HOME/.env"

# 1. تشغيل tailscaled إذا كان متوقفاً
if ! pgrep -x "tailscaled" > /dev/null; then
  sudo nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --outbound-http-proxy-listen=localhost:1055 > /tmp/tailscaled.log 2>&1 &
  sleep 3
fi

# 2. ربط Tailscale تلقائياً إذا لم يكن متصلاً وتوفر TS_AUTHKEY
if ! tailscale status >/dev/null 2>&1; then
  if [ -n "${TS_AUTHKEY:-}" ]; then
    sudo tailscale up --authkey="$TS_AUTHKEY" --ssh >/dev/null 2>&1 || true
  else
    sudo tailscale up >/dev/null 2>&1 || true
  fi
fi

# 3. تفعيل Tailscale Funnel على المنفذ 8000
tailscale funnel --bg 8000 2>/dev/null || sudo tailscale funnel --bg 8000 2>/dev/null || true

# 4. تشغيل سيرفر MCP في الخلفية
if ! pgrep -f "termux_mcp.py" > /dev/null; then
  nohup python3 "$REPO_DIR/termux_mcp.py" > /tmp/mcp.log 2>&1 &
  sleep 2
fi

# 5. تشغيل المراقب الذاتي watchdog.sh
if [ -f "$REPO_DIR/watchdog.sh" ] && ! pgrep -f "watchdog.sh" > /dev/null; then
  nohup "$REPO_DIR/watchdog.sh" > /tmp/watchdog.log 2>&1 &
fi

echo "Gateway startup check completed."
