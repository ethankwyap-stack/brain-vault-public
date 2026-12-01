# Restore on a new Mac

This file is never encrypted, so you can read it on your phone.

1. Install Homebrew (brew.sh), then `brew install gh git-crypt` and `gh auth login`.
2. `gh repo clone <you>/<vault> ~/my-vault`
3. Copy the key from your password manager: `pbpaste | base64 -d > /tmp/vault.key`
4. `cd ~/my-vault && git-crypt unlock /tmp/vault.key && rm /tmp/vault.key`
   Check: open any file under `brain/`. It should be readable.
5. Copy things back: `rsync -a work/ ~/` and `rsync -a data/ ~/`, then each line in your `SOURCES`, the other way round.
6. Unsaved work, for each folder in `wip/`, after you clone that repo:
   - `git -C ~/<repo> fetch ~/my-vault/wip/<repo>/unpushed.bundle 'refs/heads/*:refs/remotes/wip/*'`, then merge
   - stashes: `git bundle unbundle` that file, then `git stash store -m "<message>" <sha>` for each line of `stashes.txt`, from the bottom up
   - `git -C ~/<repo> apply ~/my-vault/wip/<repo>/uncommitted.patch`
   - `rsync -a ~/my-vault/wip/<repo>/untracked/ ~/<repo>/`
7. Turn the nightly backup back on.
