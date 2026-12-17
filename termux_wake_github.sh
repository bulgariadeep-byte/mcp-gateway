#!/usr/bin/env bash
# سكربت مطور داخل Termux على الهاتف لإبقاء الـ Codespace مستيقظاً وتنبيهه وإرسال إشعارات ذكية عند التغيير

REPO="bulgariadeep-byte/mcp-gateway"
CODESPACE_NAME="codespaces-bca150"
FUNNEL_URL="https://codespaces-bca150.tail9d9054.ts.net"
INTERVAL=300 # كل 5 دقائق لتوازن جيد بين الاستقرار وتوفير البطارية
STATE_FILE="$HOME/.codespace_wake_state"
LOG_FILE="$HOME/wake_github.log"

[ -f "$HOME/.env" ] && source "$HOME/.env"
[ -f "$HOME/.github_token" ] && GH_TOKEN=$(cat "$HOME/.github_token")

log_msg() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
  tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null || true
}

notify_local() {
  local title="$1"
  local msg="$2"
  termux-notification -t "$title" -c "$msg" --priority high --vibrate 250,150,250 >/dev/null 2>&1 || true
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
    log_msg "No GH_TOKEN found; skipping GitHub API start call."
  fi
}

check_and_keep_alive() {
  local code
  code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 12 "$FUNNEL_URL" || echo "000")
  local prev_state="UNKNOWN"
  [ -f "$STATE_FILE" ] && prev_state=$(cat "$STATE_FILE")

  # ملاحظة: خادم MCP قد يرد برمز 400/404/405 على GET العادي وهو شغال، بينما 502 أو 000 يعني توقف الخادم أو النفق
  if [ "$code" = "502" ] || [ "$code" = "000" ] || [ "$code" -ge 500 ] 2>/dev/null; then
    log_msg "ALERT: Gateway unreachable or 5xx (HTTP $code). Attempting wake..."
    if [ "$prev_state" != "DOWN" ]; then
      notify_local "⚠️ انقطاع بوابة MCP" "الرابط $CODESPACE_NAME أعطى رمز $code — جارٍ محاولة الإيقاظ"
    fi
    echo "DOWN" > "$STATE_FILE"
    wake_via_github_api
  else
    log_msg "OK: Gateway reachable (HTTP $code)"
    if [ "$prev_state" = "DOWN" ]; then
      notify_local "✅ عادت بوابة MCP" "تمت استعادة اتصال $CODESPACE_NAME بنجاح (HTTP $code)"
    fi
    echo "UP" > "$STATE_FILE"
  fi
}

termux-wake-lock 2>/dev/null || true
log_msg "Started TermuxDroid Keep-Alive v2 for $CODESPACE_NAME (interval=${INTERVAL}s)"

while true; do
  check_and_keep_alive
  sleep "$INTERVAL"
done
