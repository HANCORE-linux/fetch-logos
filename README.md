<div align="center">

<h3>Fastfetch logos by <a href="https://github.com/HANCORE-linux" title="HANCORE-linux"><img src="assets/hancore-mark.svg" alt="HANCORE" height="19" align="top"></a></h3>

Opinionated for **Omarchy · Arch Linux · CachyOS · NixOS · Ubuntu**

<br>

![fetch-logos](assets/header.png)

<br>

<sub>Adapts live to Omarchy's active theme (or <code>~/.config/fastfetch/palette.toml</code> on other distros) and auto-detects your distro.</sub>

<br>

![Demo](assets/demo.gif)

</div>

## Requirements

- `fastfetch`, `python3`, `imagemagick` (for Sixel logos in `foot` / `kitty` / `wezterm`; falls back to ASCII logo otherwise)

```bash
# Arch Linux / CachyOS
sudo pacman -S fastfetch python imagemagick

# Ubuntu
sudo apt install fastfetch python3 imagemagick

# NixOS
nix-env -iA nixos.fastfetch nixos.python3 nixos.imagemagick
```

## Install

```bash
git clone https://github.com/HANCORE-linux/fetch-logos.git ~/.local/share/fetch-logos-repo
~/.local/share/fetch-logos-repo/install.sh
```

Lives strictly in `~/.config/` and `~/.local/share/` — never touches `/usr/share/omarchy` or `/etc/fastfetch`, so system/Omarchy updates won't break anything.

## Usage

```bash
fastfetch           # run active logo
fastfetch toggle    # cycle: hand -> ghost -> noir -> giant -> mark
fastfetch hand      # Hand of Code
fastfetch ghost     # Ghost Grid
fastfetch noir      # Noir Operator
fastfetch giant     # City Giant
fastfetch omarchy   # Distro pixel mark
```

Override auto-detected distro anytime with `PIXELMARK_DISTRO=arch|cachyos|nixos|ubuntu|omarchy fastfetch`.

## Update

```bash
~/.local/share/fetch-logos-repo/update.sh
```

## Uninstall

Restore your previous config (or your distro/Omarchy default `/etc/fastfetch/config.jsonc`):

```bash
~/.local/share/fetch-logos-repo/uninstall.sh
```

Force back to system default:

```bash
~/.local/share/fetch-logos-repo/uninstall.sh --default
```

## License

[MIT License](LICENSE)
