# NixBash managed shell
# shellcheck shell=bash
# https://github.com/nixfred/nixbash
# Bash 3.2 is the floor. Keep SSH commands, scp and scripts silent.
[ -n "${BASH_VERSION:-}" ] || return 0
[[ $- == *i* ]] || return 0

# Detect at shell startup, not from an installer snapshot. Keep os-release
# variables out of the interactive environment.
_nixbash_detect() {
    local ID=linux pm
    NIXBASH_PM=none
    case "$(uname -s)" in
        Darwin)
            NIXBASH_OS=macos
            NIXBASH_PM=brew
            ;;
        Linux)
            if [[ -r /etc/os-release ]]; then
                # shellcheck source=/dev/null
                ID=$( . /etc/os-release; printf '%s' "${ID:-linux}" )
            fi
            NIXBASH_OS=$ID
            if [[ $ID == arch && ( -r /usr/share/omarchy/default/bash/rc ||
                    -r "$HOME/.local/share/omarchy/default/bash/rc" ) ]]; then
                NIXBASH_OS=omarchy
            fi
            case "$NIXBASH_OS" in
                ubuntu|debian|raspbian) NIXBASH_PM=apt-get ;;
                omarchy|arch) NIXBASH_PM=pacman ;;
                *)
                    for pm in apt-get dnf pacman; do
                        if type -P "$pm" >/dev/null; then NIXBASH_PM=$pm; break; fi
                    done ;;
            esac
            ;;
        *) NIXBASH_OS=other ;;
    esac
}
_nixbash_detect
unset -f _nixbash_detect

# Stock Omarchy has already sourced its environment and rc. On a bare
# account, support both the packaged defaults and the older user checkout.
if [[ $NIXBASH_OS == omarchy && -z ${_NIXBASH_LOADED:-} ]] &&
    ! declare -F _omarchy_set_title >/dev/null &&
    ! declare -F _omarchy_lazy_bash_completion >/dev/null && ! alias ff &>/dev/null; then
    for _nixbash_root in "${OMARCHY_PATH:-/usr/share/omarchy}" "$HOME/.local/share/omarchy"; do
        if [[ -r $_nixbash_root/default/bash/rc ]]; then
            export OMARCHY_PATH=$_nixbash_root
            # shellcheck source=/dev/null
            source "$OMARCHY_PATH/default/bash/rc"
            break
        fi
    done
    unset _nixbash_root
fi

# Avoid running brew shellenv or rewriting Omarchy's wrapper/shim order
# on every terminal launch.
_nixbash_path() {
    if [[ -d $1 && :$PATH: != *":$1:"* ]]; then export PATH="$1${PATH:+:$PATH}"; fi
}
if [[ $NIXBASH_OS == macos ]]; then
    if type -P brew >/dev/null; then
        _nixbash_brew=$(type -P brew)
        _nixbash_brew=${_nixbash_brew%/bin/brew}
    elif [[ -x /opt/homebrew/bin/brew ]]; then
        _nixbash_brew=/opt/homebrew
    elif [[ -x /usr/local/bin/brew ]]; then
        _nixbash_brew=/usr/local
    fi
    if [[ -n ${_nixbash_brew:-} ]]; then
        _nixbash_path "$_nixbash_brew/sbin"
        _nixbash_path "$_nixbash_brew/bin"
    fi
fi
if [[ $NIXBASH_OS != omarchy ]]; then
    _nixbash_path "$HOME/.local/bin"
    _nixbash_path "$HOME/.bun/bin"
    _nixbash_path "$HOME/.cargo/bin"
fi
unset -f _nixbash_path
if ! type -P "$NIXBASH_PM" >/dev/null; then NIXBASH_PM=none; fi
if [[ -z ${EDITOR:-} ]]; then
    if type -P vi >/dev/null; then export EDITOR=vi
    elif type -P nano >/dev/null; then export EDITOR=nano; fi
fi

# Keep vendor aliases and functions on Omarchy. Use function syntax that
# remains parseable when an alias of the same name already exists.
_nixbash_alias() {
    if [[ $NIXBASH_OS == omarchy ]] && { alias "$1" &>/dev/null || declare -F "$1" >/dev/null; }; then
        return 0
    fi
    # The caller passes the literal expansion as the second argument.
    # shellcheck disable=SC2139
    alias "$1=$2"
}

_nixbash_admin() {
    if (( EUID != 0 )) && type -P sudo >/dev/null; then
        command sudo "$@"
    else
        command "$@"
    fi
}
_nixbash_pkg_manager() {
    if [[ $NIXBASH_PM != none ]] && type -P "$NIXBASH_PM" >/dev/null; then
        printf '%s\n' "$NIXBASH_PM"
    else
        printf 'No supported package manager available on %s.\n' "$NIXBASH_OS" >&2
        return 1
    fi
}
function si {
    if (( $# == 0 )); then printf 'Usage: si package ...\n' >&2; return 2; fi
    _nixbash_pkg_manager >/dev/null || return 1
    case "$NIXBASH_PM" in
        brew)   command brew install "$@" ;;
        apt-get) _nixbash_admin apt-get install "$@" ;;
        pacman) _nixbash_admin pacman -S --needed "$@" ;;
        dnf)    _nixbash_admin dnf install "$@" ;;
    esac
}
function aa {
    if [[ $NIXBASH_OS == omarchy ]] && type -P omarchy-update >/dev/null; then
        command omarchy-update
        return
    fi
    _nixbash_pkg_manager >/dev/null || return 1
    case "$NIXBASH_PM" in
        brew)   command brew update && command brew upgrade ;;
        apt-get) _nixbash_admin apt-get update && _nixbash_admin apt-get upgrade ;;
        pacman) _nixbash_admin pacman -Syu ;;
        dnf)    _nixbash_admin dnf upgrade ;;
    esac
}
function nixbash {
    printf 'NixBash 3.0.0 | %s | Bash %s | %s\n' "$NIXBASH_OS" "$BASH_VERSION" "$NIXBASH_PM"
}

# Navigation, history and files.
_nixbash_alias .. 'cd ..'
_nixbash_alias ... 'cd ../..'
_nixbash_alias .... 'cd ../../..'
_nixbash_alias ..... 'cd ../../../..'
_nixbash_alias home 'cd ~'
_nixbash_alias root 'cd /'
_nixbash_alias tmp 'cd /tmp'
_nixbash_alias p 'mkcd ~/Projects'
_nixbash_alias c clear
_nixbash_alias cls 'clear && ls'
_nixbash_alias e exit
_nixbash_alias h 'history | tail -20'
_nixbash_alias hg 'history | grep'
_nixbash_alias now 'date +"%T"'
_nixbash_alias nowtime 'date +"%d-%m-%Y %T"'
_nixbash_alias timestamp 'date +%s'
_nixbash_alias iso8601 'date -u +"%Y-%m-%dT%H:%M:%SZ"'
_nixbash_alias mkp 'mkdir -pv'
_nixbash_alias tarx 'tar -xvzf'
_nixbash_alias tarc 'tar -cvzf'
_nixbash_alias ff 'find . -name'
_nixbash_alias gs 'git status'
_nixbash_alias glog 'git log --oneline --graph --decorate -20'
function gitc { git commit -m "${*:-WIP $(date +%F)}"; }
function sb {
    # shellcheck source=/dev/null
    source "${_NIXBASH_FILE:-$HOME/.bashrc}"
}
_nixbash_alias reload sb
function bm { "${EDITOR:-vi}" "$HOME/.bashrc_local" && sb; }
function svi { _nixbash_admin "${EDITOR:-vi}" "$@"; }
function eh { svi /etc/hosts; }

# Prefer a native fallback if an optional package is unavailable.
_nixbash_alias l 'ls -CFh'
_nixbash_alias ll 'ls -alFh'
_nixbash_alias la 'ls -Ah'
_nixbash_alias lt 'ls -lath'
if type -P eza >/dev/null; then
    _nixbash_alias ls 'eza --icons=auto --group-directories-first'
    _nixbash_alias l 'eza --icons=auto --group-directories-first'
    _nixbash_alias ll 'eza -la --icons=auto --group-directories-first'
    _nixbash_alias lt 'eza --tree --icons=auto --level=2'
elif [[ $NIXBASH_OS == macos ]]; then
    _nixbash_alias ls 'ls -G'
elif [[ -x /usr/bin/dircolors ]]; then
    _nixbash_alias ls 'ls --color=auto --group-directories-first'
fi
if type -P batcat >/dev/null; then
    _nixbash_alias bat batcat
    _nixbash_alias cat 'batcat --style=plain --paging=never'
elif type -P bat >/dev/null; then
    _nixbash_alias cat 'bat --style=plain --paging=never'
fi
if type -P colordiff >/dev/null; then
    _nixbash_alias diff colordiff
elif [[ $NIXBASH_OS != macos && $NIXBASH_OS != other ]]; then
    _nixbash_alias diff 'diff --color=auto'
fi
if type -P tree >/dev/null; then _nixbash_alias tree 'tree -C'; fi
if type -P rg >/dev/null; then _nixbash_alias rg 'rg --smart-case'; fi
if type -P wget >/dev/null; then _nixbash_alias wget 'wget -c'; fi
_nixbash_alias grep 'grep --color=auto'
_nixbash_alias fgrep 'grep -F --color=auto'
_nixbash_alias egrep 'grep -E --color=auto'
if type -P claude >/dev/null; then
    _nixbash_alias ccc claude
    _nixbash_alias cccc 'claude -c'
fi
if type -P msfconsole >/dev/null; then _nixbash_alias ms msfconsole; fi
if type -P tailscale >/dev/null; then
    _nixbash_alias ts 'tailscale status'
    _nixbash_alias tsip 'tailscale ip -4'
fi
if type -P python3 >/dev/null; then
    _nixbash_alias www 'python3 -m http.server 8080 --bind 127.0.0.1'
    _nixbash_alias json 'python3 -m json.tool'
    _nixbash_alias urlencode 'python3 -c "import sys, urllib.parse as ul; print(ul.quote_plus(sys.argv[1]))"'
    _nixbash_alias uuid 'python3 -c "import uuid; print(uuid.uuid4())"'
fi

# Process and network tools. Apple ships BSD ps, df and ifconfig.
if [[ $NIXBASH_OS == macos ]]; then
    _nixbash_alias finder 'open -a Finder'
    _nixbash_alias ipa ifconfig
    _nixbash_alias df 'df -h'
    _nixbash_alias ports 'lsof -nP -iTCP -sTCP:LISTEN'
    _nixbash_alias memtop 'ps -A -m -o pid,pmem,comm | head -n 15'
    _nixbash_alias cputop 'ps -A -r -o pid,pcpu,comm | head -n 15'
    _nixbash_alias log 'log stream --style compact'
    _nixbash_alias authlog 'log stream --predicate "process == \"sshd\""'
else
    _nixbash_alias ipa 'ip a'
    _nixbash_alias df 'df -hT'
    _nixbash_alias memtop 'ps aux --sort=-%mem | head -n 15'
    _nixbash_alias cputop 'ps aux --sort=-%cpu | head -n 15'
    if type -P ss >/dev/null; then _nixbash_alias ports 'ss -tuln'
    elif type -P netstat >/dev/null; then _nixbash_alias ports 'netstat -tuln'; fi
    if type -P iotop >/dev/null; then _nixbash_alias io '_nixbash_admin iotop -o'; fi
    if type -P journalctl >/dev/null; then
        _nixbash_alias log 'journalctl -f'
        _nixbash_alias authlog 'journalctl -fu ssh -u sshd'
    else
        _nixbash_alias log 'tail -f /var/log/syslog'
        _nixbash_alias authlog '_nixbash_admin tail -f /var/log/auth.log'
    fi
fi
if type -P btop >/dev/null; then _nixbash_alias top btop
elif type -P htop >/dev/null; then _nixbash_alias top 'htop -t'; fi
if type -P htop >/dev/null; then _nixbash_alias htop 'htop -t'; fi
_nixbash_alias ping 'ping -c 5'
_nixbash_alias pinglong 'command ping 1.1.1.1'
_nixbash_alias myip 'curl -fsS --max-time 4 https://ifconfig.me/ip'
# shellcheck disable=SC2016
_nixbash_alias myprocesses 'ps -U "$(id -un)" -f'
unset -f _nixbash_alias

function neo {
    local tool
    for tool in fastfetch neofetch screenfetch; do
        if type -P "$tool" >/dev/null; then command "$tool"; return; fi
    done
    print_system_banner "$@"
}
function temp {
    local value
    if type -P vcgencmd >/dev/null; then
        command vcgencmd measure_temp
    elif [[ -r /sys/class/thermal/thermal_zone0/temp ]] &&
         read -r value < /sys/class/thermal/thermal_zone0/temp && [[ $value =~ ^[0-9]+$ ]]; then
        printf '%dC\n' "$((value / 1000))"
    else
        printf 'N/A\n'
    fi
}
function listening {
    local port=${1:-}
    if [[ ! $port =~ ^[1-9][0-9]{0,4}$ ]] || (( port > 65535 )); then
        printf 'Usage: listening <TCP port 1-65535>\n' >&2
        return 2
    fi
    if [[ $NIXBASH_OS != macos ]] && type -P ss >/dev/null; then
        command ss -tlnp "sport = :$port"
    elif type -P lsof >/dev/null; then
        command lsof -nP -iTCP:"$port" -sTCP:LISTEN
    else
        printf 'listening requires ss or lsof.\n' >&2
        return 1
    fi
}
function psg { command pgrep -ifl "${1:?Usage: psg pattern}"; }
function duh { command du -sh "$@" | command sort -h; }
function mkcd { mkdir -p -- "${1:?Usage: mkcd directory}" && builtin cd -- "$1" || return 1; }
function cdd { builtin cd "$@" && ls -la; }
function push { command rsync -avz --progress -- "${1:?Usage: push source target}" "${2:?Missing target}"; }
function pull { command rsync -avz --progress -- "${1:?Usage: pull source}" .; }
function extract {
    local file=${1:-}
    if [[ ! -f $file ]]; then printf 'Usage: extract <archive>\n' >&2; return 2; fi
    [[ $file != -* ]] || file=./$file
    case "$file" in
        *.tar.bz2|*.tbz2|*.tar.gz|*.tgz|*.tar.xz|*.tar) tar xf "$file" ;;
        *.bz2) bunzip2 "$file" ;;
        *.rar) unrar e "$file" ;;
        *.gz) gunzip "$file" ;;
        *.xz) unxz "$file" ;;
        *.zip) unzip "$file" ;;
        *.Z) uncompress "$file" ;;
        *.7z) 7z x "$file" ;;
        *) printf 'Unsupported archive: %s\n' "$file" >&2; return 1 ;;
    esac
}

# Omarchy owns its prompt, history, PATH priority and lazy integrations.
if [[ $NIXBASH_OS != omarchy && -z ${_NIXBASH_LOADED:-} ]]; then
    HISTCONTROL=ignoreboth:erasedups
    HISTIGNORE="ls:ll:la:cd:cd ..:pwd:exit:date:* --help:history:clear:c"
    HISTSIZE=10000
    HISTFILESIZE=20000
    HISTTIMEFORMAT="%F %T "
    shopt -s histappend histverify cmdhist checkwinsize cdspell
    if (( BASH_VERSINFO[0] >= 4 )); then shopt -s dirspell autocd globstar; fi
    if [[ ${TERM:-dumb} != dumb ]] && [[ -o emacs || -o vi ]]; then
        bind '"\e[A": history-search-backward'
        bind '"\e[B": history-search-forward'
    fi
    if [[ $NIXBASH_OS == macos && -r $HOME/.bash_aliases ]]; then
        # shellcheck source=/dev/null
        source "$HOME/.bash_aliases"
    fi

    # Completion scripts use global variables. Source them at top level.
    if ! shopt -oq posix && ! declare -F _completion_loader >/dev/null; then
        for _nixbash_completion in /usr/share/bash-completion/bash_completion /etc/bash_completion \
            "${_nixbash_brew:-/usr/local}/etc/profile.d/bash_completion.sh" \
            "${_nixbash_brew:-/usr/local}/etc/bash_completion"; do
            [[ -r $_nixbash_completion ]] || continue
            if (( BASH_VERSINFO[0] < 4 )) && [[ $_nixbash_completion == */profile.d/* ||
                    $_nixbash_completion == */bash-completion/* ]]; then continue; fi
            # shellcheck source=/dev/null
            source "$_nixbash_completion"
            break
        done
        unset _nixbash_completion
    fi
    if [[ ${TERM:-dumb} != dumb ]] && type -P fzf >/dev/null && ! declare -F fzf-file-widget >/dev/null; then
        for _nixbash_fzf in "${_nixbash_brew:-/usr/local}/opt/fzf/shell" \
            /usr/share/doc/fzf/examples /usr/share/fzf /usr/share/fzf/shell; do
            [[ -r $_nixbash_fzf/key-bindings.bash ]] || continue
            # shellcheck source=/dev/null
            source "$_nixbash_fzf/key-bindings.bash"
            if [[ -r $_nixbash_fzf/completion.bash ]]; then
                # shellcheck source=/dev/null
                source "$_nixbash_fzf/completion.bash"
            fi
            break
        done
        unset _nixbash_fzf
        # Some packages ship the bindings embedded in fzf itself.
        if ! declare -F fzf-file-widget >/dev/null &&
            _nixbash_bindings=$(command fzf --bash 2>/dev/null); then
            eval "$_nixbash_bindings"
        fi
        unset _nixbash_bindings
    fi
    if type -P zoxide >/dev/null && ! declare -F __zoxide_z >/dev/null; then
        eval "$(command zoxide init bash)"
    fi
    if [[ ${TERM:-dumb} != dumb && -z ${STARSHIP_SHELL:-} ]]; then
        PS1='\[\033[1;32m\]\u\[\033[31m\]@\[\033[1;33m\]\h \[\033[1;34m\]\w\[\033[1;36m\] > \[\033[0m\]'
        if [[ $NIXBASH_OS == macos ]] && type -P starship >/dev/null; then
            eval "$(command starship init bash)"
        fi
    fi
    # A newline is valid even after a command ending in a semicolon.
    # Keep array-valued PROMPT_COMMAND intact on current Bash versions.
    if [[ ${PROMPT_COMMAND[*]:-} != *'history -a'* ]]; then
        if [[ $(declare -p PROMPT_COMMAND 2>/dev/null) == 'declare -a '* ]]; then
            PROMPT_COMMAND+=('history -a')
        else
            # The scalar branch runs only when declare did not report an array.
            # shellcheck disable=SC2178,SC2128
            PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND$'\n'}history -a"
        fi
    fi
fi
unset _nixbash_brew

# Login is local-only. Service probes and the external IP are explicitly
# requested, so a disconnected VPN or a stopped daemon cannot delay Bash.
function print_system_banner {
    local up='' load='' memory='' disk='' ips='' heat='' containers='' count=''
    if [[ $NIXBASH_OS == macos ]]; then
        load=$(command sysctl -n vm.loadavg 2>/dev/null | awk '{print $2,$3,$4}')
        memory=$(command sysctl -n hw.memsize 2>/dev/null | awk '$1 {printf "%.1f GiB total",$1/1073741824}')
        up=$(command uptime 2>/dev/null | sed -E 's/^.* up +//;s/, +[0-9]+ users?.*$//')
        ips=$(command ifconfig 2>/dev/null | awk '$1=="inet" && $2!="127.0.0.1" {print $2}' | paste -sd ' ' -)
    else
        if [[ -r /proc/loadavg ]]; then load=$(awk '{print $1,$2,$3}' /proc/loadavg); fi
        if [[ -r /proc/meminfo ]]; then
            memory=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2}
                END {if(t && a) printf "%.1f / %.1f GiB available",a/1048576,t/1048576}' /proc/meminfo)
        fi
        up=$(command uptime -p 2>/dev/null) || up=''
        ips=$(command hostname -I 2>/dev/null) || ips=''
        if [[ -z $ips ]] && type -P ip >/dev/null; then
            ips=$(command ip -o -4 addr show scope global | awk '{print $4}' | paste -sd ' ' -)
        fi
        heat=$(temp)
    fi
    disk=$(command df -h / 2>/dev/null | awk 'NR==2 {print $5}')
    printf '\n  NixBash  |  %s  |  %s  |  %s\n' "$(command hostname)" "$NIXBASH_OS" "$(date '+%F %T %Z')"
    printf '  IP       %s\n  Uptime   %s\n  Load     %s\n' "${ips:-N/A}" "${up:-N/A}" "${load:-N/A}"
    printf '  Memory   %s\n  Disk     %s used on /\n' "${memory:-N/A}" "${disk:-N/A}"
    if [[ -n $heat && $heat != N/A ]]; then printf '  Temp     %s\n' "$heat"; fi
    if [[ ${1:-} == --full ]]; then
        printf '  External %s\n' "$(command curl -fsS --max-time 3 https://ifconfig.me/ip 2>/dev/null || printf 'offline')"
        if type -P tailscale >/dev/null; then
            printf '  VPN      %s\n' "$(command tailscale ip -4 2>/dev/null || printf 'disconnected')"
        fi
        if type -P docker >/dev/null && containers=$(command docker ps -a --format '{{.State}}' 2>/dev/null); then
            printf '  Docker   %s\n' "$(awk 'NF {t++} $1=="running" {r++} END {print r+0,"running /",t+0,"total"}' <<< "$containers")"
        fi
        if type -P journalctl >/dev/null &&
            count=$(set -o pipefail; command journalctl -u ssh -u sshd --since '24 hours ago' --no-pager -q 2>/dev/null |
                awk '/Failed password/ {n++} END {print n+0}'); then
            printf '  SSH      %s password failures in visible logs (24h)\n' "$count"
        fi
    fi
    printf '\n'
}

_NIXBASH_FILE=${BASH_SOURCE[0]}
_NIXBASH_LOADED=1
# Apply local settings before deciding whether to show the banner.
if [[ -r $HOME/.bashrc_local ]]; then
    # shellcheck source=/dev/null
    source "$HOME/.bashrc_local"
fi
if [[ -t 1 && -z ${NIXBASH_NO_BANNER:-} && -z ${_NIXBASH_BANNER_SHOWN:-} &&
      ${TERM:-dumb} != dumb && ${NIXBASH_OS} != omarchy ]] && shopt -q login_shell; then
    _NIXBASH_BANNER_SHOWN=1
    print_system_banner --local
fi
# End NixBash
