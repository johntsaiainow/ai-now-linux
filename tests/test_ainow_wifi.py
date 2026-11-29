import contextlib
import io
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, patch


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import ainow_wifi


class WifiTests(unittest.TestCase):
    def test_scan_lists_supported_unique_networks_by_signal(self):
        results = (
            b"bssid / frequency / signal level / flags / ssid\n"
            b"a\t2412\t-80\t[WPA2-PSK-CCMP][ESS]\tTravel\n"
            b"b\t2412\t-35\t[WPA2-PSK+SAE-CCMP][ESS]\tHome\\x20Network\n"
            b"c\t2412\t-22\t[WPA2-PSK-CCMP][ESS]\tTravel\n"
            b"d\t2412\t-11\t[WPA2-EAP-CCMP][ESS]\tEnterprise\n"
            b"e\t2412\t-12\t[ESS]\tOpen\n"
            b"f\t2412\t-30\t[WPA2-PSK-CCMP][ESS]\t\n"
        )
        self.assertEqual(ainow_wifi.scan_networks(results), [b"Travel", b"Home Network"])

    def test_selected_network_generates_psk_without_plaintext_password(self):
        wpa = Mock(side_effect=[b"OK", b"ap\t2412\t-30\t[WPA2-PSK-CCMP][ESS]\tIEEE\n"])
        output = io.StringIO()
        with (contextlib.redirect_stdout(output), patch("ainow_wifi.time.sleep"),
              patch("builtins.input", side_effect=["99", "3"]),
              patch("ainow_wifi.getpass", return_value="password")):
            config = ainow_wifi.choose_network(wpa)
        self.assertIn("3. IEEE", output.getvalue())
        self.assertIn("Choose a number", output.getvalue())
        self.assertIn("ssid=49454545", config)
        self.assertIn("f42c6fc52df0ebef9ebb4b90b38a5f902e83fe1b135a70e23aed762e9710a12e", config)
        self.assertNotIn("password", config)

    def test_hidden_network_and_invalid_passphrase(self):
        self.assertIn("scan_ssid=1", ainow_wifi.wpa_config(b"Hidden", "abcdefgh", hidden=True))
        with self.assertRaisesRegex(ValueError, "passphrase"):
            ainow_wifi.wpa_config(b"Hidden", "short")


if __name__ == "__main__":
    unittest.main()
