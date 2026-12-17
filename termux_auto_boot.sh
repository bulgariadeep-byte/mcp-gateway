#!/usr/bin/env bash
# سكربت إقلاع تلقائي داخل Termux يُشغّل sshd و termux-wake-lock و termux_wake_github.sh تلقائياً دون تدخل يدوي

termux-wake-lock 2>/dev/null || true

# تشغيل خادم SSH داخل Termux إذا لم يكن شغالاً
if ! pgrep -x "sshd" > /dev/null; then
  sshd 2>/dev/null || true
fi

# تشغيل مراقب إيقاظ GitHub Codespace إذا لم يكن شغالاً
if ! pgrep -f "termux_wake_github.sh" > /dev/null; then
  setsid "$HOME/termux_wake_github.sh" > "$HOME/wake_github.log" 2>&1 < /dev/null &
fi
