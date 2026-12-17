#!/usr/bin/env bash
set -e

REPO_DIR="/workspaces/mcp-gateway"

# 1. تشغيل tailscaled إذا كان متوقفاً
if ! pgrep -x "tailscaled" > /dev/null; then
  sudo nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --outbound-http-proxy-listen=localhost:1055 > /tmp/tailscaled.log 2>&1 &
  sleep 3
fi

# 2. التأكد من حالة Tailscale وتفعيل Funnel على المنفذ 8000
tailscale status >/dev/null 2>&1 || sudo tailscale up >/dev/null 2>&1 || true
tailscale funnel --bg 8000 2>/dev/null || sudo tailscale funnel --bg 8000 2>/dev/null || true

# 3. تشغيل سيرفر MCP في الخلفية
if ! pgrep -f "termux_mcp.py" > /dev/null; then
  nohup python3 "$REPO_DIR/termux_mcp.py" > /tmp/mcp.log 2>&1 &
  sleep 2
fi

# 4. تشغيل المراقب الذاتي watchdog.sh
if [ -f "$REPO_DIR/watchdog.sh" ] && ! pgrep -f "watchdog.sh" > /dev/null; then
  nohup "$REPO_DIR/watchdog.sh" > /tmp/watchdog.log 2>&1 &
fi

echo "Gateway startup check completed."
