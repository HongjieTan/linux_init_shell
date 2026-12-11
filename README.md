# Niri + Noctalia on openSUSE Tumbleweed

![Platform](https://img.shields.io/badge/platform-openSUSE%20Tumbleweed-73ba25?logo=opensuse&logoColor=white)
![Compositor](https://img.shields.io/badge/compositor-niri-1e1e2e)
![Session](https://img.shields.io/badge/session-Wayland-blue)
![Shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)

A reproducible, script-driven desktop setup: a [niri](https://github.com/YaLTeR/niri) scrolling-tiling Wayland session with the [Noctalia](https://github.com/neifua/noctalia) shell, on top of a minimal openSUSE Tumbleweed install. Two scripts take a bare system to a fully themed, Chinese-ready desktop.

![Screenshot](assets/screenshot.png)

## Overview

Instead of maintaining a hand-tuned machine, this repo rebuilds one from scratch:

- `init.sh` — one-time provisioning: package repos, packages, filesystem tuning, dotfiles, system services, firewall, and the display manager.
- `outputs_set.sh` — a second pass **after reboot** that reads your actual monitors and generates the display / HiDPI settings no static config can guess.

The dotfiles are plain copies into `$HOME` rather than symlinks, so you can read them, edit them, and keep your own changes. Note that `init.sh` is a one-time provisioner, not a sync tool: repository setup is not idempotent, and a second run on an already-configured system will stop at the first duplicate repo.

## Requirements

- **openSUSE Tumbleweed, minimal install.** The scripts assume a fresh, unmodified system.
- A regular user with `sudo` rights. Both scripts refuse to run as `root`.
- **Btrfs root with subvolumes** is recommended — the `fstab` step is designed around it, and it verifies with `mount -a`.
- A wired or working network connection during install; the package set is large.

## Installation

```bash
git clone https://github.com/HongjieTan/arch_init_shell.git
cd arch_init_shell
./init.sh
```

1. **Run `./init.sh`.** You will be asked once for your `sudo` password, then prompted whether to proceed with the basic setup.
2. The machine reboots automatically when the script finishes. Press `Ctrl+C` to cancel the reboot and inspect the changes first.
3. **Log into the niri session**, open a terminal, and run:

```bash
./outputs_set.sh
```

There is no reboot after this step — changes are picked up on the next session start.

## What `init.sh` does

The script runs its steps in order and stops on the first error (`set -Eeuo pipefail`).

### Repositories and mirrors

The stock `openSUSE` service repo is disabled, then all repos are dropped (`zypper mr -da`) and replaced with a known set:

| Repo | Purpose |
| --- | --- |
| `mirror-oss`, `mirror-non-oss`, `mirror-factory-update` (CERNET, priority 98) | Tumbleweed base, noarch, and updates |
| `packman-essentials` (USTC, priority 90) | Codecs and multimedia |
| `vscode` (Microsoft) | Visual Studio Code |
| `X11:common:Factory` | Shared X11/Wayland bits |
| `home:neifua:Noctalia` | The Noctalia shell and greeter |
| `git:contrib-fedora:-profile:factory` | `luciole` file manager |

Pakman is then given vendor priority so codecs actually replace the openSUSE builds:

```bash
sudo zypper dist-upgrade --from packman-essentials --allow-vendor-change
```

Flatpak is pointed at the CERNET mirror, with Flathub added.

### Packages

Installed in a single transaction, so a missing package fails the whole step instead of leaving a half-built desktop. Broadly:

- **Desktop**: `niri`, `noctalia`, `noctalia-greeter`, `xwayland-satellite`, `xdg-desktop-portal-gtk`/`-gnome`, `bluez`
- **Terminal & CLI**: `ghostty`, `fish`, `eza`, `fastfetch`, `wl-clipboard`, `git`, `qalculate`
- **Fonts**: Noto Sans/Serif CJK SC, Noto Color Emoji, Noto Sans Mono CJK, Fira Code
- **Theming**: `adw-gtk3-theme`, `papirus-icon-theme`, `bibata-cursor-theme`, `luciole`
- **Gaming**: `steam`, `gamemode`, `mangohud`, plus Bottles via Flatpak
- **Security & monitoring**: `clamav`, `lynis`, `cockpit-ws`/`cockpit-snapshots`, `seahorse`, `oo7`
- **Hardware & power**: `power-profiles-daemon`, `ddcutil`, `upower`, `playerctl`
- **Network**: `mihomo`

IBus is removed once fcitx5 is in place, to avoid two input-method daemons fighting over the same keys.

### Filesystem tuning

`/etc/fstab` is backed up to `/etc/fstab.bak.<date>` and rewritten in place:

- **Btrfs** → `defaults,noatime,compress=zstd:1`, preserving any existing `subvol=` / `subvolid=`.
- **ext4** → `defaults,noatime`.

Comments and malformed lines are left untouched, then `mount -a` validates the result.

### Dotfiles

`home_base/` is copied over `$HOME`, then `home_add_zh/` on top of it when the locale is Chinese. After that:

- `oo7-daemon` is enabled (keyring / secret portal backend).
- GTK theme is set to `adw-gtk3` with `prefer-dark`.

### System configuration

- GTK 3/4 config, `.nanorc` and the theme are shared with `root` via symlinks, so `sudo`-launched GUI apps look the same.
- `chsh` switches the login shell to `fish`.
- ClamAV (`clamd`, `freshclam.timer`), Cockpit, and SELinux's `antivirus_can_scan_system` boolean are enabled.
- `mihomo` gets `cap_net_bind_service` + `cap_net_admin` instead of running as root.
- Plymouth theme is set to `bgrt`.

### NVIDIA (auto-detected)

Selected automatically when `lsmod` reports `nvidia` or `nouveau`:

- Installs `openSUSE-repos-NVIDIA` and `nvidia-open-driver-G07-signed-kmp-meta`.
- Appends a marked block to `~/.profile` with `LIBVA_DRIVER_NAME`, `GBM_BACKEND=nvidia-drm`, `NVD_BACKEND=direct`, and a 48 GB GL shader cache. The block is fenced with start/end markers so it is never duplicated.

### Firewall

`firewalld` runs with the **home** zone as default and a `REJECT` target, opening only:

- `ssh`, rate-limited to 3 connections/minute
- `http`, `https`
- `53317/tcp` + `53317/udp` (LocalSend)
- `27031–27036/udp` (Steam Remote Play)

The `mihomo` interface is placed in the trusted zone.

### Display manager

`greetd` replaces the default greeter and launches `noctalia-greeter-session` with the Bibata cursor theme. A `pam.d` edit keeps `auto_start` entries from conflicting with `greetd`, which otherwise breaks unlock prompts.

## What `outputs_set.sh` does

A static config can't know your monitors, so this script derives everything from the running session. It requires niri to be up and bails out early with a clear message otherwise.

### Detecting the right mode

`niri msg outputs` is parsed per output. For each monitor it picks the mode with the **largest pixel area**, breaking ties by **highest refresh rate** — i.e. native resolution at the highest supported Hz.

### HiDPI scaling

Scale is chosen from the horizontal resolution of each output:

| Output width | `scale` | `Xft.dpi` | kmscon `font-size` | 
| --- | --- | --- | --- |
| ≥ 3840 | `2` | 192 | 30 |
| ≥ 2560 | `1.5` | 144 | 25 |
| ≥ 1920 | `1` | 96 | — |
| < 1920 | — | — | — |

Per-output `scale` is written per monitor; `Xft.dpi`, kmscon use the largest scale found across all outputs.

### Generated settings

- **`~/.config/niri/config.kdl`** — inserts or replaces an `output "<name>" { ... }` block per monitor with `mode`, `scale`, and `variable-refresh-rate on-demand=true`. Existing blocks are matched and replaced in place, so re-running after a hardware change is safe.
- **`~/.Xresources`** — sets `Xft.dpi` so Xwayland apps scale consistently.
- **`/etc/kmscon/kmscon.conf`** — bumps the console font size on HiDPI, matching the Pango-rendered TTY set up by `init.sh`.

## Chinese locale

Both scripts key off `$LANG` containing `zh_CN`; on an English install they simply skip this part.

- **`init.sh`**: installs `kmscon-pango` and `fcitx5-rime`, plus WeChat via Flatpak with an input-method override so the IME works inside the sandbox. Noto CJK families are installed, `fontconfig` is configured with `adw-gtk3`-friendly hinting and CJK fallbacks, and `kmscon` replaces `getty` on virtual terminals with a Pango-rendered font (Fira Code + Noto Sans Mono CJK SC + Symbols Nerd Font).
- **`home_add_zh/`**: fcitx5 profile (US keyboard + Rime), classic UI theme, and the fontconfig rules above.
- **`outputs_set.sh`**: raises the kmscon `font-size` along with the HiDPI scale, since CJK glyphs need more room than the default.

## Key bindings

The `Mod` key is **Super**. The full set lives in `home_base/.config/niri/config.kdl`.

| Binding | Action |
| --- | --- |
| `Mod+Space` | Application launcher |
| `Mod+R` | Terminal (new Ghostty tab) |
| `Mod+B` | Firefox |
| `Mod+E` | File manager (luciole) |
| `Mod+C` | Noctalia settings |
| `Mod+Q` | Power menu |
| `Mod+Tab` | Overview |
| `Mod+A` / `Mod+D` | Focus column left / right |
| `Mod+Shift+A` / `Mod+Shift+D` | Move column left / right |
| `Mod+W` / `Mod+S` | Cycle preset column width |
| `Mod+F` / `Mod+Shift+F` | Fullscreen / maximize |
| `Mod+V` / `Mod+Shift+V` | Toggle floating / tiling |
| `Mod+X` | Close window |
| `Mod+1…4` | Switch workspace |
| `Mod+Shift+1…4` | Move column to workspace |
| `Print`, `Mod+P` | Region screenshot |
| `Mod+Wheel`, `Mod+Shift+Wheel` | Switch workspace |
| `Alt+Tab` | Recent windows (overrides `Mod+Tab`) |

Media and brightness keys are routed through Noctalia (`noctalia msg volume-up`, `brightness-down`, …) so they stay in sync with the shell's OSD.

## Repository layout

```
.
├── init.sh                 # Phase 1: repos, packages, dotfiles, services
├── outputs_set.sh          # Phase 2: display mode, HiDPI, TTY & boot font
├── home_base/              # Dotfiles for every install
│   ├── .config/
│   │   ├── niri/config.kdl # niri: layout, blur, keybinds, Noctalia integration
│   │   ├── ghostty/        # Terminal, Noctalia theme
│   │   ├── fish/           # Shell config, prompt, done notifications
│   │   ├── fastfetch/      # Boxed system-info layout
│   │   ├── gtk-3.0/        # adw-gtk3, Papirus, Bibata
│   │   └── xdg-desktop-portal/
│   ├── .profile            # Wayland/IME environment variables
│   └── .Xresources
├── home_add_zh/            # Chinese-locale overrides (fcitx5, fontconfig)
└── assets/screenshot.png
```

## Customization notes

- **Edit before running, not after.** `home_base/` is copied into `$HOME` unconditionally, so any edits you make in your live config are overwritten the next time `init.sh` runs. Change the repo copy instead — that's the point of keeping it.
- **Mirrors are China-optimized.** CERNET and USTC hosts are fast from mainland China and slow or unreachable elsewhere. Swap the `zypper ar` lines for your local mirrors if that doesn't fit.

## Disclaimer

These scripts rewrite `/etc/fstab`, replace repository configuration, modify `pam.d`, and install or remove a substantial number of packages on a running system. Read them before you run them, and don't point them at a machine you care about without a backup.

## Credits

Built on [niri](https://github.com/YaLTeR/niri) by Ivan Molodetskikh and [Noctalia](https://github.com/neifua/noctalia) by neifua. Wallpapers from [Wallhaven](https://wallhaven.cc). Icons [Papirus](https://github.com/PapirusDevelopmentTeam/papirus-icon-theme), cursor [Bibata](https://github.com/ful1e5/Bibata_Cursor), GTK theme [adw-gtk3](https://github.com/lassekongo83/adw-gtk3).
