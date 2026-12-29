# PR Confetti

Confetti on your screens when one of your GitHub pull requests is approved.
A small macOS background process: no Dock icon, no menu, no windows of its own.

## Install

Needs macOS, the Xcode command line tools (`xcode-select --install`) and a
logged-in [GitHub CLI](https://cli.github.com) (`brew install gh && gh auth login`).

```bash
gh repo clone amitde69/pr-confetti && ./pr-confetti/install.sh
```

It builds on your machine, starts now and at every login, and throws one burst
to show it works. It watches the pull requests of whoever `gh` is logged in as.

macOS announces a new login item with an "App Background Activity" notice. To
skip the login item, and so the notice, install with:

```bash
./pr-confetti/install.sh --no-login
```

It then runs only until you log out or restart.

## Use

```bash
pkill -USR1 -x pr-confetti                   # fire confetti now
tail -f ~/Library/Logs/pr-confetti.log       # see what it is doing
```

It checks GitHub every 2 minutes and only celebrates approvals submitted after
its first run.

**Update:** `git -C pr-confetti pull && ./pr-confetti/install.sh`

**Uninstall:** `./pr-confetti/install.sh --uninstall`

## Develop

```bash
swiftc -O main.swift -o pr-confetti && ./pr-confetti --self-test && ./pr-confetti --check
```
