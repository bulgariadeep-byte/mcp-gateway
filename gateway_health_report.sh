#!/usr/bin/env bash
# تقرير تشخيصي ذكي وفوري لحالة بوابة TermuxDroid MCP والهاتف والسحابة

FUNNEL_URL="https://codespaces-bca150.tail9d9054.ts.net"
PHONE_IP="100.71.171.94"
PHONE_PORT="8022"
SMART_NOTIFY="/workspaces/mcp-gateway/smart_notify.sh"

echo "=== 1. CLOUD PROCESSES ==="
pgrep -a -f "tailscaled|termux_mcp.py|watchdog.sh" || echo "NONE"

echo "=== 2. TAILSCALE & FUNNEL ==="
tailscale status 2>/dev/null | grep -E "codespaces-bca150|redmi-14c" || true
tailscale funnel status 2>/dev/null | head -n 10 || true

echo "=== 3. FUNNEL HTTP CHECK ==="
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "$FUNNEL_URL" || echo "000")
echo "Funnel HTTP code: $HTTP_CODE"

echo "=== 4. PHONE SSH & SERVICES ==="
if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
    -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
    -p "$PHONE_PORT" "$PHONE_IP" \
    "echo PHONE_OK; pgrep -a -f 'sshd|termux_wake_github.sh|termux_auto_boot.sh' || true; tail -n 3 ~/wake_github.log 2>/dev/null || true" 2>/dev/null; then
  :
else
  echo "PHONE_SSH_UNREACHABLE"
  if [ -x "$SMART_NOTIFY" ]; then
    "$SMART_NOTIFY" "critical" "تعذر الوصول للهاتف" "فحص التشخيص لم يتمكن من الوصول إلى Redmi 14C عبر SSH" "diag_phone_down" "auto"
  fi
fi
