#!/usr/bin/env bash
# سكربت إقلاع تلقائي داخل Termux v2 يُشغّل sshd و termux-wake-lock و termux_wake_github.sh تلقائياً

termux-wake-lock 2>/dev/null || true

if ! pgrep -x "sshd" > /dev/null; then
  sshd >/dev/null 2>&1 || true
fi

if ! pgrep -f "termux_wake_github.sh" > /dev/null; then
  nohup "$HOME/termux_wake_github.sh" > "$HOME/wake_github.log" 2>&1 </dev/null >/dev/null &
fi
