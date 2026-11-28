import contextlib
import io
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "scripts/ainow-setup"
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


if __name__ == "__main__":
    unittest.main()
