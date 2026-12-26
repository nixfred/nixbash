# NixBash changes

## 3.0.0 · 2026-12-26

Release tag `milestone/nixbash-portable-2026-12-26`

- New Bash accounts detect macOS, Ubuntu and Omarchy at startup. Existing Linux package manager fallbacks remain available.
- Installation preserves native startup files and adds a loader for `~/.config/nixbash/bashrc`. The [installation guide](README.md) covers legacy configurations and linked dotfiles.
- Existing Omarchy shortcuts and prompt integrations take precedence. Apple Bash 3.2 uses compatible shell options and BSD utilities.
- Login status uses local data. Run `print_system_banner --full` for network and service queries.
- `gitc` commits staged changes. `ccc` and `cccc` use normal CLI permissions. `bm` edits only the local override file. `aa` no longer automatically removes packages.
- Server setup separates privileged package installation from account configuration. Passwordless sudo, Docker group membership, upgrades, firewall and SSH changes are opt-in.
