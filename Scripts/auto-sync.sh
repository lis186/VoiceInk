#!/usr/bin/env bash
set -euo pipefail

# Auto-sync upstream → main → merge into sync branch → build → install → restart
# Usage: make sync  (or: bash scripts/auto-sync.sh)

SYNC_BRANCH="sync/upstream-2026q2"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
LOG_FILE="$PROJECT_DIR/.sync-log"
REPORT=""

log()  { echo "▸ $*"; }
warn() { echo "⚠ $*" >&2; }
die()  {
    echo "✗ $*" >&2
    notify "VoiceInk 同步失敗" "$*"
    exit 1
}

add_report() { REPORT="${REPORT}${1}\n"; }

notify() {
    local title="$1" body="$2"
    osascript -e "display notification \"$body\" with title \"$title\"" 2>/dev/null || true
}

print_report() {
    [ -z "$REPORT" ] && return
    echo ""
    echo "=== Sync Report ==="
    printf "%b" "$REPORT"
}

# ── Conflict resolvers ───────────────────────────────────────────

resolve_pbxproj() {
    local file="$1"
    log "  Auto-resolving pbxproj: $file"
    # Rule 1: DEVELOPMENT_TEAM conflicts → keep ours (no team ID)
    perl -0777 -i -pe '
        s/<<<<<<< HEAD\n=======\n\s*DEVELOPMENT_TEAM = [^;]*;\n>>>>>>> [^\n]*\n//g;
    ' "$file"
    # Rule 2: additive deps — keep both sides
    perl -0777 -i -pe '
        s/<<<<<<< HEAD\n(.*?)=======\n(.*?)>>>>>>> [^\n]*\n/$1$2/gs;
    ' "$file"
    add_report "AUTO: $file (pbxproj rules)"
}

resolve_makefile() {
    local file="$1"
    log "  Auto-resolving Makefile: $file"
    # Keep both sides (ours + theirs) — additive targets from both branches
    perl -0777 -i -pe '
        s/<<<<<<< HEAD\n(.*?)=======\n(.*?)>>>>>>> [^\n]*\n/$1$2/gs;
    ' "$file"
    add_report "AUTO: $file (keep both sides)"
}

resolve_package_resolved() {
    local file="$1"
    log "  Auto-resolving Package.resolved: $file"
    git checkout --theirs "$file" 2>/dev/null || true
    add_report "AUTO: $file (checkout --theirs)"
}

# ── Step 0: ensure we're on the sync branch ──────────────────────
CURRENT=$(git branch --show-current 2>/dev/null || true)
if [ "$CURRENT" != "$SYNC_BRANCH" ]; then
    # stash if dirty
    if ! git diff --quiet HEAD 2>/dev/null || ! git diff --cached --quiet HEAD 2>/dev/null; then
        git stash push -m "auto-sync: pre-sync stash" -q
        trap 'git stash pop -q 2>/dev/null || true' EXIT
    fi
    git checkout "$SYNC_BRANCH" -q
fi

# ── Step 1: fetch ────────────────────────────────────────────────
log "Fetching upstream..."
git fetch upstream -q
git fetch origin -q

# ── Step 2: check for new commits ────────────────────────────────
UPSTREAM_AHEAD=$(git rev-list --count main..upstream/main 2>/dev/null || echo 0)
SYNC_BEHIND=$(git rev-list --count HEAD..upstream/main 2>/dev/null || echo 0)

if [ "$UPSTREAM_AHEAD" = "0" ] && [ "$SYNC_BEHIND" = "0" ]; then
    log "已是最新，無需同步。"
    exit 0
fi
log "上游有 $UPSTREAM_AHEAD 個新 commit（sync branch 落後 upstream $SYNC_BEHIND 個 commit）"
add_report "Upstream ahead of main: $UPSTREAM_AHEAD; sync behind upstream: $SYNC_BEHIND"

# ── Step 3: reset main to upstream/main ──────────────────────────
# ponytail: main = upstream mirror, no local commits allowed, reset is safe
if [ "$UPSTREAM_AHEAD" -gt 0 ]; then
    log "Resetting main to upstream/main..."
    git branch -f main upstream/main
    git push origin main --force-with-lease -q
    add_report "main reset to upstream/main"
fi

# ── Step 4: merge main into sync branch ──────────────────────────
log "Merging main into $SYNC_BRANCH..."

if git merge main --no-edit 2>/dev/null; then
    log "Merge 乾淨通過"
    add_report "Merge: clean (no conflicts)"
else
    log "Merge 有衝突，嘗試自動解決..."
    CONFLICTED_FILES=$(git diff --name-only --diff-filter=U 2>/dev/null || true)

    if [ -z "$CONFLICTED_FILES" ]; then
        add_report "Merge: clean after auto-merge"
    else
        CAN_AUTO_RESOLVE=true

        while IFS= read -r file; do
            case "$file" in
                *.pbxproj)
                    resolve_pbxproj "$file"
                    ;;
                *Package.resolved)
                    resolve_package_resolved "$file"
                    ;;
                Makefile)
                    resolve_makefile "$file"
                    ;;
                *)
                    warn "無法自動解決衝突: $file"
                    add_report "MANUAL: $file"
                    CAN_AUTO_RESOLVE=false
                    ;;
            esac
        done <<< "$CONFLICTED_FILES"

        if [ "$CAN_AUTO_RESOLVE" = false ]; then
            git merge --abort 2>/dev/null || true
            add_report "Merge: ABORTED (manual conflicts)"
            print_report
            die "有衝突需要手動解決，merge 已 abort。衝突檔案：$(echo "$CONFLICTED_FILES" | tr '\n' ' ')"
        fi

        echo "$CONFLICTED_FILES" | xargs git add
        git commit --no-edit
        add_report "Merge: conflicts auto-resolved"
    fi
fi

# ── Step 5: resolve SPM packages ────────────────────────────────
log "Resolving SPM packages..."
xcodebuild -project VoiceInk.xcodeproj -scheme VoiceInk -resolvePackageDependencies -quiet 2>/dev/null || true

# ── Step 6: build + install ──────────────────────────────────────
log "Building..."
if make build; then
    add_report "Build: SUCCESS"
else
    add_report "Build: FAILED"
    print_report
    die "Build 失敗"
fi

# ── Step 7: restart app ──────────────────────────────────────────
if pgrep -x "VoiceInk" >/dev/null 2>&1; then
    log "Restarting VoiceInk..."
    pkill -x "VoiceInk" 2>/dev/null || true
    sleep 1
    open /Applications/VoiceInk.app
    add_report "App: restarted"
fi

# ── Step 8: push ─────────────────────────────────────────────────
log "Pushing $SYNC_BRANCH..."
git push origin "$SYNC_BRANCH" -q
add_report "Push: to origin/$SYNC_BRANCH"

# ── Step 9: sync report commit ───────────────────────────────────
REPORT_BODY=$(printf "%b" "$REPORT")
git commit --allow-empty -m "chore(sync): upstream sync report $(date +%Y-%m-%d)

$REPORT_BODY" -q 2>/dev/null || true
git push origin "$SYNC_BRANCH" -q 2>/dev/null || true

# ── Done ─────────────────────────────────────────────────────────
print_report
notify "VoiceInk 同步完成" "上游 $UPSTREAM_AHEAD 個新 commit 已合併並建置完成"
log "同步完成 ✓"
