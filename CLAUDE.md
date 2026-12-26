# NixBash contributor guide

NixBash is a public Bash environment for new macOS, Ubuntu and Omarchy accounts. Preserve the clean-account experience. Keep personal names, private hosts, network addresses, credentials and machine-specific aliases out of this repository.

## Entry points

- `.bashrc` is a self-contained payload. Its first and last marker lines allow the installer to reject a truncated download. Support Apple Bash 3.2 and modern Bash. Skip noninteractive shells before running detection or tool integrations.
- `install.sh` is noninteractive, including when streamed over stdin. It uses its sibling payload in a checkout. It maintains `~/.config/nixbash/bashrc` and guarded startup lines. Leave user dotfiles and the current login shell under their owner’s control.
- `setup.sh` is an optional interactive, privileged Ubuntu or Debian wizard. It reads prompts from the terminal, runs `install.sh --packages-only` for native packages and installs the payload as the target account. Keep the stale-installer checks in sync with the installer entry point.
- `README.md` and `assets/readme/` describe the public install and rollback paths.

## Platform contracts

- Use Homebrew without sudo, with BSD-compatible utilities on macOS. Homebrew is optional.
- Keep native APT repositories. Check availability before grouping packages. Handle `batcat` and minimal Ubuntu images.
- Preserve Omarchy’s environment bootstrap, aliases, prompt, history, key bindings and completion. Respect both the packaged and developer-selected defaults. Avoid partial Pacman upgrades.
- Keep `~/.bashrc_local` as the final customization layer. Respect `NIXBASH_NO_BANNER` before printing. Network checks require an explicit command.
- Repeated installation and reloading must not duplicate loaders or prompt hooks. Preserve the actual login file selected by Bash.

## Verify safely

Use the tests in `.github/workflows/verify.yml` and an isolated home or disposable container. Never run the provisioning wizard against a development machine. Check the default-off choices, stop on required dependency failures and test SSH rollback separately with simulated services.

```bash
for file in .bashrc install.sh setup.sh; do bash -n "$file" || break; done
shellcheck .bashrc install.sh setup.sh
bash install.sh --dry-run
git diff --check
```

Inspect the staged diff and run secret scanning before publishing. Verify the public raw download as well as the Git commit because the raw endpoint can cache earlier revisions.
