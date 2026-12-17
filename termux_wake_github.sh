#!/usr/bin/env bash
# حارس ذاتي كامل داخل Termux v6: منع نوم الجلسة، إصلاح sshd، إيقاظ Codespace، ومراقبة البطارية

REPO="bulgariadeep-byte/mcp-gateway"
CODESPACE_NAME="codespaces-bca150"
FUNNEL_URL="https://codespaces-bca150.tail9d9054.ts.net"
INTERVAL=240
STATE_FILE="$HOME/.codespace_wake_state"
LOG_FILE="$HOME/wake_github.log"
SMART_NOTIFY="$HOME/smart_notify.sh"
LOW_BAT_WARNED_FILE="$HOME/.low_battery_warned"

[ -f "$HOME/.env" ] && source "$HOME/.env"
[ -f "$HOME/.github_token" ] && GH_TOKEN=$(cat "$HOME/.github_token")

log_msg() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
  tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null || true
}

notify_local() {
  local level="$1"
  local title="$2"
  local msg="$3"
  local tag="$4"
  local speak="${5:-auto}"
  if [ -x "$SMART_NOTIFY" ]; then
    "$SMART_NOTIFY" "$level" "$title" "$msg" "$tag" "$speak"
  else
    termux-notification -t "$title" -c "$msg" --priority high --vibrate 250,150,250 >/dev/null 2>&1 || true
  fi
}

self_heal_phone() {
  termux-wake-lock 2>/dev/null || true
  if ! pgrep -x "sshd" > /dev/null; then
    sshd >/dev/null 2>&1 || true
    log_msg "Self-healed local sshd."
  fi
}

check_battery_health() {
  if command -v termux-battery-status >/dev/null 2>&1; then
    local pct
    pct=$(termux-battery-status 2>/dev/null | grep -o '"percentage"[[:space:]]*:[[:space:]]*[0-9]*' | grep -o '[0-9]*' || echo "")
    if [ -n "$pct" ] && [ "$pct" -le 15 ]; then
      if [ ! -f "$LOW_BAT_WARNED_FILE" ]; then
        touch "$LOW_BAT_WARNED_FILE"
        notify_local "critical" "انخفاض بطارية Redmi 14C" "نسبة البطارية وصلت إلى ${pct}% — يُنصح بتوصيل الشاحن" "low_battery" "auto"
      fi
    elif [ -n "$pct" ] && [ "$pct" -gt 20 ]; then
      rm -f "$LOW_BAT_WARNED_FILE" 2>/dev/null || true
    fi
  fi
}

wake_via_github_api() {
  if [ -n "${GH_TOKEN:-}" ]; then
    local resp
    resp=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
      -H "Authorization: Bearer $GH_TOKEN" \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      "https://api.github.com/user/codespaces/${CODESPACE_NAME}/start" || echo "000")
    log_msg "GitHub API start trigger for $CODESPACE_NAME -> HTTP $resp"
  else
    log_msg "No GH_TOKEN found; pinged funnel to keep Codespace warm."
  fi
}

check_and_keep_alive() {
  self_heal_phone
  check_battery_health

  local code
  code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 12 "$FUNNEL_URL" || echo "000")
  local prev_state="UNKNOWN"
  [ -f "$STATE_FILE" ] && prev_state=$(cat "$STATE_FILE")

  if [ "$code" = "502" ] || [ "$code" = "000" ] || [ "$code" -ge 500 ] 2>/dev/null; then
    log_msg "ALERT: Gateway unreachable or 5xx (HTTP $code). Triggering wake..."
    if [ "$prev_state" != "DOWN" ]; then
      notify_local "critical" "إيقاظ بوابة GitHub" "الرابط $CODESPACE_NAME أعطى رمز $code — جارٍ إيقاظه تلقائياً" "codespace_state" "auto"
    fi
    echo "DOWN" > "$STATE_FILE"
    wake_via_github_api
  else
    log_msg "OK: Gateway alive (HTTP $code)"
    if [ "$prev_state" = "DOWN" ]; then
      notify_local "info" "استعادة بوابة GitHub" "عاد $CODESPACE_NAME للعمل تلقائياً (HTTP $code)" "codespace_state" "never"
    fi
    echo "UP" > "$STATE_FILE"
  fi
}

self_heal_phone
log_msg "Started TermuxDroid Zero-Manual Keep-Alive v6 for $CODESPACE_NAME (interval=${INTERVAL}s)"

while true; do
  check_and_keep_alive
  sleep "$INTERVAL"
done
