#!/usr/bin/env bash
# نظام إشعارات ذكي حقيقي لـ TermuxDroid Gateway:
# - ساعات هدوء فعلية من 00:00 إلى 07:00 (تُصمّت غير الحرج فقط وتُبقي critical مفعّلاً)
# - فترة تهدئة (Cooldown) فعلية 300 ثانية (5 دقائق) لكل وسم (TAG) لتجنب الإغراق
# - الإشعارات العادية (info / warning) تبقى نشطة في بقية أوقات اليوم

LEVEL="${1:-info}"
TITLE="${2:-TermuxDroid Gateway}"
MSG="${3:-}"
TAG="${4:-default}"
SPEAK="${5:-auto}" # auto | always | never

COOLDOWN_SEC=300
QUIET_START_HOUR=0
QUIET_END_HOUR=7
STATE_DIR="/tmp/notify_cooldowns"
mkdir -p "$STATE_DIR"

[ -z "$MSG" ] && exit 0

SAFE_TAG=$(echo "$TAG" | tr -c 'a-zA-Z0-9_-' '_')
STAMP_FILE="$STATE_DIR/${SAFE_TAG}.last"
NOW=$(date +%s)

# التحقق من فترة التهدئة (300 ثانية = 5 دقائق) لتجنب تكرار الإشعارات المزعجة
if [ "$LEVEL" != "critical" ] && [ -f "$STAMP_FILE" ]; then
  LAST=$(cat "$STAMP_FILE" 2>/dev/null || echo 0)
  ELAPSED=$((NOW - LAST))
  if [ "$ELAPSED" -lt "$COOLDOWN_SEC" ]; then
    exit 0
  fi
fi

# التحقق من ساعات الهدوء (من 00:00 إلى 07:00) لتصميت الإشعارات غير الحرجة فقط
HOUR=$(date +%H)
HOUR_NUM=$((10#$HOUR))
if [ "$LEVEL" != "critical" ] && [ "$HOUR_NUM" -ge "$QUIET_START_HOUR" ] && [ "$HOUR_NUM" -lt "$QUIET_END_HOUR" ]; then
  LEVEL="silent"
fi

case "$LEVEL" in
  critical)
    PRIO="max"
    VIB="500,200,500,200,500"
    PREFIX="🚨 "
    ;;
  warning)
    PRIO="high"
    VIB="250,150,250"
    PREFIX="⚠️ "
    ;;
  silent)
    PRIO="min"
    VIB="0"
    PREFIX="🔕 "
    ;;
  *)
    PRIO="default"
    VIB="120"
    PREFIX="ℹ️ "
    ;;
esac

case "$TITLE" in
  🚨*|⚠️*|🔕*|ℹ️*) FULL_TITLE="$TITLE" ;;
  *) FULL_TITLE="${PREFIX}${TITLE}" ;;
esac

echo "$NOW" > "$STAMP_FILE"

if command -v termux-notification >/dev/null 2>&1; then
  if [ "$LEVEL" = "silent" ]; then
    termux-notification -t "$FULL_TITLE" -c "$MSG" --priority min --id "$SAFE_TAG" >/dev/null 2>&1 || true
  else
    termux-notification -t "$FULL_TITLE" -c "$MSG" --priority "$PRIO" --vibrate "$VIB" --id "$SAFE_TAG" >/dev/null 2>&1 || true
  fi

  if [ "$SPEAK" = "always" ] || { [ "$SPEAK" = "auto" ] && [ "$LEVEL" = "critical" ]; }; then
    if command -v termux-tts-speak >/dev/null 2>&1; then
      termux-tts-speak "$MSG" >/dev/null 2>&1 || true
    fi
  fi
else
  PHONE_IP="100.71.171.94"
  PHONE_PORT="8022"
  SAFE_T=$(printf '%s' "$FULL_TITLE" | tr -d "'")
  SAFE_M=$(printf '%s' "$MSG" | tr -d "'")

  if [ "$LEVEL" = "silent" ]; then
    REMOTE_CMD="termux-notification -t '$SAFE_T' -c '$SAFE_M' --priority min --id '$SAFE_TAG' >/dev/null 2>&1 || true"
  else
    REMOTE_CMD="termux-notification -t '$SAFE_T' -c '$SAFE_M' --priority '$PRIO' --vibrate '$VIB' --id '$SAFE_TAG' >/dev/null 2>&1 || true"
  fi

  if [ "$SPEAK" = "always" ] || { [ "$SPEAK" = "auto" ] && [ "$LEVEL" = "critical" ]; }; then
    REMOTE_CMD="$REMOTE_CMD; termux-tts-speak '$SAFE_M' >/dev/null 2>&1 || true"
  fi

  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
    -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
    -p "$PHONE_PORT" "$PHONE_IP" "$REMOTE_CMD" >/dev/null 2>&1 || true
fi
