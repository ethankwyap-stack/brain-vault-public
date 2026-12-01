# Brain Vault

**A nightly, encrypted backup of everything on my Mac that isn't already safe somewhere else: notes, AI memory, settings, databases, and code I haven't pushed yet. If anything looks wrong, it sends nothing and tells me.**

![Bash](https://img.shields.io/badge/Bash-4EAA25?logo=gnubash&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-000000?logo=apple&logoColor=white)
![Encryption](https://img.shields.io/badge/encrypted-git--crypt-5A29E4)
![Tests](https://img.shields.io/badge/tests-12%20passing-brightgreen)
![Cost](https://img.shields.io/badge/cost-%240-success)

![The same note twice: readable on my Mac with the key, unreadable bytes on GitHub without it](docs/sealed.png)

## Why I built it

I work with AI coding tools every day. Over time they collect a lot that only lives on my laptop: memory notes, custom skills, settings, half-finished work. None of it was backed up anywhere. One lost laptop would have erased it all.

## What it does

| | |
|---|---|
| **Copies every night** | Notes, settings and project folders, at 9:05 pm. |
| **Saves unpushed code** | For every git project: unsaved edits, new files, local commits, and every stash (work set aside for later). |
| **Copies databases safely** | Uses SQLite's own backup, so a copy made mid-write still opens. |
| **Encrypts before upload** | File contents are locked with git-crypt. GitHub only sees scrambled bytes. |
| **Tells me what's missing** | Any new folder I forgot to list is reported, so nothing is skipped by accident. |
| **Alerts me** | A Mac notification and a Telegram message when a run fails. |
| **Comes with the way back** | A plain restore guide I can read on my phone. |

![The nightly run: files copied, unsaved work found, a missing folder reported, two safety gates passed, pushed](docs/run.png)

## Two gates before anything leaves the Mac

1. **Secret scan.** [gitleaks](https://github.com/gitleaks/gitleaks) reads every file. If it finds a password or key, nothing is pushed.
2. **Encryption check.** The script asks git-crypt to list every file that is *not* encrypted. If one is on the list that shouldn't be, nothing is pushed.

```mermaid
flowchart LR
    A[Notes, settings,<br>databases] --> C[Vault folder]
    B[Unpushed code] --> C
    C --> D{Secret found?}
    D -- yes --> X[Stop + alert]
    D -- no --> E{Any file<br>not encrypted?}
    E -- yes --> X
    E -- no --> F[(Private GitHub repo)]
    F --> G[Watchdog on GitHub:<br>no backup in 50 h?]
    G -- yes --> Y[Alert]
```

## What I learned

- **A backup can fail by staying silent.** If the Mac is off, the script can't warn anyone. So a second job, the [watchdog](templates/watchdog.yml), runs on GitHub's computers and alerts me after 50 hours with no backup.
- **A backup you haven't restored is a guess.** The tests don't stop at "it uploaded". They pull it down like a new Mac and check that each thing comes back.
- **Git hides work in odd places.** Git's list of names only includes the newest stash. Older ones are easy to lose, so the script asks for them by name.
- **Encryption settings can break quietly.** One bad line in a settings file would upload private notes as plain text. That is why gate 2 checks the result, not the settings.

## Tests

`bash tests/test.sh` builds a fake home folder, backs it up, then restores it as a new Mac. It touches nothing real.

![12 tests passing](docs/tests.png)

## Run it

You need a Mac, a **private** GitHub repo for the vault, and:

```bash
brew install git-crypt gitleaks
git clone https://github.com/ethankwyap-stack/brain-vault-public.git
cd brain-vault-public && bash tests/test.sh
```

<details>
<summary><b>Set up your own vault</b></summary>

1. Clone your empty private repo to `~/my-vault`, go into it, and run `git-crypt init`.
2. Copy `templates/gitattributes` there as `.gitattributes`, plus `templates/RESTORE.md`. Commit both.
3. Save the key outside the Mac: `git-crypt export-key /tmp/vault.key`, then put `base64 -i /tmp/vault.key` in your password manager. Delete the file. Without this key, the backup can't be read.
4. Copy `vault.example.conf` to `~/.config/brain-vault/vault.conf` and list your own folders.
5. Try it without uploading: `NO_PUSH=1 bash backup.sh`.
6. For every night, use `templates/com.example.brain-vault.plist`. For the watchdog, copy `templates/watchdog.yml` into the vault as `.github/workflows/watchdog.yml`.

</details>

**Good to know:** git-crypt hides what is in a file, not its name. Files over 50 MB are skipped.

## How I built it

I decided what had to be protected, what should stop a run, and how a restore should work. I wrote the code with [Claude Code](https://claude.com/claude-code) as my pair programmer. My own copy has run since October 2026.

This repo is the public version of the tool, with made-up data and none of my files.

## Credits

[git-crypt](https://github.com/AGWA/git-crypt) does the encryption and [gitleaks](https://github.com/gitleaks/gitleaks) does the secret scan.

---

Built by **Ethan Yap** · UC Davis · [LinkedIn](https://www.linkedin.com/in/ethan-yap-827a45346/)
