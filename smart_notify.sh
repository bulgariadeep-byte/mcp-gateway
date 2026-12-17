#!/usr/bin/env bash
# نظام إشعارات ذكي لـ TermuxDroid Gateway بأسلوب Mr. Robot:
# - ساعات هدوء فعلية من 00:00 إلى 07:00 (تُصمّت غير الحرج فقط وتُبقي critical مفعّلاً)
# - فترة تهدئة (Cooldown) فعلية 300 ثانية (5 دقائق) لكل وسم (TAG) لتجنب الإغراق
# - نطق صوتي محاكٍ لأسلوب Mr. Robot (إيقاع أبطأ، طبقة أخفض، وتأثير صدى/تردد اختياري على الهاتف)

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
    VIB="600,150,600,150,600"
    PREFIX="🚨 "
    ;;
  warning)
    PRIO="high"
    VIB="300,150,300"
    PREFIX="⚠️ "
    ;;
  silent)
    PRIO="min"
    VIB="0"
    PREFIX="🔕 "
    ;;
  *)
    PRIO="default"
    VIB="140"
    PREFIX="ℹ️ "
    ;;
esac

case "$TITLE" in
  🚨*|⚠️*|🔕*|ℹ️*) FULL_TITLE="$TITLE" ;;
  *) FULL_TITLE="${PREFIX}${TITLE}" ;;
esac

echo "$NOW" > "$STAMP_FILE"

build_mrrobot_voice_cmd() {
  local raw_text="$1"
  local clean_text
  clean_text=$(printf '%s' "$raw_text" | tr -d "'\"" | tr -s ' ')
  # إعداد صوت أبطأ وأعمق بنبرة هادئة شبيهة بأسلوب Mr. Robot + معالجة صوتية عبر sox إذا توفرت
  cat << VOICE_EOF
termux-tts-speak -r 0.82 -p 0.72 "$clean_text" >/dev/null 2>&1 || termux-tts-speak "$clean_text" >/dev/null 2>&1 || true
if command -v sox >/dev/null 2>&1 && command -v termux-tts-speak >/dev/null 2>&1; then
  TMP_WAV="\$HOME/.mrrobot_voice.wav"
  TMP_FX="\$HOME/.mrrobot_voice_fx.wav"
  termux-tts-speak -r 0.80 -p 0.70 -f "\$TMP_WAV" "$clean_text" >/dev/null 2>&1 && \
  sox "\$TMP_WAV" "\$TMP_FX" pitch -220 tempo 0.90 reverb 25 50 50 >/dev/null 2>&1 && \
  play -q "\$TMP_FX" >/dev/null 2>&1 || true
  rm -f "\$TMP_WAV" "\$TMP_FX" >/dev/null 2>&1 || true
fi
VOICE_EOF
}

if command -v termux-notification >/dev/null 2>&1; then
  if [ "$LEVEL" = "silent" ]; then
    termux-notification -t "$FULL_TITLE" -c "$MSG" --priority min --id "$SAFE_TAG" >/dev/null 2>&1 || true
  else
    termux-notification -t "$FULL_TITLE" -c "$MSG" --priority "$PRIO" --vibrate "$VIB" --id "$SAFE_TAG" >/dev/null 2>&1 || true
  fi

  if [ "$SPEAK" = "always" ] || { [ "$SPEAK" = "auto" ] && [ "$LEVEL" = "critical" ]; }; then
    VOICE_SCRIPT=$(build_mrrobot_voice_cmd "$MSG")
    eval "$VOICE_SCRIPT"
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
    VOICE_SCRIPT=$(build_mrrobot_voice_cmd "$SAFE_M")
    REMOTE_CMD="$REMOTE_CMD; $VOICE_SCRIPT"
  fi

  ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes \
    -o ConnectTimeout=6 -o ProxyCommand="nc -X 5 -x 127.0.0.1:1055 %h %p" \
    -p "$PHONE_PORT" "$PHONE_IP" "$REMOTE_CMD" >/dev/null 2>&1 || true
fi
