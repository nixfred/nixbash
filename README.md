<div align="center">

<img src="assets/readme/nixbash-hero.svg" alt="NixBash on macOS, Ubuntu and Omarchy" width="100%">

# NixBash 3.0.0

**One Bash setup for new Macs, Ubuntu machines and Omarchy desktops.**

[![Verify Bash](https://github.com/nixfred/nixbash/actions/workflows/verify.yml/badge.svg)](https://github.com/nixfred/nixbash/actions/workflows/verify.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

</div>

## Install as the person who will use Bash

Run this from Bash or zsh. It installs the shell, tries to add missing tools with the native package manager and opens a Bash login session.

```sh
bash -o pipefail -c 'curl -fsSL https://raw.githubusercontent.com/nixfred/nixbash/main/install.sh | bash' && exec bash -l
```

Then run `nixbash` to see the version, detected system, Bash version and package manager. Detection runs in each interactive Bash shell. Scripts and remote commands get no NixBash output.

| New system | Before installation | What changes |
| --- | --- | --- |
| macOS | Apple Bash 3.2 works as shipped. [Homebrew](https://docs.brew.sh/Installation) is optional. | Finds Homebrew on Apple Silicon and Intel. Uses BSD commands, Finder, `lsof` and optional Starship. |
| Ubuntu | For optional tools, run `sudo -v` first. If curl is missing, install `curl` and `ca-certificates` using APT. | Uses [apt-get](https://ubuntu.com/server/docs/how-to/software/package-management/), handles `batcat` and skips unavailable packages. Keeps the Ubuntu login profile active. |
| Omarchy | Start from an up-to-date Omarchy install. Run `sudo -v` for missing packages. | Keeps the distribution’s startup files, prompt, shortcuts, shell history, mise and completion. Pacman installs only missing tools. |

**On a Mac**, the installer leaves your default shell alone. If new windows start in zsh, use `exec bash -l` for this window. To open Bash permanently, [set Terminal’s shell](https://support.apple.com/guide/terminal/change-the-default-shell-trml113/mac) to `/bin/bash` or your installed Homebrew Bash. Load Bash files only in Bash.

**On Linux**, the installer uses cached sudo credentials or root for package commands. Without them, the shell still installs. Debian, Raspberry Pi OS, Fedora and plain Arch have package-manager fallbacks.

### Preview or install from a checkout

```sh
git clone https://github.com/nixfred/nixbash.git
cd nixbash
bash install.sh --dry-run
bash install.sh --no-packages
exec bash -l
```

A checkout uses its own [shell configuration](.bashrc). The streamed installer downloads it over HTTPS. Both check the file markers and Bash syntax before replacing the managed copy.

| Option | Effect |
| --- | --- |
| `--dry-run` | Show platform, manager and target without writing files or installing packages. |
| `--no-packages` | Install just the shell. Equivalent to `NIXBASH_SKIP_PACKAGES=1`. |
| `--packages-only` | Install tools only. Leaves Bash startup files alone. |
| No options | Install the shell and attempt the tool setup. Review warnings for missing tools. |

<img src="assets/readme/toolbelt.svg" alt="Optional tools include eza, bat, fzf, zoxide, ripgrep and btop" width="100%">

Package availability depends on your configured repositories. For example, Ubuntu 24.04 can lack `fastfetch`. The installer uses native repositories and adds no third-party package source. Homebrew runs without sudo. NixBash never auto-installs Homebrew.

## Everyday commands

| Command | Behavior |
| --- | --- |
| `nixbash` | Report the running version and platform. |
| `si package ...` | Install packages with the detected manager. |
| `aa` | Update via Homebrew, APT, DNF or Pacman. On Omarchy, use `omarchy-update` when available. |
| `ll`, `lt`, `la` | List files with `eza` when installed or native `ls`. |
| `p`, `mkcd path`, `cdd path` | Enter Projects, create and enter a directory, or change and list. |
| `extract file` | Unpack common archives with the installed utilities. |
| `gs`, `glog`, `gitc message` | Git status, history and a commit of already staged changes. |
| `ports`, `listening 8080`, `ipa` | Inspect listeners, a specific TCP port or local interfaces. |
| `memtop`, `cputop`, `psg pattern`, `duh path` | Inspect processes and disk usage. |
| `push source destination`, `pull source` | Copy via rsync. |
| `bm`, `sb` | Edit local overrides or reload NixBash. |

Existing Omarchy aliases take precedence. For example, `ff` stays the native fuzzy finder. On other systems `ff '*.txt'` searches by filename.

<img src="assets/readme/banner-anatomy.svg" alt="The login banner shows local information. Service probes run on request." width="100%">

Interactive login terminals on macOS and Ubuntu get a compact local status display. Omarchy keeps its own startup display. Run `print_system_banner` on demand, or `print_system_banner --full` to query the public IP service, Tailscale, Docker and available SSH journal entries. Network and service checks stay out of ordinary startup.

## Customize, update or undo

<img src="assets/readme/safe-customization.svg" alt="NixBash loads a separate local override file after the managed configuration" width="100%">

The installer adds one guarded line to `~/.bashrc` and the active Bash login file. It follows Bash’s precedence of `~/.bash_profile`, `~/.bash_login`, then `~/.profile`. It creates `~/.bash_profile` only if none exists. A second install keeps those lines and skips unchanged content.

Put personal settings in `~/.bashrc_local`. They load last, before the login banner. For example, to turn the banner off, add this line there.

```bash
NIXBASH_NO_BANNER=1
```

- **Update** by running the installer again. Changed files have unique `.pre-nixbash.*` backups. The installer prints each exact path.
- **Disable** by removing the lines ending in `# NixBash` from your startup files, then open a fresh terminal. This leaves packages, local settings and backups in place. To restore a file, compare it with the specific backup first.
- **Linked dotfiles** stay under your control. For a manual setup, source the checkout’s `.bashrc` from your own interactive Bash configuration and make sure the login profile loads it.
- **Legacy installs** that used a whole NixBash `~/.bashrc` stop before installation. Save the old file, move personal settings to `~/.bashrc_local` and restore your distribution’s original startup file before rerunning.

## Optional Ubuntu or Debian server setup

<img src="assets/readme/install-paths.svg" alt="The regular shell installer runs as the account owner. The server wizard requires root and a terminal." width="100%">

The [server wizard](setup.sh) is separate. Use it for initial provisioning with a terminal and administrative access. On macOS or Omarchy it offers the regular shell installation and skips the server steps. Review the script before running it. A protected root-owned checkout supplies the local server installer. Otherwise the wizard retrieves the installer from this repository over HTTPS.

```sh
curl -fsSL https://raw.githubusercontent.com/nixfred/nixbash/main/setup.sh -o nixbash-setup.sh
less nixbash-setup.sh
sudo bash nixbash-setup.sh
```

The wizard asks for the target account, hostname, timezone and optional components. It shows the choices and defaults to cancel at the final confirmation. Optional features include SSH key import, system upgrades, Docker, Tailscale, Claude Code, admin tools, firewall configuration and swap. Unrestricted passwordless sudo and Docker group access require explicit opt-in.

Keep the original connection open for SSH changes. The wizard checks SSH ports before enabling UFW and tests changes with [OpenSSH configuration validation](https://ubuntu.com/server/docs/how-to/security/openssh-server/). A key-only trial requires a second login and confirmation. If the rollback timer cannot be armed, the trial is skipped. Review `/var/log/nixbash-setup.log` for results.

## Verification

[Automated checks](.github/workflows/verify.yml) exercise fresh homes, reloads, broken profiles, symlinks, incomplete downloads and Omarchy compatibility. To check a checkout without changing your account, run the following in Bash.

```bash
for file in .bashrc install.sh setup.sh; do bash -n "$file" || break; done
shellcheck .bashrc install.sh setup.sh
bash install.sh --dry-run
```

[MIT license](LICENSE)
