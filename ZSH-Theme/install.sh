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
