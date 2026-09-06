#!/bin/bash
# AnimeDeskRice-style ZSH setup for macOS
# Adapted from:
# https://github.com/sPROFFEs/AnimeDeskRice
#
# macOS changes:
# - apt/dpkg -> Homebrew
# - xclip -> pbcopy
# - batcat -> bat
# - Linux terminal configuration -> Kitty config only
# - GNU-specific grep/dircolors removed
# - preserves macOS's terminal-provided TERM value
#
# This script backs up ~/.zshrc, ~/.p10k.zsh and Kitty config before replacing them.

set -e

ask_yes_no() {
    while true; do
        printf "%s [y/n]: " "$1"
        read -r yn
        case "$yn" in
            [Yy]*) return 0 ;;
            [Nn]*) return 1 ;;
            *) echo "Please answer yes (y) or no (n)." ;;
        esac
    done
}

backup_file() {
    target="$1"
    if [ -e "$target" ]; then
        backup="${target}.backup.$(date +%Y%m%d-%H%M%S)"
        cp -R "$target" "$backup"
        echo "Backup: $target -> $backup"
    fi
}

clone_or_update() {
    repo="$1"
    dest="$2"

    if [ -d "$dest/.git" ]; then
        echo "Updating $(basename "$dest")..."
        git -C "$dest" pull --ff-only || true
    else
        echo "Installing $(basename "$dest")..."
        git clone --depth=1 "$repo" "$dest"
    fi
}

if [ "$(uname -s)" != "Darwin" ]; then
    echo "This script is intended for macOS."
    exit 1
fi

echo "== macOS ZSH / Powerlevel10k setup =="

# Find Homebrew on Apple Silicon or Intel.
if ! command -v brew >/dev/null 2>&1; then
    if [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
fi

if ! command -v brew >/dev/null 2>&1; then
    echo "Homebrew is required but was not found."
    if ask_yes_no "Install Homebrew now?"; then
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

        if [ -x /opt/homebrew/bin/brew ]; then
            eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [ -x /usr/local/bin/brew ]; then
            eval "$(/usr/local/bin/brew shellenv)"
        fi
    else
        echo "Cancelled."
        exit 1
    fi
fi

echo
echo "Updating Homebrew..."
brew update

echo
echo "Installing command-line dependencies..."
brew install fzf bat lsd

echo
echo "Installing JetBrains Mono Nerd Font..."
brew install --cask font-jetbrains-mono-nerd-font

INSTALL_KITTY=no
if [ -d "/Applications/kitty.app" ] || brew list --cask kitty >/dev/null 2>&1; then
    echo "Kitty is already installed."
    INSTALL_KITTY=yes
else
    if ask_yes_no "Would you like to install Kitty terminal?"; then
        brew install --cask kitty
        INSTALL_KITTY=yes
    fi
fi

if [ "$INSTALL_KITTY" = yes ]; then
    KITTY_DIR="$HOME/.config/kitty"
    KITTY_CONF="$KITTY_DIR/kitty.conf"

    mkdir -p "$KITTY_DIR"
    backup_file "$KITTY_CONF"

    cat > "$KITTY_CONF" <<'KITTY_EOF'
# Kitty configuration - AnimeDeskRice-inspired macOS edition

font_family      JetBrainsMono Nerd Font
bold_font        auto
italic_font      auto
bold_italic_font auto
font_size        12.0
adjust_line_height 110%

# Kali-inspired palette
background #111111
foreground #ffffff
selection_background #444444
selection_foreground #ffffff

color0  #000000
color8  #555555
color1  #ff6b6b
color9  #ff6b6b
color2  #4ecdc4
color10 #4ecdc4
color3  #45b7d1
color11 #45b7d1
color4  #4d96be
color12 #4d96be
color5  #c678dd
color13 #c678dd
color6  #5bc0eb
color14 #5bc0eb
color7  #ffffff
color15 #ffffff

cursor_shape block
cursor_blink_interval 0.5

window_padding_width 10
remember_window_size no
initial_window_width 100c
initial_window_height 30c

tab_bar_style powerline
tab_powerline_style angled

enable_audio_bell no
visual_bell_duration 0.1

# macOS-friendly shortcuts
map cmd+c copy_to_clipboard
map cmd+v paste_from_clipboard
map cmd+t new_tab
map cmd+w close_tab
map cmd+enter toggle_fullscreen
map alt+left send_text all \x1bb
map alt+right send_text all \x1bf
KITTY_EOF

    echo "Kitty configured: $KITTY_CONF"
fi

echo
echo "Installing Oh My Zsh..."
if [ ! -d "$HOME/.oh-my-zsh" ]; then
    RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
        sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
else
    echo "Oh My Zsh already installed."
fi

ZSH_CUSTOM_DIR="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"

clone_or_update \
    "https://github.com/zsh-users/zsh-syntax-highlighting.git" \
    "$ZSH_CUSTOM_DIR/plugins/zsh-syntax-highlighting"

clone_or_update \
    "https://github.com/zsh-users/zsh-autosuggestions.git" \
    "$ZSH_CUSTOM_DIR/plugins/zsh-autosuggestions"

clone_or_update \
    "https://github.com/romkatv/powerlevel10k.git" \
    "$ZSH_CUSTOM_DIR/themes/powerlevel10k"

echo
echo "Writing ~/.zshrc..."
backup_file "$HOME/.zshrc"

cat > "$HOME/.zshrc" <<'ZSHRC_EOF'
# ---------------------------------------------------------------------------
# macOS ZSH configuration - AnimeDeskRice inspired
# ---------------------------------------------------------------------------

# Powerlevel10k instant prompt. Keep near the top of ~/.zshrc.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Find Homebrew without forcing it ahead of an already configured PATH.
if ! command -v brew >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi

export ZSH="$HOME/.oh-my-zsh"

# Do NOT force TERM=xterm-256color on macOS/Kitty.
# Kitty, Terminal.app and iTerm2 set the appropriate TERM themselves.

ZSH_THEME="powerlevel10k/powerlevel10k"
POWERLEVEL9K_MODE=nerdfont-complete
DISABLE_MAGIC_FUNCTIONS="true"

plugins=(
  sudo
  fzf
  git
  zsh-autosuggestions
  zsh-syntax-highlighting
)

source "$ZSH/oh-my-zsh.sh"

# Key bindings
bindkey -e
bindkey '^U' backward-kill-line
bindkey '^[[3~' delete-char
bindkey '^[[1;3C' forward-word
bindkey '^[[1;3D' backward-word
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line

# Completion
autoload -Uz compinit
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}"
compinit -d "${XDG_CACHE_HOME:-$HOME/.cache}/zcompdump"

zstyle ':completion:*' auto-description 'specify: %d'
zstyle ':completion:*' completer _expand _complete _correct _approximate
zstyle ':completion:*' format 'Completing %d'
zstyle ':completion:*' group-name ''
zstyle ':completion:*' menu select=2
zstyle ':completion:*' matcher-list \
  '' \
  'm:{a-z}={A-Z}' \
  'm:{a-zA-Z}={A-Za-z}' \
  'r:|[._-]=* r:|=* l:|=*'
zstyle ':completion:*' verbose true

# macOS ps uses "command" rather than Linux's "cmd".
zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,command'

# History
HISTFILE="$HOME/.zsh_history"
HISTSIZE=10000
SAVEHIST=10000
setopt HIST_IGNORE_DUPS
setopt SHARE_HISTORY

# lsd aliases
alias ll='lsd -lh --group-dirs=first'
alias la='lsd -a --group-dirs=first'
alias l='lsd --group-dirs=first'
alias lla='lsd -lha --group-dirs=first'
alias ls='lsd --group-dirs=first'

# bat aliases (Homebrew uses "bat", not Debian's "batcat")
alias cat='bat'
alias catn='/bin/cat'
alias catnl='bat --paging=never'

# Handy macOS aliases
alias flushdns='sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder'
alias showfiles='defaults write com.apple.finder AppleShowAllFiles -bool true && killall Finder'
alias hidefiles='defaults write com.apple.finder AppleShowAllFiles -bool false && killall Finder'

# Create the usual pentest workspace.
function mkt() {
  mkdir -p nmap content exploits scripts
}

# Extract open ports and first IPv4 address from an nmap-style text file.
# Uses macOS's built-in Perl and pbcopy instead of GNU grep -P and xclip.
function extractPorts() {
  if [[ -z "$1" || ! -f "$1" ]]; then
    echo "Usage: extractPorts <file>"
    return 1
  fi

  local ports
  local ip_address

  ports="$(
    /usr/bin/perl -ne \
      'while (/\b(\d{1,5})\/open\b/g) { print "$1\n" }' "$1" |
      /usr/bin/paste -sd, -
  )"

  ip_address="$(
    /usr/bin/perl -ne \
      'if (/\b((?:\d{1,3}\.){3}\d{1,3})\b/) { print "$1\n" }' "$1" |
      /usr/bin/sort -u |
      /usr/bin/head -n 1
  )"

  print
  print "[*] Extracting information..."
  print
  print "    [*] IP Address: ${ip_address:-not found}"
  print "    [*] Open ports: ${ports:-not found}"
  print

  if [[ -n "$ports" ]]; then
    print -rn -- "$ports" | pbcopy
    print "[*] Ports copied to the macOS clipboard."
  fi
}

function fzf-lovely() {
  if [[ "$1" == "h" ]]; then
    fzf -m --reverse --preview-window down:20 \
      --preview 'bat --style=numbers --color=always --line-range :500 {} 2>/dev/null || /bin/cat {}'
  else
    fzf -m \
      --preview 'bat --style=numbers --color=always --line-range :500 {} 2>/dev/null || /bin/cat {}'
  fi
}

# BSD rm -P exists on macOS, but secure deletion is NOT guaranteed on APFS/SSDs
# because copy-on-write/wear-leveling can leave old blocks elsewhere.
function rmk() {
  echo "Warning: rm -P is not guaranteed to securely erase data on APFS/SSDs."
  command rm -P -- "$@"
}

[[ ! -f "$HOME/.p10k.zsh" ]] || source "$HOME/.p10k.zsh"
ZSHRC_EOF

echo
echo "Writing ~/.p10k.zsh..."
backup_file "$HOME/.p10k.zsh"

cat > "$HOME/.p10k.zsh" <<'P10K_EOF'
# Powerlevel10k configuration - AnimeDeskRice inspired, macOS edition.

'builtin' 'local' '-a' 'p10k_config_opts'
[[ ! -o 'aliases'         ]] || p10k_config_opts+=('aliases')
[[ ! -o 'sh_glob'         ]] || p10k_config_opts+=('sh_glob')
[[ ! -o 'no_brace_expand' ]] || p10k_config_opts+=('no_brace_expand')
'builtin' 'setopt' 'no_aliases' 'no_sh_glob' 'brace_expand'

() {
  emulate -L zsh -o extended_glob

  unset -m '(POWERLEVEL9K_*|DEFAULT_USER)~POWERLEVEL9K_GITSTATUS_DIR'
  [[ $ZSH_VERSION == (5.<1->*|<6->.*) ]] || return

  typeset -g POWERLEVEL9K_MODE=nerdfont-complete
  typeset -g POWERLEVEL9K_ICON_PADDING=none
  typeset -g POWERLEVEL9K_ICON_BEFORE_CONTENT=true

  typeset -g POWERLEVEL9K_LEFT_PROMPT_ELEMENTS=(
    os_icon
    dir
    vcs
    status
    command_execution_time
    context
  )

  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(
    background_jobs
  )

  typeset -g POWERLEVEL9K_PROMPT_ADD_NEWLINE=true
  typeset -g POWERLEVEL9K_MULTILINE_FIRST_PROMPT_PREFIX='%242F╭─'
  typeset -g POWERLEVEL9K_MULTILINE_NEWLINE_PROMPT_PREFIX='%242F├─'
  typeset -g POWERLEVEL9K_MULTILINE_LAST_PROMPT_PREFIX='%242F╰─'

  typeset -g POWERLEVEL9K_LEFT_SEGMENT_SEPARATOR='\uE0B4'
  typeset -g POWERLEVEL9K_RIGHT_SEGMENT_SEPARATOR='\uE0B6'

  # macOS icon segment
  typeset -g POWERLEVEL9K_OS_ICON_FOREGROUND=232
  typeset -g POWERLEVEL9K_OS_ICON_BACKGROUND=254

  # Directory
  typeset -g POWERLEVEL9K_DIR_BACKGROUND=93
  typeset -g POWERLEVEL9K_DIR_FOREGROUND=254
  typeset -g POWERLEVEL9K_SHORTEN_STRATEGY=truncate_to_unique
  typeset -g POWERLEVEL9K_SHORTEN_DIR_LENGTH=1
  typeset -g POWERLEVEL9K_DIR_MAX_LENGTH=80

  # Git/VCS
  typeset -g POWERLEVEL9K_VCS_CLEAN_BACKGROUND=2
  typeset -g POWERLEVEL9K_VCS_MODIFIED_BACKGROUND=3
  typeset -g POWERLEVEL9K_VCS_UNTRACKED_BACKGROUND=2
  typeset -g POWERLEVEL9K_VCS_CONFLICTED_BACKGROUND=3
  typeset -g POWERLEVEL9K_VCS_LOADING_BACKGROUND=8
  typeset -g POWERLEVEL9K_VCS_BRANCH_ICON='\uF126 '
  typeset -g POWERLEVEL9K_VCS_UNTRACKED_ICON='?'

  # Last command status
  typeset -g POWERLEVEL9K_STATUS_OK=true
  typeset -g POWERLEVEL9K_STATUS_OK_VISUAL_IDENTIFIER_EXPANSION='✔'
  typeset -g POWERLEVEL9K_STATUS_OK_FOREGROUND=255
  typeset -g POWERLEVEL9K_STATUS_OK_BACKGROUND=99

  typeset -g POWERLEVEL9K_STATUS_ERROR=true
  typeset -g POWERLEVEL9K_STATUS_ERROR_VISUAL_IDENTIFIER_EXPANSION='✘'
  typeset -g POWERLEVEL9K_STATUS_ERROR_FOREGROUND=232
  typeset -g POWERLEVEL9K_STATUS_ERROR_BACKGROUND=196

  # Execution time
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_FOREGROUND=255
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_BACKGROUND=105
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_THRESHOLD=3
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_PRECISION=0

  # Jobs
  typeset -g POWERLEVEL9K_BACKGROUND_JOBS_FOREGROUND=6
  typeset -g POWERLEVEL9K_BACKGROUND_JOBS_BACKGROUND=0

  # user@hostname
  typeset -g POWERLEVEL9K_CONTEXT_ROOT_FOREGROUND=232
  typeset -g POWERLEVEL9K_CONTEXT_ROOT_BACKGROUND=208
  typeset -g POWERLEVEL9K_CONTEXT_FOREGROUND=3
  typeset -g POWERLEVEL9K_CONTEXT_BACKGROUND=0

  typeset -g POWERLEVEL9K_TRANSIENT_PROMPT=always
  typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet
  typeset -g POWERLEVEL9K_DISABLE_HOT_RELOAD=true
}

typeset -g POWERLEVEL9K_CONFIG_FILE=${${(%):-%x}:a}
(( ${#p10k_config_opts} )) && setopt ${p10k_config_opts[@]}
'builtin' 'unset' 'p10k_config_opts'
P10K_EOF

# macOS has used zsh as the default shell for years, but fix it if necessary.
CURRENT_SHELL="$(dscl . -read "/Users/$USER" UserShell 2>/dev/null | awk '{print $2}')"
if [ "$CURRENT_SHELL" != "/bin/zsh" ]; then
    echo
    if ask_yes_no "Set /bin/zsh as your default shell?"; then
        chsh -s /bin/zsh
    fi
fi

echo
echo "============================================================"
echo "Installation complete."
echo "Backups were created for any config files that were replaced."
echo
echo "Open a new terminal window, or run:"
echo "  exec zsh"
echo
if [ "$INSTALL_KITTY" = yes ]; then
    echo "Open Kitty to get the configured font/colors immediately."
fi
echo "============================================================"
