import re
import sys
import unittest
from pathlib import Path

SHELL = Path(__file__).resolve().parents[1] / "shell"
sys.path.insert(0, str(SHELL / "libexec"))
import shortcuts
import web_search


class Shell(unittest.TestCase):
    def test_open_only_web_addresses(self):
        url = "https://example.org/studio?a=1&b=2"
        self.assertEqual(web_search.destination("Open", url), url)
        for unsafe in (
            "file:///tmp/test",
            "http://name@example.org",
            "http://host:0",
            "https://bad path",
        ):
            with self.assertRaises(ValueError):
                web_search.destination("Open", unsafe)

    def test_shortcuts_hide_arguments(self):
        binding = {
            "description": "",
            "dispatcher": "HL.Dispatcher(exec_cmd)",
            "modmask": 8,
            "key": "Space",
            "arg": "not for display",
        }
        rows = list(shortcuts.rows([binding, binding]))
        self.assertEqual(len(rows), 1)
        self.assertNotIn(binding["arg"], str(rows))
        self.assertEqual(rows[0]["keys"], "Alt Space")

    def test_shell_assets(self):
        for source in SHELL.glob("*.qml"):
            for name in re.findall(r'"((?:libexec|assets)/[^"]+)"', source.read_text()):
                self.assertTrue((SHELL / name).is_file(), name)
        for name in ["osd", "power-action", "calendar-python"]:
            self.assertTrue((SHELL / "libexec" / name).stat().st_mode & 0o111)

    def test_python_syntax(self):
        for path in (SHELL / "libexec").glob("*.py"):
            compile(path.read_text(), str(path), "exec")
