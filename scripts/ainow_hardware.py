"""Identify systems that can safely use installer defaults."""

from pathlib import Path


def use_eeepc_defaults(profile, dmi=Path("/sys/class/dmi/id")):
    if profile != "eeepc1005p":
        return False
    try:
        vendor = (dmi / "sys_vendor").read_text().strip().casefold()
        product = (dmi / "product_name").read_text().strip().casefold()
    except OSError:
        return False
    return "asus" in vendor and product.removeprefix("eee pc ") in {"1005p", "1005pe"}
