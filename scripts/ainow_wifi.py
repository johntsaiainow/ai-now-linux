"""Connect the installer to WPA2-Personal and retain its configuration."""

from contextlib import contextmanager
from getpass import getpass
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import time


def scan_networks(results):
    escapes = {b"e": b"\x1b", b"n": b"\n", b"r": b"\r", b"t": b"\t"}
    networks = {}
    for line in results.splitlines():
        fields = line.split(b"\t", 4)
        if len(fields) != 5 or not re.search(rb"\[WPA2-(?:FT/)?PSK(?:[-+]|\])", fields[3]):
            continue
        ssid = re.sub(rb'\\(?:x([a-fA-F0-9]{2})|([\\\"enrt]))',
                      lambda match: bytes.fromhex(match[1].decode()) if match[1]
                      else escapes.get(match[2], match[2]),
                      fields[4])
        if not 1 <= len(ssid) <= 32:
            continue
        try:
            signal = int(fields[2])
        except ValueError:
            continue
        networks[ssid] = max(signal, networks.get(ssid, signal))
    return sorted(networks, key=lambda name: (-networks[name], name))


def describe(ssid):
    return "".join(char if char.isprintable() else "?" for char in ssid.decode("utf-8", "replace"))


def wpa_config(ssid, password, hidden=False):
    if not 1 <= len(ssid) <= 32:
        raise ValueError("SSID must be 1 to 32 bytes")
    if not 8 <= len(password) <= 63 or not all(32 <= ord(char) < 127 for char in password):
        raise ValueError("WPA2 passphrase must be 8 to 63 printable ASCII characters")
    key = hashlib.pbkdf2_hmac("sha1", password.encode("ascii"), ssid, 4096, 32).hex()
    scan = "    scan_ssid=1\n" if hidden else ""
    return f"network={{\n    ssid={ssid.hex()}\n    psk={key}\n    key_mgmt=WPA-PSK\n{scan}}}\n"


def network_config(interface):
    return f"[Match]\nName={interface}\n\n[Network]\nDHCP=yes\n"


def command(*args):
    return subprocess.check_output(args, timeout=10, stderr=subprocess.STDOUT)


def wait_until(ready, timeout):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if ready():
            return True
        time.sleep(1)
    return False


def selection(prompt, count):
    while True:
        reply = input(prompt).strip() or "0"
        if re.fullmatch(r"[0-9]{1,4}", reply) and int(reply) < count:
            return int(reply)
        print("Choose a number from the list.")


def choose_network(wpa):
    while True:
        status = wpa("scan").strip()
        if status not in {b"OK", b"FAIL-BUSY"}:
            raise ValueError("The wireless adapter could not start a scan")
        time.sleep(4)
        networks = scan_networks(wpa("scan_results"))
        print("0. Use the current connection or skip Wi-Fi")
        print("1. Scan again")
        print("2. Connect to a hidden WPA2 network")
        for index, ssid in enumerate(networks, 3):
            print(f"{index}. {describe(ssid)}")
        choice = selection("Wi-Fi [0]: ", len(networks) + 3)
        if choice == 0:
            return None
        if choice == 1:
            continue
        ssid = input("Hidden network name: ").encode() if choice == 2 else networks[choice - 3]
        password = getpass("Wi-Fi passphrase: ")
        try:
            return wpa_config(ssid, password, hidden=choice == 2)
        except ValueError as error:
            print(error)


@contextmanager
def installer_wifi(workspace, automatic=False):
    interfaces = [item.name for item in sorted(Path("/sys/class/net").iterdir())
                  if (item / "wireless").is_dir() or (item / "phy80211").exists()]
    if not interfaces:
        yield None
        return
    tools = ("wpa_supplicant", "wpa_cli", "ip", "systemctl", "networkctl")
    if any(shutil.which(tool) is None for tool in tools):
        print("Wi-Fi tools are missing from this media. Use Ethernet or skip Wi-Fi.")
        yield None
        return
    if automatic and len(interfaces) == 1:
        interface = interfaces[0]
    else:
        print("0. Use the current connection or skip Wi-Fi")
        for index, interface in enumerate(interfaces, 1):
            print(f"{index}. Set up Wi-Fi on {interface}")
        choice = selection("Network [0]: ", len(interfaces) + 1)
        if not choice:
            yield None
            return
        interface = interfaces[choice - 1]
    if not re.fullmatch(r"[a-zA-Z0-9_.-]{1,15}", interface):
        raise ValueError("Unsupported Wi-Fi interface name")
    if Path("/run/wpa_supplicant", interface).exists():
        print("This adapter is already managed. Use its current network connection.")
        yield None
        return

    control = workspace / "ctrl"
    live_conf = workspace / "live-wpa.conf"
    target_conf = workspace / "target-wpa.conf"
    network = Path("/run/systemd/network/00-ainow-installer-wifi.network")

    def wpa(*args):
        return command("wpa_cli", "-p", str(control), "-i", interface, *args)

    command("ip", "link", "set", interface, "up")
    header = f"ctrl_interface={control}\n"
    with os.fdopen(os.open(live_conf, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as stream:
        stream.write(header)
    process = subprocess.Popen(
        ["wpa_supplicant", "-i", interface, "-c", str(live_conf)],
        stdout=subprocess.DEVNULL,
    )
    configured = False
    try:
        if not wait_until(lambda: (control / interface).exists() or process.poll() is not None, 10):
            raise ValueError("Wi-Fi control socket did not appear")
        if process.poll() is not None:
            raise ValueError("Could not start Wi-Fi on the selected adapter")
        while True:
            config = choose_network(wpa)
            if config is None:
                yield None
                return
            live_conf.write_text(header + config, encoding="ascii")
            if wpa("reconfigure").strip() != b"OK":
                raise ValueError("The Wi-Fi adapter rejected its configuration")
            if wait_until(lambda: b"wpa_state=COMPLETED" in wpa("status").splitlines(), 20):
                break
            print("Could not connect. Choose a network again or skip Wi-Fi.")

        network.parent.mkdir(parents=True, exist_ok=True)
        with network.open("x", encoding="ascii") as stream:
            configured = True
            stream.write(network_config(interface))
        command("systemctl", "start", "systemd-networkd.service", "systemd-resolved.service")
        command("networkctl", "reload")
        command("networkctl", "reconfigure", interface)
        if not wait_until(lambda: bool(command("ip", "-4", "-o", "addr", "show",
                                               "dev", interface, "scope", "global").strip()), 35):
            raise ValueError("Wi-Fi connected, but DHCP did not provide an IPv4 address")
        with os.fdopen(os.open(target_conf, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as stream:
            stream.write(config)
        print("Wi-Fi connected and received an IPv4 address.")
        yield interface, target_conf
    finally:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        if configured:
            network.unlink(missing_ok=True)
            subprocess.run(["networkctl", "reload"], check=False)
