#!/usr/bin/env bash
#
# bootstrap.sh — set up a fresh machine from this repo.
# Safe to re-run: every step is idempotent.
#
#   ./bootstrap.sh          # do everything
#   ./bootstrap.sh brew     # only install Homebrew + packages
#   ./bootstrap.sh link     # only (re)link dotfiles
#   ./bootstrap.sh mise     # only install mise
#   ./bootstrap.sh atuin    # only install atuin
#   ./bootstrap.sh rust     # only install rust (rustup)
#   ./bootstrap.sh claude   # only install Claude Code + status line
#
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Dotfiles in the repo root that get hard-linked into $HOME.
# Hard links (not symlinks) are deliberate — symlinks have caused problems.
# (zsh_scripts/ and .zshrc.local are referenced from the repo directly by
#  .zshrc, so they intentionally aren't linked here.)
DOTFILES=(.zshrc .zprofile .zshenv .vimrc .ideavimrc)

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

install_homebrew() {
  if command -v brew >/dev/null 2>&1; then
    log "Homebrew already installed."
  else
    log "Installing Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
  # Load brew into this shell (the linked .zprofile handles future shells).
  eval "$(/opt/homebrew/bin/brew shellenv)"
}

install_brew_packages() {
  install_homebrew
  # oauth2c moved from cloudentity/tap; newer brew requires explicit tap trust.
  brew tap secureauthcorp/tap
  brew trust --formula secureauthcorp/tap/oauth2c
  log "Installing brew formulae..."
  brew install $(<"$REPO_DIR/brew-packages.txt")
  log "Installing brew casks..."
  brew install --cask $(<"$REPO_DIR/brew-cask-packages.txt")
}

install_mise() {
  if command -v mise >/dev/null 2>&1; then
    log "mise already installed."
  else
    log "Installing mise..."
    curl https://mise.run | sh
  fi
}

install_atuin() {
  if command -v atuin >/dev/null 2>&1; then
    log "atuin already installed."
  else
    log "Installing atuin..."
    curl --proto '=https' --tlsv1.2 -LsSf https://setup.atuin.sh | sh
  fi
  # atuin's shell init lives in the linked .zshrc; nothing else to do here.
}

install_rust() {
  if command -v rustup >/dev/null 2>&1; then
    log "rustup already installed; updating toolchain..."
    rustup update
  else
    log "Installing rust via rustup..."
    # --no-modify-path: the linked .zshenv already sources ~/.cargo/env.
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
  fi
}

install_claude() {
  if command -v claude >/dev/null 2>&1; then
    log "Claude Code already installed."
  else
    log "Installing Claude Code..."
    curl -fsSL https://claude.ai/install.sh | bash
  fi
}

BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"

# link_file <path relative to repo> <dest>: hard-link, backing up whatever's in the way.
link_file() {
  local f="$1" src="$REPO_DIR/$1" dest="$2"
  [ -e "$src" ] || { log "  skip $f (missing in repo)"; return; }

  # Already the same inode? Nothing to do.
  if [ "$dest" -ef "$src" ]; then
    log "  ok   $f"
    return
  fi

  # Back up anything real that's in the way (copy, old link, etc.).
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    mkdir -p "$(dirname "$BACKUP_DIR/$f")"
    mv "$dest" "$BACKUP_DIR/$f"
    log "  moved existing $f -> $BACKUP_DIR/$f"
  fi

  mkdir -p "$(dirname "$dest")"
  ln "$src" "$dest"
  log "  link $f -> $src"
}

link_dotfiles() {
  log "Hard-linking dotfiles into $HOME..."
  for f in "${DOTFILES[@]}"; do
    link_file "$f" "$HOME/$f"
  done
}

# Link the status line script and point ~/.claude/settings.json at it,
# leaving the rest of settings.json alone.
setup_claude_statusline() {
  log "Setting up Claude Code status line..."
  link_file claude/statusline.sh "$HOME/.claude/statusline.sh"

  local settings="$HOME/.claude/settings.json"
  [ -s "$settings" ] || echo '{}' >"$settings"
  local tmp
  tmp="$(mktemp)"
  jq '.statusLine = {type: "command", command: "~/.claude/statusline.sh"}' "$settings" >"$tmp"
  if cmp -s "$tmp" "$settings"; then
    rm "$tmp"
    log "  ok   statusLine in settings.json"
  else
    cat "$tmp" >"$settings" && rm "$tmp"
    log "  set  statusLine in settings.json"
  fi
}

main() {
  case "${1:-all}" in
    brew) install_brew_packages ;;
    mise) install_mise ;;
    atuin) install_atuin ;;
    rust) install_rust ;;
    claude) install_claude; setup_claude_statusline ;;
    link) link_dotfiles; setup_claude_statusline ;;
    all)
      install_brew_packages
      install_mise
      install_atuin
      install_rust
      install_claude
      link_dotfiles
      setup_claude_statusline
      log "Done. Open a new shell (or 'source ~/.zshrc') to pick everything up."
      ;;
    *) echo "usage: $0 [all|brew|mise|atuin|rust|claude|link]" >&2; exit 1 ;;
  esac
}

main "$@"
