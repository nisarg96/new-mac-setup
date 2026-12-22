# Template for config.sh, the private settings read by setup-new-mac.sh.
# Copy it to config.sh and edit. config.sh is git-ignored. Leave a list empty to skip it.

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
# Merged into ~/.claude/settings.json. Must be valid JSON.
CLAUDE_SETTINGS='{"theme": "auto"}'

# Extra reminders printed at the end of the run.
MANUAL_STEPS=()
