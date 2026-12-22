#!/usr/bin/env bash
# Bootstrap a new Apple Silicon Mac: tools, CLIs, Claude Code plugins, configs, logins.
# Usage: bash setup-new-mac.sh [--dry-run]
# Re-runnable: each step checks state before changing it. Existing dotfiles are
# backed up (.bak.<timestamp>) before they are replaced. No secrets are copied;
# logins are interactive and run on this Mac.
# Note: no `set -u`, because macOS ships bash 3.2 where empty arrays trip it.
set -o pipefail

DRY_RUN=0
LOG_FILE="$HOME/setup-new-mac.log"
BREW_PREFIX="/opt/homebrew"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="$SCRIPT_DIR"
FAILED=()
MANUAL=()

# Private choices (apps, plugins, preferences) live in config.sh, which git ignores.
load_config() {
  local file="$SCRIPT_DIR/config.sh"
  if [[ ! -f "$file" ]]; then
    echo "Missing $file. Copy config.example.sh to config.sh and edit it." >&2
    exit 1
  fi
  # shellcheck source=config.example.sh
  if ! source "$file"; then
    echo "Could not load $file. Fix the error above and re-run." >&2
    exit 1
  fi
}

log() { printf '%s\n' "$*" | tee -a "$LOG_FILE"; }
step() { log ""; log "==> $*"; }

fail() {
  log "    FAILED: $*"
  FAILED+=("$*")
}

# Run a command with its output in the log, or print it in dry-run. A failure is recorded,
# not fatal. It gets no stdin, so a hidden question cannot block the run; sudo still asks
# for the password on the terminal.
run() {
  if (( DRY_RUN )); then
    log "[dry-run] $*"
    return 0
  fi
  log "    $*"
  if ! "$@" >>"$LOG_FILE" 2>&1 </dev/null; then
    fail "$*"
    return 1
  fi
}

# run_installer <url> [NAME=value ...]: download an install script, then run it with its
# output and questions on the terminal. A failed download is never run as an empty script.
run_installer() {
  local url="$1" script status=0
  shift
  if (( DRY_RUN )); then
    log "[dry-run] download and run $url"
    return 0
  fi
  script="$(mktemp)"
  if ! run curl -fsSL -o "$script" "$url"; then
    status=1
  elif ! env "$@" /bin/bash "$script"; then
    fail "installer $url"
    status=1
  fi
  rm -f "$script"
  return "$status"
}

# Ask a question on the terminal; uses the default when empty or in dry-run.
ask() {
  local answer=""
  if (( DRY_RUN )) || ! { : </dev/tty; } 2>/dev/null; then
    printf '%s' "$2"
    return
  fi
  read -r -p "$1 [$2]: " answer </dev/tty
  printf '%s' "${answer:-$2}"
}

# Read a file's new content from stdin; back up and replace only when it differs.
write_config() {
  local dest="$1" tmp
  tmp="$(mktemp)"
  cat >"$tmp"
  if [[ -f "$dest" ]] && cmp -s "$tmp" "$dest"; then
    rm -f "$tmp"
    log "    unchanged $dest"
    return
  fi
  if (( DRY_RUN )); then
    rm -f "$tmp"
    log "[dry-run] write $dest"
    return
  fi
  [[ -f "$dest" ]] && cp "$dest" "$dest.bak.$(date +%Y%m%d%H%M%S)"
  mkdir -p "$(dirname "$dest")"
  mv "$tmp" "$dest"
  log "    wrote $dest"
}

# brew_pkg <formula|cask> <name>: skip when installed, else install.
brew_pkg() {
  local kind="$1" name="$2"
  if [[ "$kind" == cask ]]; then
    brew list --cask "$name" >/dev/null 2>&1 && return 0
    run brew install --cask "$name"
  else
    brew list --formula "$name" >/dev/null 2>&1 && return 0
    run brew install "$name"
  fi
}

# login_step <label> <status cmd...> -- <login cmd...>
# Skips when the status command succeeds. Otherwise asks, then runs the login
# interactively on the terminal (output not logged, so prompts show).
login_step() {
  local label="$1" status_cmd=() login_cmd answer
  shift
  while [[ "$1" != "--" ]]; do
    status_cmd+=("$1")
    shift
  done
  shift
  login_cmd=("$@")
  if "${status_cmd[@]}" >/dev/null 2>&1; then
    log "    $label: already logged in"
    return
  fi
  if (( DRY_RUN )); then
    log "[dry-run] login $label: ${login_cmd[*]}"
    return
  fi
  if ! command -v "${login_cmd[0]}" >/dev/null 2>&1; then
    log "    $label: not installed; skipping login"
    return
  fi
  answer="$(ask "Log in to $label now? (y/n)" y)"
  if [[ "$answer" != [yY]* ]]; then
    MANUAL+=("Log in to $label later: ${login_cmd[*]}")
    return
  fi
  if ! "${login_cmd[@]}" </dev/tty; then
    fail "login $label"
  fi
}

preflight() {
  step "Preflight"
  if [[ "$(uname -m)" != "arm64" ]]; then
    log "    This script supports Apple Silicon only; this shell reports $(uname -m)."
    exit 1
  fi
}

install_homebrew() {
  step "Homebrew"
  local brew="$BREW_PREFIX/bin/brew"
  if [[ -x "$brew" ]]; then
    log "    present"
  else
    # It also installs the Command Line Tools, which bring git and python3.
    run_installer https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh
  fi
  if [[ -x "$brew" ]]; then
    eval "$("$brew" shellenv)"
  elif (( ! DRY_RUN )); then
    log "    Homebrew is missing and the later steps need it. Fix the error above, then re-run."
    exit 1
  fi
}

install_brew_packages() {
  step "Brew taps, formulae, casks"
  local tap formula cask args
  for tap in "${BREW_TAPS[@]}"; do
    # "<user>/<repo>", plus the git URL when the repository is not named homebrew-<repo>.
    read -r -a args <<<"$tap"
    # Homebrew refuses to load packages from a third-party tap until it is trusted.
    run brew tap "${args[@]}" && run brew trust --tap "${args[0]}"
  done
  for formula in "${BREW_FORMULAE[@]}"; do brew_pkg formula "$formula"; done
  for cask in "${BREW_CASKS[@]}"; do brew_pkg cask "$cask"; done
}

install_mas_apps() {
  step "App Store apps (mas)"
  if ! command -v mas >/dev/null 2>&1; then
    log "    mas missing; skipping"
    return
  fi
  if (( ${#MAS_APPS[@]} == 0 )); then
    log "    none configured; skipping"
    return
  fi
  # mas can neither sign in nor tell whether you are signed in.
  if [[ "$(ask 'Are you signed in to the App Store app? (y/n)' y)" != [yY]* ]]; then
    MANUAL+=("Sign in to the App Store app, then re-run this script to install the App Store apps")
    return
  fi
  local pair
  for pair in "${MAS_APPS[@]}"; do run mas install "${pair%%:*}"; done
}

install_languages() {
  step "Languages"
  (( ${#PYTHON_VERSIONS[@]} )) && run uv python install "${PYTHON_VERSIONS[@]}"
  (( ${#NPM_GLOBALS[@]} )) && run npm install -g "${NPM_GLOBALS[@]}"
}

install_claude_code() {
  step "Claude Code CLI"
  if command -v claude >/dev/null 2>&1; then
    log "    present"
    return
  fi
  run_installer https://claude.ai/install.sh
  export PATH="$HOME/.local/bin:$PATH"
}

setup_shell() {
  step "Oh My Zsh and shell config"
  if [[ -d "$HOME/.oh-my-zsh" ]]; then
    log "    Oh My Zsh present"
  else
    run_installer https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh RUNZSH=no CHSH=no KEEP_ZSHRC=yes
  fi
  write_config "$HOME/.zshrc" <<'EOF'
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="robbyrussell"
plugins=(git)
source "$ZSH/oh-my-zsh.sh"

export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"

if [[ -f /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
  source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
fi
EOF
  write_config "$HOME/.zprofile" <<'EOF'
eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="$HOME/.local/bin:$PATH"
EOF
}

setup_git() {
  step "Git"
  local name email
  name="$(ask 'Git user.name' "$(id -F 2>/dev/null)")"
  email="$(ask 'Git user.email' '')"
  write_config "$HOME/.gitconfig" <<EOF
[user]
    name = $name
    email = $email
[filter "lfs"]
    required = true
    clean = git-lfs clean -- %f
    smudge = git-lfs smudge -- %f
    process = git-lfs filter-process
[core]
    excludesfile = $HOME/.gitignore_global
[credential "https://github.com"]
    helper =
    helper = !$BREW_PREFIX/bin/gh auth git-credential
[credential "https://gist.github.com"]
    helper =
    helper = !$BREW_PREFIX/bin/gh auth git-credential
EOF
  run git lfs install
}

setup_vscode() {
  step "VS Code extensions"
  local code_bin="code" ext
  if ! command -v code >/dev/null 2>&1; then
    code_bin="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
  fi
  for ext in "${VSCODE_EXTENSIONS[@]}"; do run "$code_bin" --install-extension "$ext"; done
  MANUAL+=("VS Code: sign in to Settings Sync and the GitHub account if wanted")
}

setup_android_sdk() {
  step "Android SDK packages"
  if (( ${#ANDROID_PACKAGES[@]} == 0 )); then
    log "    none configured; skipping"
    return
  fi
  # Android Studio does not install sdkmanager. This cask does, and it needs Java.
  if ! brew_pkg cask android-commandlinetools || ! brew_pkg formula openjdk@17; then return; fi
  local sdk_root="$HOME/Library/Android/sdk"
  export JAVA_HOME="$BREW_PREFIX/opt/openjdk@17"
  run bash -c 'yes | sdkmanager --sdk_root="$1" --licenses' _ "$sdk_root"
  run sdkmanager --sdk_root="$sdk_root" "${ANDROID_PACKAGES[@]}"
}

setup_xcode() {
  step "Xcode"
  if [[ ! -d /Applications/Xcode.app ]]; then
    MANUAL+=("Xcode not installed: install it from the App Store, then re-run this script")
    return
  fi
  # xcodebuild fails while the Command Line Tools are the selected developer folder.
  run sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
  run sudo xcodebuild -license accept
  run sudo xcodebuild -runFirstLaunch
  MANUAL+=("Xcode: sign in with the Apple ID in Settings > Accounts, then add simulator runtimes in Settings > Platforms")
}

setup_macos_defaults() {
  step "macOS defaults"
  local setting args
  for setting in "${MACOS_DEFAULTS[@]}"; do
    read -r -a args <<<"$setting"
    run defaults write "${args[@]}"
  done
  run killall Dock
  run killall Finder
}

# Merge our keys into ~/.claude/settings.json; keep everything else as is.
merge_claude_settings() {
  python3 - "$HOME" "$BREW_PREFIX" "$CLAUDE_SETTINGS" "$@" <<'PY'
import json, os, shutil, sys, time

home, brew_prefix, settings, *plugins = sys.argv[1:]
preferences = json.loads(settings or "{}")
path = os.path.join(home, ".claude", "settings.json")
cfg = {}
if os.path.exists(path):
    with open(path) as f:
        cfg = json.load(f)
    shutil.copy(path, f"{path}.bak.{time.strftime('%Y%m%d%H%M%S')}")

# Combine permission rules from both files so neither side's rules are dropped.
saved_perms = cfg.get("permissions", {})
new_perms = preferences.pop("permissions", {})
rules = {k: sorted({*saved_perms.get(k, []), *new_perms.get(k, [])})
         for k in ("allow", "ask", "deny") if k in saved_perms or k in new_perms}
perms = {**saved_perms, **new_perms, **rules}
new_plugins = preferences.pop("enabledPlugins", {})
deny =set(perms.get("deny", [])) | {
    "Bash(git push --force:*)",
    "Bash(git push -f:*)",
    "Bash(git push * --force*)",
    "Bash(git push * -f*)",
    "Bash(git push -uf*)",
    "Bash(git push * -uf*)",
    "Bash(git push *+*)",
    "Bash(git push *--force*)",
}
# String rules cannot cover every git form. Server-side branch protection is the real control.
cfg.update({
    **preferences,
    "permissions": {**perms, "deny": sorted(deny)},
    "enabledPlugins": {**cfg.get("enabledPlugins", {}), **{p: True for p in plugins}, **new_plugins},
})

hud = os.path.join(home, ".claude", "plugins", "claude-hud", "statusline.mjs")
node = os.path.join(brew_prefix, "bin", "node")
if os.path.exists(hud):
    cfg["statusLine"] = {"type": "command", "command": f"'{node}' '{hud}'"}
else:
    print("    statusLine skipped: claude-hud statusline.mjs not found")

tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump(cfg, f, indent=2)
os.replace(tmp, path)
print("    merged " + path)
PY
}

setup_claude() {
  step "Claude marketplaces"
  local src plugin
  for src in "${MARKETPLACE_SOURCES[@]}"; do run claude plugin marketplace add "$src"; done
  step "Claude plugins"
  for plugin in "${CLAUDE_PLUGINS[@]}"; do run claude plugin install -y "$plugin"; done
  step "Claude settings"
  if (( DRY_RUN )); then
    log "[dry-run] merge ~/.claude/settings.json"
  else
    merge_claude_settings "${CLAUDE_PLUGINS[@]}" >>"$LOG_FILE" 2>&1 || FAILED+=("merge ~/.claude/settings.json")
  fi
}

# Per-tool config that depends on a tool being present (run after installs).
setup_tool_config() {
  step "Tool config"
  if command -v gh >/dev/null 2>&1; then
    run gh config set git_protocol https
  fi
  if command -v uv >/dev/null 2>&1; then
    log "    uv: no extra config"
  fi
}

# Each login is skipped when already signed in. Output is not logged so prompts show.
setup_logins() {
  step "Logins"
  login_step "GitHub CLI" gh auth status -- gh auth login
  if gh auth status >/dev/null 2>&1; then
    run gh auth setup-git
  fi
  login_step "Claude Code" claude auth status -- claude auth login
  login_step "Codex" codex login status -- codex login
  login_step "Azure CLI" az account show -- az login
  MANUAL+=(
    "Apple ID and iCloud: System Settings > Apple Account"
  )
}

check_cmd() {
  if command -v "$1" >/dev/null 2>&1; then
    log "    ok       $1"
  else
    log "    MISSING  $1"
  fi
}

verify() {
  step "Verify"
  local c
  for c in brew git gh node npm uv bun ruby java claude codex az code mas; do check_cmd "$c"; done
  run claude plugin list
}

summary() {
  step "Summary"
  local item
  if (( ${#FAILED[@]} )); then
    log "Failed steps:"
    for item in "${FAILED[@]}"; do log "  - $item"; done
  else
    log "No failed steps."
  fi
  MANUAL+=(
    "Permissions: Accessibility, Screen Recording, Full Disk Access as prompted"
    "Turn on FileVault if wanted (System Settings > Privacy & Security)"
    "Not copied on purpose: API tokens, auth files, Claude history"
    "${MANUAL_STEPS[@]}"
  )
  log "Manual steps:"
  for item in "${MANUAL[@]}"; do log "  - $item"; done
}

# restore_file <source in payload> <destination>: back up then replace when different.
restore_file() {
  if [[ ! -f "$1" ]]; then return; fi
  if (( DRY_RUN )); then
    log "[dry-run] restore $2 from payload"
    return
  fi
  write_config "$2" <"$1"
}

# restore_dir <source in payload> <destination>: back up the existing folder, then copy in.
restore_dir() {
  if [[ ! -d "$1" ]]; then return; fi
  if (( DRY_RUN )); then
    log "[dry-run] restore $2/ from payload"
    return
  fi
  [[ -e "$2" ]] && cp -R "$2" "$2.bak.$(date +%Y%m%d%H%M%S)"
  mkdir -p "$2"
  cp -R "$1/." "$2/"
  log "    restored $2/"
}

# Copy the files exported from the old Mac (export-from-this-mac.sh). Runs after the
# generated config steps, so the exported files win.
restore_payload() {
  step "Restore exported config from payload"
  if [[ ! -f "$PAYLOAD/.zshrc" && ! -d "$PAYLOAD/claude" ]]; then
    log "    no exported files next to this script; skipping"
    return
  fi
  local vscode_user="$HOME/Library/Application Support/Code/User"
  restore_file "$PAYLOAD/.zshrc" "$HOME/.zshrc"
  restore_file "$PAYLOAD/.zprofile" "$HOME/.zprofile"
  restore_file "$PAYLOAD/.gitignore_global" "$HOME/.gitignore_global"
  restore_file "$PAYLOAD/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
  restore_dir "$PAYLOAD/claude/rules" "$HOME/.claude/rules"
  restore_dir "$PAYLOAD/claude/agents" "$HOME/.claude/agents"
  restore_file "$PAYLOAD/vscode/settings.json" "$vscode_user/settings.json"
  restore_file "$PAYLOAD/vscode/keybindings.json" "$vscode_user/keybindings.json"
  restore_dir "$PAYLOAD/vscode/snippets" "$vscode_user/snippets"
  if [[ -f "$PAYLOAD/iterm2/com.googlecode.iterm2.plist" ]]; then
    run defaults import com.googlecode.iterm2 "$PAYLOAD/iterm2/com.googlecode.iterm2.plist"
  fi
}

main() {
  case "$*" in
    "") ;;
    --dry-run)
      DRY_RUN=1
      LOG_FILE=/dev/null
      ;;
    *)
      echo "Usage: bash setup-new-mac.sh [--dry-run]" >&2
      exit 2
      ;;
  esac
  load_config
  log "New Mac setup started $(date) (dry-run=$DRY_RUN)"
  preflight
  install_homebrew
  install_brew_packages
  install_mas_apps
  install_languages
  install_claude_code
  setup_shell
  setup_git
  setup_vscode
  restore_payload
  setup_android_sdk
  setup_xcode
  setup_macos_defaults
  setup_claude
  setup_tool_config
  setup_logins
  verify
  summary
  log "Log: $LOG_FILE"
  (( ${#FAILED[@]} == 0 ))
}

# Sourcing the file only defines the functions, so each one can be tested alone.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
