#!/usr/bin/env bash
# نظام إشعارات ذكي للغاية v6 لـ TermuxDroid Gateway:
# - تجميع الذروات (Burst Aggregation) لتقليل الإزعاج أثناء الانهيارات المتلاحقة
# - تصعيد تلقائي للخطورة (Escalation) إذا استمر العطل لأكثر من 15 دقيقة
# - ساعات هدوء فعلية (00:00 - 07:00) وتهدئة (300 ثانية) لكل وسم
# - إرسال عبر SSH أو تلقائياً إلى طابور انتظار لتفريغه عند عودة الاتصال

LEVEL="${1:-info}"
TITLE="${2:-TermuxDroid Gateway}"
MSG="${3:-}"
TAG="${4:-default}"
SPEAK="${5:-auto}" # auto | always | never

COOLDOWN_SEC=300
ESCALATE_SEC=900
QUIET_START_HOUR=0
QUIET_END_HOUR=7

STATE_DIR="/tmp/notify_v6"
QUEUE_DIR="/tmp/notify_queue"
mkdir -p "$STATE_DIR" "$QUEUE_DIR"

[ -z "$MSG" ] && exit 0

SAFE_TAG=$(echo "$TAG" | tr -c 'a-zA-Z0-9_-' '_')
STAMP_FILE="$STATE_DIR/${SAFE_TAG}.last"
FIRST_SEEN_FILE="$STATE_DIR/${SAFE_TAG}.first"
COUNT_FILE="$STATE_DIR/${SAFE_TAG}.count"
NOW=$(date +%s)

if [ -f "$FIRST_SEEN_FILE" ]; then
  FIRST_SEEN=$(cat "$FIRST_SEEN_FILE" 2>/dev/null || echo "$NOW")
  AGE=$((NOW - FIRST_SEEN))
else
  FIRST_SEEN="$NOW"
  echo "$NOW" > "$FIRST_SEEN_FILE"
  AGE=0
fi

PREV_COUNT=$(cat "$COUNT_FILE" 2>/dev/null || echo 0)
NEW_COUNT=$((PREV_COUNT + 1))
echo "$NEW_COUNT" > "$COUNT_FILE"

if [ "$LEVEL" != "critical" ] && [ "$AGE" -ge "$ESCALATE_SEC" ]; then
  LEVEL="critical"
  MSG="${MSG} (متواصل منذ $((AGE / 60)) دقيقة)"
fi

if [ "$LEVEL" != "critical" ] && [ -f "$STAMP_FILE" ]; then
  LAST=$(cat "$STAMP_FILE" 2>/dev/null || echo 0)
  ELAPSED=$((NOW - LAST))
  if [ "$ELAPSED" -lt "$COOLDOWN_SEC" ]; then
    exit 0
  fi
fi

if [ "$NEW_COUNT" -gt 1 ]; then
  MSG="${MSG} [تكرر ${NEW_COUNT} مرات]"
  echo "0" > "$COUNT_FILE"
  echo "$NOW" > "$FIRST_SEEN_FILE"
fi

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

send_to_phone_ssh() {
  local t="$1"
  local m="$2"
  local p="$3"
  local v="$4"
  local id_tag="$5"
  local lvl="$6"
  local spk="$7"

  local safe_t safe_m cmd
  safe_t=$(printf '%s' "$t" | tr -d "'")
  safe_m=$(printf '%s' "$m" | tr -d "'")

  if [ "$lvl" = "silent" ]; then
    cmd="termux-notification -t '$safe_t' -c '$safe_m' --priority min --id '$id_tag' >/dev/null 2>&1 || true"
  else
    cmd="termux-notification -t '$safe_t' -c '$safe_m' --priority '$p' --vibrate '$v' --id '$id_tag' >/dev/null 2>&1 || true"
  fi

  if [ "$spk" = "always" ] || { [ "$spk" = "auto" ] && [ "$lvl" = "critical" ]; }; then
    cmd="$cmd; termux-tts-speak '$safe_m' >/dev/null 2>&1 || true"
  fi

  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
    -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
    -p "8022" "100.71.171.94" "$cmd" >/dev/null 2>&1
}

if command -v termux-notification >/dev/null 2>&1; then
  if [ "$LEVEL" = "silent" ]; then
    termux-notification -t "$FULL_TITLE" -c "$MSG" --priority min --id "$SAFE_TAG" >/dev/null 2>&1 || true
  else
    termux-notification -t "$FULL_TITLE" -c "$MSG" --priority "$PRIO" --vibrate "$VIB" --id "$SAFE_TAG" >/dev/null 2>&1 || true
  fi
  if [ "$SPEAK" = "always" ] || { [ "$SPEAK" = "auto" ] && [ "$LEVEL" = "critical" ]; }; then
    termux-tts-speak "$MSG" >/dev/null 2>&1 || true
  fi
else
  for qf in "$QUEUE_DIR"/*.cmd; do
    [ -f "$qf" ] || continue
    if ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
        -o ConnectTimeout=5 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
        -p "8022" "100.71.171.94" "$(cat "$qf")" >/dev/null 2>&1; then
      rm -f "$qf"
    fi
  done

  if ! send_to_phone_ssh "$FULL_TITLE" "$MSG" "$PRIO" "$VIB" "$SAFE_TAG" "$LEVEL" "$SPEAK"; then
    qfile="$QUEUE_DIR/${NOW}_${SAFE_TAG}_$$.cmd"
    safe_t=$(printf '%s' "$FULL_TITLE" | tr -d "'")
    safe_m=$(printf '%s' "$MSG" | tr -d "'")
    echo "termux-notification -t '$safe_t' -c '$safe_m' --priority '$PRIO' --vibrate '$VIB' --id '$SAFE_TAG' >/dev/null 2>&1 || true" > "$qfile"
    ls -1t "$QUEUE_DIR"/*.cmd 2>/dev/null | tail -n +26 | xargs -r rm -f
  fi
fi
