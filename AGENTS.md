# AGENTS.md — fetch-logos

Repository guide and hard invariants for AI agents and contributors working on `fetch-logos`.

## Project Overview

Animated terminal Fastfetch logos for **Omarchy 4.5, Arch Linux, CachyOS, and NixOS** (these 4 distros only — do not re-add Ubuntu or other distros unless requested).

- `bin/pixelmark` — single-file Python (>= 3.8, stdlib + ImageMagick CLI) renderer, cache manager, Sixel/Kitty graphics driver, and 2-column interactive picker (`pick`).
- `config/<distro>.jsonc` — Fastfetch configs for `omarchy`, `arch`, `cachyos`, `nixos`.
- `shell/fastfetch.{sh,fish}` — shell wrapper functions routing `fastfetch <mode>`, `-list`, and `toggle`.
- `install.sh`, `update.sh`, `uninstall.sh` — hardened user-space lifecycle scripts.
- `assets/` — `396x396` monochrome grayscale pixel-art logo sources, `assets/marks/<distro>.png`, `assets/header.png`, `assets/demo.gif`.
- `tests/test_suite.py` — automated regression & lifecycle test suite (also run in `.github/workflows/ci.yml` on `archlinux:latest` and `cachyos/cachyos:latest`).

## Non-Negotiable Invariants

### 1. Theme & Color Resolution (Omarchy 4.5)
- Always read `~/.local/state/omarchy/current/theme/colors.toml` (with optional user override `~/.config/fastfetch/palette.toml`). Never parse terminal configs (`alacritty.toml`, `foot.ini`, `kitty.conf`, `ghostty.conf`).
- Preserve `_resolve_theme_colors()` and `_parse_toml_fallback()` in `bin/pixelmark`, mirroring `/usr/share/omarchy/bin/omarchy-theme-color`. Third-party/extra themes using `color0..color15`, legacy short names (`bg`/`fg`/`purple`), `[sections]`, `0x`/`rgb()`/`#rgb`, or base colors without `bright_*` must resolve cleanly without gray `DEFAULT_THEME` bleed.

### 2. Graphics Protocols & ImageMagick Quirks
- **Transparent backgrounds are mandatory on both Kitty/Ghostty and Sixel (`foot`, `wezterm`, `konsole`)**:
  - Kitty: RGBA PNG frames (`transparent_bg=True`), per-run image ID (`i={run_id},p=1`) to avoid RAM stacking.
  - Sixel: `P2=1` transparent Sixel with binary alpha on background pixels and RGB brightness fading for smooth reveal/wordmark animations.
- **ImageMagick 6 & 7 compatibility**:
  - Always pass `-background black -alpha remove -alpha off -depth 8` when feeding `ppm:-` in `_theme_remap()` (1-bit bilevel PNGs like `assets/marks/omarchy.png` break without `-depth 8`).
  - Use `CopyOpacity` masking — never 3-image `-compose Over` masks (broken in IM 7.1.2).
- Bump the cache version tag in `_cache_key()` whenever rendered frame output changes.

### 3. Adding or Updating a Logo Mode
- Artwork must be authentic **16-bit/DOS monochrome grayscale pixel art** on `#000000` (`396x396` PNG, no baked color/red, no outer frame/corner brackets).
- Embed the full, unclipped `208x49` `OMARCHY` wordmark (`y=310..358` from existing assets such as `assets/cyber-ufo.png`). Red eyes/lenses, if any, are applied dynamically via `_draw_red_eyes()` or `_tint_lenses()`.
- Wire every new mode across:
  1. `bin/pixelmark` (`*_SRC`, `MODES`, `PICK_ITEMS`, `set_logo_mode()`, `REVEAL_SPECS`)
  2. `shell/fastfetch.sh` and `shell/fastfetch.fish`
  3. `README.md` and `assets/header.png`
  4. `tests/test_suite.py` (`test_pick_non_interactive_lists_all_modes`)

### 4. Installer, Config & Security Rules
- Strictly user-space (`~/.local/share/fetch-logos`, `~/.cache/fetch-logos`, `~/.config/fastfetch`, `~/.config/fish/functions`). Never touch `/usr/share/omarchy`, `/etc/fastfetch`, or any symlinked dotfile or file beneath a symlinked parent directory (`has_symlink_component`).
- Keep `install.sh` and `uninstall.sh` free of `awk` and `which`; keep `install.sh` transactional with rollback on failure.
- Whenever `config/*.jsonc` changes, add the previous shipped SHA-256 digests to `is_known_shipped_config_hash()` in `install.sh` if legacy migration needs them, and keep all 4 distro configs consistent (top section keys `blue`, bottom section keys `green`, single-row `■` color palette).

## Verification & Workflow

Before committing:
```bash
python3 -B -m unittest -v tests/test_suite.py
```
- All tests must pass both locally and inside minimal non-root CI containers (use `shutil.which`, never external `which`; keep git tests self-contained for shallow clones).
- Sync local edits to `~/.local/share/fetch-logos/` (and `~/.config/fish/functions/fastfetch.fish` / `~/.config/fastfetch/config.jsonc` when applicable) when testing live.
- Do not push to `origin` unless explicitly requested by the user.
