import contextlib
import hashlib
import io
from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch


SCRIPT = Path(__file__).resolve().parents[1] / "scripts/ainow-setup"
sys.path.insert(0, str(SCRIPT.parent))
SETUP = runpy.run_path(str(SCRIPT))


class TimezoneMenuTests(unittest.TestCase):
    def test_time_zone_selection_retries_and_can_browse(self):
        with TemporaryDirectory() as workspace:
            root = Path(workspace)
            zoneinfo = root / "usr/share/zoneinfo"
            for name in ("UTC", "America/Los_Angeles", "Asia/Taipei"):
                zone = zoneinfo / name
                zone.parent.mkdir(parents=True, exist_ok=True)
                zone.touch()
            (zoneinfo / "zone.tab").write_text(
                "US\t+340308-1181434\tAmerica/Los_Angeles\n"
                "TW\t+2503+12130\tAsia/Taipei\n"
                "JP\t+353916+1394441\tAsia/Tokyo\n", encoding="utf-8",
            )
            with contextlib.redirect_stdout(io.StringIO()) as output:
                with patch("builtins.input", side_effect=["PST", "2"]):
                    self.assertEqual(SETUP["choose_timezone"](root)[0], "America/Los_Angeles")
                with patch("builtins.input", side_effect=["3", "3", "2"]):
                    self.assertEqual(SETUP["choose_timezone"](root)[0], "Asia/Taipei")
                with patch("builtins.input", return_value=""):
                    self.assertEqual(SETUP["choose_timezone"](root)[0], "UTC")
            self.assertIn("Choose a number shown on this page.", output.getvalue())
            self.assertNotIn("Tokyo", output.getvalue())

    def test_numbered_menu_can_select_from_later_page(self):
        choices = [f"Choice {index}" for index in range(1, 17)]
        with contextlib.redirect_stdout(io.StringIO()):
            with patch("builtins.input", side_effect=["n", "16"]):
                self.assertEqual(SETUP["choose_number"]("Cities", choices), 15)


class HardwareDefaultsTests(unittest.TestCase):
    def test_defaults_require_matching_media_and_model(self):
        with TemporaryDirectory() as workspace:
            dmi = Path(workspace)
            self.assertFalse(SETUP["use_eeepc_defaults"]("eeepc1005p", dmi))
            (dmi / "sys_vendor").write_text("ASUSTeK Computer INC.\n")
            for model in ("1005P", "Eee PC 1005PE"):
                (dmi / "product_name").write_text(model + "\n")
                self.assertTrue(SETUP["use_eeepc_defaults"]("eeepc1005p", dmi))
                self.assertFalse(SETUP["use_eeepc_defaults"]("generic64", dmi))
            for model in ("Standard PC (i440FX)", "1005PX"):
                (dmi / "product_name").write_text(model + "\n")
                self.assertFalse(SETUP["use_eeepc_defaults"]("eeepc1005p", dmi))

    def test_eeepc_offers_two_modes_and_generic_keeps_all_three(self):
        with TemporaryDirectory() as workspace:
            catalog = Path(workspace)
            for group in ("x11", "fluxbox"):
                (catalog / group).mkdir()
                (catalog / group / "SHA256SUMS").touch()
            easy = io.StringIO()
            with contextlib.redirect_stdout(easy), patch("builtins.input", return_value="2"):
                self.assertEqual(SETUP["choose_session"](catalog, True), "fluxbox")
            self.assertIn("1. Console\n2. Desktop\n", easy.getvalue())
            self.assertNotIn("xterm", easy.getvalue())
            generic = io.StringIO()
            with contextlib.redirect_stdout(generic), patch("builtins.input", return_value="2"):
                self.assertEqual(SETUP["choose_session"](catalog, False), "x11")
            self.assertIn("3. X11 + Fluxbox", generic.getvalue())

    def test_known_eeepc_setup_only_prompts_for_mode_timezone_and_user(self):
        with TemporaryDirectory() as workspace:
            root = Path(workspace)
            (root / "etc").mkdir()
            (root / "etc/ainow-hardware-profile").write_text("eeepc1005p\n")
            (root / "etc/passwd").write_text("root:x:0:0:root:/root:/bin/bash\n")
            zone = root / "usr/share/zoneinfo/UTC"
            zone.parent.mkdir(parents=True)
            zone.touch()
            expected = []
            for group in ("x11", "fluxbox", "extras"):
                package = root / "opt/ainow-packages" / group / f"{group}.ainpkg"
                package.parent.mkdir(parents=True)
                package.write_bytes(b"package fixture")
                digest = hashlib.sha256(package.read_bytes()).hexdigest()
                package.with_name("SHA256SUMS").write_text(f"{digest}  {package.name}\n")
                if group != "extras":
                    expected.append(package)
            main = SETUP["main"]
            install = Mock()
            with (contextlib.redirect_stdout(io.StringIO()),
                  patch.object(sys, "argv", [str(SCRIPT), "--root", str(root)]),
                  patch("os.geteuid", return_value=0),
                  patch.object(sys.stdin, "isatty", return_value=True),
                  patch("builtins.input", side_effect=["2", "", ""]) as prompts,
                  patch.dict(main.__globals__, {"use_eeepc_defaults": lambda _: True,
                                                "run": Mock(), "install_packages": install})):
                main()
                install.assert_called_once_with(root, expected, "eeepc1005p")
                self.assertEqual(prompts.call_count, 3)
            self.assertEqual((root / "etc/locale.conf").read_text(), "LANG=C.UTF-8\n")
            self.assertEqual((root / "etc/ainow-session").read_text(), "fluxbox\n")


if __name__ == "__main__":
    unittest.main()
