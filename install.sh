#!/usr/bin/env bash
# NixBash Installer - non-interactive, including on Apple's Bash 3.2.
# Use a local checkout or stream this file to bash. Run as the shell owner.
set -euo pipefail

info() { printf '[NixBash] %s\n' "$*"; }
warn() { printf '[NixBash] Warning: %s\n' "$*" >&2; }
fail() { printf '[NixBash] Error: %s\n' "$*" >&2; exit 1; }

detect_platform() {
    PLATFORM=$(uname -s)
    MANAGER=none
    case "$PLATFORM" in
        Darwin)
            PLATFORM=macos
            if ! command -v brew >/dev/null; then
                for prefix in /opt/homebrew /usr/local; do
                    if [ -x "$prefix/bin/brew" ]; then
                        export PATH="$prefix/bin:$prefix/sbin:$PATH"
                        break
                    fi
                done
            fi
            if command -v brew >/dev/null; then MANAGER=brew; fi
            ;;
        Linux)
            if [ -r /etc/os-release ]; then
                # shellcheck source=/dev/null
                PLATFORM=$( . /etc/os-release; printf '%s' "${ID:-linux}" )
            fi
            if [ "$PLATFORM" = arch ] && { [ -f /usr/share/omarchy/default/bash/rc ] ||
                [ -f "$HOME/.local/share/omarchy/default/bash/rc" ]; }; then
                PLATFORM=omarchy
            fi
            case "$PLATFORM" in
                ubuntu|debian|raspbian) MANAGER=apt-get ;;
                arch|omarchy) MANAGER=pacman ;;
                *)
                    for pm in apt-get dnf pacman; do
                        if command -v "$pm" >/dev/null; then MANAGER=$pm; break; fi
                    done ;;
            esac
            if ! command -v "$MANAGER" >/dev/null; then MANAGER=none; fi
            ;;
    esac
}

# Only package commands get privileges. Never run Homebrew through sudo.
as_root() {
    if [ "$EUID" -eq 0 ]; then "$@"; else sudo -n "$@"; fi
}

install_packages() {
    local tool cmd pkg completion policy
    local -a missing=()
    case "$MANAGER" in
        none)
            if [ "$PLATFORM" = macos ]; then
                warn "Homebrew not found. The shell works without it. Install Homebrew and rerun for optional tools."
            else
                warn "No supported package manager. Skipping tools."
            fi
            return 1 ;;
        brew)
            if [ "$EUID" -eq 0 ]; then warn "Homebrew requires an ordinary user."; return 1; fi
            export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
            ;;
    esac

    for tool in git curl rsync bat fzf rg:ripgrep tree htop btop ncdu fastfetch eza zoxide; do
        cmd=${tool%:*}
        pkg=${tool#*:}
        if [ "$cmd" = bat ] && command -v batcat >/dev/null; then continue; fi
        if ! command -v "$cmd" >/dev/null; then missing+=("$pkg"); fi
    done

    if [ "$MANAGER" != brew ]; then
        if ! command -v vi >/dev/null && ! command -v nano >/dev/null; then missing+=(nano); fi
        if [ "$MANAGER" = apt-get ] && [ ! -s /etc/ssl/certs/ca-certificates.crt ]; then
            missing+=(ca-certificates)
        fi
        if [ ! -r /usr/share/bash-completion/bash_completion ] && [ ! -r /etc/bash_completion ]; then
            missing+=(bash-completion)
        fi
        if ! command -v ss >/dev/null; then
            case "$MANAGER" in
                dnf) missing+=(iproute) ;;
                *)   missing+=(iproute2) ;;
            esac
        fi
    elif [ "${BASH_VERSINFO[0]}" -ge 5 ]; then
        completion=$(brew --prefix)/etc/profile.d/bash_completion.sh
        if [ ! -r "$completion" ]; then missing+=(bash-completion@2); fi
    fi
    if [ "${#missing[@]}" -eq 0 ]; then info "Tools already available."; return 0; fi
    if [ "$MANAGER" != brew ] && [ "$EUID" -ne 0 ] && ! sudo -n true 2>/dev/null; then
        warn "No cached sudo access. Skipping packages. Run sudo -v then rerun as yourself."
        return 1
    fi

    info "Requested packages: ${missing[*]}"
    case "$MANAGER" in
        apt-get)
            as_root apt-get -o APT::Update::Error-Mode=any update || {
                warn "APT refresh failed. Check the configured repositories."
                return 1
            }
            # Newer tools are absent from some LTS releases. One unavailable
            # package must not prevent all the others from being installed.
            local -a available=()
            # Read the whole result. A short-circuiting grep can terminate
            # apt-cache with SIGPIPE and make pipefail reject valid packages.
            policy=$(LC_ALL=C apt-cache policy "${missing[@]}") || return 1
            for pkg in "${missing[@]}"; do
                if awk -v name="$pkg:" '$1==name {found=1}
                    found && $1=="Candidate:" {ok=($2!="(none)"); exit} END {exit !ok}' <<< "$policy"; then
                    available+=("$pkg")
                else
                    warn "$pkg has no candidate in these repositories. Skipping."
                fi
            done
            if [ "${#available[@]}" -eq 0 ]; then
                info "No further packages available from these repositories."
                return 0
            fi
            # Minimal Ubuntu images omit /usr/share/doc. Older fzf packages
            # put their only Bash key bindings there. Include just those files
            # for this transaction, without changing global dpkg settings.
            as_root env DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends --no-remove \
                -o DPkg::Lock::Timeout=60 -o Dpkg::Options::=--force-confold \
                -o 'Dpkg::Options::=--path-include=/usr/share/doc/fzf/examples/*.bash' \
                install "${available[@]}" || return 1
            ;;
        pacman) as_root pacman -S --needed --noconfirm "${missing[@]}" || return 1 ;;
        dnf)
            local failed=0
            for pkg in "${missing[@]}"; do
                as_root dnf -y install "$pkg" || failed=1
            done
            if [ "$failed" = 1 ]; then return 1; fi ;;
        brew)   brew install "${missing[@]}" || return 1 ;;
    esac
    info "Package transaction completed."
}

# Stage on the destination filesystem. Only transient files from this run
# are discarded. A modified startup file always has a unique backup.
temp=''
cleanup() { if [ -n "$temp" ]; then rm -f "$temp"; fi; }
trap cleanup EXIT

backup() {
    local saved
    saved=$(mktemp "$1.pre-nixbash.XXXXXXXX")
    cp -p "$1" "$saved"
    info "Backup: $saved"
}

install_payload() {
    local dir file source_dir
    dir="$HOME/.config/nixbash"
    file="$dir/bashrc"
    mkdir -p "$dir"
    temp=$(mktemp "$dir/.bashrc.XXXXXXXX")
    source_dir=''
    if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
        source_dir=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    fi
    if [ -n "$source_dir" ] && [ -f "$source_dir/.bashrc" ] && [ "$source_dir" != "$HOME" ]; then
        info "Using local checkout $source_dir"
        cat "$source_dir/.bashrc" > "$temp"
    else
        info "Downloading the NixBash configuration."
        curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 60 \
            https://raw.githubusercontent.com/nixfred/nixbash/main/.bashrc -o "$temp" ||
            fail "Download failed. Startup files are unchanged."
    fi
    if [ "$(head -n 1 "$temp")" != '# NixBash managed shell' ] ||
        [ "$(tail -n 1 "$temp")" != '# End NixBash' ] ||
        ! "$BASH" --noprofile --norc -n "$temp"; then
        fail "Incomplete or invalid shell configuration. Startup files are unchanged."
    fi
    if [ -f "$file" ]; then
        if cmp -s "$temp" "$file"; then
            cleanup
            temp=''
            info "Configuration already current."
            return 0
        fi
        backup "$file"
    fi
    mv "$temp" "$file"
    temp=''
}

add_hook() {
    local file=$1 hook=$2
    if [ -f "$file" ] && grep -qxF "$hook" "$file"; then return 0; fi
    temp=$(mktemp "$file.nixbash.XXXXXXXX")
    if [ -f "$file" ]; then
        cp -p "$file" "$temp"
        printf '\n' >> "$temp"
    fi
    if [ "$file" = "$HOME/.bashrc" ] && [ "$PLATFORM" = omarchy ] &&
        [ ! -s "$file" ] && [ -r /etc/skel/.bashrc ]; then
        cat /etc/skel/.bashrc > "$temp"
        printf '\n' >> "$temp"
    fi
    printf '%s\n' "$hook" >> "$temp"
    "$BASH" --noprofile --norc -n "$temp" || fail "Check the syntax of $file. Left it unchanged."
    if [ -f "$file" ]; then backup "$file"; fi
    mv "$temp" "$file"
    temp=''
    info "Added the NixBash loader to $file"
}

main() {
    local mode=install skip=${NIXBASH_SKIP_PACKAGES:-0} preview=0 profile file mask
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --no-packages) skip=1 ;;
            --packages-only) mode=packages ;;
            --dry-run) preview=1 ;;
            --help|-h) info "Usage: bash install.sh [--no-packages | --packages-only] [--dry-run]"; return 0 ;;
            *) fail "Unknown argument $1. See --help." ;;
        esac
        shift
    done
    if [ "$mode" = packages ] && [ "$skip" = 1 ]; then
        fail "Choose either --packages-only or --no-packages."
    fi
    detect_platform
    info "Detected $PLATFORM, package manager $MANAGER, Bash $BASH_VERSION."
    if [ "$mode" = packages ]; then
        if [ "$preview" = 1 ]; then info "Dry run. Packages only. No changes."; return 0; fi
        install_packages </dev/null || fail "Package installation did not complete."
        return 0
    fi
    if [ "$EUID" -eq 0 ] && [ "${SUDO_USER:-root}" != root ]; then
        fail "Run as your own account. Use sudo -v beforehand for optional packages."
    fi
    [[ ${HOME:-} = /* && $HOME != / && -d $HOME && -w $HOME ]] || fail "A writable home directory is required."

    # Follow Bash login precedence. Creating .bash_profile unconditionally
    # would hide the Ubuntu .profile (and any settings in it).
    profile="$HOME/.bash_profile"
    for file in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
        if [ -e "$file" ] || [ -L "$file" ]; then profile=$file; break; fi
    done
    if [ -L "$HOME/.config/nixbash" ]; then fail "Refusing a symlinked NixBash directory."; fi
    for file in "$HOME/.bashrc" "$profile" "$HOME/.config/nixbash/bashrc"; do
        if [ -L "$file" ] || { [ -e "$file" ] && [ ! -f "$file" ]; }; then
            fail "Leaving symlink or special file untouched: $file. See README for manual integration."
        fi
    done
    # Reject invalid or read-only profiles before publishing either hook.
    for file in "$HOME/.bashrc" "$profile"; do
        if [ -f "$file" ]; then
            if [ ! -r "$file" ] || [ ! -w "$file" ]; then fail "Cannot update $file."; fi
            "$BASH" --noprofile --norc -n "$file" || fail "Fix the existing syntax error in $file first."
        fi
    done
    if [ -f "$HOME/.bashrc" ] && grep -q '^# NixBash - Fast Linux Server Shell Environment' "$HOME/.bashrc"; then
        fail "Legacy NixBash found. Preserve local edits and follow the README migration instructions."
    fi
    info "Shell owner: $(id -un). Login file: $profile"
    if [ "$preview" = 1 ]; then info "Dry run. No changes."; return 0; fi

    mask=$(umask)
    umask 077
    install_payload
    # HOME, shell flags and the loader guard must expand at login.
    # shellcheck disable=SC2016
    add_hook "$HOME/.bashrc" 'if [ -n "${BASH_VERSION:-}" ] && [ -r "$HOME/.config/nixbash/bashrc" ]; then . "$HOME/.config/nixbash/bashrc"; fi # NixBash'
    # shellcheck disable=SC2016
    add_hook "$profile" 'case $- in *i*) if [ -n "${BASH_VERSION:-}" ] && [ -z "${_NIXBASH_LOADED:-}" ] && [ -r "$HOME/.bashrc" ]; then . "$HOME/.bashrc"; fi ;; esac # NixBash'
    umask "$mask"
    if [ "$skip" != 1 ]; then
        install_packages </dev/null || warn "Optional tools incomplete. The shell remains usable."
    fi
    info "Installed. Start a fresh Bash session with: exec bash -l"
    info "Put local overrides in $HOME/.bashrc_local."
}

main "$@"
