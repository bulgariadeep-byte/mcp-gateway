#!/usr/bin/env bash
# سكربت يعمل داخل Termux على الهاتف لإبقاء الـ Codespace مستيقظاً وتنبيهه عبر GitHub API

REPO="bulgariadeep-byte/mcp-gateway"
CODESPACE_NAME="codespaces-bca150"
FUNNEL_URL="https://codespaces-bca150.tail9d9054.ts.net"
INTERVAL=240 # كل 4 دقائق (أقل من مهلة سكون Codespaces)

# تحميل التوكن من ~/.env أو ~/.github_token إن وجد
[ -f "$HOME/.env" ] && source "$HOME/.env"
[ -f "$HOME/.github_token" ] && GH_TOKEN=$(cat "$HOME/.github_token")

wake_codespace() {
  local status_code
  status_code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "$FUNNEL_URL" || echo "000")

  # إذا كان Funnel يعطي 502 أو 000 أو فشل، نحاول إيقاظ الـ Codespace عبر GitHub REST API إذا توفر التوكن
  if [ "$status_code" = "502" ] || [ "$status_code" = "000" ]; then
    if [ -n "${GH_TOKEN:-}" ]; then
      curl -s -X POST \
        -H "Authorization: Bearer $GH_TOKEN" \
        -H "Accept: application/vnd.github+json" \
        "https://api.github.com/user/codespaces/${CODESPACE_NAME}/start" >/dev/null 2>&1 || true
    fi
  fi
}

termux-wake-lock 2>/dev/null || true
echo "[$(date)] Termux -> GitHub Codespace Keep-Alive started for $CODESPACE_NAME"

while true; do
  wake_codespace
  sleep "$INTERVAL"
done
