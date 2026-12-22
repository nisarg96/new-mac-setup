# New Mac Setup: macOS bootstrap script for Apple Silicon

[![platform](https://img.shields.io/badge/platform-macOS-black)](#requirements)
[![chip](https://img.shields.io/badge/chip-Apple%20Silicon-blue)](#requirements)
[![shell](https://img.shields.io/badge/shell-bash-green)](#quick-start)

**One bash script to set up a new Mac the way your current Mac is set up.** It installs
Homebrew packages, apps and CLIs, restores your zsh, git, VS Code and iTerm2 config, copies
the settings of your AI coding tools (Claude Code, Codex, Cursor, GitHub Copilot, Continue,
OpenCode), applies macOS defaults, and walks you through logins. A companion script exports
the config from your current Mac, so nothing is typed twice.

Use it to:

- set up a new MacBook or Mac mini in one run
- clone your developer environment onto a second machine
- move your AI tool settings, MCP servers, rules and skills to another Mac
- rebuild a Mac after a reinstall

## Features

- **Homebrew bootstrap:** installs Homebrew, taps, formulae, casks and Mac App Store apps.
- **Developer tools:** the ones you list, such as Node, Python via uv, Bun, Java, Ruby and the Android SDK, plus Xcode setup.
- **AI coding tools:** settings, MCP servers, instructions, rules, agents and skills. See [AI tools](#ai-tools).
- **Claude Code:** installs the CLI, marketplaces and plugins, and merges your settings.
- **Shell and git:** Oh My Zsh, `.zshrc`, `.zprofile`, `.gitconfig`, global gitignore, Git LFS.
- **Editors and terminal:** VS Code extensions, settings, keybindings and snippets, and iTerm2 preferences.
- **macOS defaults:** any `defaults write` settings you list, such as Dock and Finder.
- **Logins:** interactive GitHub CLI, Claude Code, Codex and Azure sign-in, each skipped if already done.
- **Private by default:** git ignores everything except the scripts, the template and the docs.
- **Safe to re-run:** installed tools are skipped, and each export is restored only once, so later edits to those files stay. The lists in `config.sh` are applied on every run.
- **Backups:** a file that the export replaces is first saved as `<name>.bak.<timestamp>`.
- **Dry run:** `--dry-run` prints the steps and changes nothing.

## Requirements

- A Mac with Apple Silicon. The script stops on Intel.
- Internet connection
- Your Apple ID, for the App Store and Xcode steps
- A GitHub account, for `gh` login

## Quick start

**1. On your current Mac**, create your private `config.sh`, list the apps and settings you want in it, then export your config into this folder:

```bash
cp -n config.example.sh config.sh   # then edit config.sh
bash export-from-this-mac.sh
```

It lists what it copied and prints a secret scan. Review anything it flags.

**2. Copy the whole folder** to the new Mac with AirDrop or a USB drive. It contains hidden files, so copy the folder itself, not the files in it. The exported config is not in git, so a clone is not enough.

**3. On the new Mac**, sign in to the App Store app, preview, then run:

```bash
bash setup-new-mac.sh --dry-run   # shows the steps, changes nothing
bash setup-new-mac.sh             # runs the setup
```

The run asks for your password, a few questions and your logins, and ends with a list of failed steps and manual steps. Details go to `~/setup-new-mac.log`. If something failed, fix it and run the script again.

## AI tools

The export copies these files when they exist. Tools you do not have are skipped.

| Tool | What is copied |
|------|----------------|
| Claude Code | `settings.json`, `CLAUDE.md`, keybindings, rules, agents, commands, hooks, output styles, skills |
| Claude desktop | `claude_desktop_config.json` |
| Codex | `config.toml`, `AGENTS.md`, hooks, rules, prompts, agents, your own skills |
| Cursor | editor settings, keybindings, snippets, `mcp.json`, permissions, hooks, rules, agents, commands, skills |
| GitHub Copilot | CLI settings, `mcp-config.json`, instructions, agents, skills, hooks, and prompts in VS Code |
| VS Code | `mcp.json`, next to the normal settings |
| Continue | `config.yaml` or `config.json`, `config.ts`, ignore file, rules, prompts |
| OpenCode | `opencode.json`, `AGENTS.md`, agents, commands, plugins, skills, themes, tools |
| Shared skills | `~/.agents/skills` |

- **Another tool:** add its settings file to `EXTRA_PATHS` in `config.sh`.
- **Apps are separate:** the export copies settings, not apps. List the app itself in `BREW_CASKS` or `NPM_GLOBALS`.
- **Plugins:** Claude Code plugins are installed from the lists in `config.sh`. Plugins of other tools are not.
- **Hooks:** if a Claude Code hook starts a script that is not on the new Mac yet, the run ends with a reminder that names it.
- **Force pushes:** the setup adds rules to the Claude Code settings that block `git push --force`.
- **MCP servers can contain keys.** Those files are copied as they are. Check them before you move the folder.

## Files

| File | Purpose |
|------|---------|
| `setup-new-mac.sh` | Installs and configures the new Mac. Run this on the new machine. |
| `export-from-this-mac.sh` | Copies the config from the current Mac. Run this first. |
| `config.example.sh` | Template for `config.sh` |
| `config.sh` | Your private app list, plugins and preferences. You create it. |
| `home/` | Created by the export: the copied files, in the same places as in your home folder |
| `iterm2/` | Created by the export: iTerm2 preferences as an XML plist |
| `Brewfile` | Created by the export: a list of this Mac's Homebrew packages, for reference |
| `.export-id` | Created by the export: tells the setup which export it already restored |

`.gitignore` is an allowlist, so `config.sh` and everything the export creates stay on your Mac.

## What is not copied

These stay on the old Mac. You sign in again on the new one:

- GitHub token (`~/.config/gh/hosts.yml`)
- Claude account state (`~/.claude.json`), including MCP servers added with `claude mcp add`
- Codex, Copilot and Azure logins
- SSH private keys and the macOS Keychain
- `.env` files inside the copied folders
- Shell history, AI chat history and memories

## Manual steps

The script cannot automate these, so it lists them at the end of the run:

- Sign in to your Apple ID and iCloud
- Xcode: sign in with your Apple ID and add simulator runtimes
- Grant Accessibility, Screen Recording and Full Disk Access when macOS asks
- Anything you add to `MANUAL_STEPS` in `config.sh`

## FAQ

**Will it overwrite my existing config?**
A file from the export replaces the one on the new Mac, and the old one is saved next to it as `<name>.bak.<timestamp>`. Other files stay as they are, except that the setup adds its own entries to `~/.gitconfig` and `~/.claude/settings.json`.

**Can I run it more than once?**
Yes. Installed tools are skipped and an export is not restored a second time. To restore it again, delete `~/.config/new-mac-setup/restored-export`, or make a new export.

**Is it safe to publish my config?**
The export skips login files and scans the copies for common token patterns, but no scan finds everything. Keep `config.sh` and the exported files private.

**How do I preview what it will do?**
Run `bash setup-new-mac.sh --dry-run`. It prints each command and writes nothing.

**Does this work on Intel Macs?**
No. The paths assume Homebrew in `/opt/homebrew`.

## Notes

- Some settings contain `/Users/<username>` paths. They work when the new Mac has the same username.
- The setup was tested with stub commands, and a real export was restored into an empty folder. A full run on a fresh Mac has not been tested yet. Open an issue if you hit a problem.

## License

MIT. See [LICENSE](LICENSE).

## Keywords

macOS setup script, new Mac setup, Apple Silicon Mac setup, Homebrew bootstrap, Brewfile alternative, dotfiles export, zsh configuration, Oh My Zsh, VS Code settings, iTerm2 preferences, Claude Code settings and plugins, Codex config, Cursor settings backup, GitHub Copilot MCP config, MCP servers, AI coding tools setup, developer machine setup, macOS developer environment, Android SDK setup, Xcode setup, bash automation
