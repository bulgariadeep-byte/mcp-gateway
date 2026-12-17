#!/usr/bin/env bash
PHONE_IP="100.71.171.94"
PHONE_PORT="8022"
STATE_FILE="/tmp/phone_link_state"
SMART_NOTIFY="/workspaces/mcp-gateway/smart_notify.sh"
LOG_FILE="/tmp/watchdog.log"

log_wd() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
  tail -n 200 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null || true
}

notify_smart() {
  local level="$1"
  local title="$2"
  local msg="$3"
  local tag="$4"
  local speak="${5:-auto}"
  if [ -x "$SMART_NOTIFY" ]; then
    "$SMART_NOTIFY" "$level" "$title" "$msg" "$tag" "$speak"
  fi
}

log_wd "Watchdog v5 started."

while true; do
  if ! pgrep -x "tailscaled" > /dev/null; then
    sudo nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --outbound-http-proxy-listen=localhost:1055 > /tmp/tailscaled.log 2>&1 &
    sleep 3
    log_wd "Restarted tailscaled."
  fi

  if ! pgrep -f "termux_mcp.py" > /dev/null; then
    nohup python3 /workspaces/mcp-gateway/termux_mcp.py > /tmp/mcp.log 2>&1 &
    sleep 3
    log_wd "Restarted termux_mcp.py."
    notify_smart "warning" "TermuxDroid Gateway" "تم إعادة تشغيل سيرفر MCP تلقائياً" "mcp_restart" "never"
  fi

  if ! tailscale funnel status 2>/dev/null | grep -q "8000"; then
    tailscale funnel --bg 8000 2>/dev/null || sudo tailscale funnel --bg 8000 2>/dev/null || true
    log_wd "Re-enabled tailscale funnel on port 8000."
    notify_smart "warning" "TermuxDroid Gateway" "تم إعادة تفعيل Tailscale Funnel تلقائياً" "funnel_restart" "never"
  fi

  if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
      -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
      -p "$PHONE_PORT" "$PHONE_IP" "true" >/dev/null 2>&1; then
    if [ -f "$STATE_FILE" ] && [ "$(cat "$STATE_FILE")" = "DOWN" ]; then
      log_wd "Phone link recovered (UP)."
      notify_smart "info" "TermuxDroid Gateway" "عاد الاتصال بين السحابة وهاتفك بنجاح" "link_state" "never"
    fi
    echo "UP" > "$STATE_FILE"
  else
    if [ ! -f "$STATE_FILE" ] || [ "$(cat "$STATE_FILE")" != "DOWN" ]; then
      log_wd "Phone link lost (DOWN)."
      notify_smart "critical" "انقطاع الاتصال بالهاتف" "تعذر الوصول إلى Termux عبر Tailscale SSH" "link_state" "auto"
    fi
    echo "DOWN" > "$STATE_FILE"
  fi

  sleep 30
done
