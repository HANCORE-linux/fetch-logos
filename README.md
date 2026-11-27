![fetch-logos](assets/header.png)

Opinionated animated `fastfetch` logos for **Omarchy, Arch Linux, CachyOS, NixOS & Ubuntu**. Adapts live to Omarchy's active theme (or `~/.config/fastfetch/palette.toml` on other distros).

![Demo](assets/demo.gif)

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
git clone https://github.com/HANCORE-linux/omarchy-fetch-logos.git ~/.local/share/omarchy-fetch-logos-repo
~/.local/share/omarchy-fetch-logos-repo/install.sh
```

Lives strictly in `~/.config/` and `~/.local/share/` — never touches `/usr/share/omarchy` or `/etc/fastfetch`, so system/Omarchy updates won't break anything.

## Usage

```bash
fastfetch           # run active logo
fastfetch toggle    # cycle: hand -> ghost -> noir -> giant -> omarchy
fastfetch hand      # Hand of Code
fastfetch ghost     # Ghost Grid
fastfetch noir      # Noir Operator
fastfetch giant     # City Giant
fastfetch omarchy   # Pixel mark
```

## Update

```bash
~/.local/share/omarchy-fetch-logos-repo/update.sh
```

## Uninstall

Restore your previous config (or your distro/Omarchy default `/etc/fastfetch/config.jsonc`):

```bash
~/.local/share/omarchy-fetch-logos-repo/uninstall.sh
```

Force back to system default:

```bash
~/.local/share/omarchy-fetch-logos-repo/uninstall.sh --default
```

## License

[MIT License](LICENSE)
