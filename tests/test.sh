#!/bin/bash
# Proves the promises on a throwaway fake home folder. Touches nothing real. Needs git-crypt and gitleaks.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" QUIET=1 GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
mkdir -p "$HOME"; git config --global user.name Demo; git config --global user.email demo@example.com
git config --global init.defaultBranch main
F=0; ok() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; else echo "FAIL  $1"; F=1; fi; }
run() { bash "$HERE/backup.sh" "$T/vault.conf" > "$T/log" 2>&1; }

# a small fake Mac
mkdir -p "$HOME/notes" "$HOME/drawings" "$HOME/planner" "$HOME/new-idea"
echo "my private note" > "$HOME/notes/a.md"; echo sketch > "$HOME/drawings/cat.txt"; echo hi > "$HOME/new-idea/x"
sqlite3 "$HOME/planner/planner.db" "create table t(x); insert into t values (42);"
git init -q --bare "$T/app.git"; git init -q "$HOME/app"
( cd "$HOME/app"; git remote add origin "$T/app.git"; echo 1 > f; git add f; git commit -qm one; git push -q origin main; git fetch -q
  echo stashed > f; git stash -q; echo 2 > f; git commit -qam "not pushed"; echo 3 > f; echo new > untracked.txt )
# an empty vault with encryption on
git init -q --bare "$T/vault.git"; git init -q "$HOME/vault"
( cd "$HOME/vault"; git remote add origin "$T/vault.git"; git-crypt init >/dev/null 2>&1; git-crypt export-key "$T/key"
  cp "$HERE/templates/gitattributes" .gitattributes; cp "$HERE/templates/RESTORE.md" .; echo "# vault" > README.md
  git add -A; git commit -qm start )
printf '%s\n' 'VAULT="$HOME/vault"' 'SOURCES=("notes/|brain/notes/")' 'WORK=(drawings)' 'DATABASES=("planner/planner.db")' 'SKIP=(planner)' > "$T/vault.conf"

run; ok "a normal run pushes" '[ "$(git -C "$T/vault.git" rev-list --count main)" = 2 ]'
[ "${SHOW:-0}" = 1 ] && cat "$T/log"
git clone -q "$T/vault.git" "$T/stranger" 2>/dev/null
ok "without the key, the note is unreadable"      '! grep -q private "$T/stranger/brain/notes/a.md"'
ok "without the key, the restore guide is readable" 'grep -q Restore "$T/stranger/RESTORE.md"'
ok "a folder nobody listed is reported"           'grep -q "NOT SAVED.*new-idea" "$T/log"'
git clone -q "$T/vault.git" "$T/newmac" 2>/dev/null; ( cd "$T/newmac"; git-crypt unlock "$T/key" )
ok "with the key, the note comes back"            'grep -q "my private note" "$T/newmac/brain/notes/a.md"'
ok "the project folder comes back"                'grep -q sketch "$T/newmac/work/drawings/cat.txt"'
ok "the database comes back and opens"            '[ "$(sqlite3 "$T/newmac/data/planner/planner.db" "select x from t")" = 42 ]'
git clone -q "$T/app.git" "$T/app2" 2>/dev/null; W="$T/newmac/wip/app"
( cd "$T/app2"; git fetch -q "$W/unpushed.bundle" 'refs/heads/*:refs/remotes/wip/*'; git merge -q wip/main; git apply "$W/uncommitted.patch"; rsync -a "$W/untracked/" . ) >/dev/null 2>&1
ok "the commit that was never pushed comes back"  'git -C "$T/app2" log --format=%s | grep -q "not pushed"'
ok "the unsaved edit and the new file come back"  '[ "$(cat "$T/app2/f")" = 3 ] && [ -f "$T/app2/untracked.txt" ]'
ok "the stash comes back"                         'cd "$T/app2" && git bundle unbundle "$W/unpushed.bundle" && git show "$(cut -d" " -f1 "$W/stashes.txt")":f | grep -q stashed'

before="$(git -C "$T/vault.git" rev-parse main)"
# the fake key is built in two halves, so this file itself never trips a scanner
printf 'aws_access_key_id = %s%s\n' AKIA Z7QX2MPLW6RT4KVN > "$HOME/notes/oops.md"
run; ok "a key in a note stops the push"          '[ "$(git -C "$T/vault.git" rev-parse main)" = "$before" ] && grep -q "password or key" "$T/log"'
rm "$HOME/notes/oops.md"
echo 'brain/** !filter !diff' >> "$HOME/vault/.gitattributes"; echo changed > "$HOME/notes/b.md"
run; ok "a file that lost its encryption stops the push" '[ "$(git -C "$T/vault.git" rev-parse main)" = "$before" ] && grep -q "without encryption" "$T/log"'
[ $F = 0 ] && echo "ALL PASS" || { echo "--- last log"; cat "$T/log"; }
exit $F
