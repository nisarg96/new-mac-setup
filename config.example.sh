# shellcheck shell=bash disable=SC2034
# Template for config.sh, the private settings read by both scripts.
# Copy it to config.sh and edit. config.sh is git-ignored. Leave a list empty to skip it.

# Third-party taps: "<user>/<repo>", plus the git URL if the repo is not named homebrew-<repo>.
BREW_TAPS=()
BREW_FORMULAE=(git gh git-lfs node uv mas zsh-autosuggestions)
BREW_CASKS=(visual-studio-code iterm2)
# "<App Store ID>:<name>"
MAS_APPS=("497799835:Xcode")
PYTHON_VERSIONS=(3.13)
NPM_GLOBALS=(typescript)
ANDROID_PACKAGES=()

VSCODE_EXTENSIONS=(esbenp.prettier-vscode)

# Arguments for `defaults write`, one setting per line. Values cannot contain spaces.
MACOS_DEFAULTS=(
  "com.apple.dock autohide -bool true"
)

MARKETPLACE_SOURCES=(anthropics/claude-plugins-official)
CLAUDE_PLUGINS=()
# Merged into ~/.claude/settings.json on every run. Must be valid JSON. An export already
# brings your own settings.json, so this is only for values you want to change.
CLAUDE_SETTINGS='{}'
# Extra profile folders used with CLAUDE_CONFIG_DIR, such as .claude-second. They get links
# to the settings, skills and history in ~/.claude.
CLAUDE_PROFILES=()

# More files or folders to export, relative to the home folder. Never list login files.
EXTRA_PATHS=()
# Folders in ~/.claude/skills that another tool installs, so they are not exported.
SKIP_SKILLS=()

# Extra reminders printed at the end of the run.
MANUAL_STEPS=()
