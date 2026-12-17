#!/usr/bin/env bash
set -u

APP_DIR="/workspaces/mcp-gateway"
MCP_SCRIPT="$APP_DIR/termux_mcp.py"
MCP_LOG="/tmp/mcp.log"
LOG_FILE="/tmp/gateway_watchdog.log"
LOCK_FILE="/tmp/termux_gateway_watchdog.lock"
PHONE_IP="100.71.171.94"
PHONE_PORT="8022"
MAX_LOG_BYTES=1048576

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  exit 0
fi

log() {
  echo "[$(date '+%F %T')] [cloud-watchdog] $*" >> "$LOG_FILE"
}

rotate_logs() {
  for lf in "$LOG_FILE" "$MCP_LOG" "/tmp/tailscaled.log"; do
    if [ -f "$lf" ] && [ "$(wc -c < "$lf" 2>/dev/null || echo 0)" -gt "$MAX_LOG_BYTES" ]; then
      tail -n 300 "$lf" > "${lf}.tmp" && mv "${lf}.tmp" "$lf"
    fi
  done
}

port_open() {
  python3 - << 'PY'
import socket, sys
s = socket.socket()
s.settimeout(2)
try:
    s.connect(("127.0.0.1", 8000))
    s.close()
    sys.exit(0)
except Exception:
    sys.exit(1)
PY
}

mcp_fail_count=0
phone_state="unknown"
tick=0

log "started (pid=$$)"

while true; do
  rotate_logs

  # 1. Tailscale daemon
  if ! pgrep -x tailscaled >/dev/null 2>&1; then
    log "tailscaled down -> restarting"
    nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 >> /tmp/tailscaled.log 2>&1 < /dev/null &
    sleep 3
  fi

  # 2. MCP Server (process + TCP port 8000 with 2-strike check)
  if pgrep -f "termux_mcp.py" >/dev/null 2>&1 && port_open; then
    mcp_fail_count=0
  else
    mcp_fail_count=$((mcp_fail_count + 1))
    log "mcp check failed ($mcp_fail_count/2)"
    if [ "$mcp_fail_count" -ge 2 ]; then
      log "restarting termux_mcp.py"
      pkill -f "termux_mcp.py" >/dev/null 2>&1 || true
      sleep 1
      setsid nohup python3 "$MCP_SCRIPT" >> "$MCP_LOG" 2>&1 < /dev/null &
      mcp_fail_count=0
      sleep 3
    fi
  fi

  # 3. Tailscale Funnel
  if ! tailscale funnel status 2>/dev/null | grep -q "8000"; then
    log "funnel missing -> re-enabling"
    tailscale funnel --bg 8000 >/dev/null 2>&1 || true
  fi

  # 4. Phone SSH reachability transition check (every ~60s)
  if [ $((tick % 3)) -eq 0 ]; then
    if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=6 -o "ProxyCommand=nc -X 5 -x 127.0.0.1:1055 %h %p" -p "$PHONE_PORT" "$PHONE_IP" "true" >/dev/null 2>&1; then
      if [ "$phone_state" != "up" ]; then
        log "phone SSH status: UP"
        phone_state="up"
      fi
    else
      if [ "$phone_state" != "down" ]; then
        log "phone SSH status: DOWN"
        phone_state="down"
      fi
    fi
  fi

  tick=$((tick + 1))
  sleep 20
done
