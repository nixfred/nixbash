#!/usr/bin/env bash
# NixBash Interactive Setup - Full server provisioning
# https://github.com/nixfred/nixbash
#
# Usage: curl -fsSL https://raw.githubusercontent.com/nixfred/nixbash/main/setup.sh | sudo bash
#
# Interactive first-boot setup for fresh Linux servers.
# For non-interactive shell-only install, use install.sh instead.

set +x
set -euo pipefail

# The server steps write Debian-family system files. On desktops, offer the
# standard installer under the original login account, even after sudo.
desktop_setup() {
    local answer checkout='' file=${BASH_SOURCE[0]:-}
    local -a shell=("$BASH")
    if (( EUID == 0 )); then
        if [[ -z ${SUDO_USER:-} || ${SUDO_USER:-} == root || $(id -u "$SUDO_USER") == 0 ]]; then
            echo "Run bash install.sh from your regular account for this platform." >&2
            return 1
        fi
        shell=(sudo -n -H -u "$SUDO_USER" -- /bin/bash)
    fi
    echo "The full server wizard is for Ubuntu and Debian. This system supports the Bash environment."
    if ! (: </dev/tty) 2>/dev/null; then
        echo "Use bash install.sh for an unattended shell installation." >&2
        return 1
    fi
    read -rp "Install NixBash for the current account instead? [y/N] " answer </dev/tty || return 1
    if [[ ! $answer =~ ^[Yy]([Ee][Ss])?$ ]]; then echo "Nothing changed."; return 0; fi
    if [[ -n $file && -f $file ]]; then
        checkout=$(cd -P -- "$(dirname -- "$file")" && pwd)
    fi
    if [[ -n $checkout && -f $checkout/install.sh && -f $checkout/.bashrc ]] &&
        grep -qxF '# NixBash managed shell' "$checkout/.bashrc"; then
        "${shell[@]}" "$checkout/install.sh" </dev/null
    else
        curl -fsSL --proto '=https' --max-time 60 \
            https://raw.githubusercontent.com/nixfred/nixbash/main/install.sh | "${shell[@]}"
    fi
}

if [[ $(uname -s) != Linux || ! -f /etc/debian_version ]] || ! command -v apt-get >/dev/null; then
    desktop_setup
    exit 0
fi
if (( EUID != 0 )); then
    echo "Run 'sudo bash setup.sh' for server provisioning or 'bash install.sh' as your regular user for the shell alone." >&2
    exit 1
fi
if ! (: </dev/tty) 2>/dev/null; then
    echo "Server setup requires an interactive terminal. Nothing changed." >&2
    exit 1
fi
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export DEBIAN_FRONTEND=noninteractive

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
RED='\033[0;31m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

info()  { echo -e "${CYAN}[NixSetup]${RESET} $*"; }
ok()    { echo -e "${GREEN}[NixSetup]${RESET} ✅ $*"; }
WARNINGS=0
warn()  { WARNINGS=$((WARNINGS + 1)); echo -e "${YELLOW}[NixSetup]${RESET} ⚠️  $*" >&2; }
fail()  { echo -e "${RED}[NixSetup]${RESET} ❌ $*" >&2; exit 1; }
step()  { echo -e "\n${BOLD}${CYAN}━━ Step $1/$TOTAL_STEPS: $2 ━━${RESET}"; }

ask() {
    local prompt="$1" default="${2:-}" var
    read -rp "[?] ${prompt}${default:+ [${default}]}: " var </dev/tty || fail "Input interrupted. Stopping."
    printf '%s\n' "${var:-$default}"
}

ask_yn() {
    local prompt="$1" default="${2:-y}" answer
    read -rp "[?] ${prompt} [${default}]: " answer </dev/tty || fail "Input interrupted. Stopping."
    answer="${answer:-$default}"
    [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]
}

ask_secret() {
    local prompt="$1" var=""
    IFS= read -rsp "[?] ${prompt}: " var </dev/tty || fail "Input interrupted. Stopping."
    echo "" > /dev/tty
    printf '%s' "$var"
}

# Keep subprocesses away from a piped copy of the wizard and the caller's
# personal shell configuration. All user-owned files are written as that user.
as_target() {
    (cd "$TARGET_HOME" && sudo -n -H -u "$TARGET_USER" -- env -i \
        HOME="$TARGET_HOME" USER="$TARGET_USER" LOGNAME="$TARGET_USER" \
        PATH=/usr/local/bin:/usr/bin:/bin SHELL=/bin/bash LANG=C.UTF-8 "$@")
}

apt_install() {
    apt-get -o DPkg::Lock::Timeout=60 -o Dpkg::Options::="--force-confold" \
        install -y --no-remove "$@"
}

# Filter a group before installing it, so one package absent on an older
# release does not block all the packages in the same group.
install_group() {
    local policy name
    local -a available=()
    if ! policy=$(LC_ALL=C apt-cache policy "$@"); then
        warn "Could not check package availability for $*"
        return
    fi
    for name in "$@"; do
        if awk -v p="$name:" '$1==p {pkg=1} pkg && $1=="Candidate:" {ok=($2!="(none)"); exit} END {exit !ok}' <<< "$policy"; then
            available+=("$name")
        else
            warn "Package unavailable: $name"
        fi
    done
    if (( ${#available[@]} )); then
        apt_install "${available[@]}" || warn "Failed package group: ${available[*]}"
    fi
}

# Only protected, root-owned files may supply the privileged package step.
trusted_checkout() {
    local dir=$1 path owner mode
    [[ -f $dir/install.sh && -f $dir/.bashrc ]] || return 1
    local -a paths=("$dir/install.sh" "$dir/.bashrc" /)
    while [[ $dir != / ]]; do
        paths+=("$dir")
        dir=$(dirname -- "$dir")
    done
    for path in "${paths[@]}"; do
        [[ ! -L $path ]] || return 1
        read -r owner mode < <(stat -c '%u %a' -- "$path") || return 1
        [[ $owner == 0 ]] || return 1
        (( (8#$mode & 022) == 0 )) || return 1
    done
}

# Stage once in a root-owned directory. No curl failure can turn into an
# apparently successful empty pipe, and a target account cannot swap scripts.
stage_installer() {
    local checkout='' source_file=${BASH_SOURCE[0]:-}
    if [[ -n $source_file && -f $source_file ]]; then
        checkout=$(cd -- "$(dirname -- "$source_file")" && pwd -P)
    fi
    if [[ -n $checkout ]] && trusted_checkout "$checkout"; then
        info "Using protected local checkout $checkout"
        install -m 0644 "$checkout/.bashrc" "$STAGE/.bashrc"
        install -m 0644 "$checkout/install.sh" "$STAGE/install.sh"
    else
        info "Fetching the NixBash installer from the official HTTPS source"
        curl -fsSL --proto '=https' --max-time 60 \
            https://raw.githubusercontent.com/nixfred/nixbash/main/install.sh -o "$STAGE/install.sh" \
            || fail "NixBash installer download failed."
        chmod 0644 "$STAGE/install.sh"
    fi
    # A cached legacy installer ignores --packages-only and would modify
    # root's Bash files. Reject that version and any truncated response.
    if [[ $(sed -n '2p' "$STAGE/install.sh") != '# NixBash Installer'* ]] \
        || ! grep -Fq -- '--packages-only)' "$STAGE/install.sh" \
        || [[ $(tail -n 1 "$STAGE/install.sh") != 'main "$@"' ]] \
        || ! bash -n "$STAGE/install.sh"; then
        fail "NixBash installer is stale, incomplete or invalid. Retry with a current checkout."
    fi
    chmod 0711 "$STAGE"
}

finish_setup() {
    local status=$?
    if [[ -n ${STAGE:-} ]]; then
        rm -f "$STAGE/install.sh" "$STAGE/.bashrc" "$STAGE/tailscale.sh" "$STAGE/claude.sh"
        rmdir "$STAGE" || warn "Check temporary files in $STAGE"
    fi
    # A fast failure can otherwise close the terminal before tee logs the error.
    exec >&3 2>&4 3>&- 4>&-
    wait "$LOG_TEE" || fail "Could not flush setup log $LOG_FILE"
    exit "$status"
}

# Parse the entire wizard before mutating the system. A truncated download
# cannot leave a half-executed setup or feed script text to apt.
main() {

START_TIME=$(date +%s)

echo ""
echo -e "${BOLD}${CYAN}⚡ NixBash Interactive Setup${RESET}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "  Full server provisioning for fresh apt-based Linux boxes"
echo -e "  ${DIM}Running as root on $(hostname) at $(date '+%Y-%m-%d %H:%M:%S %Z')${RESET}"
echo -e "  For shell-only install, use ${BOLD}install.sh${RESET} instead"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""

# ══════════════════════════════════════════════════════════════════
# GATHER CHOICES
# ══════════════════════════════════════════════════════════════════

# ── User Setup ────────────────────────────────────────────────────
echo -e "${BOLD}── User Setup ──${RESET}"
CREATE_USER="n"
SET_PASS="n"
NOPASSWD="n"
EXISTING_USER=""
# Rerun support: when launched with sudo from an existing account, set that
# account up instead of asking to create one.
INVOKER="${SUDO_USER:-}"
if [ -n "$INVOKER" ] && [ "$INVOKER" != "root" ] && id "$INVOKER" &>/dev/null \
   && ask_yn "Set up the current user '${INVOKER}' (already exists)?" "y"; then
    EXISTING_USER="$INVOKER"
    ok "Setting up existing user '${INVOKER}' -- password unchanged"
elif ask_yn "Create (or set up) a sudo user?"; then
    CREATE_USER="y"
    # FIX: validate username BEFORE password loop, reject dangerous characters
    while true; do
        NEW_USER=$(ask "Username")
        if [ -z "$NEW_USER" ]; then
            warn "Username cannot be empty -- try again"
        elif ! [[ "$NEW_USER" =~ ^[a-z_][a-z0-9._-]*$ ]]; then
            warn "Username must start with a lowercase letter or _, then lowercase letters, numbers, . _ - -- try again"
        elif [ "${#NEW_USER}" -gt 32 ]; then
            warn "Username cannot exceed 32 characters -- try again"
        elif id "$NEW_USER" &>/dev/null && [[ $(id -u "$NEW_USER") -lt 1000 || "$NEW_USER" == nobody ]]; then
            warn "Choose a regular user, not a system account"
        else
            break
        fi
    done
    SET_PASS="y"
    if id "$NEW_USER" &>/dev/null; then
        info "User '${NEW_USER}' already exists -- it will be set up, not recreated"
        ask_yn "Reset ${NEW_USER}'s password?" "n" || SET_PASS="n"
    fi
    while [ "$SET_PASS" = "y" ]; do
        NEW_PASS=$(ask_secret "Password for ${NEW_USER}")
        NEW_PASS2=$(ask_secret "Confirm password")
        if [ -z "$NEW_PASS" ]; then
            warn "Password cannot be empty -- try again"
        elif [ "$NEW_PASS" != "$NEW_PASS2" ]; then
            warn "Passwords do not match -- try again"
        else
            ok "Password confirmed"
            break
        fi
    done
    if ask_yn "Grant unrestricted passwordless sudo to ${NEW_USER}?" "n"; then NOPASSWD="y"; fi
elif ask_yn "Configure the root account itself, including its Bash environment?" "n"; then
    EXISTING_USER=root
else
    info "No target account selected. Nothing changed."
    exit 0
fi

# ── Hostname ──────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}── System ──${RESET}"
CURRENT_HOST=$(hostname)
while true; do
    NEW_HOST=$(ask "Hostname" "$CURRENT_HOST")
    [[ "$NEW_HOST" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] && break
    warn "Hostname: letters, numbers and hyphens only (no dots/spaces, not starting or ending with -) -- try again"
done

# ── Timezone ──────────────────────────────────────────────────────
CURRENT_TZ=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo "UTC")
# Numbered menu so only a real zoneinfo name can be chosen (a typed "CST"
# once left a box on UTC).
TZ_CHOICES=(America/New_York America/Chicago America/Denver America/Phoenix
            America/Los_Angeles America/Anchorage Pacific/Honolulu UTC
            Europe/London Europe/Berlin Asia/Tokyo Australia/Sydney)
echo -e "  Timezone (current: ${BOLD}${CURRENT_TZ}${RESET})"
echo "   0) Keep current (${CURRENT_TZ})"
for i in "${!TZ_CHOICES[@]}"; do
    printf '  %2d) %s\n' "$((i + 1))" "${TZ_CHOICES[$i]}"
done
echo "  99) Other (type a Region/City name)"
while true; do
    TZ_PICK=$(ask "Choose timezone" "0")
    if [ "$TZ_PICK" = "0" ]; then
        NEW_TZ="$CURRENT_TZ"
        # Minimal images may not have zoneinfo until tzdata is bootstrapped.
        break
    elif [[ "$TZ_PICK" =~ ^[1-9][0-9]?$ ]] && [ "$TZ_PICK" -le "${#TZ_CHOICES[@]}" ]; then
        NEW_TZ="${TZ_CHOICES[$((TZ_PICK - 1))]}"
    elif [ "$TZ_PICK" = "99" ]; then
        NEW_TZ=$(ask "Timezone (e.g. America/Chicago, see: timedatectl list-timezones)")
    else
        warn "Pick a number from the list -- try again"
        continue
    fi
    # On minimal images, validate the spelling here and the zone file
    # after tzdata has been installed, before any host settings change.
    if [[ $NEW_TZ =~ ^(UTC|[A-Za-z_]+(/[A-Za-z0-9_+-]+)+)$ ]] &&
        [[ ! -f /usr/share/zoneinfo/UTC || -f /usr/share/zoneinfo/$NEW_TZ ]]; then
        ok "Timezone: ${NEW_TZ}"
        break
    fi
    warn "Unknown timezone '${NEW_TZ}' -- try again"
done

# ── SSH Key ───────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}── SSH ──${RESET}"
SSH_METHOD="none"
GH_USER=""
SSH_KEY=""
if ask_yn "Import SSH key?" "n"; then
    echo -e "  ${CYAN}1)${RESET} From GitHub username"
    echo -e "  ${CYAN}2)${RESET} Paste public key manually"
    SSH_CHOICE=$(ask "Choose" "1")
    if [ "$SSH_CHOICE" = "1" ]; then
        SSH_METHOD="github"
        while true; do
            GH_USER=$(ask "GitHub username")
            [[ "$GH_USER" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,38})$ ]] && break
            warn "Not a valid GitHub username -- try again"
        done
    else
        SSH_METHOD="paste"
        SSH_KEY=$(ask "Paste your public key")
    fi
fi

# ── Optional Components ──────────────────────────────────────────
echo ""
echo -e "${BOLD}── Components ──${RESET}"
if ask_yn "Upgrade installed OS packages?" "n"; then UPGRADE=y; else UPGRADE=n; fi
INSTALL_DOCKER=n
DOCKER_GROUP=n
if ask_yn "Install Docker from the distribution?" "n"; then
    INSTALL_DOCKER=y
    if [[ "$EXISTING_USER" != root ]] && ask_yn "Add the account to the docker group (grants root privileges)?" "n"; then
        DOCKER_GROUP=y
    fi
fi
if ask_yn "Install Claude Code using the vendor installer?" "n"; then INSTALL_CLAUDE=y; else INSTALL_CLAUDE=n; fi
if ask_yn "Install Tailscale using the vendor installer?" "n"; then INSTALL_TAILSCALE=y; else INSTALL_TAILSCALE=n; fi

TS_KEY=""
if [ "$INSTALL_TAILSCALE" = "y" ]; then
    TS_KEY=$(ask_secret "Tailscale auth key (blank = authenticate manually)")
fi

if ask_yn "Install admin tools, OpenSSH server, fail2ban, zram and unattended updates?" "n"; then INSTALL_ESSENTIALS=y; else INSTALL_ESSENTIALS=n; fi
if ask_yn "Install extras (monitoring, Tor, hardware, remote tools and games)?" "n"; then INSTALL_EXTRAS=y; else INSTALL_EXTRAS=n; fi

echo ""
echo -e "${BOLD}── Security & System ──${RESET}"
if ask_yn "Enable UFW after allowing SSH ports, then offer tested key-only SSH?" "n"; then HARDEN=y; else HARDEN=n; fi
if ask_yn "Create swap if none, generate en_US.UTF-8 and enable clock sync?" "n"; then SYS_BASICS=y; else SYS_BASICS=n; fi

GIT_NAME=""; GIT_EMAIL=""
GIT_NAME=$(ask "Git user.name (blank = skip)")
[ -n "$GIT_NAME" ] && GIT_EMAIL=$(ask "Git user.email")

# ── Confirmation ──────────────────────────────────────────────────
echo ""
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "${BOLD}  Setup Summary${RESET}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
[ "$CREATE_USER" = "y" ] && echo -e "  User:       ${GREEN}${NEW_USER}${RESET} (sudo, grant NOPASSWD: ${NOPASSWD})"
[ -n "$EXISTING_USER" ] && echo -e "  User:       ${GREEN}${EXISTING_USER}${RESET} (existing, set up in place)"
echo -e "  Hostname:   ${GREEN}${NEW_HOST}${RESET}"
echo -e "  Timezone:   ${GREEN}${NEW_TZ}${RESET}"
echo "  OS upgrade: ${UPGRADE}"
[ "$SSH_METHOD" = "github" ] && echo -e "  SSH Key:    ${GREEN}from github.com/${GH_USER}${RESET}"
[ "$SSH_METHOD" = "paste" ] && echo -e "  SSH Key:    ${GREEN}manual paste${RESET}"
echo -e "  Docker:     $([ "$INSTALL_DOCKER" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
[ "$DOCKER_GROUP" = y ] && echo "  Docker group membership grants root privileges"
echo -e "  Claude:     $([ "$INSTALL_CLAUDE" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
echo -e "  Tailscale:  $([ "$INSTALL_TAILSCALE" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
echo -e "  Essentials: $([ "$INSTALL_ESSENTIALS" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
echo -e "  Extras:     $([ "$INSTALL_EXTRAS" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
echo -e "  Hardening:  $([ "$HARDEN" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
echo -e "  Sys basics: $([ "$SYS_BASICS" = "y" ] && echo "${GREEN}yes${RESET}" || echo "${YELLOW}no${RESET}")"
[ -n "$GIT_NAME" ] && echo -e "  Git:        ${GREEN}${GIT_NAME} <${GIT_EMAIL}>${RESET}"
echo -e "  NixBash:    ${GREEN}yes, including apt dependencies and CLI tools${RESET}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""

if ! ask_yn "Proceed with setup?" "n"; then
    warn "Aborted by user."
    exit 0
fi

# ══════════════════════════════════════════════════════════════════
# EXECUTION
# ══════════════════════════════════════════════════════════════════

# Calculate total steps dynamically
TOTAL_STEPS=4  # packages, hostname/tz, user env, NixBash
[ "$HARDEN" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$SYS_BASICS" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$CREATE_USER" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$SSH_METHOD" != "none" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$INSTALL_ESSENTIALS" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$INSTALL_EXTRAS" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$INSTALL_DOCKER" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$INSTALL_TAILSCALE" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))
[ "$INSTALL_CLAUDE" = "y" ] && TOTAL_STEPS=$((TOTAL_STEPS + 1))

WARNINGS=0
LOG_FILE=/var/log/nixbash-setup.log
[[ ! -L $LOG_FILE ]] || fail "Refusing a symlinked log file"
(umask 077; touch "$LOG_FILE")
chmod 600 "$LOG_FILE"
echo "===== NixBash setup $(date '+%F %T %Z') =====" >> "$LOG_FILE"
STAGE=''
exec 3>&1 4>&2
exec > >(tee -a "$LOG_FILE") 2>&1
LOG_TEE=$!
trap finish_setup EXIT
trap 'warn "Setup stopped unexpectedly at setup.sh line ${LINENO} -- full log: ${LOG_FILE}"' ERR

CURRENT_STEP=0
next_step() { CURRENT_STEP=$((CURRENT_STEP + 1)); step "$CURRENT_STEP" "$1"; }

echo ""
echo -e "${BOLD}${GREEN}🚀 Starting setup with ${TOTAL_STEPS} steps...${RESET}"

# ── Prerequisites ────────────────────────────────────────────────
next_step "System Packages"
info "Updating package lists..."
apt-get -o APT::Update::Error-Mode=any update || fail "Package index refresh failed. Check the apt sources and network."
apt_install sudo curl ca-certificates openssh-client tzdata || fail "Required bootstrap packages failed to install."
if [[ $NEW_TZ != "$CURRENT_TZ" && ! -f /usr/share/zoneinfo/$NEW_TZ ]]; then
    fail "Unknown timezone $NEW_TZ. Host settings left unchanged."
fi
if [[ $UPGRADE == y ]]; then
    apt-get -o DPkg::Lock::Timeout=60 -o Dpkg::Options::="--force-confold" upgrade -y --no-remove \
        || fail "OS upgrade failed. Check apt before retrying."
    ok "OS upgrade completed"
fi

STAGE=$(mktemp -d /run/nixbash.XXXXXXXX)
stage_installer

# ── Hostname & Timezone ──────────────────────────────────────────
next_step "Hostname & Timezone"
if [ "$NEW_HOST" != "$CURRENT_HOST" ]; then
    info "Changing hostname: ${CURRENT_HOST} → ${NEW_HOST}"
    if ! hostnamectl set-hostname "$NEW_HOST"; then
        hostname "$NEW_HOST" || fail "Unable to set hostname"
        printf '%s\n' "$NEW_HOST" > /etc/hostname
    fi
    if grep -qE '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
        sed -i -E "s/^(127\.0\.1\.1[[:space:]]+)[^[:space:]]+/\1${NEW_HOST}/" /etc/hosts \
            || warn "Unable to update the local hostname in /etc/hosts"
    else
        printf '127.0.1.1\t%s\n' "$NEW_HOST" >> /etc/hosts
    fi
    ok "Hostname set to ${NEW_HOST}"
else
    info "Hostname unchanged: ${CURRENT_HOST}"
fi
if [[ $NEW_TZ != "$CURRENT_TZ" ]]; then
    timedatectl set-timezone "$NEW_TZ" || ln -sfn "/usr/share/zoneinfo/${NEW_TZ}" /etc/localtime
    ok "Timezone set to ${NEW_TZ}"
fi

# ── Create user ───────────────────────────────────────────────────
if [ "$CREATE_USER" = "y" ]; then
    next_step "Create User"
    if id "$NEW_USER" &>/dev/null; then
        usermod -aG sudo "$NEW_USER"
    else
        useradd -m -s /bin/bash -G sudo "$NEW_USER"
    fi
    if [[ $SET_PASS == y ]]; then
        printf '%s:%s\n' "$NEW_USER" "$NEW_PASS" | chpasswd
        unset NEW_PASS NEW_PASS2
    fi
    if [[ $NOPASSWD == y ]]; then
        # sudo ignores drop-ins with dots. A numeric UID is safe for dotted names.
        SUDO_RULE="/etc/sudoers.d/90-nixbash-$(id -u "$NEW_USER")"
        if [[ -e $SUDO_RULE || -L $SUDO_RULE ]]; then
            warn "Existing $SUDO_RULE left unchanged. Check its sudo policy."
        else
            RULE_TMP=$(mktemp /etc/sudoers.d/.nixbash.XXXXXXXX)
            printf '%s ALL=(ALL:ALL) NOPASSWD: ALL\n' "$NEW_USER" > "$RULE_TMP"
            chmod 440 "$RULE_TMP"
            if visudo -cf "$RULE_TMP"; then
                mv "$RULE_TMP" "$SUDO_RULE"
                ok "Granted passwordless sudo to $NEW_USER"
            else
                rm -f "$RULE_TMP"
                fail "sudoers validation failed. Passwordless sudo was not enabled."
            fi
        fi
    fi
    TARGET_USER="$NEW_USER"
else
    TARGET_USER="$EXISTING_USER"
fi
TARGET_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6) || fail "Cannot resolve home for $TARGET_USER."
[[ $TARGET_HOME == /* && $TARGET_HOME != / && -d $TARGET_HOME ]] || fail "Invalid home for $TARGET_USER."
info "Target user: ${TARGET_USER} (home: ${TARGET_HOME})"

# ── SSH Key ───────────────────────────────────────────────────────
if [ "$SSH_METHOD" != "none" ]; then
    next_step "SSH Key Import"
    SSH_DIR="$TARGET_HOME/.ssh"
    # Treat an invalid or empty response as an optional component failure.
    if [[ $SSH_METHOD == github ]]; then
        info "Fetching public keys from github.com/${GH_USER}..."
        SSH_KEY=$(curl -fsSL --proto '=https' --max-time 30 "https://github.com/${GH_USER}.keys") || SSH_KEY=""
    fi
    if [[ -z $SSH_KEY ]]; then
        warn "No public keys received for $TARGET_USER. Verify the source before trying again."
    elif [[ -L $SSH_DIR || -L $SSH_DIR/authorized_keys ]]; then
        warn "Symlinked SSH directory or key file. Review manually before adding keys."
    else
        # Repair only the two paths an older run could leave root-owned.
        # Pin the directory before touching its contents. Never recurse into
        # user-managed files or follow symlinks while privileged.
        if [[ -d $SSH_DIR && $TARGET_USER != root ]]; then
            (
                cd -P -- "$SSH_DIR" || exit 1
                [[ $PWD == "$SSH_DIR" ]] || exit 1
                owner="$TARGET_USER:$(id -g "$TARGET_USER")"
                chown -h --from=root -- "$owner" .
                if [[ -f authorized_keys && ! -L authorized_keys && $(stat -c %h authorized_keys) == 1 ]]; then
                    chown -h --from=root -- "$owner" authorized_keys
                fi
            ) || warn "Could not repair SSH path ownership"
        fi
        # shellcheck disable=SC2016 # The target shell expands these variables.
        if as_target bash -euc '
            umask 077
            mkdir -p .ssh
            chmod 700 .ssh
            cd .ssh
            [[ ! -L authorized_keys && ( ! -e authorized_keys || -f authorized_keys ) ]] || exit 1
            touch authorized_keys
            chmod 600 authorized_keys
            count=0
            while IFS= read -r key; do
                [[ $key == ssh-* || $key == ecdsa-* || $key == sk-* ]] || continue
                ssh-keygen -lf - <<< "$key" >/dev/null 2>&1 || continue
                read -r _ blob _ <<< "$key"
                if ! grep -qF -- " $blob" authorized_keys; then
                    if [[ -s authorized_keys && -n $(tail -c 1 authorized_keys) ]]; then printf "\\n" >> authorized_keys; fi
                    printf "%s\\n" "$key" >> authorized_keys
                fi
                count=$((count + 1))
            done
            (( count > 0 ))
        ' <<< "$SSH_KEY"; then
            # This includes an already-installed key.
            ok "SSH key configured for ${TARGET_USER}"
        else
            warn "Key import failed. Check the key and ownership of $SSH_DIR/authorized_keys."
        fi
    fi
fi

# ── User environment ─────────────────────────────────────────────
next_step "User Environment"
if [ "$TARGET_USER" != "root" ]; then
    if as_target mkdir -p Projects; then
        ok "${TARGET_HOME}/Projects ready (the p alias goes there)"
    else
        warn "Cannot create Projects in $TARGET_HOME"
    fi
fi
if [ -n "$GIT_NAME" ]; then
    if [[ -n $GIT_EMAIL ]] && (command -v git >/dev/null || apt_install git) \
        && as_target git config --global user.name "$GIT_NAME" \
        && as_target git config --global user.email "$GIT_EMAIL" \
        && as_target git config --global init.defaultBranch main; then
        ok "Git identity configured"
    else
        warn "Could not set Git identity. Check Git and supply both fields."
    fi
fi

# ── System basics ─────────────────────────────────────────────────
if [ "$SYS_BASICS" = "y" ]; then
    next_step "Swap, Locale & Time Sync"
    if [[ -z $(swapon --noheadings 2>/dev/null) && ! -e /swapfile && ! -L /swapfile ]]; then
        RAM_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
        SWAP_MB=$(( RAM_MB * 2 )); [ "$SWAP_MB" -gt 4096 ] && SWAP_MB=4096; [ "$SWAP_MB" -lt 1024 ] && SWAP_MB=1024
        info "No swap found -- creating ${SWAP_MB}MB /swapfile..."
        if { fallocate -l "${SWAP_MB}M" /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count="$SWAP_MB" status=none; } \
           && chmod 600 /swapfile && mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile 2>/dev/null; then
            grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
            ok "Swap enabled: ${SWAP_MB}MB (persistent)"
        else
            rm -f /swapfile
            warn "Could not create swap (container or unsupported filesystem?) -- skipped"
        fi
    else
        ok "Swap already present -- unchanged"
    fi
    if apt_install locales && locale-gen en_US.UTF-8 && locale -a | grep -ix 'en_US.utf8' >/dev/null; then
        ok "Locale en_US.UTF-8 is available. Existing defaults preserved."
    else
        warn "Could not generate en_US.UTF-8"
    fi
    if timedatectl set-ntp true 2>/dev/null; then
        ok "Clock sync (NTP) enabled"
    else
        warn "Could not enable NTP via timedatectl -- skipped"
    fi
fi

# ── Hardening ─────────────────────────────────────────────────────
# Cover sshd, Ubuntu socket activation and the current SSH session. If any
# port cannot be verified, never enable UFW on this pass.
configure_firewall() {
    local config listeners socket='' port rules ports state
    config=$(sshd -T) || return 1
    # The running daemon can have command-line ports absent from sshd_config.
    listeners=$(ss -Hltpn) || return 1
    if systemctl is-active --quiet ssh.socket; then
        socket=$(systemctl show ssh.socket -p Listen --value) || return 1
        [[ $socket == *'(Stream)'* ]] || return 1
    fi
    ports=$({
        echo 22 &&
        awk '$1=="port"{print $2; found=1} $1=="listenaddress"{sub(/^.*:/,"",$2); print $2} END{exit !found}' <<< "$config" &&
        awk '/"sshd"/{sub(/^.*:/,"",$4); print $4}' <<< "$listeners" &&
        awk '{for (i=2;i<=NF;i++) if ($i=="(Stream)") {v=$(i-1); sub(/^.*:/,"",v); print v}}' <<< "$socket" &&
        if [[ -n ${SSH_CONNECTION:-} ]]; then printf '%s\n' "${SSH_CONNECTION##* }"; fi
    } | sort -u) || return 1
    state=$(LC_ALL=C ufw status) || return 1
    if [[ $state != 'Status: inactive'* ]]; then
        info "Existing firewall policy left in place. Review allowed SSH ports manually."
        return 0
    fi
    rules=$(LC_ALL=C ufw show added) || return 1
    if grep -Eq '(^| )(deny|reject)( |$)' <<< "$rules"; then
        warn "Existing deny rules require manual review. UFW left inactive."
        return 0
    fi
    while IFS= read -r port; do
        [[ $port =~ ^[1-9][0-9]{0,4}$ && $port -le 65535 ]] || return 1
        ufw allow "${port}/tcp" || return 1
    done <<< "$ports"
    rules=$(LC_ALL=C ufw show added) || return 1
    while IFS= read -r port; do
        grep -Fxq "ufw allow ${port}/tcp" <<< "$rules" || return 1
    done <<< "$ports"
    ufw --force enable || return 1
    ok "UFW enabled with SSH ports ${ports//$'\n'/ }"
    if [[ $INSTALL_DOCKER == y ]]; then info "Docker-published ports may bypass UFW."; fi
}

# Arm the rollback before touching a live config. The timer owns just this
# trial's inode and cannot remove a previous or subsequently replaced config.
test_key_login() {
    local conf=/etc/ssh/sshd_config.d/10-nixbash.conf unit=nixbash-ssh-revert
    local trial effective answer
    if [[ -e $conf || -L $conf ]]; then
        info "Existing $conf preserved"
        return
    fi
    if [[ ! -d /etc/ssh/sshd_config.d || ! -f $TARGET_HOME/.ssh/authorized_keys ]] \
        || ! as_target ssh-keygen -lf "$TARGET_HOME/.ssh/authorized_keys" >/dev/null 2>&1; then
        warn "SSH policy unchanged. Need a valid authorized key for $TARGET_USER and sshd_config.d."
        return
    fi
    info "First confirm you can sign in as $TARGET_USER with a public key in a separate terminal."
    if ! ask_yn "Did the key work, and should we test disabling password login for all accounts?" "n"; then
        return
    fi
    trial=$(mktemp /etc/ssh/sshd_config.d/.nixbash.XXXXXXXX)
    printf '%s\n' '# NixBash key login' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' > "$trial"
    if ! systemd-run --unit="$unit" --on-active=600 --timer-property=AccuracySec=1s /bin/sh -c \
        "if [ '$trial' -ef '$conf' ]; then rm -f '$conf' && systemctl reload ssh; fi; rm -f '$trial'" \
        || ! systemctl is-active --quiet "$unit.timer"; then
        rm -f "$trial"
        warn "Could not arm rollback. SSH policy unchanged."
        return
    fi
    if ln -T "$trial" "$conf" && sshd -t && effective=$(sshd -T) \
        && grep -Fxq 'passwordauthentication no' <<< "$effective" \
        && grep -Fxq 'kbdinteractiveauthentication no' <<< "$effective" \
        && grep -Fxq 'pubkeyauthentication yes' <<< "$effective" \
        && systemctl reload ssh; then
        info "Keep this session open. Test another public-key login in a NEW terminal on the same port."
        info "This change rolls back automatically in ten minutes unless confirmed."
        if read -rt 540 -p "[?] Did login succeed? Type yes to keep key-only SSH [no]: " answer </dev/tty \
            && [[ $answer == yes ]] && systemctl is-active --quiet "$unit.timer" \
            && systemctl stop "$unit.timer" && [[ $trial -ef $conf ]]; then
            rm -f "$trial"
            ok "Password and keyboard-interactive SSH login disabled. Drop-in: $conf"
            return
        fi
    fi
    if [[ $trial -ef $conf ]]; then
        rm -f "$conf"
        systemctl reload ssh || fail "SSH config restored on disk. Check ssh.service before disconnecting."
    fi
    rm -f "$trial"
    systemctl stop "$unit.timer" || warn "Check the expired SSH rollback timer."
    warn "SSH password policy change was not confirmed. Previous configuration restored."
}

if [[ $HARDEN == y ]]; then
    next_step "Firewall & SSH Hardening"
    if apt_install ufw openssh-server iproute2; then
        mkdir -p /run/sshd
        if configure_firewall; then
            test_key_login
        else
            warn "Firewall or SSH port checks failed. Inspect UFW before disconnecting. SSH policy unchanged."
        fi
    else
        warn "Could not install UFW and OpenSSH. Skipping hardening."
    fi
fi

# ── Essential tools ───────────────────────────────────────────────
if [ "$INSTALL_ESSENTIALS" = "y" ]; then
    next_step "Essential Tools"
    info "Installing core sysadmin packages..."
    echo ""

    install_group git vim nano tmux mc
    install_group nmap mtr-tiny traceroute tcpdump net-tools iputils-ping
    install_group ncdu tree rsync pv lsof unzip wget rclone
    install_group fail2ban iptables openssh-server
    install_group unattended-upgrades zram-tools
    install_group nala python3-pip

    if command -v unattended-upgrade >/dev/null; then
        AUTO_CONF=/etc/apt/apt.conf.d/51nixbash-unattended
        if [[ ! -e $AUTO_CONF && ! -L $AUTO_CONF ]]; then
            printf '%s\n' 'APT::Periodic::Update-Package-Lists "1";' \
                'APT::Periodic::Unattended-Upgrade "1";' \
                'Unattended-Upgrade::Automatic-Reboot "false";' > "$AUTO_CONF"
            ok "Configured daily unattended updates without automatic reboots"
        else
            info "Existing unattended update configuration preserved"
        fi
    fi
    if command -v fail2ban-server >/dev/null; then
        JAIL=/etc/fail2ban/jail.d/90-nixbash.local
        if [[ ! -e $JAIL && ! -L $JAIL ]]; then
            printf '%s\n' '[sshd]' 'enabled = true' 'backend = systemd' > "$JAIL"
        fi
        if systemctl enable --now fail2ban && systemctl reload fail2ban && fail2ban-client status sshd; then
            ok "fail2ban SSH jail active"
        else
            warn "Check the fail2ban SSH jail and systemd backend"
        fi
    fi
    if [[ -f /etc/default/zramswap ]]; then
        if systemctl enable --now zramswap; then
            ok "zram enabled with distribution settings"
        else
            warn "Unable to enable zram"
        fi
    fi
fi

# ── Extras ────────────────────────────────────────────────────────
if [ "$INSTALL_EXTRAS" = "y" ]; then
    next_step "Extra Tools"
    info "Installing extras (monitoring, fun, security, hardware)..."
    echo ""

    install_group atop iotop iftop glances bmon dstat vnstat inxi iptraf-ng
    install_group tor proxychains4
    install_group pciutils smartmontools lm-sensors
    install_group sshfs cifs-utils autossh ansible
    install_group figlet lolcat cowsay cmatrix
fi

# ── Docker ────────────────────────────────────────────────────────
if [[ $INSTALL_DOCKER == y ]]; then
    next_step "Docker"
    if (command -v docker >/dev/null || apt_install docker.io) && docker --version; then
        ok "Docker CLI installed"
        if [[ $DOCKER_GROUP == y ]]; then
            if usermod -aG docker "$TARGET_USER"; then
                ok "Added $TARGET_USER to the docker group. Sign in again for membership."
            else
                warn "Failed to add $TARGET_USER to the docker group"
            fi
        fi
    else
        warn "Docker installation failed"
    fi
fi

# ── Tailscale ─────────────────────────────────────────────────────
if [[ $INSTALL_TAILSCALE == y ]]; then
    next_step "Tailscale"
    if ! command -v tailscale >/dev/null; then
        if ! (curl -fsSL --proto '=https' --max-time 60 https://tailscale.com/install.sh -o "$STAGE/tailscale.sh" \
            && test -s "$STAGE/tailscale.sh" && sh -n "$STAGE/tailscale.sh" && sh "$STAGE/tailscale.sh"); then
            warn "Tailscale vendor installer failed"
        fi
    fi
    if ! command -v tailscale >/dev/null; then
        warn "Tailscale unavailable. Skipping authentication."
    elif [[ -n $TS_KEY ]]; then
        # Send the key over a pipe, never in argv, a log or a file on disk.
        if printf '%s\n' "$TS_KEY" | tailscale up --auth-key=file:/dev/stdin >/dev/null 2>&1; then
            ok "Tailscale connected"
        else
            warn "Tailscale authentication failed. Run 'sudo tailscale up' to connect."
        fi
    else
        info "Run 'sudo tailscale up' to connect to your tailnet"
    fi
    unset TS_KEY
fi

# ── NixBash (always) ─────────────────────────────────────────────
next_step "NixBash Shell Environment"
info "Installing NixBash packages and configuring the shell for $TARGET_USER..."
if ! env -i HOME=/root PATH="$PATH" DEBIAN_FRONTEND=noninteractive bash "$STAGE/install.sh" --packages-only; then
    warn "Package installation incomplete. Continuing with shell configuration."
fi
as_target env NIXBASH_SKIP_PACKAGES=1 bash "$STAGE/install.sh" \
    || fail "NixBash shell installation failed. Review $LOG_FILE before retrying."
ok "NixBash shell environment installed for $TARGET_USER"

# ── Claude Code ───────────────────────────────────────────────────
if [[ $INSTALL_CLAUDE == y ]]; then
    next_step "Claude Code"
    if curl -fsSL --proto '=https' --max-time 60 https://claude.ai/install.sh -o "$STAGE/claude.sh" \
        && [[ -s $STAGE/claude.sh ]] && bash -n "$STAGE/claude.sh" \
        && as_target bash < "$STAGE/claude.sh"; then
        ok "Claude Code installer finished for $TARGET_USER"
    else
        warn "Claude Code installation failed"
    fi
fi

# ── Done ──────────────────────────────────────────────────────────
ELAPSED=$(( $(date +%s) - START_TIME ))
echo ""
if (( WARNINGS == 0 )); then
    ok "NixBash setup finished in ${ELAPSED}s"
else
    info "Setup finished in ${ELAPSED}s with $WARNINGS warning(s). Review the log."
fi
echo "  Account:   $TARGET_USER on $(hostname)"
echo "  Activate:  Open a new Bash session as $TARGET_USER."
echo "  Full log:  $LOG_FILE"
if [ -f /var/run/reboot-required ]; then
    info "The OS requests a reboot to finish updates."
    if ask_yn "Reboot now?" "n"; then
        reboot
    fi
fi
}

main </dev/null
