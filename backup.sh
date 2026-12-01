#!/bin/bash
# Nightly encrypted backup of everything on this Mac that is not already safe in the cloud.
#   backup.sh [config]      NO_PUSH=1 backup.sh   (commit only, for testing)
# Anything that goes wrong stops the run, pushes nothing, and sends an alert.
set -Eeuo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
CONF="${1:-$HOME/.config/brain-vault/vault.conf}"
[ -r "$CONF" ] || { echo "no config at $CONF (copy vault.example.conf)" >&2; exit 2; }
SOURCES=(); WORK=(); DATABASES=(); SKIP=(); MAX_FILE=50m
. "$CONF"
cd "$VAULT"
STEP=start
TG="$HOME/.config/brain-vault/telegram.env"      # TELEGRAM_TOKEN=... and TELEGRAM_CHAT_ID=... (optional)

say() { printf '  %-10s %s\n' "$1" "$2"; }
tg() {  # the token reaches curl on stdin (-K -), so it is never in the process list or the log
  [ -r "$TG" ] || return 0
  ( set +eu; . "$TG"
    printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "${TELEGRAM_TOKEN//[[:space:]\"]/}" |
      curl -sS -m 20 -K - --data-urlencode "chat_id=${TELEGRAM_CHAT_ID//[[:space:]\"]/}" \
           --data-urlencode "text=$1" >/dev/null ) || true
}
alert() {
  say STOPPED "$1" >&2
  [ "${QUIET:-0}" = 1 ] || osascript -e "display notification \"$1\" with title \"Backup FAILED\"" >/dev/null 2>&1 || true
  tg "Backup FAILED: $1 ($(date '+%F %R'))"
}
trap 'alert "step $STEP, line $LINENO"' ERR

X=(--exclude .git --exclude node_modules --exclude .venv --exclude venv --exclude __pycache__ --exclude .DS_Store
   --exclude '*.log' --exclude '.env*' --max-size="$MAX_FILE")
copy() {  # copy FROM TO; a missing source is reported, not fatal
  [ -e "${1%/}" ] || { say skipped "${1/#$HOME/~} (not there)"; return 0; }
  mkdir -p "$(dirname "${2%/}")"
  rsync -a --delete "${X[@]}" "$1" "$2"
}

# ---- 1. copy ----
STEP=copy
for pair in "${SOURCES[@]+"${SOURCES[@]}"}"; do copy "$HOME/${pair%%|*}" "${pair##*|}"; done
for d in "${WORK[@]+"${WORK[@]}"}"; do
  if [ -d "$HOME/$d/.git" ]; then rm -rf "work/$d"; else copy "$HOME/$d/" "work/$d/"; fi   # it has its own repo now
done
for db in "${DATABASES[@]+"${DATABASES[@]}"}"; do
  [ -f "$HOME/$db" ] || continue
  mkdir -p "data/$(dirname "$db")"
  sqlite3 "$HOME/$db" ".backup '$VAULT/data/$db.tmp'"; mv "data/$db.tmp" "data/$db"
done
say copied "$(find . -path ./.git -prune -o -type f -print | wc -l | tr -d ' ') files in the vault"

# ---- 2. work git has not pushed yet: edits, new files, local commits, every stash ----
STEP=wip
mkdir -p wip; N=0
for g in "$HOME"/*/.git; do
  [ -d "$g" ] || continue
  r="${g%/.git}"; n="$(basename "$r")"; out="wip/$n"
  [ "$r" -ef "$VAULT" ] && continue                     # never back up the vault into itself
  refs=$(git -C "$r" for-each-ref --format='%(refname)' refs/heads refs/stash || true)
  stashes=$(git -C "$r" stash list --format=%H 2>/dev/null || true)   # refs/stash is only the newest one
  dirty=$( (git -C "$r" status --porcelain 2>/dev/null || true) | wc -l | tr -d ' ')
  ahead=$(git -C "$r" rev-list --count $refs $stashes --not --remotes 2>/dev/null || echo 0)
  rm -rf "$out"
  [ "$dirty" = 0 ] && [ "$ahead" = 0 ] && continue
  N=$((N+1)); mkdir -p "$out"
  git -C "$r" diff HEAD --binary > "$out/uncommitted.patch" 2>/dev/null || true
  git -C "$r" ls-files -z --others --exclude-standard |
    rsync -a --from0 --files-from=- --max-size=20m "$r/" "$out/untracked/" || true
  [ "$ahead" = 0 ] || git -C "$r" bundle create "$VAULT/$out/unpushed.bundle" $refs $stashes --not --remotes >/dev/null 2>&1 || true
  [ -z "$stashes" ] || git -C "$r" stash list --format='%H %gs' > "$out/stashes.txt"
  say unsaved "$n: $dirty changed files, $ahead commits not pushed"
done

# ---- 3. what is NOT covered ----
STEP=unlisted
MISSING=()
for p in "$HOME"/*/; do
  n="$(basename "$p")"; { [ -d "$p/.git" ] || [ "$p" -ef "$VAULT" ]; } && continue
  case " ${WORK[*]-} ${SKIP[*]-} " in *" $n "*) continue ;; esac
  case "|${SOURCES[*]-}" in *"|$n/"*|*" $n/"*) continue ;; esac
  MISSING+=("$n")
done
[ ${#MISSING[@]} = 0 ] || say "NOT SAVED" "${MISSING[*]} (add to WORK or SKIP)"

# ---- 4. two safety gates, then push ----
STEP=secret-scan
gitleaks dir . --no-banner --redact --log-level error >/dev/null 2>&1 ||
  { alert "a password or key was found in the files. Nothing pushed."; exit 1; }
say gate-1 "no passwords or keys found"

STEP=encryption-check
date -u +%FT%TZ > last-run.txt                          # plain on purpose: the watchdog reads it
git add -A
plain=$(git-crypt status 2>&1 | grep -E '^ *not encrypted: ' |
  grep -vE 'not encrypted: (README\.md|RESTORE\.md|last-run\.txt|\.gitattributes|\.gitignore|\.gitleaks[^/]*|\.github/.*)$' || true)
if [ -n "$plain" ]; then
  git reset -q; alert "a file would be pushed without encryption. Nothing pushed."; echo "$plain" >&2; exit 1
fi
say gate-2 "every private file is encrypted"

STEP=commit
git commit -qm "backup $(date '+%Y-%m-%d %H:%M')"
[ "${NO_PUSH:-0}" = 1 ] && { say done "committed, not pushed (NO_PUSH=1)"; exit 0; }
STEP=push
for i in 1 2 3; do
  git push -q origin HEAD && break
  [ "$i" = 3 ] && { alert "git push failed 3 times (offline?)"; exit 1; }
  sleep 60
done
[ "$(date +%u)" != 7 ] || tg "Backup OK $(date '+%F'). Repos with unsaved work: $N. Not covered: ${MISSING[*]:-none}"   # Sundays: proves alerts still work
say done "pushed $(date '+%F %R')"
