#!/usr/bin/env bash
# Bootstrap a new Apple Silicon Mac: tools, CLIs, Claude Code plugins, configs, logins.
# Usage: bash setup-new-mac.sh [--dry-run]
# Re-runnable: installed tools are skipped, and an export is restored only once. A file is
# backed up (.bak.<timestamp>) before it is replaced. Logins are interactive.
# Note: no `set -u`, because macOS ships bash 3.2 where empty arrays trip it.
set -o pipefail

DRY_RUN=0
LOG_FILE="$HOME/setup-new-mac.log"
BREW_PREFIX="/opt/homebrew"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESTORED_MARK="$HOME/.config/new-mac-setup/restored-export"
BACKUP_SUFFIX=".bak.$(date +%Y%m%d%H%M%S)"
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

# write_if_missing <file>: create it from stdin, unless it is already there.
write_if_missing() {
  if [[ -e "$1" ]]; then
    log "    kept $1"
  elif (( DRY_RUN )); then
    log "[dry-run] write $1"
  elif cat >"$1"; then
    log "    wrote $1"
  else
    fail "write $1"
  fi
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
  if (( ! DRY_RUN )) && ! command -v mas >/dev/null 2>&1; then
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
  # Before Oh My Zsh, because its installer adds its own .zshrc when there is none.
  write_if_missing "$HOME/.zshrc" <<'EOF'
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
  write_if_missing "$HOME/.zprofile" <<'EOF'
eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="$HOME/.local/bin:$PATH"
EOF
  if [[ -f "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]]; then
    log "    Oh My Zsh present"
  else
    run_installer https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh RUNZSH=no CHSH=no KEEP_ZSHRC=yes
  fi
}

# ask_git_value <key> <default>: ask for a global git value, unless it is already set.
ask_git_value() {
  local value
  # On a fresh Mac any git command opens a dialog to install the Command Line Tools.
  if (( DRY_RUN )); then
    log "[dry-run] ask for git $1, unless it is set"
    return
  fi
  if git config --global "$1" >/dev/null 2>&1; then return; fi
  value="$(ask "Git $1" "$2")"
  if [[ -n "$value" ]]; then
    run git config --global "$1" "$value"
  else
    MANUAL+=("Git: set $1 with: git config --global $1 <value>")
  fi
}

setup_git() {
  step "Git"
  ask_git_value user.name "$(id -F 2>/dev/null)"
  ask_git_value user.email ""
  if [[ -f "$HOME/.gitignore_global" ]]; then
    run git config --global core.excludesfile "$HOME/.gitignore_global"
  fi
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
  if (( ! DRY_RUN )) && [[ ! -d /Applications/Xcode.app ]]; then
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

# Merge CLAUDE_SETTINGS and the plugin list into ~/.claude/settings.json and keep the rest.
# Prints a reminder when hooks or the status line start a script that is not on this Mac yet.
# They stay in the file: a hook can be a safety check, and it works once its script is there.
merge_claude_settings() {
  python3 - "$HOME" "$BREW_PREFIX" "$BACKUP_SUFFIX" "$CLAUDE_SETTINGS" "$@" <<'PY'
import json, os, re, shlex, shutil, sys

home, brew_prefix, backup_suffix, settings, *plugins = sys.argv[1:]
preferences = json.loads(settings or "{}")
path = os.path.realpath(os.path.join(home, ".claude", "settings.json"))
saved = {}
if os.path.exists(path):
    with open(path) as f:
        saved = json.load(f)

# Homebrew's Cellar paths contain a version number, so they break on the next Mac or upgrade.
cellar = re.escape(brew_prefix) + r"/Cellar/[^/\"]+/[^/\"]+/bin/"
cfg = json.loads(re.sub(cellar, brew_prefix + "/bin/", json.dumps(saved)))

RUNNERS = {"bash", "sh", "zsh", "node", "bun", "python3", "ruby"}


def missing_script(entry):
    """The program or script that a hook or status line starts, if it is not on this Mac."""
    lexer = shlex.shlex(entry.get("command", ""), posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    try:
        words = list(lexer)
    except ValueError:  # an unfinished quote, so there is no telling
        return None
    for before, word in zip([""] + words, words):
        started = before in ("", "&&", "||", "|", ";") or os.path.basename(before) in RUNNERS
        if started and word.startswith(("/", "~/")) and not os.path.exists(os.path.expanduser(word)):
            return word
    return None


hooks = [hook for groups in cfg.get("hooks", {}).values() for group in groups for hook in group["hooks"]]
missing = sorted({missing_script(entry) for entry in [*hooks, cfg.get("statusLine", {})]} - {None})

# Combine permission rules from both files so neither side's rules are dropped.
saved_perms = cfg.get("permissions", {})
new_perms = preferences.pop("permissions", {})
rules = {k: sorted({*saved_perms.get(k, []), *new_perms.get(k, [])})
         for k in ("allow", "ask", "deny") if k in saved_perms or k in new_perms}
perms = {**saved_perms, **new_perms, **rules}
new_plugins = preferences.pop("enabledPlugins", {})
# String rules cannot cover every git form. Server-side branch protection is the real control.
deny = set(perms.get("deny", [])) | {
    "Bash(git push --force:*)",
    "Bash(git push -f:*)",
    "Bash(git push * --force*)",
    "Bash(git push * -f*)",
    "Bash(git push -uf*)",
    "Bash(git push * -uf*)",
    "Bash(git push *+*)",
    "Bash(git push *--force*)",
}
cfg.update({
    **preferences,
    "permissions": {**perms, "deny": sorted(deny)},
    "enabledPlugins": {**cfg.get("enabledPlugins", {}), **{p: True for p in plugins}, **new_plugins},
})

if cfg != saved:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(cfg, f, indent=2)
    if saved:
        # Restoring the export may already have backed up the original under this name.
        if not os.path.exists(path + backup_suffix):
            shutil.copy2(path, path + backup_suffix)
        shutil.copymode(path, tmp)
    os.replace(tmp, path)
if missing:
    print("Claude Code: hooks or the status line show errors until these scripts exist, so set up "
          "the tools they belong to: " + ", ".join(missing))
PY
}

# Extra profiles are folders used with CLAUDE_CONFIG_DIR. Links give them the settings, skills
# and history of the main profile; each one keeps its own login and plugins.
link_claude_profiles() {
  local profile item
  for profile in "${CLAUDE_PROFILES[@]}"; do
    run mkdir -p "$HOME/$profile" "$HOME/.claude/projects"
    for item in settings.json CLAUDE.md agents commands hooks skills projects history.jsonl; do
      if [[ -e "$HOME/$profile/$item" || -L "$HOME/$profile/$item" ]]; then continue; fi
      run ln -s "$HOME/.claude/$item" "$HOME/$profile/$item"
    done
  done
}

setup_claude() {
  step "Claude marketplaces"
  local src plugin reminder
  for src in "${MARKETPLACE_SOURCES[@]}"; do run claude plugin marketplace add "$src"; done
  step "Claude plugins"
  for plugin in "${CLAUDE_PLUGINS[@]}"; do run claude plugin install -y "$plugin"; done
  step "Claude settings"
  if (( DRY_RUN )); then
    log "[dry-run] merge ~/.claude/settings.json"
  elif reminder="$(merge_claude_settings "${CLAUDE_PLUGINS[@]}" 2>>"$LOG_FILE")"; then
    log "    merged ~/.claude/settings.json"
    if [[ -n "$reminder" ]]; then MANUAL+=("$reminder"); fi
  else
    fail "merge ~/.claude/settings.json"
  fi
  link_claude_profiles
}

# Per-tool config that depends on a tool being present (run after installs).
setup_tool_config() {
  step "Tool config"
  if (( DRY_RUN )) || command -v gh >/dev/null 2>&1; then
    run gh config set git_protocol https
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
  for c in brew git gh node npm uv bun ruby claude codex az code mas; do check_cmd "$c"; done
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

restore_iterm() {
  local domain="com.googlecode.iterm2"
  local plist="$SCRIPT_DIR/iterm2/$domain.plist"
  if [[ ! -f "$plist" ]]; then return; fi
  if defaults read "$domain" >/dev/null 2>&1; then
    run defaults export "$domain" "$HOME/$domain.plist$BACKUP_SUFFIX" || return
  fi
  run defaults import "$domain" "$plist"
}

# Folders of the export that are links on this Mac. rsync would replace such a link with a real
# folder, and everything else behind the link would drop out of sight.
linked_folders() {
  local folder
  (cd "$SCRIPT_DIR/home" && find . -mindepth 1 -type d) | while IFS= read -r folder; do
    if [[ -L "$HOME/$folder" ]]; then printf '  ~/%s' "${folder#./}"; fi
  done
}

# Copy the files exported from the old Mac (export-from-this-mac.sh) into this home folder.
# Each export is restored once, so a later run does not undo changes made on this Mac.
restore_export() {
  step "Restore exported config"
  local export_home="$SCRIPT_DIR/home" export_id="$SCRIPT_DIR/.export-id" linked
  if [[ ! -f "$export_id" ]]; then
    if [[ -d "$export_home" ]]; then
      fail "restore home/: .export-id is missing. Export again, or copy the whole folder with its hidden files"
    else
      log "    no export next to this script; skipping"
    fi
    return
  fi
  if cmp -s "$export_id" "$RESTORED_MARK"; then
    log "    already restored; to repeat it, delete $RESTORED_MARK"
    return
  fi
  linked="$(linked_folders)"
  if [[ -n "$linked" ]]; then
    fail "restore home/: these folders are links on this Mac, so move them away first:$linked"
    return
  fi
  if (( DRY_RUN )); then
    log "[dry-run] copy into $HOME:"
    log "$(rsync -rlcni --exclude=.DS_Store "$export_home/" "$HOME/" | sed -n 's/^[>c][fL][^ ]* /      /p')"
    return
  fi
  local copied=1
  run rsync -rlc --exclude=.DS_Store --backup --suffix="$BACKUP_SUFFIX" "$export_home/" "$HOME/" || copied=0
  # The files are private, and a USB stick does not keep their permissions.
  if ! (cd "$export_home" && find . -type f ! -name .DS_Store -print0) \
    | (cd "$HOME" && xargs -0 chmod go-rwx) 2>>"$LOG_FILE"; then
    fail "make the restored files private"
    copied=0
  fi
  if (( ! copied )); then return; fi
  restore_iterm || return
  run mkdir -p "$(dirname "$RESTORED_MARK")" && run cp "$export_id" "$RESTORED_MARK"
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
  # First of the config steps: the ones after it only fill in what the export does not have.
  restore_export
  setup_shell
  setup_git
  setup_vscode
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
