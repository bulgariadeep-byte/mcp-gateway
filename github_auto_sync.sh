#!/usr/bin/env bash
# مزامنة وحفظ تلقائي مستمر لمستودع mcp-gateway مع GitHub دون انقطاع أو تدخل يدوي

REPO_DIR="/workspaces/mcp-gateway"
LOG_FILE="/tmp/github_auto_sync.log"
SMART_NOTIFY="/workspaces/mcp-gateway/smart_notify.sh"
INTERVAL=180

log_sync() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
  tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" && mv "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null || true
}

notify_sync() {
  local level="$1"
  local title="$2"
  local msg="$3"
  local tag="$4"
  if [ -x "$SMART_NOTIFY" ]; then
    "$SMART_NOTIFY" "$level" "$title" "$msg" "$tag" "never"
  fi
}

sync_repo_once() {
  [ -d "$REPO_DIR/.git" ] || return 0
  cd "$REPO_DIR" || return 0

  # ضبط هوية Git محلياً إذا لم تكن مضبوطة
  git config user.name >/dev/null 2>&1 || git config user.name "TermuxDroid Gateway"
  git config user.email >/dev/null 2>&1 || git config user.email "gateway@local.invalid"

  # جلب التحديثات من origin ومحاولة الدمج النظيف عند الحاجة
  if git fetch origin main >/dev/null 2>&1; then
    LOCAL_SHA=$(git rev-parse HEAD 2>/dev/null || echo "")
    REMOTE_SHA=$(git rev-parse origin/main 2>/dev/null || echo "")
    if [ -n "$LOCAL_SHA" ] && [ -n "$REMOTE_SHA" ] && [ "$LOCAL_SHA" != "$REMOTE_SHA" ]; then
      if git merge --ff-only origin/main >/dev/null 2>&1 || git pull --rebase --autostash origin main >/dev/null 2>&1; then
        log_sync "Synced remote changes from origin/main."
      else
        log_sync "Remote main has diverged; kept local changes safe without interrupting."
      fi
    fi
  else
    log_sync "git fetch origin main skipped or temporarily unreachable."
  fi

  # حفظ ورفع أي تعديلات محلية جديدة تلقائياً
  if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
    git add -A >/dev/null 2>&1 || true
    if git commit -m "Auto-sync gateway state ($(date '+%Y-%m-%d %H:%M:%S'))" >/dev/null 2>&1; then
      if git push origin HEAD:main >/dev/null 2>&1; then
        log_sync "Auto-committed and pushed local changes to origin/main."
        notify_sync "info" "مزامنة GitHub" "تم حفظ ورفع تحديثات البوابة إلى مستودع mcp-gateway تلقائياً" "github_sync"
      else
        log_sync "Committed locally; git push will retry on next cycle."
      fi
    fi
  fi
}

log_sync "Started continuous GitHub auto-sync daemon (interval=${INTERVAL}s)."

while true; do
  sync_repo_once
  sleep "$INTERVAL"
done
