# ![NixBash, a portable Bash environment for macOS, Ubuntu and Omarchy](assets/banner.png)

<div align="center">

[**Install**](#quick-start) &emsp; [Platforms](#platforms) &emsp; [Commands](#commands) &emsp; [Configuration](#configuration) &emsp; [Servers](#server-setup) &emsp; [Checks](#verification)

</div>

**NixBash 3.0.0** brings the same project, Git and system shortcuts to macOS, Ubuntu and Omarchy. Each interactive Bash session detects the OS. Your default login shell stays the same.

## Quick start

Run this **as the account owner** from Bash or zsh with `curl` installed. On Linux, run `sudo -v` first to include optional tools. Without cached privileges the installer still configures Bash.

```sh
bash -o pipefail -c '
  gh=raw.githubusercontent.com
  repo=nixfred/nixbash/main
  url=https://$gh/$repo
  curl -fsSL \
    "$url/install.sh" | bash
' && exec bash -l
```

This runs [the installer](install.sh) from `main` and opens a Bash login session. Run `nixbash` to check the NixBash version, detected OS, Bash version and package manager.

<details>
<summary><strong>Review the source and preview changes</strong></summary>

Clone the repository into its own directory. For a repeatable deployment, check out a reviewed tag or commit before running the installer.

```sh
git clone https://github.com/nixfred/nixbash.git &&
  cd nixbash &&
  bash install.sh --dry-run
```

| Option for `bash install.sh` | What changes |
| --- | --- |
| `--dry-run` | Reports the platform, package manager and target account. Writes nothing. |
| `--no-packages` | Installs only the shell configuration. Equivalent to `NIXBASH_SKIP_PACKAGES=1`. |
| `--packages-only` | Installs missing tools without editing Bash startup files. |
| No options | Installs the shell configuration and attempts to add missing tools. |

A checkout uses the adjacent [`.bashrc`](.bashrc). The streamed installer downloads it over HTTPS. Both check the opening and closing markers and Bash syntax before replacing the managed copy. Review package warnings, then run `exec bash -l` after a shell install.

</details>

### First login

![Ubuntu 24.04 login showing NixBash 3.0.0, Bash 5.2 and apt-get, followed by a project directory example](assets/readme/first-login.png)

In this Ubuntu session, `p` creates or opens `~/Projects` and `mkcd payments/api` creates the nested directory and enters it. The container had networking disabled, so the banner shows `N/A` for its IP address.

## Platforms

![NixBash maps macOS to Homebrew when available, Ubuntu to apt-get and Omarchy to pacman](assets/readme/install-paths.svg)

**macOS** · Apple Bash 3.2 works out of the box. NixBash uses BSD utilities, Finder and `lsof`. It finds optional [Homebrew](https://docs.brew.sh/Installation) on Apple Silicon and Intel, runs it without `sudo` and uses Starship when available. If new windows open in zsh, run `exec bash -l` or [set Terminal to open Bash](https://support.apple.com/guide/terminal/change-the-default-shell-trml113/mac).

**Ubuntu** · On a minimal image, install `curl` and `ca-certificates` with [APT](https://ubuntu.com/server/docs/how-to/software/package-management/) first. NixBash keeps the existing login profile, recognizes `batcat` and skips packages without a candidate. For example, `fastfetch` may be unavailable on Ubuntu 24.04.

**Omarchy** · Start with an up-to-date desktop. NixBash keeps Omarchy’s prompt, history, shortcuts, key bindings, mise and completion. Pacman installs missing packages. The `aa` command uses `omarchy-update` when present.

<details>
<summary><strong>Optional tools and other Linux distributions</strong></summary>

The installer uses configured package sources. It adds no repositories and leaves Homebrew installation to you. Debian, Raspberry Pi OS, Fedora and plain Arch have package manager fallbacks. Run `nixbash` to see the detected manager or `none`.

</details>

## Commands

![Optional tools include eza for files, bat for code, fzf for filtering, zoxide for navigation, ripgrep for text search and btop for monitoring](assets/readme/toolbelt.svg)

| Task | Commands |
| --- | --- |
| Check the environment | `nixbash` reports the active version and platform. |
| Navigate | `p` opens Projects. `mkcd path` creates and enters a directory. `cdd path` enters and lists it. |
| Browse files | `ll`, `lt` and `la` use `eza` when available or native `ls`. `extract file` uses installed archive utilities. |
| Work with Git | `gs` shows status. `glog` shows recent history. `gitc "message"` commits already staged changes. |
| Manage packages | `si package` installs a package. `aa` updates through the platform’s updater. |
| Inspect the network | `ports` lists listeners. `listening 8080` checks one TCP port. `ipa` shows local interfaces. |
| Check resource use | `memtop` and `cputop` rank processes. `psg pattern` finds them. `duh path` reports disk usage. |
| Transfer files | `push source destination` and `pull source` use rsync. A pull copies files into the current directory. |
| Change settings | `bm` edits your overrides and reloads them. `sb` reloads NixBash. |

Omarchy’s existing aliases take precedence. For example, `ff` keeps its native fuzzy finder. Elsewhere, `ff '*.txt'` finds files by name.

<details>
<summary><strong>What runs at login and what requires a network request?</strong></summary>

![Local login status includes uptime, IP, load, memory and disk. Full mode adds public IP, Tailscale, Docker and SSH checks.](assets/readme/banner-anatomy.svg)

Interactive login terminals on macOS and Ubuntu show local status. Omarchy keeps its own startup display. Scripts and noninteractive remote commands get no NixBash output.

Run `print_system_banner` to see local status again. `print_system_banner --full` also requests your public IP from `ifconfig.me` and checks available Tailscale, Docker and SSH journal data. The SSH count covers password failures visible to your account in the last 24 hours.

</details>

## Configuration

![Bash reads ~/.bashrc, then the managed ~/.config/nixbash/bashrc, then your personal ~/.bashrc_local](assets/readme/safe-customization.svg)

Keep personal aliases, paths and preferences in **`~/.bashrc_local`**. The installer leaves that file alone. Run `bm` to edit it. To hide the login banner, add this line and open a new terminal.

```bash
NIXBASH_NO_BANNER=1
```

The installer adds one guarded line to `~/.bashrc` and one to your active login file. Bash checks `~/.bash_profile`, `~/.bash_login` and `~/.profile` in that order. NixBash creates `~/.bash_profile` only when none exists. Reinstalling skips unchanged files and avoids duplicate loaders.

<details>
<summary><strong>How Bash decides what to load</strong></summary>

```mermaid
flowchart TD
    A["Bash starts"] --> B{"Interactive?"}
    B -->|No| C["Skip NixBash"]
    B -->|Yes| D["Load .bashrc through the shell or login profile"]
    D --> E["Detect the OS and available tools"]
    E --> F["Apply NixBash defaults"]
    F --> G["Read .bashrc_local if present"]
    G --> H{"Login banner enabled for this terminal?"}
    H -->|Yes| I["Show local status"]
    H -->|No| J["Prompt"]
    I --> J
    classDef standard fill:#102739,stroke:#80d9ff,color:#ecf8ff
    classDef decision fill:#0b3537,stroke:#6df6ce,color:#defff5
    classDef result fill:#241b3c,stroke:#c7acff,color:#f4edff
    class A,D,E,F,G,I standard
    class B,H decision
    class C,J result
```

</details>

### Update or disable

- **Update** by rerunning the installer from `main` or a newer checkout. Before changing an existing file it creates a unique `.pre-nixbash.*` backup and prints the path. The `aa` command updates system packages separately.
- **Disable** by removing only the lines ending in `# NixBash` from `~/.bashrc` and your active login file. Start a fresh terminal. Packages, local settings and backups remain in place. Compare a backup with the current file before restoring it.

<details>
<summary><strong>Linked dotfiles and legacy migrations</strong></summary>

The installer stops at **symlinked startup files**. To manage the integration yourself, source the checkout’s [`.bashrc`](.bashrc) from your interactive Bash configuration. Make sure your Bash login profile loads that configuration.

If a **legacy NixBash installation** replaced your entire `~/.bashrc`, the installer stops. Save the old file, move your customizations to `~/.bashrc_local` and restore your distribution’s original startup file before rerunning the installer.

</details>

## Server setup

Use the [interactive server wizard](setup.sh) only for initial **Ubuntu or Debian server provisioning**. It requires a terminal and root access. For a regular shell, use the [account installer](#quick-start). On macOS or Omarchy, the wizard offers the regular installer and skips server changes.

Download and review the script before running it with administrator privileges.

```sh
gh=raw.githubusercontent.com
repo=nixfred/nixbash/main
url=https://$gh/$repo/setup.sh
curl -fsSL "$url" \
  -o nixbash-setup.sh &&
  less nixbash-setup.sh
```

```sh
sudo bash nixbash-setup.sh
```

Choose the account, hostname, timezone and optional components. Review the summary. **Pressing Enter at the final prompt cancels setup.**

<details>
<summary><strong>Preview the confirmation screen with default options</strong></summary>

![Ubuntu server wizard showing the selected account, optional changes off and a final confirmation that defaults to no](assets/readme/server-setup.png)

</details>

The wizard installs NixBash and its APT dependencies. Optional steps include key import, OS upgrades, Docker, Tailscale, Claude Code, admin tools, firewall rules and swap. Passwordless sudo and Docker group membership each require explicit opt-in.

**If connected over SSH, keep your current session open.** The wizard checks SSH ports before enabling UFW and [validates the OpenSSH configuration](https://ubuntu.com/server/docs/how-to/security/openssh-server/). A key-only trial requires a rollback timer, a second login and confirmation. If the timer cannot start, the wizard skips the trial.

A protected, root-owned checkout can supply the server installer. Otherwise the wizard downloads it over HTTPS. Review `/var/log/nixbash-setup.log` for results.

## Verification

[![Verify Bash](https://github.com/nixfred/nixbash/actions/workflows/verify.yml/badge.svg)](https://github.com/nixfred/nixbash/actions/workflows/verify.yml)

The [test workflow](.github/workflows/verify.yml) runs on macOS and Ubuntu. It covers fresh accounts, repeat installs, reloads, broken profiles, symlinks, partial downloads and Omarchy compatibility. For a local check from a checkout, run these commands with Bash and ShellCheck installed.

```bash
for file in .bashrc install.sh setup.sh; do
  bash -n "$file" || break
done
shellcheck .bashrc install.sh setup.sh
bash install.sh --dry-run
```

---

<div align="center">

[**NixBash 3.0.0**](CHANGELOG.md) &emsp; [Shell](.bashrc) &emsp; [Installer](install.sh) &emsp; [Server wizard](setup.sh) &emsp; [MIT license](LICENSE) &emsp; [Back to install ↑](#quick-start)

</div>
