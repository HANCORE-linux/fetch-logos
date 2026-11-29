#!/usr/bin/env python3
"""Automated regression tests for fetch-logos (F-01 through F-10)."""

import importlib.machinery
import importlib.util
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PM_PATH = REPO / "bin/pixelmark"


def load_pixelmark():
    loader = importlib.machinery.SourceFileLoader("pixelmark_test_mod", str(PM_PATH))
    spec = importlib.util.spec_from_loader("pixelmark_test_mod", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class TestStaticSyntax(unittest.TestCase):
    def test_shell_and_json_configs(self):
        for sh in ("install.sh", "uninstall.sh", "update.sh", "shell/fastfetch.sh"):
            r = subprocess.run(["bash", "-n", str(REPO / sh)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, f"bash -n failed on {sh}: {r.stderr}")
        if shutil.which("fish"):
            r = subprocess.run(["fish", "-n", str(REPO / "shell/fastfetch.fish")], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, f"fish -n failed: {r.stderr}")
        for cfg in sorted((REPO / "config").glob("*.jsonc")):
            data = json.loads(cfg.read_text(encoding="utf-8"))
            self.assertIn("modules", data, f"Invalid config {cfg}")


class TestPixelmarkUnit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pm = load_pixelmark()

    def test_sixel_terminal_allowlist_and_overrides(self):
        """F-02: Kitty, Ghostty, and tmux must NOT be treated as Sixel-capable; PIXELMARK_SIXEL=0/1 must work."""
        base_env = {}
        cases = [
            ({"TERM": "xterm-kitty"}, False),
            ({"TERM": "xterm-ghostty"}, False),
            ({"TERM": "xterm-256color"}, False),
            ({"TERM": "foot"}, True),
            ({"TERM": "foot", "TMUX": "/tmp/tmux-1000/default,123,0"}, False),
            ({"TERM": "foot", "TMUX": "/tmp/tmux-1000/default,123,0", "PIXELMARK_SIXEL": "1"}, True),
            ({"TERM": "foot", "PIXELMARK_SIXEL": "0"}, False),
            ({"TERM_PROGRAM": "WezTerm"}, True),
            ({"KONSOLE_VERSION": "240200"}, True),
            ({"WT_SESSION": "abc"}, True),
        ]
        saved = dict(os.environ)
        try:
            for env, expected in cases:
                os.environ.clear()
                os.environ.update(base_env)
                os.environ.update(env)
                self.assertEqual(self.pm._supports_sixel(), expected, f"Failed for env={env}")
        finally:
            os.environ.clear()
            os.environ.update(saved)

    def test_kitty_graphics_detection_and_overrides(self):
        """kitty and ghostty are drawn via the kitty graphics protocol; tmux and other terminals are not; PIXELMARK_KITTY=0/1 must work."""
        cases = [
            ({"TERM": "xterm-kitty"}, True),
            ({"KITTY_WINDOW_ID": "1", "TERM": "xterm-256color"}, True),
            ({"TERM": "xterm-ghostty"}, True),
            ({"GHOSTTY_RESOURCES_DIR": "/usr/share/ghostty", "TERM": "xterm-256color"}, True),
            ({"TERM": "xterm-kitty", "TMUX": "/tmp/tmux-1000/default,123,0"}, False),
            ({"TERM": "xterm-ghostty", "TMUX": "/tmp/tmux-1000/default,123,0"}, False),
            ({"TERM": "xterm-kitty", "PIXELMARK_KITTY": "0"}, False),
            ({"TERM": "xterm-ghostty", "PIXELMARK_KITTY": "0"}, False),
            ({"TERM": "xterm-256color", "PIXELMARK_KITTY": "1"}, True),
            ({"TERM": "foot"}, False),
            ({"TERM": "xterm-256color"}, False),
        ]
        saved = dict(os.environ)
        try:
            for env, expected in cases:
                os.environ.clear()
                os.environ.update(env)
                self.assertEqual(self.pm._supports_kitty_graphics(), expected, f"Failed for env={env}")
        finally:
            os.environ.clear()
            os.environ.update(saved)

    def test_kitty_image_escape_is_chunked(self):
        """PNG payload is base64-chunked into <=4096-byte APC sequences; only the last has m=0."""
        import base64, re
        png = bytes(range(256)) * 40
        out = self.pm._kitty_image(png)
        parts = re.findall(r"\x1b_G([^;]*);([^\x1b]*)\x1b\\", out)
        self.assertGreater(len(parts), 1)
        self.assertTrue(parts[0][0].startswith("a=T,f=100,q=2,C=1,i=1,p=1,"))
        self.assertTrue(all(c.endswith("m=1") for c, _ in parts[:-1]))
        self.assertEqual(parts[-1][0], "m=0")
        self.assertTrue(all(len(d) <= 4096 for _, d in parts))
        self.assertEqual(base64.b64decode("".join(d for _, d in parts)), png)

    def test_da1_sixel_probe_parsing(self):
        """DA1 Primary Device Attributes probe detects Sixel (attr 4) even when foot sets TERM=xterm-256color."""
        self.assertIs(self.pm._parse_da1_sixel(b"\x1b[?62;4;22;28c"), True)   # foot
        self.assertIs(self.pm._parse_da1_sixel(b"\x1b[?65;4;6;18;22c"), True)  # wezterm
        self.assertIs(self.pm._parse_da1_sixel(b"\x1b[?62;22c"), False)        # ghostty
        self.assertIs(self.pm._parse_da1_sixel(b"\x1b[?62;c"), False)          # kitty
        self.assertIs(self.pm._parse_da1_sixel(b"\x1b[?6c"), False)            # alacritty
        self.assertIs(self.pm._parse_da1_sixel(b"incomplete"), None)

    def test_cell_size_invalid_override_does_not_crash(self):
        """F-08: Malformed PIXELMARK_CELL must fall back cleanly instead of raising ValueError."""
        saved = os.environ.get("PIXELMARK_CELL")
        try:
            for bad in ("abcxdef", "0x16", "-5x10", "x"):
                os.environ["PIXELMARK_CELL"] = bad
                w, h = self.pm.cell_size()
                self.assertGreater(w, 0)
                self.assertGreater(h, 0)
            os.environ["PIXELMARK_CELL"] = "9x18"
            self.assertEqual(self.pm.cell_size(), (9.0, 18.0))
        finally:
            if saved is None:
                os.environ.pop("PIXELMARK_CELL", None)
            else:
                os.environ["PIXELMARK_CELL"] = saved

    def test_cache_key_tracks_all_theme_colors(self):
        """F-06: Changing bright_foreground or green must change the hand cache key."""
        t1 = dict(self.pm.DEFAULT_THEME)
        t2 = dict(self.pm.DEFAULT_THEME, bright_foreground="#ffffff")
        t3 = dict(self.pm.DEFAULT_THEME, green="#00ff00")
        k1 = self.pm._cache_key("hand", "arch", 160, t1, (self.pm.HAND_SRC, self.pm.HAND_EMPTY))
        k2 = self.pm._cache_key("hand", "arch", 160, t2, (self.pm.HAND_SRC, self.pm.HAND_EMPTY))
        k3 = self.pm._cache_key("hand", "arch", 160, t3, (self.pm.HAND_SRC, self.pm.HAND_EMPTY))
        self.assertNotEqual(k1, k2)
        self.assertNotEqual(k1, k3)

    def test_extra_theme_ansi_colors_resolution(self):
        """Omarchy 4.5 extra themes with color0..color15 only must not inherit gray DEFAULT_THEME."""
        raw = {
            "accent": "#ff5500",
            "background": "#111218",
            "foreground": "#eeeeee",
            "color0": "#111218",
            "color1": "#ff2244",
            "color2": "#22cc66",
            "color3": "#ffaa00",
            "color4": "#3366ff",
            "color5": "#cc44ff",
            "color6": "#00bbcc",
            "color7": "#eeeeee",
            "color8": "#555566",
            "color9": "#ff5577",
            "color10": "#44ee88",
            "color11": "#ffcc33",
            "color12": "#6699ff",
            "color13": "#dd77ff",
            "color14": "#33eeff",
            "color15": "#ffffff",
        }
        resolved = self.pm._resolve_theme_colors(raw)
        self.assertEqual(resolved["bright_cyan"], "#33eeff")
        self.assertEqual(resolved["bright_blue"], "#6699ff")
        self.assertEqual(resolved["bright_foreground"], "#ffffff")
        self.assertEqual(resolved["red"], "#ff2244")
        self.assertEqual(resolved["bright_red"], "#ff5577")
        self.assertEqual(resolved["orange"], "#ffaa00")
        top_c, mid_c, bot_c = self.pm._theme_gradient_stops(resolved)
        self.assertEqual(top_c, (0x33, 0xEE, 0xFF))
        self.assertEqual(mid_c, (0xFF, 0x55, 0x00))
        self.assertEqual(bot_c, (0x66, 0x99, 0xFF))

    def test_extra_theme_legacy_short_names_and_bright_derivation(self):
        """Extra themes with bg/fg short names and base colors derive bright_* (+20% white)."""
        raw = {
            "bg": "#0a0c10",
            "fg": "#ddeeff",
            "cyan": "#00a0a0",
            "blue": "#0050c8",
            "red": "#c80000",
        }
        resolved = self.pm._resolve_theme_colors(raw)
        self.assertEqual(resolved["background"], "#0a0c10")
        self.assertEqual(resolved["foreground"], "#ddeeff")
        self.assertEqual(resolved["bright_foreground"], "#ddeeff")
        self.assertEqual(resolved["accent"], "#0050c8")
        # mix(#00a0a0, #ffffff, 0.20) -> (51, 179, 179) = #33b3b3
        self.assertEqual(resolved["bright_cyan"], "#33b3b3")
        self.assertEqual(resolved["bright_blue"], "#3373d3")
        self.assertEqual(resolved["color14"], "#33b3b3")

    def test_minimal_palette_toml_avoids_gray_bleed_and_parses_tolerant(self):
        """Minimal palette.toml and unquoted #rrggbb values must resolve cleanly."""
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "colors.toml"
            p.write_text(
                "background = #1a1b26 # dark bg\n"
                "foreground = '#c0caf5'\n"
                'accent = "#7aa2f7"\n',
                encoding="utf-8",
            )
            orig_theme = self.pm.THEME
            try:
                self.pm.THEME = p
                resolved = self.pm.theme()
            finally:
                self.pm.THEME = orig_theme
        self.assertEqual(resolved["background"], "#1a1b26")
        self.assertEqual(resolved["foreground"], "#c0caf5")
        self.assertEqual(resolved["bright_foreground"], "#c0caf5")
        top_c, mid_c, bot_c = self.pm._theme_gradient_stops(resolved)
        self.assertEqual(top_c, (0x7A, 0xA2, 0xF7))
        self.assertEqual(mid_c, (0x7A, 0xA2, 0xF7))
        self.assertEqual(bot_c, (0x7A, 0xA2, 0xF7))

    def test_legacy_quirky_colors_toml_syntax(self):
        """Old colors.toml with [sections], 0x/#RGB/#RRGGBBAA/rgb(), duplicates, mixed case."""
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "colors.toml"
            p.write_text(
                "# legacy quirky theme\n"
                "[colors.primary]\n"
                "Background = 0x101418,\n"
                "Foreground = #def\n"
                "[colors.normal]\n"
                "red = \"rgb(220, 40, 60)\"\n"
                "blue = \"#224488ff\"\n"
                "cyan = \"rgb(00aa99)\"\n"
                "[colors.bright]\n"
                "cyan = \"#33eedd\"\n"
                "cyan = \"#44ffee\"\n"  # duplicate key breaks strict tomllib
                "blue = \"0x5588ff\"\n",
                encoding="utf-8",
            )
            orig_theme = self.pm.THEME
            try:
                self.pm.THEME = p
                resolved = self.pm.theme()
            finally:
                self.pm.THEME = orig_theme
        self.assertEqual(resolved["background"], "#101418")
        self.assertEqual(resolved["foreground"], "#ddeeff")
        self.assertEqual(resolved["red"], "#dc283c")
        self.assertEqual(resolved["blue"], "#224488")
        self.assertEqual(resolved["cyan"], "#00aa99")
        self.assertEqual(resolved["bright_cyan"], "#44ffee")
        self.assertEqual(resolved["bright_blue"], "#5588ff")
        self.assertEqual(resolved["accent"], "#224488")

    def test_cache_pruning_limits_entries(self):
        """F-06 & F-08: _prune_cache must cap cache subdirectories and prune stale lockfiles."""
        with tempfile.TemporaryDirectory() as td:
            mode_dir = Path(td)
            for i in range(10):
                d = mode_dir / f"entry_{i:02d}"
                d.mkdir()
                (d / ".complete").write_text("ok\n")
                lf = mode_dir / f".entry_{i:02d}.lock"
                lf.write_text("")
                os.utime(d, (1000 + i, 1000 + i))
                os.utime(lf, (1000 + i, 1000 + i))
            orphan = mode_dir / ".orphan_dead.lock"
            orphan.write_text("")
            os.utime(orphan, (100, 100))

            self.pm._prune_cache(mode_dir, keep=4)
            remaining = sorted(p.name for p in mode_dir.iterdir() if p.is_dir())
            self.assertEqual(remaining, ["entry_06", "entry_07", "entry_08", "entry_09"])
            self.assertFalse((mode_dir / ".entry_00.lock").exists())
            self.assertFalse(orphan.exists())
            self.assertTrue((mode_dir / ".entry_09.lock").exists())

    def test_term_signal_guard_runs_finally_on_sigterm(self):
        """F-08: _TermSignalGuard converts SIGTERM so finally blocks restore cursor/termios."""
        import signal
        restored = False
        caught = None
        try:
            with self.pm._TermSignalGuard():
                try:
                    os.kill(os.getpid(), signal.SIGTERM)
                finally:
                    restored = True
        except self.pm._SignalExit as exc:
            caught = exc.signum
        self.assertTrue(restored)
        self.assertEqual(caught, signal.SIGTERM)

    def test_fastfetch_error_propagation(self):
        """F-03: Non-zero fastfetch exit code and stderr must propagate from pixelmark decrypt."""
        with tempfile.TemporaryDirectory() as td:
            fake_bin = Path(td) / "bin"
            fake_bin.mkdir()
            ff = fake_bin / "fastfetch"
            ff.write_text("#!/bin/sh\necho 'boom: bad config' >&2\nexit 7\n")
            ff.chmod(0o755)
            env = dict(os.environ)
            env["HOME"] = td
            env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
            env["PIXELMARK_SIXEL"] = "0"
            r = subprocess.run([sys.executable, str(PM_PATH), "decrypt"], env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 7)
            self.assertIn("boom: bad config", r.stderr)

    def test_all_four_distro_logos_output_15_lines(self):
        for d in ("omarchy", "arch", "cachyos", "nixos"):
            env = dict(os.environ, PIXELMARK_DISTRO=d)
            r = subprocess.run([sys.executable, str(PM_PATH), "logo"], env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(len(r.stdout.splitlines()), 15, f"Unexpected line count for {d}")

    def test_default_mode_and_toggle_recovery(self):
        """'fastfetch default' switches to stock fastfetch without uninstalling, and toggle recovers cleanly."""
        with tempfile.TemporaryDirectory() as td:
            fake_bin = Path(td) / "bin"
            fake_bin.mkdir()
            ff = fake_bin / "fastfetch"
            ff.write_text("#!/bin/sh\necho \"ARGS:$*\"\n")
            ff.chmod(0o755)
            env = dict(os.environ, HOME=td, PATH=f"{fake_bin}:{os.environ.get('PATH', '')}")

            r1 = subprocess.run([sys.executable, str(PM_PATH), "use", "default"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertEqual((Path(td) / ".config/fastfetch/logo-mode").read_text().strip(), "default")

            r2 = subprocess.run([sys.executable, str(PM_PATH), "decrypt"], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertIn("ARGS:--config ", r2.stdout)

            r3 = subprocess.run([sys.executable, str(PM_PATH), "toggle"], env=env, capture_output=True, text=True)
            self.assertEqual(r3.returncode, 0, r3.stderr)
            self.assertEqual((Path(td) / ".config/fastfetch/logo-mode").read_text().strip(), "hand")

    def test_pick_non_interactive_lists_all_modes(self):
        """'pixelmark pick' works cleanly non-interactively and lists wolf, dragon, crt, default."""
        with tempfile.TemporaryDirectory() as td:
            env = dict(os.environ, HOME=td)
            r = subprocess.run([sys.executable, str(PM_PATH), "pick"], env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, r.stderr)
            for name in ("hand", "reaper", "samurai", "wolf", "dragon", "crt", "ufo", "marine", "sentinel", "cyberpunk", "eye", "occult", "omarchy", "default"):
                self.assertIn(name, r.stdout)


class TestInstallUninstallLifecycle(unittest.TestCase):
    def _env_with_home(self, home):
        env = dict(os.environ)
        env["HOME"] = str(home)
        return env

    def test_fish_backup_and_restore(self):
        """F-01: Pre-existing custom Fish function must be backed up on install and restored on uninstall."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            fish_fn = home / ".config/fish/functions/fastfetch.fish"
            fish_fn.parent.mkdir(parents=True)
            original = "function fastfetch\n    echo custom-user-fish\nend\n"
            fish_fn.write_text(original)
            env = self._env_with_home(home)

            r1 = subprocess.run([str(REPO / "install.sh"), "cachyos"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertIn("fetch-logos", fish_fn.read_text())

            r2 = subprocess.run([str(REPO / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertEqual(fish_fn.read_text(), original)

    def test_writable_symlinks_untouched(self):
        """F-01 & F-04: Writable symlinks for .bashrc, config.jsonc, and fastfetch.fish must never be modified or clobbered."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            external = home / "dotfiles"
            external.mkdir()
            rc_target = external / "bashrc"
            cfg_target = external / "config.jsonc"
            fish_target = external / "fastfetch.fish"
            rc_target.write_text("# managed bashrc\n")
            cfg_target.write_text('{"managed": true}\n')
            fish_target.write_text("# managed fish\n")

            (home / ".bashrc").symlink_to(rc_target)
            (home / ".config/fastfetch").mkdir(parents=True)
            (home / ".config/fastfetch/config.jsonc").symlink_to(cfg_target)
            (home / ".config/fish/functions").mkdir(parents=True)
            (home / ".config/fish/functions/fastfetch.fish").symlink_to(fish_target)

            env = self._env_with_home(home)
            r1 = subprocess.run([str(REPO / "install.sh"), "nixos"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertTrue((home / ".bashrc").is_symlink())
            self.assertEqual(rc_target.read_text(), "# managed bashrc\n")
            self.assertTrue((home / ".config/fastfetch/config.jsonc").is_symlink())
            self.assertEqual(cfg_target.read_text(), '{"managed": true}\n')
            self.assertTrue((home / ".config/fish/functions/fastfetch.fish").is_symlink())
            self.assertEqual(fish_target.read_text(), "# managed fish\n")

            r2 = subprocess.run([str(REPO / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertTrue((home / ".bashrc").is_symlink())
            self.assertTrue((home / ".config/fastfetch/config.jsonc").is_symlink())
            self.assertTrue((home / ".config/fish/functions/fastfetch.fish").is_symlink())

    def test_incomplete_marker_block_aborts_safely_and_preserves_mode(self):
        """F-01: Missing END_MARK must not delete trailing .bashrc content; normal removal must preserve mode & inode."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            rc = home / ".bashrc"
            broken = "# top\n# >>> fetch-logos >>>\n# hook\n# important trailing user config\n"
            rc.write_text(broken)
            rc.chmod(0o644)
            env = self._env_with_home(home)

            r = subprocess.run([str(REPO / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r.returncode, 0)
            self.assertEqual(rc.read_text(), broken)
            self.assertIn("malformed", r.stderr.lower())

            # Normal install + uninstall must preserve 0644 mode and inode
            rc.write_text("# user line 1\n")
            rc.chmod(0o644)
            ino_before = rc.stat().st_ino
            r1 = subprocess.run([str(REPO / "install.sh"), "arch"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            r2 = subprocess.run([str(REPO / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertEqual(stat.S_IMODE(rc.stat().st_mode), 0o644)
            self.assertEqual(rc.stat().st_ino, ino_before)
            self.assertEqual(rc.read_text().strip(), "# user line 1")

    def test_locally_modified_config_preserved_without_force(self):
        """F-04 & F-07: User edits to installed config.jsonc must be preserved on re-install; distro must persist."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            env = self._env_with_home(home)
            r1 = subprocess.run([str(REPO / "install.sh"), "cachyos"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertEqual((home / ".local/share/fetch-logos/distro").read_text().strip(), "cachyos")

            cfg = home / ".config/fastfetch/config.jsonc"
            cfg.write_text(cfg.read_text() + "\n// user tweak\n")

            # Re-install without explicit distro must keep cachyos AND preserve user tweak
            r2 = subprocess.run([str(REPO / "install.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertEqual((home / ".local/share/fetch-logos/distro").read_text().strip(), "cachyos")
            self.assertIn("// user tweak", cfg.read_text())

            # With --force, a timestamped backup is created and config is updated
            r3 = subprocess.run([str(REPO / "install.sh"), "--force"], env=env, capture_output=True, text=True)
            self.assertEqual(r3.returncode, 0, r3.stderr)
            self.assertNotIn("// user tweak", cfg.read_text())
            baks = list((home / ".config/fastfetch").glob("config.jsonc.bak.*"))
            self.assertEqual(len(baks), 1)
            self.assertIn("// user tweak", baks[0].read_text())

    def test_invalid_distro_and_missing_deps_fail_before_mutation(self):
        """F-07 & F-09: Invalid distro arg or missing fastfetch must abort before creating any files."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            env = self._env_with_home(home)
            r = subprocess.run([str(REPO / "install.sh"), "bogusdistro"], env=env, capture_output=True, text=True)
            self.assertNotEqual(r.returncode, 0)
            self.assertFalse((home / ".local/share/fetch-logos").exists())

            # Missing fastfetch in PATH
            env_no_ff = dict(env, PATH="/nonexistent")
            r2 = subprocess.run(["/usr/bin/env", "bash", str(REPO / "install.sh")], env=env_no_ff, capture_output=True, text=True)
            self.assertNotEqual(r2.returncode, 0)
            self.assertFalse((home / ".local/share/fetch-logos").exists())

    def test_symlinked_parent_directories_untouched(self):
        """Audit F-01: Symlinked parent dirs (Home Manager / Stow) must never be mutated or written to."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            ext_ff = home / "nix-store-ff"
            ext_fish = home / "nix-store-fish"
            ext_ff.mkdir()
            ext_fish.mkdir()
            ext_cfg = ext_ff / "config.jsonc"
            ext_fn = ext_fish / "fastfetch.fish"
            ext_cfg.write_text('{"external": true}\n')
            ext_fn.write_text("# external fish\n")

            (home / ".config/fish").mkdir(parents=True)
            (home / ".config/fastfetch").symlink_to(ext_ff)
            (home / ".config/fish/functions").symlink_to(ext_fish)

            env = self._env_with_home(home)
            r1 = subprocess.run([str(REPO / "install.sh"), "nixos"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertEqual(ext_cfg.read_text(), '{"external": true}\n')
            self.assertEqual(ext_fn.read_text(), "# external fish\n")
            self.assertEqual(sorted(p.name for p in ext_ff.iterdir()), ["config.jsonc"])
            self.assertEqual(sorted(p.name for p in ext_fish.iterdir()), ["fastfetch.fish"])

            r2 = subprocess.run([str(REPO / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertEqual(ext_cfg.read_text(), '{"external": true}\n')
            self.assertEqual(ext_fn.read_text(), "# external fish\n")

    def test_failed_install_rolls_back_previous_payload(self):
        """Audit F-03: Install failure must preserve/restore the previous working payload."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            data_dir = home / ".local/share/fetch-logos"
            data_dir.mkdir(parents=True)
            sentinel = data_dir / "sentinel.txt"
            sentinel.write_text("previous-good-payload\n")

            # Case 1: invalid file type at config.jsonc (directory) rejected before mutation
            (home / ".config/fastfetch/config.jsonc").mkdir(parents=True)
            env = self._env_with_home(home)
            r1 = subprocess.run([str(REPO / "install.sh"), "arch"], env=env, capture_output=True, text=True)
            self.assertNotEqual(r1.returncode, 0)
            self.assertTrue(sentinel.exists())
            self.assertEqual(sentinel.read_text(), "previous-good-payload\n")

            # Case 2: failure AFTER payload swap rolls back DATA_DIR (works even under root in CI containers)
            (home / ".config/fastfetch/config.jsonc").rmdir()
            ff_dir = home / ".config/fastfetch"
            ff_dir.rmdir()
            # A regular file at ~/.config/fastfetch causes `mkdir -p "$FF_DIR"` after payload swap to fail even as root
            ff_dir.write_text("blocker\n")
            try:
                r2 = subprocess.run([str(REPO / "install.sh"), "arch"], env=env, capture_output=True, text=True)
                self.assertNotEqual(r2.returncode, 0)
                self.assertTrue(sentinel.exists(), "Previous payload sentinel was lost on rollback!")
                self.assertEqual(sentinel.read_text(), "previous-good-payload\n")
            finally:
                ff_dir.unlink()

            # Case 3 (non-root): read-only ~/.config/fastfetch dir also triggers rollback
            if os.geteuid() != 0:
                ff_dir.mkdir(parents=True)
                ff_dir.chmod(0o555)
                try:
                    r3 = subprocess.run([str(REPO / "install.sh"), "arch"], env=env, capture_output=True, text=True)
                    self.assertNotEqual(r3.returncode, 0)
                    self.assertTrue(sentinel.exists(), "Previous payload sentinel was lost on read-only rollback!")
                    self.assertEqual(sentinel.read_text(), "previous-good-payload\n")
                finally:
                    ff_dir.chmod(0o755)

    def test_legacy_install_without_hash_migrates_shipped_config(self):
        """Audit F-04: Pre-hash installs with known shipped configs migrate cleanly; custom edits stay preserved."""
        with tempfile.TemporaryDirectory() as td:
            home = Path(td)
            env = self._env_with_home(home)
            data_dir = home / ".local/share/fetch-logos"
            data_dir.mkdir(parents=True)
            ff_cfg = home / ".config/fastfetch/config.jsonc"
            ff_cfg.parent.mkdir(parents=True)
            # Simulate legacy install: current arch config installed, NO config.sha256
            ff_cfg.write_bytes((REPO / "config/arch.jsonc").read_bytes())

            r1 = subprocess.run([str(REPO / "install.sh"), "cachyos"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertTrue((data_dir / "config.sha256").exists(), "Legacy migration failed to write config.sha256")
            self.assertEqual(ff_cfg.read_bytes(), (REPO / "config/cachyos.jsonc").read_bytes())

            # Legacy install with local user tweak must still be preserved without --force
            (data_dir / "config.sha256").unlink()
            ff_cfg.write_text(ff_cfg.read_text() + "\n// custom legacy tweak\n")
            r2 = subprocess.run([str(REPO / "install.sh"), "arch"], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertIn("// custom legacy tweak", ff_cfg.read_text())

    def test_update_check_non_interactive_guard_and_yes(self):
        """Audit F-05 & F-03: update.sh previews with --check, refuses blind non-interactive pull without --yes, rolls back on install failure, and succeeds with --yes."""
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            home = root / "home"
            home.mkdir()
            upstream = root / "upstream.git"
            clone = root / "clone"

            # Build a self-contained non-shallow upstream repo so tests work on shallow CI clones & tarballs
            subprocess.run(["git", "init", "--bare", "-b", "main", str(upstream)], check=True, capture_output=True)
            seed = root / "seed"
            seed.mkdir()
            for fname in ("install.sh", "uninstall.sh", "update.sh", "README.md"):
                shutil.copy2(REPO / fname, seed / fname)
            for dname in ("bin", "assets", "config", "shell"):
                shutil.copytree(REPO / dname, seed / dname)
            subprocess.run(["git", "-C", str(seed), "init", "-b", "main"], check=True, capture_output=True)
            subprocess.run(["git", "-C", str(seed), "config", "user.email", "t@example.com"], check=True)
            subprocess.run(["git", "-C", str(seed), "config", "user.name", "Test"], check=True)
            subprocess.run(["git", "-C", str(seed), "add", "."], check=True, capture_output=True)
            subprocess.run(["git", "-C", str(seed), "commit", "-m", "initial"], check=True, capture_output=True)
            subprocess.run(["git", "-C", str(seed), "remote", "add", "origin", str(upstream)], check=True)
            subprocess.run(["git", "-C", str(seed), "push", "-u", "origin", "main"], check=True, capture_output=True)

            subprocess.run(["git", "clone", str(upstream), str(clone)], check=True, capture_output=True)
            env = self._env_with_home(home)

            # Push one new commit to upstream via a separate worktree
            work = root / "work"
            subprocess.run(["git", "clone", str(upstream), str(work)], check=True, capture_output=True)
            (work / "README.md").write_text((work / "README.md").read_text() + "\n<!-- test -->\n")
            subprocess.run(["git", "-C", str(work), "config", "user.email", "t@example.com"], check=True)
            subprocess.run(["git", "-C", str(work), "config", "user.name", "Test"], check=True)
            subprocess.run(["git", "-C", str(work), "commit", "-am", "upstream test commit"], check=True, capture_output=True)
            subprocess.run(["git", "-C", str(work), "push", "origin", "HEAD"], check=True, capture_output=True)

            # --check previews without merging
            orig_head = subprocess.check_output(["git", "-C", str(clone), "rev-parse", "HEAD"], text=True).strip()
            r_chk = subprocess.run([str(clone / "update.sh"), "--check"], env=env, capture_output=True, text=True)
            self.assertEqual(r_chk.returncode, 0, r_chk.stderr)
            self.assertIn("upstream test commit", r_chk.stdout)
            self.assertEqual(subprocess.check_output(["git", "-C", str(clone), "rev-parse", "HEAD"], text=True).strip(), orig_head)

            # Non-interactive without --yes must refuse
            r_refuse = subprocess.run([str(clone / "update.sh"), "arch"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertNotEqual(r_refuse.returncode, 0)
            self.assertEqual(subprocess.check_output(["git", "-C", str(clone), "rev-parse", "HEAD"], text=True).strip(), orig_head)

            # Failed install.sh after merge must roll back git HEAD to orig_head
            (home / ".config/fastfetch/config.jsonc").mkdir(parents=True)
            r_fail = subprocess.run([str(clone / "update.sh"), "--yes", "arch"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertNotEqual(r_fail.returncode, 0)
            self.assertEqual(subprocess.check_output(["git", "-C", str(clone), "rev-parse", "HEAD"], text=True).strip(), orig_head)
            (home / ".config/fastfetch/config.jsonc").rmdir()

            # With --yes succeeds cleanly
            r_yes = subprocess.run([str(clone / "update.sh"), "--yes", "arch"], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertEqual(r_yes.returncode, 0, r_yes.stderr)
            self.assertNotEqual(subprocess.check_output(["git", "-C", str(clone), "rev-parse", "HEAD"], text=True).strip(), orig_head)

    def test_install_and_uninstall_work_without_awk(self):
        """Audit F-06: install.sh and uninstall.sh must not require awk in minimal environments."""
        import shutil
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            home = root / "home"
            home.mkdir()
            (home / ".bashrc").write_text("# user bashrc\n")
            min_bin = root / "minbin"
            min_bin.mkdir()
            needed = [
                "bash", "sh", "python3", "fastfetch", "tr", "grep", "cp", "mv", "rm",
                "mkdir", "rmdir", "mktemp", "date", "chmod", "cat", "dirname", "sha256sum",
            ]
            for tool in needed:
                found = shutil.which(tool)
                if found:
                    (min_bin / tool).symlink_to(found)
            self.assertFalse((min_bin / "awk").exists())
            env = dict(os.environ, HOME=str(home), PATH=str(min_bin))

            r1 = subprocess.run([str(min_bin / "bash"), str(REPO / "install.sh"), "nixos"], env=env, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertIn("# >>> fetch-logos >>>", (home / ".bashrc").read_text())

            r2 = subprocess.run([str(min_bin / "bash"), str(REPO / "uninstall.sh")], env=env, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertNotIn("# >>> fetch-logos >>>", (home / ".bashrc").read_text())
            self.assertIn("# user bashrc", (home / ".bashrc").read_text())


if __name__ == "__main__":
    unittest.main(verbosity=2)
