"""Run python3 tool/configure_google_ios.py <iOS-client-id-or-plist> before an iOS release."""
import argparse
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[1]
INFO = ROOT / "ios/Runner/Info.plist"
BUNDLE = "com.message.pro.com"
SERVER = "547711081497-r275qot546as6q3b86km8p594mfejhmg.apps.googleusercontent.com"


def configure(info, client):
    identifier = client.get("CLIENT_ID", "").strip()
    if client.get("BUNDLE_ID", BUNDLE) != BUNDLE:
        raise ValueError(f"Expected an iOS OAuth client for {BUNDLE}")
    project = SERVER.split("-")[0]
    if identifier == SERVER or not re.fullmatch(
        rf"{project}-[a-z0-9]+\.apps\.googleusercontent\.com", identifier
    ):
        raise ValueError(f"Expected a native iOS client ID from project {project}")
    scheme = ".".join(reversed(identifier.split(".")))
    if client.get("REVERSED_CLIENT_ID", scheme) != scheme:
        raise ValueError("OAuth callback scheme does not match CLIENT_ID")
    types = info.setdefault("CFBundleURLTypes", [])
    name = BUNDLE + ".google"
    types[:] = [item for item in types if item.get("CFBundleURLName") != name]
    if not any(scheme in item.get("CFBundleURLSchemes", []) for item in types):
        types.append({"CFBundleURLName": name, "CFBundleTypeRole": "Editor",
                      "CFBundleURLSchemes": [scheme]})
    info.update(GIDClientID=identifier, GIDServerClientID=SERVER)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("client")
    arg = parser.parse_args().client
    try:
        source = (plistlib.loads(Path(arg).read_bytes()) if arg.endswith(".plist")
                  else {"CLIENT_ID": arg})
        data = plistlib.loads(INFO.read_bytes())
        configure(data, source)
        INFO.write_bytes(plistlib.dumps(data, sort_keys=False))
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        parser.error(str(error))
