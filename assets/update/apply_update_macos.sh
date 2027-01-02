# Applies a staged macOS .app update after the running app exits.
# Usage: apply_update_macos.sh <parent_pid> <new_app_path> <current_app_path> [result_file]
# ASCII-only comments/messages to avoid encoding surprises across shells.
set -u

PARENT_PID="$1"
NEW_APP="$2"
CURRENT_APP="$3"
RESULT_FILE="${4:-}"
LOG_FILE="${TMPDIR:-/tmp}/kgm_update_apply.log"

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

write_result() {
  if [ -z "$RESULT_FILE" ]; then
    return 0
  fi
  printf '{"status":"%s","message":"%s"}\n' "$1" "$2" > "$RESULT_FILE" 2>/dev/null || true
}

if [ -z "$PARENT_PID" ] || [ -z "$NEW_APP" ] || [ -z "$CURRENT_APP" ]; then
  log "missing arguments"
  exit 1
fi

# 1. Wait for the running app to exit (up to 60s).
i=0
while kill -0 "$PARENT_PID" 2>/dev/null; do
  if [ "$i" -ge 240 ]; then
    log "timeout waiting for app exit"
    write_result "failed" "Timed out waiting for the app to exit"
    exit 1
  fi
  sleep 0.25
  i=$((i + 1))
done

if [ ! -d "$NEW_APP" ]; then
  log "staged app missing: $NEW_APP"
  write_result "failed" "Staged app is missing"
  exit 1
fi
if [ ! -d "$CURRENT_APP" ]; then
  log "current app missing: $CURRENT_APP"
  write_result "failed" "Current app is missing"
  exit 1
fi

BACKUP_APP="${CURRENT_APP}.bak-$(date +%Y%m%d%H%M%S)"

replace_app() {
  if [ -e "$BACKUP_APP" ]; then
    rm -rf "$BACKUP_APP" 2>/dev/null || true
  fi
  mv "$CURRENT_APP" "$BACKUP_APP" || return 1
  if mv "$NEW_APP" "$CURRENT_APP"; then
    rm -rf "$BACKUP_APP" 2>/dev/null || true
    return 0
  fi
  mv "$BACKUP_APP" "$CURRENT_APP" 2>/dev/null || true
  return 1
}

# 2. Plain replace first (works for ~/Applications and user-writable /Applications).
if replace_app; then
  write_result "success" ""
  open "$CURRENT_APP" >/dev/null 2>&1 || true
  log "success"
  exit 0
fi

# 3. Request administrator privileges via osascript when the directory is not writable.
if command -v osascript >/dev/null 2>&1; then
  quote_sh() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
  }
  SHELL_CMD="set -e; if [ -e $(quote_sh "$BACKUP_APP") ]; then rm -rf $(quote_sh "$BACKUP_APP"); fi; mv $(quote_sh "$CURRENT_APP") $(quote_sh "$BACKUP_APP"); if mv $(quote_sh "$NEW_APP") $(quote_sh "$CURRENT_APP"); then rm -rf $(quote_sh "$BACKUP_APP"); else mv $(quote_sh "$BACKUP_APP") $(quote_sh "$CURRENT_APP"); exit 1; fi"
  ESCAPED_CMD="$(printf '%s' "$SHELL_CMD" | sed 's/\\/\\\\/g; s/"/\\"/g')"
  if osascript -e "do shell script \"$ESCAPED_CMD\" with administrator privileges" >/dev/null 2>&1; then
    write_result "success" ""
    open "$CURRENT_APP" >/dev/null 2>&1 || true
    log "success (elevated)"
    exit 0
  fi
fi

log "replace failed"
write_result "failed" "Failed to replace the app"
# Best-effort restart of the old version.
if [ -d "$CURRENT_APP" ]; then
  open "$CURRENT_APP" >/dev/null 2>&1 || true
fi
exit 1
