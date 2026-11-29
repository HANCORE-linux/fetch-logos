<div align="center">

<h3>Fastfetch logos by <a href="https://github.com/HANCORE-linux" title="HANCORE-linux"><img src="assets/hancore-mark.svg" alt="HANCORE" height="19" align="top"></a></h3>

Opinionated for **Omarchy · Arch Linux · CachyOS · NixOS**

<br>

![fetch-logos](assets/header.png)

<br>

### In action

![Demo](assets/demo.gif)

</div>

## Requirements

- GNU/Linux with standard GNU coreutils (`bash`, `grep`, `sed`, `tr`, `stat`, `df`, `free`, `lsblk`, `sha256sum`)
- `fastfetch` (>= 2.x), `python3` (>= 3.8), and `imagemagick` (6 or 7, built with Sixel coder)
- Sixel graphics are enabled automatically in `foot`, `wezterm`, `konsole`, `mlterm`, `contour`, `mintty`, and Windows Terminal (via VT DA1 probe + allowlist); `kitty` renders the same animated logos through the kitty graphics protocol; other terminals without either (e.g. `alacritty` or `tmux`) fall back cleanly to the ASCII distro mark
- Auto-detects your distro and adapts live to Omarchy's active theme (or `~/.config/fastfetch/palette.toml` on other distros)

```bash
# Arch Linux / CachyOS
sudo pacman -S fastfetch python imagemagick

# NixOS (add to environment.systemPackages or install into profile)
nix profile install nixpkgs#fastfetch nixpkgs#python3 nixpkgs#imagemagick
```

## Install

```bash
git clone https://github.com/HANCORE-linux/fetch-logos.git ~/.local/share/fetch-logos-repo
~/.local/share/fetch-logos-repo/install.sh
```

Installs into user-space (`~/.local/share/fetch-logos`, `~/.cache/fetch-logos`, `~/.config/fastfetch/config.jsonc`, `~/.config/fish/functions/fastfetch.fish`, and a marked block in `~/.bashrc` / `~/.zshrc`). Never touches `/usr/share/omarchy`, `/etc/fastfetch`, or symlinked dotfiles — including files beneath symlinked parent directories (e.g. NixOS Home Manager / GNU Stow). Existing user configs and Fish functions are backed up before replacement, failed installs roll back cleanly to the previous payload, and locally modified configs are preserved on updates unless `--force` is passed.

## Usage

```bash
fastfetch           # run active logo
fastfetch -list     # interactive 2-column picker with live preview (↑/↓/←/→, Enter)
fastfetch toggle    # cycle: hand -> ghost -> noir -> giant -> reaper -> samurai -> wolf -> dragon -> crt -> ufo -> marine -> sentinel -> cyberpunk -> eye -> occult -> mark
fastfetch hand      # Hand of Code
fastfetch ghost     # Ghost Grid
fastfetch noir      # Noir Operator
fastfetch giant     # City Giant
fastfetch reaper    # Cyber Reaper
fastfetch samurai   # Cyber Samurai
fastfetch wolf      # Cyber Wolf
fastfetch dragon    # BBS Dragon
fastfetch crt       # Retro CRT
fastfetch ufo       # Alien UFO
fastfetch marine    # Space Marine
fastfetch sentinel  # MHD Sentinel
fastfetch cyberpunk # Neuromancer Operator
fastfetch eye       # Cyber-Circuit Eye
fastfetch occult    # Dark Occult Eye
fastfetch omarchy   # Distro pixel mark
fastfetch default   # Stock fastfetch default (without uninstalling)
```

Environment overrides:
- `PIXELMARK_DISTRO=omarchy|arch|cachyos|nixos` — override detected distro
- `PIXELMARK_SIXEL=0|1` — force-disable or force-enable Sixel rendering (e.g. inside `tmux`)
- `PIXELMARK_KITTY=0|1` — force-disable or force-enable kitty graphics protocol rendering (e.g. to try it in `ghostty`)
- `PIXELMARK_CELL=WxH` — override terminal cell pixel size (e.g. `8x16`) when the TTY does not report pixel dimensions

## Update

```bash
~/.local/share/fetch-logos-repo/update.sh --check   # preview incoming commits & diffstat first
~/.local/share/fetch-logos-repo/update.sh           # preview, prompt for confirmation, and apply update
~/.local/share/fetch-logos-repo/update.sh --yes     # non-interactive update (keeps your distro & edited config)
```

Optional integrity flags:
- `--verify-signatures` — verify GPG/SSH signature on the incoming commit or tag before merging
- `--tag <tag>` — update only to a specific release tag

## Uninstall

Restore your previous config and Fish function (or fall back to your system/built-in default):

```bash
~/.local/share/fetch-logos-repo/uninstall.sh
```

Force back to system/built-in default:

```bash
~/.local/share/fetch-logos-repo/uninstall.sh --default
```

## License

[MIT License](LICENSE)
