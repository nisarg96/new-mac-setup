# New Mac Setup: macOS bootstrap script for Apple Silicon

[![platform](https://img.shields.io/badge/platform-macOS-black)](#requirements)
[![chip](https://img.shields.io/badge/chip-Apple%20Silicon-blue)](#requirements)
[![shell](https://img.shields.io/badge/shell-bash-green)](#quick-start)

**One bash script to set up a new Mac the way your current Mac is set up.** It installs
Homebrew packages, apps and CLIs, restores your zsh, git, VS Code and iTerm2 config,
installs Claude Code plugins and settings, applies macOS defaults, and walks you through
logins. A companion script exports the config from your current Mac, so nothing is typed
twice.

Use it to:

- set up a new MacBook or Mac mini in one run
- clone your developer environment onto a second machine
- rebuild a Mac after a reinstall
- keep a reproducible Homebrew, zsh and VS Code setup

## Features

- **Homebrew bootstrap:** installs Homebrew, taps, formulae, casks and Mac App Store apps.
- **Developer tools:** Node, Python via uv, Bun, Java, Ruby, Android SDK, Xcode setup.
- **Shell:** Oh My Zsh, `.zshrc`, `.zprofile`, zsh autosuggestions, PATH and env vars.
- **Git:** `.gitconfig` with GitHub CLI credential helper, Git LFS, global gitignore.
- **Editors:** VS Code extensions and settings, keybindings and snippets.
- **Terminal:** iTerm2 preferences restored from an export.
- **Claude Code:** CLI install, marketplaces, plugins, `CLAUDE.md`, rules, agents.
- **macOS defaults:** any `defaults write` settings you list, such as Dock and Finder.
- **Private by default:** your app list, plugins and preferences live in a git-ignored `config.sh`.
- **Logins:** interactive GitHub CLI, Claude Code, Codex and Azure sign-in, each skipped if already done.
- **Safe to re-run:** each step checks state first. Replaced files are backed up as `*.bak.<timestamp>`.
- **Dry run:** `--dry-run` prints every step and changes nothing.
- **No secrets copied:** tokens, auth files, SSH keys, history and Keychain are excluded.

## Requirements

- Apple Silicon Mac (M1, M2, M3 or M4) on macOS
- Internet connection
- Your Apple ID, for the App Store and Xcode steps
- A GitHub account, for `gh` login

## Quick start

**1. On your current Mac**, create your private `config.sh`, list the apps and settings you want in it, then export your config into this folder:

```bash
cp -n config.example.sh config.sh   # then edit config.sh
bash export-from-this-mac.sh
```

It copies only what is needed and prints a secret scan. Review anything it flags.

**2. Copy the folder** to the new Mac with AirDrop or a USB drive. The exported config is not in git, so copy the folder itself, not a clone.

**3. On the new Mac**, preview, then run:

```bash
bash setup-new-mac.sh --dry-run   # shows every step, changes nothing
bash setup-new-mac.sh             # runs the setup
```

Logs go to `~/setup-new-mac.log`.

## Files

| File | Purpose |
|------|---------|
| `setup-new-mac.sh` | Installs and configures the new Mac. Run this on the new machine. |
| `export-from-this-mac.sh` | Copies the non-secret config from the current Mac. Run this first. |
| `.zshrc`, `.zprofile`, `.gitignore_global` | Shell and git ignore config, created by the export |
| `claude/` | Claude Code `CLAUDE.md`, rules, agents and plugin list |
| `vscode/` | VS Code `settings.json`, `keybindings.json` and snippets |
| `iterm2/` | iTerm2 preferences as an XML plist |
| `Brewfile` | Reference list of Homebrew packages from the current Mac |
| `config.example.sh` | Template for `config.sh` |
| `config.sh` | Your private app list, plugins and preferences. You create it; git ignores it. |

The exported files (`.zshrc`, `.zprofile`, `.gitignore_global`, `claude/`, `vscode/`, `iterm2/`, `Brewfile`) are created on your Mac by the export and listed in `.gitignore`. They are never pushed.

## What is not copied

These stay on the old Mac. You sign in again on the new one:

- GitHub token (`~/.config/gh/hosts.yml`)
- Claude account state (`~/.claude.json`) and OAuth tokens
- Codex and Azure logins
- SSH private keys
- Claude and shell history
- Other tool configs under `~/.config`, which may hold API keys
- macOS Keychain

## Manual steps

The script cannot automate these, so it lists them at the end of the run:

- Sign in to the App Store, Apple ID and iCloud, then re-run for App Store apps
- Xcode: sign in with your Apple ID and add simulator runtimes
- Android: open Android Studio once so the SDK tools exist, then re-run
- Sign in to your other apps on first launch
- Grant Accessibility, Screen Recording and Full Disk Access when macOS asks
- Anything you add to `MANUAL_STEPS` in `config.sh`

## FAQ

**Does this work on Intel Macs?**
The script assumes Apple Silicon paths under `/opt/homebrew`. It warns on Intel but has not been tested there.

**Will it overwrite my existing config?**
No. Each file is backed up before it is replaced, with a `.bak.<timestamp>` suffix.

**Can I run it more than once?**
Yes. Each step checks what is already installed or configured before it changes anything.

**Is it safe to publish my config?**
The export skips credentials and personal data, and scans the copied files for common token patterns. Still review the export before you push it anywhere.

**How do I preview what it will do?**
Run `bash setup-new-mac.sh --dry-run`. It prints each command and writes nothing.

**Where are the logs?**
In `~/setup-new-mac.log`.

## Notes

- The exported `.zshrc` and Claude settings use `/Users/<username>` paths. They work when the new Mac has the same username.
- The scripts were tested with dry runs on the source Mac. A full run on a fresh Mac has not been tested yet. Open an issue if you hit a problem.

## License

MIT. See [LICENSE](LICENSE).

## Keywords

macOS setup script, new Mac setup, Apple Silicon Mac setup, Homebrew bootstrap, Brewfile alternative, dotfiles export, zsh configuration, Oh My Zsh, VS Code settings sync, iTerm2 preferences, Claude Code plugins, developer machine setup, macOS developer environment, Android SDK setup, Xcode setup, bash automation
