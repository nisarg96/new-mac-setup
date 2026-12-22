#!/usr/bin/env bash
# Copies this Mac's shell, git, editor and AI tool settings into this folder, next to the scripts.
# Usage: bash export-from-this-mac.sh
# Then copy the whole folder to the new Mac and run setup-new-mac.sh there.
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXPORT_HOME="${SCRIPT_DIR:?}/home"
EXPORT_ID_FILE="$SCRIPT_DIR/.export-id"
ITERM_DOMAIN="com.googlecode.iterm2"
MAC_ID="$(ioreg -rd1 -c IOPlatformExpertDevice | awk -F'"' '/IOPlatformUUID/ {print $4}')"

# What to copy, relative to the home folder. Anything this Mac does not have is skipped.
# List files one by one, never a whole tool folder: logins, tokens and history sit next to
# the settings. Add your own in EXTRA_PATHS in config.sh.
APP_SUPPORT="Library/Application Support"
CONFIG_PATHS=(
  .zshrc .zprofile .gitconfig .gitignore_global
  # VS Code, with its MCP servers and Copilot prompts
  "$APP_SUPPORT/Code/User"/{settings.json,keybindings.json,mcp.json,snippets,prompts}
  # Claude Code and the Claude desktop app
  .claude/{settings.json,CLAUDE.md,keybindings.json,rules,agents,commands,hooks,output-styles,skills}
  "$APP_SUPPORT/Claude/claude_desktop_config.json"
  # Codex
  .codex/{config.toml,AGENTS.md,AGENTS.override.md,hooks.json,hooks,rules,prompts,agents,skills}
  # Cursor
  .cursor/{mcp.json,permissions.json,hooks.json,hooks,rules,agents,commands,skills}
  "$APP_SUPPORT/Cursor/User"/{settings.json,keybindings.json,snippets}
  # GitHub Copilot CLI
  .copilot/{settings.json,mcp-config.json,copilot-instructions.md,instructions,agents,skills,hooks}
  # Continue
  .continue/{config.yaml,config.json,config.ts,.continuerc.json,.continueignore,rules,prompts}
  # OpenCode
  .config/opencode/{opencode.json,AGENTS.md,agents,commands,plugins,skills,themes,tools}
  # Skills shared between agents
  .agents/{skills,.skill-lock.json}
)

# Left out of those folders: what the tools bring back themselves, secrets, git history and junk.
EXCLUDES=(
  --exclude=/.claude/skills/synced --exclude=/.claude/skills/.trash
  --exclude=/.codex/skills/.system --exclude=.env
  --exclude=.git --exclude=node_modules --exclude=.DS_Store --exclude='*.swp'
)

stop() {
  echo "$*" >&2
  exit 1
}

# config.sh is optional here. It may set EXTRA_PATHS and SKIP_SKILLS.
load_config() {
  if [[ ! -f "$SCRIPT_DIR/config.sh" ]]; then return; fi
  # shellcheck source=config.example.sh
  source "$SCRIPT_DIR/config.sh" || stop "Could not load config.sh. Fix the error above and re-run."
}

check_destination() {
  if [[ "$SCRIPT_DIR" -ef "$HOME" ]]; then
    stop "Move these scripts into their own folder first, for example on the Desktop."
  fi
  local exported_by=""
  if [[ -f "$EXPORT_ID_FILE" ]]; then read -r exported_by _ <"$EXPORT_ID_FILE"; fi
  if [[ -n "$exported_by" && "$exported_by" != "$MAC_ID" ]]; then
    stop "This folder holds the export of another Mac. To replace it, delete home/ and .export-id first."
  fi
}

export_home() {
  echo "== config files"
  local path skill mode excludes=("${EXCLUDES[@]}")
  for skill in "${SKIP_SKILLS[@]}"; do excludes+=("--exclude=/.claude/skills/$skill"); done
  rm -rf "$EXPORT_HOME" "$EXPORT_ID_FILE"
  mkdir "$EXPORT_HOME" || stop "Could not create $EXPORT_HOME."
  for path in "${EXTRA_PATHS[@]}"; do
    if [[ ! -e "$HOME/$path" ]]; then echo "  WARNING: ~/$path from EXTRA_PATHS does not exist"; fi
  done
  for path in "${CONFIG_PATHS[@]}" "${EXTRA_PATHS[@]}"; do
    if [[ ! -e "$HOME/$path" ]]; then continue; fi
    # R keeps the path below the home folder. L copies the file behind a link, for example into
    # a dotfiles folder. It is only used for a listed file, because links inside a folder could
    # pull in files from anywhere.
    mode=-aR
    if [[ -L "$HOME/$path" && -f "$HOME/$path" ]]; then
      mode=-aRL
    elif [[ -L "$HOME/$path" ]]; then
      echo "  WARNING: ~/$path is a link, so only the link is copied. List its folder in EXTRA_PATHS."
    fi
    (cd "$HOME" && rsync "$mode" "${excludes[@]}" "$path" "$EXPORT_HOME/") \
      || stop "Could not copy all of ~/$path. The export is incomplete; fix the error above and re-run."
    echo "  ~/$path"
  done
}

export_iterm() {
  echo "== iTerm2"
  local folder="${SCRIPT_DIR:?}/iterm2"
  rm -rf "$folder"
  # Checked first, because exporting settings that do not exist succeeds with an empty file.
  if ! defaults read "$ITERM_DOMAIN" >/dev/null 2>&1; then
    echo "  no iTerm2 settings on this Mac"
    return
  fi
  # Writing to stdout gives XML, which the secret scan can read.
  if ! mkdir "$folder" || ! defaults export "$ITERM_DOMAIN" - >"$folder/$ITERM_DOMAIN.plist"; then
    stop "Could not export the iTerm2 settings."
  fi
  echo "  preferences"
}

export_brew_list() {
  if ! command -v brew >/dev/null 2>&1; then return; fi
  echo "== Homebrew"
  if brew bundle dump --file="$SCRIPT_DIR/Brewfile" --force >/dev/null 2>&1; then
    echo "  Brewfile (for reference; the setup reads its lists from config.sh)"
  else
    echo "  WARNING: 'brew bundle dump' failed, so the Brewfile is missing or old"
  fi
}

# Flag likely secrets in the copies, so they can be reviewed before the folder is moved.
scan_export() {
  echo "== secret scan"
  local item targets=() hits status quote="[\"']" name="(api[_-]?key|secret|passw(or)?d|credential)"
  for item in home iterm2 Brewfile; do
    if [[ -e "$SCRIPT_DIR/$item" ]]; then targets+=("$item"); fi
  done
  hits="$(cd "$SCRIPT_DIR" && grep -rEIil \
    -e 'gh[pousr]_[A-Za-z0-9]{20,}' \
    -e 'github_pat_[A-Za-z0-9_]{20,}' \
    -e 'glpat-[A-Za-z0-9_-]{20,}' \
    -e 'AIza[0-9A-Za-z_-]{35}' \
    -e 'sk-[A-Za-z0-9_-]{20,}' \
    -e 'AKIA[0-9A-Z]{16}' \
    -e 'xox[baprs]-[A-Za-z0-9-]{10,}' \
    -e 'BEGIN [A-Z ]*PRIVATE KEY' \
    -e '[sr]k_(live|test)_[A-Za-z0-9]{10,}' \
    -e '[a-z][a-z0-9+.-]*://[^/[:space:]:@]+:[^/[:space:]@]+@' \
    -e "authorization$quote?[[:space:]]*[=:][[:space:]]*$quote?(basic|bearer|token)[[:space:]]+[A-Za-z0-9]" \
    -e "[A-Za-z0-9]_key$quote?[[:space:]]*[=:]" \
    -e "${name}[A-Za-z0-9_-]*$quote?[[:space:]]*[=:]" \
    -e "token[A-Za-z0-9_-]*$quote?[[:space:]]*[=:][[:space:]]*(${quote}[^\"']|[0-9]*[^][:space:]0-9,}\"'])" \
    -e "--[a-z0-9-]*(${name}|token)[a-z0-9-]*(${quote}[[:space:]]*,|[[:space:]]+[^-[:space:]])" \
    -e '<key>[^<]*(api[ _-]?key|secret|token|passw(or)?d|credential)[^<]*</key>' \
    "${targets[@]}")"
  status=$?
  if [[ -n "$hits" ]]; then
    echo "WARNING: possible secrets in these files. Review or remove them before moving the folder:"
    printf '%s\n' "$hits" | sed 's/^/  /'
  fi
  # grep exits 1 for "no match"; anything higher means some files were not scanned.
  if (( status > 1 )); then
    echo "WARNING: secret scan failed (grep exit $status). Treat the export as unscanned."
  elif [[ -z "$hits" ]]; then
    echo "  nothing suspicious found"
  fi
}

main() {
  load_config
  check_destination
  export_home
  export_iterm
  export_brew_list
  # The setup restores each export once and uses this line to tell them apart.
  printf '%s %s\n' "$MAC_ID" "$(date +%Y-%m-%dT%H:%M:%S)" >"$EXPORT_ID_FILE"
  scan_export
  echo
  echo "Not copied on purpose: login files (GitHub, Claude, Codex, Copilot, Azure), SSH keys, the"
  echo "Keychain, and shell and chat history. Sign in again on the new Mac."
  echo "MCP server settings are copied and can contain keys. The scan only knows common forms."
  echo "Exported into: $SCRIPT_DIR"
}

main "$@"
