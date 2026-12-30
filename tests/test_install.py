"""The real file operations run in separate XDG roots, with no live desktop."""

import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "installer"))
import deps
import hypr
import manage
from plan import Options, Paths, Plan, inventory


class Lifecycle(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="desk test '")
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        self.paths = Paths(home / "config", home / "state", home / "data")
        self.paths.lua.parent.mkdir(parents=True)
        self.original = b"-- local settings without a final newline"
        self.paths.lua.write_bytes(self.original)
        self.addCleanup(os.umask, os.umask(0o077))
        self.start_mock = self.stub("manage.Shell.start")
        self.stub("manage.Shell.running", False)
        self.stub("plan.toolset", {})
        self.stub("plan.qs_binary", "qs")
        self.stub("plan.modules", True)
        self.stub("plan.os.geteuid", 1000)
        self.stub("hypr.query", [])
        self.stub("hypr.validate")
        self.reload = self.stub("hypr.reload_config")
        self.stub("hypr.check_session", "0.57.2")
        env = patch.dict(os.environ, WAYLAND_DISPLAY="test")
        env.start()
        self.addCleanup(env.stop)

    def stub(self, name, return_value=None):
        mock = patch(name, return_value=return_value)
        self.addCleanup(mock.stop)
        return mock.start()

    def plan(self, **params):
        return Plan(Options(**params), self.paths).inspect()

    def apply(self, **params):
        plan = self.plan(**params)
        self.assertEqual(plan.errors, [])
        manage.apply(plan)

    def test_preview_never_installs(self):
        plan = self.plan()
        self.assertIn("desk:launcher", plan.block)
        self.assertIn("quickshell-desk", plan.block)
        self.assertFalse(self.paths.target.exists())
        self.assertFalse(self.paths.state.exists())
        self.assertEqual(self.paths.lua.read_bytes(), self.original)

    def test_upgrade_and_remove_keep_other_edits(self):
        self.apply()
        self.apply()
        self.assertEqual(self.paths.lua.read_text().count(hypr.BEGIN), 1)
        with self.paths.lua.open("ab") as out:
            out.write(b"\n-- local edit\n")
        self.apply(uninstall=True)
        self.assertEqual(self.paths.lua.read_bytes(), self.original + b"\n-- local edit\n")
        self.assertFalse(self.paths.target.exists())
        self.assertFalse(self.paths.manifest.exists())
        backups = list((self.paths.state / "backups").iterdir())
        self.assertTrue(any(f.read_bytes() == self.original for f in backups))
        self.assertTrue(all(f.stat().st_mode & 0o077 == 0 for f in backups))

    def test_no_keys_or_start(self):
        plan = self.plan(keys=False, autostart=False, start=False)
        self.assertNotIn("hl.bind(", plan.block)
        self.assertNotIn("hyprland.start", plan.block)
        manage.apply(plan)
        self.start_mock.assert_not_called()

    def test_files_only_never_touches_hyprland(self):
        self.apply(files_only=True)
        self.apply(files_only=True)
        self.apply(uninstall=True)
        self.reload.assert_not_called()
        self.start_mock.assert_not_called()
        self.assertEqual(self.paths.lua.read_bytes(), self.original)

    def test_reject_unmanaged_target(self):
        self.paths.target.mkdir(parents=True)
        local = self.paths.target / "shell.qml"
        local.write_text("custom")
        with self.assertRaisesRegex(RuntimeError, "Unmanaged"):
            manage.apply(self.plan())
        self.assertEqual(local.read_text(), "custom")

    def test_reject_extra_files_and_symlinks(self):
        self.apply()
        extra = self.paths.target / "mine"
        extra.write_text("custom")
        with self.assertRaisesRegex(RuntimeError, "changed"):
            manage.apply(self.plan(uninstall=True))
        extra.unlink()
        extra.symlink_to(self.paths.lua)
        self.assertTrue(self.plan().errors)
        self.assertTrue(extra.is_symlink())

    def test_reject_edit_to_block(self):
        self.apply()
        lua = self.paths.lua
        lua.write_text(lua.read_text().replace("desk:launcher", "custom"))
        self.assertTrue(self.plan(uninstall=True).errors)
        self.assertIn("custom", lua.read_text())

    def test_changed_during_review(self):
        plan = self.plan()
        self.paths.lua.write_bytes(b"-- new")
        with self.assertRaisesRegex(RuntimeError, "changed"):
            manage.apply(plan)
        self.assertFalse(self.paths.target.exists())
        self.assertEqual(self.paths.lua.read_bytes(), b"-- new")

    def test_reload_failure_rolls_back(self):
        self.reload.side_effect = [RuntimeError("reload"), None]
        with self.assertRaisesRegex(RuntimeError, "reload"):
            self.apply()
        self.assertEqual(self.paths.lua.read_bytes(), self.original)
        self.assertFalse(self.paths.target.exists())
        self.assertFalse(self.paths.manifest.exists())

    def test_failed_upgrade_restores_previous_tree(self):
        self.apply()
        before = inventory(self.paths.target)
        lua = self.paths.lua.read_bytes()
        manifest = self.paths.manifest.read_bytes()
        self.start_mock.side_effect = RuntimeError("IPC")
        with self.assertRaisesRegex(RuntimeError, "IPC"):
            self.apply(keys=False)
        self.assertEqual(self.paths.lua.read_bytes(), lua)
        self.assertEqual(inventory(self.paths.target), before)
        self.assertEqual(self.paths.manifest.read_bytes(), manifest)

    def test_refuse_changed_paths(self):
        self.apply()
        self.paths.config = self.paths.config.parent / "another"
        self.assertTrue(self.plan(uninstall=True).errors)

    def test_corrupt_manifest(self):
        self.apply()
        self.paths.manifest.write_bytes(b"{")
        self.assertTrue(self.plan().errors)


class Detection(unittest.TestCase):
    def test_busy_by_name_or_code(self):
        for binding in ({"modmask": 8, "key": "space"}, {"modmask": 8, "keycode": 65}):
            self.assertTrue(hypr.busy("ALT + Space", [binding]))
        self.assertFalse(hypr.busy("ALT + Space", [{"modmask": 64, "key": "space"}]))

    def test_debian_candidates(self):
        data = "pkg-a:\n  Candidate: (none)\npkg-b:amd64:\n  Candidate: 2.0\n"
        self.assertEqual(deps.candidates(data, ["pkg-a", "pkg-b"]), ["pkg-b"])

    def test_arch_catalog(self):
        with patch("deps.read", return_value="python-gobject\nqrencode\n"):
            packages = deps.package_names("arch", ["gi", "gi.cairo", "qrencode", "iw"])
            self.assertEqual(deps.available("arch", packages), ["python-gobject", "qrencode"])

    def test_unknown_distribution(self):
        self.assertEqual(deps.package_names("", ["QuickShell"]), [])
