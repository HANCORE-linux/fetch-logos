#!/usr/bin/env python3
"""Automated regression tests for fetch-logos (F-01 through F-10)."""

import importlib.machinery
import importlib.util
import json
import os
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
        if subprocess.run(["which", "fish"], capture_output=True).returncode == 0:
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

    def test_cache_pruning_limits_entries(self):
        """F-06: _prune_cache must cap cache subdirectories to keep."""
        with tempfile.TemporaryDirectory() as td:
            mode_dir = Path(td)
            for i in range(10):
                d = mode_dir / f"entry_{i:02d}"
                d.mkdir()
                (d / ".complete").write_text("ok\n")
                os.utime(d, (1000 + i, 1000 + i))
            self.pm._prune_cache(mode_dir, keep=4)
            remaining = sorted(p.name for p in mode_dir.iterdir() if p.is_dir())
            self.assertEqual(remaining, ["entry_06", "entry_07", "entry_08", "entry_09"])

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

    def test_all_five_distro_logos_output_15_lines(self):
        for d in ("omarchy", "arch", "cachyos", "nixos", "ubuntu"):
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
            for name in ("hand", "reaper", "samurai", "wolf", "dragon", "crt", "omarchy", "default"):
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

            r1 = subprocess.run([str(REPO / "install.sh"), "ubuntu"], env=env, capture_output=True, text=True)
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


if __name__ == "__main__":
    unittest.main(verbosity=2)
