#!/usr/bin/env bash
# حارس ذاتي شامل v8: إصلاح تلقائي + مزامنة GitHub + عقدة خروج الهاتف + إشعارات ذكية

PHONE_IP="100.71.171.94"
PHONE_PORT="8022"
STATE_FILE="/tmp/phone_link_state"
SMART_NOTIFY="/workspaces/mcp-gateway/smart_notify.sh"
EXIT_NODE_SCRIPT="/workspaces/mcp-gateway/phone_exit_node.sh"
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

log_wd "Watchdog v8 (with Phone Exit Node) started."

while true; do
  if ! pgrep -x "tailscaled" > /dev/null; then
    sudo nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --outbound-http-proxy-listen=localhost:1055 > /tmp/tailscaled.log 2>&1 &
    sleep 3
    log_wd "Auto-healed tailscaled."
  fi

  if ! pgrep -f "termux_mcp.py" > /dev/null; then
    nohup python3 /workspaces/mcp-gateway/termux_mcp.py > /tmp/mcp.log 2>&1 &
    sleep 3
    log_wd "Auto-healed termux_mcp.py."
    notify_smart "warning" "إصلاح تلقائي للبوابة" "أعدت تشغيل سيرفر MCP تلقائياً دون تدخل يدوي" "mcp_restart" "never"
  fi

  if ! tailscale funnel status 2>/dev/null | grep -q "8000"; then
    tailscale funnel --bg 8000 2>/dev/null || sudo tailscale funnel --bg 8000 2>/dev/null || true
    log_wd "Auto-healed tailscale funnel on port 8000."
    notify_smart "warning" "إصلاح تلقائي للنفق" "أعدت تفعيل Tailscale Funnel تلقائياً" "funnel_restart" "never"
  fi

  if [ -x "/workspaces/mcp-gateway/github_auto_sync.sh" ] && ! pgrep -f "github_auto_sync.sh" > /dev/null; then
    nohup /workspaces/mcp-gateway/github_auto_sync.sh > /tmp/github_auto_sync.log 2>&1 </dev/null >/dev/null &
    sleep 1
    log_wd "Auto-healed github_auto_sync.sh."
  fi

  if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
      -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
      -p "$PHONE_PORT" "$PHONE_IP" \
      "pgrep -x sshd >/dev/null || sshd >/dev/null 2>&1; pgrep -f termux_wake_github.sh >/dev/null || nohup ~/termux_wake_github.sh > ~/wake_github.log 2>&1 </dev/null >/dev/null &" >/dev/null 2>&1; then
    if [ -f "$STATE_FILE" ] && [ "$(cat "$STATE_FILE")" = "DOWN" ]; then
      log_wd "Phone link and services restored automatically."
      notify_smart "info" "استعادة الربط التلقائي" "عاد الاتصال بالهاتف وتم تأمين خدمات Termux تلقائياً" "link_state" "never"
    fi
    echo "UP" > "$STATE_FILE"

    if [ -x "$EXIT_NODE_SCRIPT" ]; then
      "$EXIT_NODE_SCRIPT" start >/dev/null 2>&1 || true
    fi
  else
    if [ ! -f "$STATE_FILE" ] || [ "$(cat "$STATE_FILE")" != "DOWN" ]; then
      log_wd "Phone link currently unreachable; queuing smart alert."
      notify_smart "critical" "انقطاع الربط بالهاتف" "تعذر الوصول إلى Redmi 14C مؤقتاً — جارٍ الاستمرار في المراقبة" "link_state" "auto"
    fi
    echo "DOWN" > "$STATE_FILE"
  fi

  sleep 25
done
