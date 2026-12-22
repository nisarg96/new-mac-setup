#!/usr/bin/env bash
# Copies the non-secret setup from THIS Mac into this same folder, next to the scripts.
# Usage: bash export-from-this-mac.sh
# Then copy the whole folder to the new Mac and run setup-new-mac.sh.
# Credentials, auth files, history and SSH keys are never copied (see EXCLUDED below).
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VSCODE_USER="$HOME/Library/Application Support/Code/User"
ITERM_DOMAIN="com.googlecode.iterm2"

# Everything this script creates. Only these names are cleared before each export.
OUTPUTS=(".zshrc" ".zprofile" ".gitignore_global" "claude" "vscode" "iterm2" "Brewfile")

EXCLUDED=(
  "~/.config/gh/hosts.yml (GitHub token)"
  "~/.claude.json (account state)"
  "~/.codex/auth.json (Codex login)"
  "~/.azure (Azure login)"
  "~/.ssh private keys"
  "~/.claude/history.jsonl and shell history (personal logs)"
  "Other tool configs under ~/.config (may hold tokens or API keys)"
  "~/Library/Keychains (Keychain)"
)

# copy_item <source> <destination name inside this folder>
copy_item() {
  local src="$1" dest="$SCRIPT_DIR/$2"
  if [[ ! -e "$src" ]]; then
    echo "skip (missing): $src"
    return
  fi
  mkdir -p "$(dirname "$dest")"
  cp -R "$src" "$dest"
  echo "copied: $src"
}

clear_previous_outputs() {
  local item
  for item in "${OUTPUTS[@]}"; do
    rm -rf "${SCRIPT_DIR:?}/$item"
  done
}

export_shell() {
  echo "== shell"
  copy_item "$HOME/.zshrc" ".zshrc"
  copy_item "$HOME/.zprofile" ".zprofile"
  copy_item "$HOME/.gitignore_global" ".gitignore_global"
}

export_claude() {
  echo "== claude (user-authored config only)"
  copy_item "$HOME/.claude/CLAUDE.md" "claude/CLAUDE.md"
  copy_item "$HOME/.claude/rules" "claude/rules"
  copy_item "$HOME/.claude/agents" "claude/agents"
  if command -v claude >/dev/null 2>&1; then
    mkdir -p "$SCRIPT_DIR/claude"
    claude plugin list >"$SCRIPT_DIR/claude/plugins-reference.txt" 2>&1
    echo "wrote: plugins-reference.txt (reference only; setup installs plugins itself)"
  fi
}

export_vscode() {
  echo "== vscode"
  copy_item "$VSCODE_USER/settings.json" "vscode/settings.json"
  copy_item "$VSCODE_USER/keybindings.json" "vscode/keybindings.json"
  copy_item "$VSCODE_USER/snippets" "vscode/snippets"
}

export_iterm() {
  echo "== iTerm2"
  mkdir -p "$SCRIPT_DIR/iterm2"
  if defaults export "$ITERM_DOMAIN" "$SCRIPT_DIR/iterm2/$ITERM_DOMAIN.plist" 2>/dev/null; then
    # XML so the secret scan can read it (binary plists are skipped by grep -I).
    if plutil -convert xml1 "$SCRIPT_DIR/iterm2/$ITERM_DOMAIN.plist" 2>/dev/null; then
      echo "exported: iTerm2 preferences"
    else
      # Unscanned binary data must not be shipped: drop it and say so.
      rm -f "$SCRIPT_DIR/iterm2/$ITERM_DOMAIN.plist"
      echo "WARNING: iTerm2 plist could not be converted to XML, so it was not exported"
    fi
  else
    echo "skip: iTerm2 preferences not found"
  fi
}

export_brew_list() {
  echo "== Homebrew reference list"
  if command -v brew >/dev/null 2>&1; then
    brew bundle dump --file="$SCRIPT_DIR/Brewfile" --force >/dev/null 2>&1 \
      && echo "wrote: Brewfile (reference only; setup uses its own package lists)"
  fi
}

# Remove editor and Finder junk from the copies.
strip_junk() {
  local item
  for item in "${OUTPUTS[@]}"; do
    [[ -e "$SCRIPT_DIR/$item" ]] && find "$SCRIPT_DIR/$item" \( -name '.DS_Store' -o -name '*.swp' \) -delete
  done
}

# Flag likely secrets in the copies only (not the scripts) so they can be reviewed.
scan_outputs() {
  echo "== secret scan"
  local item targets=() hits status
  for item in "${OUTPUTS[@]}"; do
    [[ -e "$SCRIPT_DIR/$item" ]] && targets+=("$SCRIPT_DIR/$item")
  done
  if (( ${#targets[@]} == 0 )); then
    echo "nothing exported"
    return
  fi
  hits="$(grep -rEIil \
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
    -e '[A-Za-z0-9]_key["'"'"']?[[:space:]]*[=:]' \
    -e '(api[_-]?key|secret|token|passw(or)?d|credential)[A-Za-z0-9_-]*["'"'"']?[[:space:]]*[=:]' \
    -e '<key>[^<]*(api[ _-]?key|secret|token|passw(or)?d|credential)[^<]*</key>' \
    "${targets[@]}")"
  status=$?
  if [[ -n "$hits" ]]; then
    echo "WARNING: possible secrets in these files. Review or remove them before moving the folder:"
    echo "$hits" | sed "s|$SCRIPT_DIR/|  |"
  fi
  # grep exits 1 for "no match"; anything higher means some files were not scanned.
  if (( status > 1 )); then
    echo "WARNING: secret scan failed (grep exit $status). Treat the export as unscanned."
  elif [[ -z "$hits" ]]; then
    echo "no secret patterns found"
  fi
}

main() {
  clear_previous_outputs
  export_shell
  export_claude
  export_vscode
  export_iterm
  export_brew_list
  strip_junk
  scan_outputs
  echo
  echo "Not copied on purpose:"
  printf '  - %s\n' "${EXCLUDED[@]}"
  echo
  echo "Exported into: $SCRIPT_DIR"
}

main "$@"
