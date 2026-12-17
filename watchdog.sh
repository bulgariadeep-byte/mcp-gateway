#!/usr/bin/env bash
PHONE_IP="100.71.171.94"
PHONE_PORT="8022"
STATE_FILE="/tmp/phone_link_state"

notify_phone() {
  local title="$1"
  local msg="$2"
  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
    -o ConnectTimeout=8 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
    -p "$PHONE_PORT" "$PHONE_IP" \
    "termux-notification -t '$title' -c '$msg' --priority high --vibrate 200,100,200" >/dev/null 2>&1 || true
}

while true; do
  if ! pgrep -x "tailscaled" > /dev/null; then
    sudo nohup tailscaled --tun=userspace-networking --socks5-server=localhost:1055 --outbound-http-proxy-listen=localhost:1055 > /tmp/tailscaled.log 2>&1 &
    sleep 3
  fi

  if ! pgrep -f "termux_mcp.py" > /dev/null; then
    nohup python3 /workspaces/mcp-gateway/termux_mcp.py > /tmp/mcp.log 2>&1 &
    sleep 3
    notify_phone "TermuxDroid Gateway" "تم إعادة تشغيل سيرفر MCP تلقائياً ✅"
  fi

  if ! tailscale funnel status 2>/dev/null | grep -q "8000"; then
    tailscale funnel --bg 8000 2>/dev/null || sudo tailscale funnel --bg 8000 2>/dev/null || true
    notify_phone "TermuxDroid Gateway" "تم إعادة تفعيل Tailscale Funnel تلقائياً 🔗"
  fi

  if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
      -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
      -p "$PHONE_PORT" "$PHONE_IP" "true" >/dev/null 2>&1; then
    if [ -f "$STATE_FILE" ] && [ "$(cat "$STATE_FILE")" = "DOWN" ]; then
      notify_phone "TermuxDroid Gateway" "عاد الاتصال بين السحابة وهاتفك بنجاح 🟢"
    fi
    echo "UP" > "$STATE_FILE"
  else
    echo "DOWN" > "$STATE_FILE"
  fi

  sleep 30
done
