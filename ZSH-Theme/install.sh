#!/usr/bin/env bash
# AnimeDeskRice - unified ZSH / Kitty / Tmux installer.
# Based on the existing ZSH-Theme installers. Bash 3.2+ (including macOS).
set -Eeuo pipefail

FONT_VERSION=3.4.0
FONT_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/v${FONT_VERSION}/JetBrainsMono.zip"
PROFILE=unknown
DETECTED=unknown
SYSTEM_ID=unknown
SYSTEM_NAME=Unknown
KERNEL=unknown
MANAGER=unknown
WSL=no
DRY_RUN=no
KITTY=no
TMUX=no
CHANGE_SHELL=no
KITTY_DEFAULT=no
INSTALL_BREW=no
TERMINAL=skip
TMUX_PREFIX=C-b
WORK_DIR=
BACKUP_DIR=

if [[ -t 1 && -z ${NO_COLOR:-} ]]; then
    GREEN=$'\033[32m'; PURPLE=$'\033[35m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
    GREEN=; PURPLE=; YELLOW=; RESET=
fi
info() { printf '%s[+]%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s[!]%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
die() { warn "$*"; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }
ask() {
    local question=$1 default=${2:-n} reply hint
    [[ $default == y ]] && hint='Y/n' || hint='y/N'
    while :; do
        printf '[?] %s [%s]: ' "$question" "$hint" >&2
        read -r reply || die 'Input closed; installation cancelled.'
        reply=${reply:-$default}
        case "$reply" in y|Y|yes|YES) return 0;; n|N|no|NO) return 1;; esac
    done
}
cleanup() {
    if [[ -n $WORK_DIR && -d $WORK_DIR ]]; then rm -rf -- "$WORK_DIR"; fi
}
usage() {
    cat <<'EOF'
Usage: bash install.sh [--detect | --dry-run] [--system PROFILE]

  --detect          Show detected system and exit without changes.
  --dry-run         Show the selected installation plan without changes.
  --system PROFILE  Preselect debian, kali, arch, wsl or macos.
  --help            Show this help.

Run as your regular user, not with sudo. The installer will request sudo
only for system-level operations. Existing configuration files are backed up.
EOF
}

detect_system() {
    local ID= ID_LIKE= PRETTY_NAME= NAME= release=
    KERNEL=$(uname -s)
    WSL=no; MANAGER=unknown; DETECTED=unknown; SYSTEM_ID=unknown; SYSTEM_NAME=Unknown
    case "$KERNEL" in
        Darwin)
            DETECTED=macos; SYSTEM_ID=macos; SYSTEM_NAME=macOS; MANAGER=brew
            ;;
        Linux)
            if [[ -r /etc/os-release ]]; then
                # os-release is the operating system's standard metadata file.
                . /etc/os-release
            fi
            SYSTEM_ID=${ID:-unknown}; SYSTEM_NAME=${PRETTY_NAME:-${NAME:-Linux}}
            release=$(uname -r)
            if [[ -n ${WSL_DISTRO_NAME:-} || -n ${WSL_INTEROP:-} ]] ||
               printf '%s\n' "$release" | grep -qiE 'microsoft|wsl' ||
               { [[ -r /proc/version ]] && grep -qi microsoft /proc/version; }; then
                WSL=yes
            fi
            case " $ID $ID_LIKE " in
                *' kali '*|*' debian '*|*' ubuntu '*|*' linuxmint '*|*' pop '*)
                    MANAGER=apt
                    if [[ $WSL == yes ]]; then DETECTED=wsl
                    elif [[ $ID == kali ]]; then DETECTED=kali
                    else DETECTED=debian; fi
                    ;;
                *' arch '*|*' archlinux '*|*' manjaro '*|*' endeavouros '*)
                    MANAGER=pacman
                    [[ $WSL == yes ]] || DETECTED=arch
                    ;;
            esac
            # A package manager alone is not enough to recommend a distribution.
            if [[ $MANAGER == unknown ]]; then
                if has apt-get && ! has pacman; then MANAGER=apt
                elif has pacman && ! has apt-get; then MANAGER=pacman; fi
            fi
            ;;
    esac
}
profile_label() {
    case "$1" in
        debian) printf 'Debian / Ubuntu / Mint';;
        kali) printf 'Kali Linux';;
        arch) printf 'Arch Linux / derivatives';;
        wsl) printf 'Debian / Ubuntu / Kali (WSL)';;
        macos) printf 'macOS';;
        *) printf 'Unknown / unsupported';;
    esac
}
show_detection() {
    info "Detected OS: $SYSTEM_NAME"
    info "Architecture: $(uname -m)"
    info "Package manager: $MANAGER"
    info "WSL: $WSL"
    info "Recommended profile: $(profile_label "$DETECTED")"
}
profile_number() {
    case "$1" in debian) echo 1;; kali) echo 2;; arch) echo 3;; wsl) echo 4;; macos) echo 5;; *) echo '';; esac
}
profile_compatible() {
    case "$1" in
        debian|kali) [[ $KERNEL == Linux && $WSL == no && $MANAGER == apt ]] && has apt-get;;
        arch) [[ $KERNEL == Linux && $WSL == no && $MANAGER == pacman ]] && has pacman;;
        wsl) [[ $KERNEL == Linux && $WSL == yes && $MANAGER == apt ]] && has apt-get;;
        macos) [[ $KERNEL == Darwin ]];;
        *) return 1;;
    esac
}
select_system() {
    local default choice i name label
    default=$(profile_number "$DETECTED")
    while :; do
        printf '\nSelect your operating system:\n'
        i=0
        for name in debian kali arch wsl macos; do
            i=$((i + 1)); label=$(profile_label "$name")
            if [[ $name == "$DETECTED" ]]; then
                printf '  %s[%s] %s (Recommended)%s\n' "$GREEN" "$i" "$label" "$RESET"
            elif profile_compatible "$name"; then printf '  [%s] %s\n' "$i" "$label"
            else printf '  [%s] %s (incompatible)\n' "$i" "$label"; fi
        done
        printf '  [0] Exit\nSelect an option%s: ' "${default:+ [$default]}"
        read -r choice || die 'Input closed; installation cancelled.'
        choice=${choice:-$default}
        case "$choice" in 1) PROFILE=debian;; 2) PROFILE=kali;; 3) PROFILE=arch;; 4) PROFILE=wsl;; 5) PROFILE=macos;; 0) exit 0;; *) warn 'Invalid option.'; continue;; esac
        if profile_compatible "$PROFILE"; then break; fi
        warn 'This profile is incompatible with the detected environment.'
    done
}
load_brew_path() {
    local candidate
    if has brew; then return; fi
    for candidate in /opt/homebrew/bin /usr/local/bin; do
        if [[ -x $candidate/brew ]]; then export PATH="$candidate:$PATH"; return; fi
    done
    return 0
}
choose_terminal() {
    local choice
    printf '\nConfigure your existing terminal font?\n  [1] GNOME Terminal\n  [2] XFCE Terminal\n  [3] MATE Terminal\n  [0] Skip\n'
    while :; do
        printf 'Select an option [0]: '
        read -r choice || die 'Input closed; installation cancelled.'
        case "${choice:-0}" in 1) TERMINAL=gnome; return;; 2) TERMINAL=xfce; return;; 3) TERMINAL=mate; return;; 0) TERMINAL=skip; return;; esac
        warn 'Invalid option.'
    done
}
select_components() {
    if [[ $PROFILE == macos ]]; then
        load_brew_path
        if ! has brew; then
            ask 'Homebrew not found. Download and run its official installer?' n || die 'Homebrew is required for this profile.'
            INSTALL_BREW=yes
        fi
    fi
    if [[ $PROFILE != wsl ]]; then
        if ask 'Install and configure Kitty?' y; then
            KITTY=yes
            if [[ $MANAGER == apt ]] && ask 'Make Kitty the default terminal?' n; then KITTY_DEFAULT=yes; fi
        elif [[ $KERNEL == Linux ]]; then choose_terminal; fi
    else
        info 'WSL: Kitty and Linux GUI font configuration skipped. Configure the font in Windows Terminal.'
    fi
    if ask 'Install and configure Tmux?' n; then
        TMUX=yes
        while :; do
            printf 'Tmux prefix (e.g. C-a or C-b) [C-b]: '
            read -r TMUX_PREFIX || die 'Input closed; installation cancelled.'
            TMUX_PREFIX=${TMUX_PREFIX:-C-b}
            [[ $TMUX_PREFIX =~ ^C-[a-z]$ ]] && break
            warn 'Use C- followed by one lowercase letter.'
        done
    fi
    if ask 'Set ZSH as the default login shell?' y; then CHANGE_SHELL=yes; fi
}
show_plan() {
    printf '\n%sInstallation plan%s\n' "$PURPLE" "$RESET"
    printf '  Profile:             %s\n' "$(profile_label "$PROFILE")"
    printf '  Base components:     ZSH, Oh My Zsh, Powerlevel10k, plugins, bat, lsd, fzf\n'
    printf '  Kitty:               %s\n  Tmux:                %s\n  Change login shell:  %s\n' "$KITTY" "$TMUX" "$CHANGE_SHELL"
    [[ $TMUX != yes ]] || printf '  Tmux prefix:         %s\n' "$TMUX_PREFIX"
    [[ $KITTY_DEFAULT != yes ]] || printf '  Default terminal:    Kitty\n'
    [[ $TERMINAL == skip ]] || printf '  Existing terminal:   %s\n' "$TERMINAL"
    [[ $INSTALL_BREW != yes ]] || printf '  Homebrew:            install official distribution\n'
    if [[ $PROFILE == wsl ]]; then printf '  Nerd Font:           install manually in Windows\n'; else printf '  Nerd Font:           install JetBrainsMono Nerd Font\n'; fi
    [[ $PROFILE != arch ]] || warn 'Pacman will perform a full system upgrade (-Syu), not a partial upgrade.'
    warn 'Selected configuration files will be replaced; original files will be backed up.'
}

install_packages() {
    local packages=() shell_installer
    info 'Installing system dependencies...'
    case "$MANAGER" in
        apt)
            packages=(zsh curl git unzip fzf bat lsd file)
            [[ $PROFILE == wsl ]] || packages+=(fontconfig fonts-font-awesome xclip)
            [[ $KITTY != yes ]] || packages+=(kitty)
            [[ $TMUX != yes ]] || packages+=(tmux)
            # Fail on index-fetch errors instead of silently using stale lists.
            if ! sudo apt-get -o APT::Update::Error-Mode=any update; then
                die 'APT index update failed. Resolve the repository/network errors above and rerun. No packages were installed by this script.'
            fi
            # Let APT resolve the actual transaction (including dependencies).
            # Avoid parsing localized apt-cache output or grep -q/pipefail races.
            local apt_plan
            info 'Checking APT dependencies...'
            if ! apt_plan=$(sudo apt-get --simulate install "${packages[@]}" 2>&1); then
                printf '%s\n' "$apt_plan" >&2
                warn "APT could not resolve the requested package set on $SYSTEM_NAME."
                warn 'APT package candidates:'
                LC_ALL=C apt-cache policy "${packages[@]}" >&2 || true
                if [[ $SYSTEM_ID == ubuntu ]]; then
                    warn 'Some optional dependencies are in Ubuntu Universe. If APT reports those packages missing, check whether Universe is enabled.'
                fi
                die 'Resolve the APT errors above and rerun. No packages were installed by this script.'
            fi
            sudo apt-get install -y "${packages[@]}"
            ;;
        pacman)
            packages=(zsh curl git unzip fzf bat lsd file fontconfig xclip ttf-font-awesome)
            [[ $KITTY != yes ]] || packages+=(kitty)
            [[ $TMUX != yes ]] || packages+=(tmux)
            sudo pacman -Syu --needed "${packages[@]}"
            ;;
        brew)
            if [[ $INSTALL_BREW == yes ]]; then
                shell_installer="$WORK_DIR/homebrew-install.sh"
                curl -fL --retry 3 https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$shell_installer"
                /bin/bash "$shell_installer"
                load_brew_path
            fi
            has brew || die 'Homebrew is not available in PATH.'
            brew update
            packages=(fzf bat lsd)
            [[ $TMUX != yes ]] || packages+=(tmux)
            brew install "${packages[@]}"
            brew install --cask font-jetbrains-mono-nerd-font
            if [[ $KITTY == yes && ! -d /Applications/kitty.app && ! -d $HOME/Applications/kitty.app ]]; then
                brew install --cask kitty
            fi
            ;;
        *) die 'Unsupported package manager.';;
    esac
}
install_fonts() {
    local target="$HOME/.local/share/fonts/NerdFonts"
    [[ $PROFILE != macos && $PROFILE != wsl ]] || return 0
    info "Installing JetBrainsMono Nerd Font v$FONT_VERSION..."
    mkdir -p "$target"
    curl -fL --retry 3 "$FONT_URL" -o "$WORK_DIR/JetBrainsMono.zip"
    unzip -oq "$WORK_DIR/JetBrainsMono.zip" '*.ttf' -d "$target"
    fc-cache -f "$target"
}
clone_if_missing() {
    local url=$1 dest=$2 required=$3
    if [[ -e $dest || -L $dest ]]; then
        [[ -f $dest/$required ]] || die "Existing directory '$dest' is not a valid installation. Move it aside and retry."
        info "Keeping existing $(basename "$dest") installation."
    else
        mkdir -p "$(dirname "$dest")"
        git clone --depth=1 "$url" "$dest"
        [[ -f $dest/$required ]] || die "Expected file '$required' missing from $dest."
    fi
}
install_zsh_components() {
    local omz="$HOME/.oh-my-zsh" custom="$HOME/.oh-my-zsh/custom"
    info 'Installing Oh My Zsh, plugins and Powerlevel10k...'
    # Clone rather than executing the Oh My Zsh remote installer, which could
    # replace the user's .zshrc or start a new shell before setup is complete.
    clone_if_missing https://github.com/ohmyzsh/ohmyzsh.git "$omz" oh-my-zsh.sh
    clone_if_missing https://github.com/zsh-users/zsh-autosuggestions.git "$custom/plugins/zsh-autosuggestions" zsh-autosuggestions.plugin.zsh
    clone_if_missing https://github.com/zsh-users/zsh-syntax-highlighting.git "$custom/plugins/zsh-syntax-highlighting" zsh-syntax-highlighting.plugin.zsh
    clone_if_missing https://github.com/romkatv/powerlevel10k.git "$custom/themes/powerlevel10k" powerlevel10k.zsh-theme
}
backup_file() {
    local target=$1 relative
    if [[ -e $target || -L $target ]]; then
        relative=${target#"$HOME"/}
        [[ $relative != "$target" ]] || die "Cannot back up a configuration outside HOME: $target"
        mkdir -p "$BACKUP_DIR/$(dirname "$relative")"
        cp -pP -- "$target" "$BACKUP_DIR/$relative"
        info "Backup: $BACKUP_DIR/$relative"
    fi
}
install_config() {
    local src=$1 dest=$2 temp
    if [[ -d $dest ]]; then die "Configuration path is a directory: $dest"; fi
    if [[ -f $dest && ! -L $dest ]] && cmp -s "$src" "$dest"; then
        info "Unchanged: $dest"; return
    fi
    backup_file "$dest"
    mkdir -p "$(dirname "$dest")"
    temp=$(mktemp "$(dirname "$dest")/.animedeskrice.XXXXXX")
    if ! cp -- "$src" "$temp" || ! mv -f -- "$temp" "$dest"; then
        rm -f -- "$temp"; die "Could not install $dest"
    fi
    info "Configured: $dest"
}

write_zshrc() {
    cat > "$1" <<'ZSHRC'
# AnimeDeskRice - cross-platform ZSH configuration
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Homebrew on Apple Silicon and Intel macOS.
if [[ $OSTYPE == darwin* ]] && ! command -v brew >/dev/null 2>&1; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi
export PATH="$HOME/.local/bin:$PATH"
export ZSH="$HOME/.oh-my-zsh"
export ZSH_CUSTOM="$ZSH/custom"
ZSH_THEME="powerlevel10k/powerlevel10k"
POWERLEVEL9K_MODE=nerdfont-complete
DISABLE_MAGIC_FUNCTIONS=true
plugins=(sudo fzf git zsh-autosuggestions zsh-syntax-highlighting)
source "$ZSH/oh-my-zsh.sh"

# Respect the terminal's TERM and the user's locale.
bindkey -e
bindkey '^U' backward-kill-line
bindkey '^[[3~' delete-char
bindkey '^[[1;3C' forward-word
bindkey '^[[1;3D' backward-word
bindkey '^[[H' beginning-of-line
bindkey '^[[F' end-of-line

zstyle ':completion:*' auto-description 'specify: %d'
zstyle ':completion:*' completer _expand _complete _correct _approximate
zstyle ':completion:*' format 'Completing %d'
zstyle ':completion:*' group-name ''
zstyle ':completion:*' menu select=2
zstyle ':completion:*' matcher-list '' 'm:{a-z}={A-Z}' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=* l:|=*'
zstyle ':completion:*' verbose true
if command -v dircolors >/dev/null 2>&1; then
  eval "$(dircolors -b)"
  zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}
fi
if [[ $OSTYPE == darwin* ]]; then
  zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,command'
else
  zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,cmd'
fi

HISTFILE="$HOME/.zsh_history"
HISTSIZE=10000
SAVEHIST=10000
setopt HIST_IGNORE_DUPS SHARE_HISTORY

if command -v lsd >/dev/null 2>&1; then
  alias ll='lsd -lh --group-dirs=first'
  alias la='lsd -a --group-dirs=first'
  alias l='lsd --group-dirs=first'
  alias lla='lsd -lha --group-dirs=first'
  alias ls='lsd --group-dirs=first'
fi
if command -v batcat >/dev/null 2>&1; then
  alias cat='batcat'
  alias catnl='batcat --paging=never'
  export ANIMERICE_BAT=batcat
elif command -v bat >/dev/null 2>&1; then
  alias cat='bat'
  alias catnl='bat --paging=never'
  export ANIMERICE_BAT=bat
fi
alias catn='command cat'

# Clipboard and Windows integration (never shadow the native wslpath binary).
function _animerice_is_wsl() {
  [[ $OSTYPE == linux* ]] && { [[ -n ${WSL_INTEROP:-} || -n ${WSL_DISTRO_NAME:-} ]] || grep -qi microsoft /proc/version 2>/dev/null; }
}
function _animerice_clip() {
  if _animerice_is_wsl && command -v clip.exe >/dev/null 2>&1; then command clip.exe
  elif [[ $OSTYPE == darwin* ]] && command -v pbcopy >/dev/null 2>&1; then command pbcopy
  elif [[ -n ${WAYLAND_DISPLAY:-} ]] && command -v wl-copy >/dev/null 2>&1; then command wl-copy
  elif [[ -n ${DISPLAY:-} ]] && command -v xclip >/dev/null 2>&1; then command xclip -selection clipboard -in
  else return 1; fi
}
if _animerice_is_wsl; then
  if command -v clip.exe >/dev/null 2>&1; then alias pbcopy='clip.exe'; fi
  if command -v powershell.exe >/dev/null 2>&1; then
    alias pbpaste="powershell.exe -NoProfile -Command 'Get-Clipboard' | tr -d '\r'"
    alias powershell='powershell.exe -Command'
  fi
  if command -v explorer.exe >/dev/null 2>&1; then
    alias explorer='explorer.exe'
    function open() {
      if (( $# == 0 )); then command explorer.exe .; return; fi
      local item winpath
      for item in "$@"; do
        [[ -e $item ]] || { print -u2 -- "Not found: $item"; return 1; }
        winpath=$(command wslpath -w "$item") || return
        command explorer.exe "$winpath"
      done
    }
  fi
  if command -v notepad.exe >/dev/null 2>&1; then alias notepad='notepad.exe'; fi
  if command -v code.exe >/dev/null 2>&1 && ! command -v code >/dev/null 2>&1; then alias code='code.exe'; fi
  if command -v cmd.exe >/dev/null 2>&1; then alias cmd='cmd.exe /c'; fi
  unsetopt BG_NICE
elif [[ $OSTYPE == darwin* ]]; then
  alias flushdns='sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder'
  alias showfiles='defaults write com.apple.finder AppleShowAllFiles -bool true && killall Finder'
  alias hidefiles='defaults write com.apple.finder AppleShowAllFiles -bool false && killall Finder'
fi

function mkt() { mkdir -p nmap content exploits scripts; }

# Parse an existing Nmap text file; works with BSD and GNU awk.
function extractPorts() {
  if [[ $# != 1 || ! -f $1 ]]; then print -u2 'Usage: extractPorts <file>'; return 1; fi
  local ports ip_address
  ports=$(command awk '
    { for(i=1;i<=NF;i++) {
        f=$i; sub(/^[,;]/,"",f)
        if (f ~ /^[0-9]+\/open([\/,;]|$)/ || (f ~ /^[0-9]+\/(tcp|udp)$/ && $(i+1)=="open")) {
          sub(/\/.*/,"",f); if (!seen[f]++) { printf "%s%s",sep,f; sep="," }
        }
      } }' < "$1")
  ip_address=$(command awk 'match($0, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/) { print substr($0,RSTART,RLENGTH); exit }' < "$1")
  print -r -- "[*] IP Address: ${ip_address:-not found}"
  print -r -- "[*] Open ports: ${ports:-not found}"
  if [[ -n $ports ]] && print -rn -- "$ports" | _animerice_clip; then
    print '[*] Ports copied to clipboard.'
  fi
}
function fzf-lovely() {
  local -a opts
  opts=(-m)
  if [[ ${1:-} == h ]]; then opts+=(--reverse --preview-window down:20); fi
  fzf "${opts[@]}" --preview 'if [ -d {} ]; then ls -la -- {}; elif file --mime {} | grep -q binary; then file {}; elif [ -n "$ANIMERICE_BAT" ]; then "$ANIMERICE_BAT" --style=numbers --color=always --line-range :500 -- {}; else head -n 500 -- {}; fi'
}

# Secure erasure cannot be guaranteed on SSDs or copy-on-write filesystems.
function rmk() {
  if [[ $# -eq 0 ]]; then print -u2 'Usage: rmk <file>...'; return 1; fi
  local item answer
  for item in "$@"; do
    [[ -f $item && ! -L $item ]] || { print -u2 -- "Refusing non-regular file: $item"; return 1; }
  done
  print -u2 'Warning: irreversible deletion; secure erasure is not guaranteed.'
  read 'answer?Continue? [y/N] '
  [[ $answer == y || $answer == Y ]] || return 1
  if command -v shred >/dev/null 2>&1; then command shred -zun 10 -v -- "$@"
  elif [[ $OSTYPE == darwin* ]]; then command rm -P -- "$@"
  else print -u2 'shred is not installed.'; return 1; fi
}

[[ ! -f "$HOME/.p10k.zsh" ]] || source "$HOME/.p10k.zsh"
ZSHRC
}

write_p10k() {
    cat > "$1" <<'P10K'
# AnimeDeskRice - based on the original Powerlevel10k rainbow configuration.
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
  typeset -g POWERLEVEL9K_LEFT_PROMPT_ELEMENTS=(os_icon dir vcs status command_execution_time context)
  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(background_jobs)
  typeset -g POWERLEVEL9K_PROMPT_ADD_NEWLINE=true
  typeset -g POWERLEVEL9K_MULTILINE_FIRST_PROMPT_PREFIX=$'%242F\u256d\u2500'
  typeset -g POWERLEVEL9K_MULTILINE_NEWLINE_PROMPT_PREFIX=$'%242F\u251c\u2500'
  typeset -g POWERLEVEL9K_MULTILINE_LAST_PROMPT_PREFIX=$'%242F\u2570\u2500'
  typeset -g POWERLEVEL9K_LEFT_SEGMENT_SEPARATOR=$'\uE0B4'
  typeset -g POWERLEVEL9K_RIGHT_SEGMENT_SEPARATOR=$'\uE0B6'
  typeset -g POWERLEVEL9K_OS_ICON_FOREGROUND=232
  typeset -g POWERLEVEL9K_OS_ICON_BACKGROUND=254
  typeset -g POWERLEVEL9K_DIR_BACKGROUND=93
  typeset -g POWERLEVEL9K_DIR_FOREGROUND=254
  typeset -g POWERLEVEL9K_SHORTEN_STRATEGY=truncate_to_unique
  typeset -g POWERLEVEL9K_SHORTEN_DIR_LENGTH=1
  typeset -g POWERLEVEL9K_DIR_MAX_LENGTH=80
  typeset -g POWERLEVEL9K_VCS_CLEAN_BACKGROUND=2
  typeset -g POWERLEVEL9K_VCS_MODIFIED_BACKGROUND=3
  typeset -g POWERLEVEL9K_VCS_UNTRACKED_BACKGROUND=2
  typeset -g POWERLEVEL9K_VCS_CONFLICTED_BACKGROUND=3
  typeset -g POWERLEVEL9K_VCS_LOADING_BACKGROUND=8
  typeset -g POWERLEVEL9K_VCS_BRANCH_ICON=$'\uF126 '
  typeset -g POWERLEVEL9K_VCS_UNTRACKED_ICON='?'
  typeset -g POWERLEVEL9K_STATUS_OK=true
  typeset -g POWERLEVEL9K_STATUS_OK_VISUAL_IDENTIFIER_EXPANSION=$'\u2714'
  typeset -g POWERLEVEL9K_STATUS_OK_FOREGROUND=255
  typeset -g POWERLEVEL9K_STATUS_OK_BACKGROUND=99
  typeset -g POWERLEVEL9K_STATUS_ERROR=true
  typeset -g POWERLEVEL9K_STATUS_ERROR_VISUAL_IDENTIFIER_EXPANSION=$'\u2718'
  typeset -g POWERLEVEL9K_STATUS_ERROR_FOREGROUND=232
  typeset -g POWERLEVEL9K_STATUS_ERROR_BACKGROUND=196
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_FOREGROUND=255
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_BACKGROUND=105
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_THRESHOLD=3
  typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_PRECISION=0
  typeset -g POWERLEVEL9K_BACKGROUND_JOBS_FOREGROUND=6
  typeset -g POWERLEVEL9K_BACKGROUND_JOBS_BACKGROUND=0
  typeset -g POWERLEVEL9K_CONTEXT_ROOT_FOREGROUND=232
  typeset -g POWERLEVEL9K_CONTEXT_ROOT_BACKGROUND=208
  typeset -g POWERLEVEL9K_CONTEXT_FOREGROUND=3
  typeset -g POWERLEVEL9K_CONTEXT_BACKGROUND=0

  function my_git_formatter() {
    emulate -L zsh
    if [[ -n $P9K_CONTENT ]]; then
      typeset -g my_git_format=$P9K_CONTENT
      return
    fi
    local meta='%7F' clean='%0F' modified='%0F' untracked='%0F' conflicted='%1F' res
    if [[ -n $VCS_STATUS_LOCAL_BRANCH ]]; then
      local branch=${(V)VCS_STATUS_LOCAL_BRANCH}
      (( $#branch > 32 )) && branch[13,-13]=$'\u2026'
      res+="${clean}${(g::)POWERLEVEL9K_VCS_BRANCH_ICON}${branch//\%/%%}"
    fi
    if [[ -n $VCS_STATUS_TAG && -z $VCS_STATUS_LOCAL_BRANCH ]]; then
      local tag=${(V)VCS_STATUS_TAG}
      (( $#tag > 32 )) && tag[13,-13]=$'\u2026'
      res+="${meta}#${clean}${tag//\%/%%}"
    fi
    [[ -z $VCS_STATUS_LOCAL_BRANCH && -z $VCS_STATUS_TAG ]] && res+="${meta}@${clean}${VCS_STATUS_COMMIT[1,8]}"
    if [[ -n ${VCS_STATUS_REMOTE_BRANCH:#$VCS_STATUS_LOCAL_BRANCH} ]]; then
      res+="${meta}:${clean}${(V)VCS_STATUS_REMOTE_BRANCH//\%/%%}"
    fi
    if [[ $VCS_STATUS_COMMIT_SUMMARY == (|*[^[:alnum:]])(wip|WIP)(|[^[:alnum:]]*) ]]; then res+=" ${modified}wip"; fi
    if (( VCS_STATUS_COMMITS_AHEAD || VCS_STATUS_COMMITS_BEHIND )); then
      (( VCS_STATUS_COMMITS_BEHIND )) && res+=" ${clean}"$'\u21e3'"${VCS_STATUS_COMMITS_BEHIND}"
      (( VCS_STATUS_COMMITS_AHEAD && !VCS_STATUS_COMMITS_BEHIND )) && res+=' '
      (( VCS_STATUS_COMMITS_AHEAD )) && res+="${clean}"$'\u21e1'"${VCS_STATUS_COMMITS_AHEAD}"
    fi
    [[ -z $VCS_STATUS_ACTION ]] || res+=" ${conflicted}${VCS_STATUS_ACTION}"
    (( VCS_STATUS_NUM_CONFLICTED )) && res+=" ${conflicted}~${VCS_STATUS_NUM_CONFLICTED}"
    (( VCS_STATUS_NUM_STAGED     )) && res+=" ${modified}+${VCS_STATUS_NUM_STAGED}"
    (( VCS_STATUS_NUM_UNSTAGED   )) && res+=" ${modified}!${VCS_STATUS_NUM_UNSTAGED}"
    (( VCS_STATUS_NUM_UNTRACKED  )) && res+=" ${untracked}${(g::)POWERLEVEL9K_VCS_UNTRACKED_ICON}${VCS_STATUS_NUM_UNTRACKED}"
    (( VCS_STATUS_HAS_UNSTAGED == -1 )) && res+=" ${modified}"$'\u2500'
    typeset -g my_git_format=$res
  }
  functions -M my_git_formatter 2>/dev/null
  typeset -g POWERLEVEL9K_VCS_MAX_INDEX_SIZE_DIRTY=-1
  typeset -g POWERLEVEL9K_VCS_DISABLED_WORKDIR_PATTERN='~'
  typeset -g POWERLEVEL9K_VCS_DISABLE_GITSTATUS_FORMATTING=true
  typeset -g POWERLEVEL9K_VCS_CONTENT_EXPANSION='${$((my_git_formatter()))+${my_git_format}}'
  typeset -g POWERLEVEL9K_VCS_{STAGED,UNSTAGED,UNTRACKED,CONFLICTED,COMMITS_AHEAD,COMMITS_BEHIND}_MAX_NUM=-1
  typeset -g POWERLEVEL9K_TRANSIENT_PROMPT=always
  typeset -g POWERLEVEL9K_INSTANT_PROMPT=quiet
  typeset -g POWERLEVEL9K_DISABLE_HOT_RELOAD=true
}
typeset -g POWERLEVEL9K_CONFIG_FILE=${${(%):-%x}:a}
(( ${#p10k_config_opts} )) && setopt ${p10k_config_opts[@]}
'builtin' 'unset' 'p10k_config_opts'
P10K
}

write_kitty() {
    local dest=$1
    {
        cat <<'EOF'
# AnimeDeskRice - Kitty configuration
font_family JetBrainsMono Nerd Font
bold_font auto
italic_font auto
bold_italic_font auto
EOF
        if [[ $PROFILE == macos ]]; then printf 'font_size 12.0\n'; else printf 'font_size 10.0\n'; fi
        if [[ $PROFILE == debian ]]; then
            cat <<'EOF'
background #300a24
color0 #000000
color8 #555555
color1 #cc0000
color9 #ef2929
color2 #4e9a06
color10 #8ae234
color3 #c4a000
color11 #fce94f
color4 #3465a4
color12 #729fcf
color5 #75507b
color13 #ad7fa8
color6 #06989a
color14 #34e2e2
color7 #d3d7cf
color15 #eeeeec
EOF
        else
            cat <<'EOF'
background #111111
color0 #000000
color8 #555555
color1 #ff6b6b
color9 #ff6b6b
color2 #4ecdc4
color10 #4ecdc4
color3 #45b7d1
color11 #45b7d1
color4 #4d96be
color12 #4d96be
color5 #c678dd
color13 #c678dd
color6 #5bc0eb
color14 #5bc0eb
color7 #ffffff
color15 #ffffff
EOF
        fi
        cat <<'EOF'
foreground #ffffff
selection_background #444444
selection_foreground #ffffff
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
EOF
        if [[ $PROFILE == macos ]]; then
            cat <<'EOF'
map cmd+c copy_to_clipboard
map cmd+v paste_from_clipboard
map cmd+t new_tab
map cmd+w close_tab
map cmd+enter toggle_fullscreen
map alt+left send_text all \x1bb
map alt+right send_text all \x1bf
EOF
        fi
    } > "$dest"
}
write_tmux() {
    local dest=$1 clipboard
    case "$PROFILE" in
        wsl) clipboard='clip.exe';;
        macos) clipboard='pbcopy';;
        *) clipboard='if [ -n "$WAYLAND_DISPLAY" ] && command -v wl-copy >/dev/null 2>&1; then wl-copy; elif [ -n "$DISPLAY" ] && command -v xclip >/dev/null 2>&1; then xclip -selection clipboard -in; else cat >/dev/null; fi';;
    esac
    {
        cat <<'EOF'
# AnimeDeskRice - Tmux configuration
set -g history-limit 10000
set -g allow-rename off
set -g mouse on
setw -g mode-keys vi
EOF
        if [[ $TMUX_PREFIX != C-b ]]; then printf 'unbind-key C-b\n'; fi
        printf 'set -g prefix %s\nbind-key %s send-prefix\n' "$TMUX_PREFIX" "$TMUX_PREFIX"
        # Single quotes prevent expansion by tmux; the clipboard shell expands them.
        printf "bind-key -T copy-mode-vi y send-keys -X copy-pipe-and-cancel '%s'\n" "$clipboard"
        printf "bind-key -T copy-mode-vi MouseDragEnd1Pane send-keys -X copy-pipe-and-cancel '%s'\n" "$clipboard"
    } > "$dest"
}
write_wsl_guide() {
    cat > "$1" <<EOF
# AnimeDeskRice: Windows Subsystem for Linux

1. Download JetBrainsMono Nerd Font: $FONT_URL
2. Extract and install the TTF font files in Windows, not inside WSL.
3. Windows Terminal > Settings > your WSL profile > Appearance > Font face:
   JetBrainsMono Nerd Font.
4. For VS Code, set Terminal > Integrated: Font Family to JetBrainsMono Nerd Font.

Windows clipboard integration uses clip.exe and powershell.exe when available.
Use the native wslpath command to convert between Windows and Linux paths.
Kitty installation is intentionally skipped inside WSL.
EOF
}
configure_existing_terminal() {
    local schema id rc
    [[ $TERMINAL != skip ]] || return 0
    case "$TERMINAL" in
        gnome|mate)
            if ! has gsettings; then warn 'gsettings not available. Set the font manually.'; return; fi
            if [[ $TERMINAL == gnome ]]; then
                if ! id=$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null); then
                    warn 'GNOME Terminal profile unavailable. Set the font manually.'; return
                fi
                id=${id//\'/}
                schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:$id/"
            else schema='org.mate.terminal.profile:/org/mate/terminal/profiles/default/'; fi
            if ! { printf 'Schema: %s\n' "$schema"; gsettings get "$schema" font && gsettings get "$schema" use-system-font; } > "$BACKUP_DIR/$TERMINAL-font-settings.txt" 2>/dev/null; then
                warn 'Could not back up terminal font settings. Set the font manually.'; return
            fi
            if ! gsettings set "$schema" font 'JetBrainsMono Nerd Font 10' || ! gsettings set "$schema" use-system-font false; then
                warn 'Terminal font could not be fully configured. Set it manually.'
            fi
            ;;
        xfce)
            rc="$HOME/.config/xfce4/terminal/terminalrc"
            if [[ -f $rc ]]; then
                awk 'BEGIN{done=0; section=0}
                /^\[/ {if(section && !done){print "FontName=JetBrainsMono Nerd Font 10"; done=1} section=($0=="[Configuration]")}
                section && /^FontName=/ {if(!done){print "FontName=JetBrainsMono Nerd Font 10";done=1} next}
                {print}
                END{if(!done){if(!section)print "[Configuration]";print "FontName=JetBrainsMono Nerd Font 10"}}' "$rc" > "$WORK_DIR/terminalrc"
            else printf '[Configuration]\nFontName=JetBrainsMono Nerd Font 10\n' > "$WORK_DIR/terminalrc"; fi
            install_config "$WORK_DIR/terminalrc" "$rc"
            ;;
    esac
}
configure_all() {
    local zsh_bin
    zsh_bin=$(command -v zsh) || die 'ZSH not available after installation.'
    write_zshrc "$WORK_DIR/zshrc"
    write_p10k "$WORK_DIR/p10k.zsh"
    # Check generated ZSH files before changing the user's existing files.
    "$zsh_bin" -n "$WORK_DIR/zshrc"
    "$zsh_bin" -n "$WORK_DIR/p10k.zsh"
    install_config "$WORK_DIR/zshrc" "$HOME/.zshrc"
    install_config "$WORK_DIR/p10k.zsh" "$HOME/.p10k.zsh"
    if [[ $KITTY == yes ]]; then
        write_kitty "$WORK_DIR/kitty.conf"
        install_config "$WORK_DIR/kitty.conf" "$HOME/.config/kitty/kitty.conf"
        if [[ $KITTY_DEFAULT == yes ]]; then
            local kitty_bin
            kitty_bin=$(command -v kitty) || die 'Kitty is not available in PATH.'
            sudo update-alternatives --install /usr/bin/x-terminal-emulator x-terminal-emulator "$kitty_bin" 50
            sudo update-alternatives --set x-terminal-emulator "$kitty_bin"
        fi
    fi
    if [[ $TMUX == yes ]]; then
        write_tmux "$WORK_DIR/tmux.conf"
        install_config "$WORK_DIR/tmux.conf" "$HOME/.tmux.conf"
    fi
    if [[ $PROFILE == wsl ]]; then
        write_wsl_guide "$WORK_DIR/WSL_SETUP_INSTRUCTIONS.md"
        install_config "$WORK_DIR/WSL_SETUP_INSTRUCTIONS.md" "$HOME/WSL_SETUP_INSTRUCTIONS.md"
    fi
    configure_existing_terminal
}
set_login_shell() {
    local shell_path
    [[ $CHANGE_SHELL == yes ]] || return 0
    if [[ $PROFILE == macos ]]; then shell_path=/bin/zsh; else shell_path=$(command -v zsh); fi
    if [[ ! -x $shell_path ]] || ! grep -Fxq "$shell_path" /etc/shells; then
        warn "Cannot set login shell: $shell_path not listed in /etc/shells. Change it manually."; return
    fi
    if [[ $PROFILE == macos ]]; then
        if ! chsh -s "$shell_path"; then warn 'Could not change login shell. Run chsh manually.'; fi
    else
        if ! sudo chsh -s "$shell_path" "$(id -un)"; then warn 'Could not change login shell. Run chsh manually.'; fi
    fi
}

main() {
    local detect_only=no
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --help|-h) usage; return;;
            --detect) detect_only=yes;;
            --dry-run) DRY_RUN=yes;;
            --system) [[ $# -ge 2 ]] || die '--system requires a profile.'; PROFILE=$2; shift;;
            *) die "Unknown option: $1 (use --help)";;
        esac
        shift
    done
    printf '%s\n' "${PURPLE}========== A N I M E D E S K R I C E ==========${RESET}"
    detect_system
    show_detection
    [[ $detect_only != yes ]] || return 0
    [[ $DRY_RUN == yes || $EUID -ne 0 ]] || die 'Run as your normal user, not as root or with sudo.'
    if [[ $PROFILE == unknown ]]; then select_system; fi
    profile_compatible "$PROFILE" || die "Profile '$PROFILE' is incompatible with this environment."
    if [[ $DETECTED != unknown && $PROFILE != "$DETECTED" ]]; then
        warn 'Selected profile differs from detection. Only compatible package-manager profiles are permitted.'
    fi
    if [[ $DRY_RUN != yes ]]; then
        [[ -z ${ZDOTDIR:-} || $ZDOTDIR == "$HOME" ]] || die 'Custom ZDOTDIR detected; this installer writes configurations to HOME.'
        [[ -z ${XDG_CONFIG_HOME:-} || $XDG_CONFIG_HOME == "$HOME/.config" ]] || die 'Custom XDG_CONFIG_HOME detected; this installer writes Kitty/XFCE configuration to HOME/.config.'
        [[ $MANAGER == brew ]] || has sudo || die 'sudo is required for Linux package installation.'
    fi
    select_components
    show_plan
    if [[ $DRY_RUN == yes ]]; then info 'Dry run complete. Nothing was changed.'; return; fi
    if ! ask 'Start installation?' n; then info 'Installation cancelled.'; return; fi
    WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/animerice.XXXXXX")
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    umask 077
    mkdir -p "$HOME/.local/state/AnimeDeskRice/backups"
    BACKUP_DIR=$(mktemp -d "$HOME/.local/state/AnimeDeskRice/backups/$(date +%Y%m%d-%H%M%S).XXXXXX")
    trap 'warn "Installation stopped. Existing configuration backups (if any): $BACKUP_DIR"' ERR
    install_packages
    install_fonts
    install_zsh_components
    configure_all
    set_login_shell
    printf '\n'
    info 'Installation complete. Open a new terminal or run: exec zsh -l'
    info "Backups: $BACKUP_DIR"
    if [[ $PROFILE == wsl ]]; then info "Windows font instructions: $HOME/WSL_SETUP_INSTRUCTIONS.md"; fi
    return 0
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
