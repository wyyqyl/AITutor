"""Export AI Tutor client settings with the Firebase CLI."""

import argparse
import json
import plistlib
import re
import shutil
import subprocess
import tempfile
from ipaddress import AddressValueError, IPv4Address, IPv4Network
from pathlib import Path
from urllib.parse import urlsplit

APP_ID = "bid.stephen.aitutor"
OUTPUT = Path(__file__).resolve().parents[1] / "app/assets/firebase.json"
PRIVATE_IPV4 = tuple(
    IPv4Network(cidr) for cidr in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
)


def local_http_host(host: str) -> bool:
    if host in ("localhost", "127.0.0.1", "::1"):
        return True
    try:
        address = IPv4Address(host)
    except AddressValueError:
        return False
    return any(address in network for network in PRIVATE_IPV4)


def client_options(firebase: str, project: str, api_origin: str | None) -> dict[str, object]:
    def command(*args: str) -> list[str]:
        return [firebase, *args, "--project", project, "--non-interactive"]

    listing = subprocess.run(
        command("apps:list", "--json"), check=True, stdout=subprocess.PIPE, encoding="utf-8"
    )
    apps = json.loads(listing.stdout)["result"]
    selected = {}
    for platform in ("WEB", "ANDROID", "IOS"):
        matching = [
            app["appId"]
            for app in apps
            if app["platform"] == platform and (platform == "WEB" or app["namespace"] == APP_ID)
        ]
        if len(matching) != 1 or not re.fullmatch(
            rf"1:[0-9]+:{platform.lower()}:[a-f0-9]+", matching[0]
        ):
            raise ValueError(f"Register one {platform} Firebase app for AI Tutor.")
        selected[platform] = matching[0]

    with tempfile.TemporaryDirectory() as directory:

        def fetch(platform: str) -> bytes:
            out = Path(directory) / f"{platform}.config"
            subprocess.run(
                command("apps:sdkconfig", platform, selected[platform], "--out", str(out)),
                check=True,
                stdout=subprocess.DEVNULL,
            )
            return out.read_bytes()

        web = json.loads(fetch("WEB"))
        android = json.loads(fetch("ANDROID"))
        ios = plistlib.loads(fetch("IOS"))

    if (web["projectId"], android["project_info"]["project_id"], ios["PROJECT_ID"]) != (
        project,
    ) * 3:
        raise ValueError("The Firebase SDK configurations use different projects.")
    android_app = next(
        client
        for client in android["client"]
        if client["client_info"]["mobilesdk_app_id"] == selected["ANDROID"]
        and client["client_info"]["android_client_info"]["package_name"] == APP_ID
    )
    if (
        web["appId"] != selected["WEB"]
        or ios["GOOGLE_APP_ID"] != selected["IOS"]
        or ios["BUNDLE_ID"] != APP_ID
    ):
        raise ValueError("The Firebase SDK configuration does not match the selected app.")

    return {
        "projectId": project,
        "messagingSenderId": web["messagingSenderId"],
        "authDomain": web["authDomain"],
        "web": {"appId": web["appId"], "apiKey": web["apiKey"]},
        "android": {
            "appId": selected["ANDROID"],
            "apiKey": android_app["api_key"][0]["current_key"],
        },
        "ios": {
            "appId": ios["GOOGLE_APP_ID"],
            "apiKey": ios["API_KEY"],
            "clientId": ios.get("CLIENT_ID"),
            "reversedClientId": ios.get("REVERSED_CLIENT_ID"),
        },
        "googleWebClientId": next(
            (
                client["client_id"]
                for client in android_app.get("oauth_client", ())
                if client["client_type"] == 3
            ),
            None,
        ),
        "apiOrigin": api_origin,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, help="Firebase project ID")
    parser.add_argument("--api-origin", help="Native app server origin. Defaults to localhost.")
    parser.add_argument("--web-push-key", help="Public Firebase Web Push VAPID key, if enabled.")
    args = parser.parse_args()
    firebase = shutil.which("firebase")
    if firebase is None:
        parser.error("Install the Firebase CLI and run firebase login.")
    if not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", args.project):
        parser.error("Enter a Firebase project ID.")
    try:
        origin = args.api_origin
        push_key = args.web_push_key
        if OUTPUT.is_file():
            existing = json.loads(OUTPUT.read_text(encoding="utf-8"))
            if isinstance(existing, dict) and existing.get("projectId") == args.project:
                if origin is None:
                    origin = existing.get("apiOrigin")
                if push_key is None:
                    push_key = existing.get("webPushKey")
        if origin is not None:
            url = urlsplit(origin)
            host = url.hostname
            if (
                not host
                or url.username is not None
                or url.query
                or url.fragment
                or url.path not in ("", "/")
                or (url.scheme != "https" and not (url.scheme == "http" and local_http_host(host)))
            ):
                raise ValueError("Use an HTTPS origin, localhost, or a private IPv4 address.")
        config = client_options(firebase, args.project, origin)
        if push_key:
            if not re.fullmatch(r"[A-Za-z0-9_-]{80,100}=?", push_key):
                raise ValueError("Use the public Web Push key from Firebase Cloud Messaging.")
            config["webPushKey"] = push_key
    except subprocess.CalledProcessError:
        parser.error("Firebase CLI could not export the app configuration.")
    except (KeyError, IndexError, StopIteration, TypeError, plistlib.InvalidFileException):
        parser.error("The Firebase CLI returned incomplete app configuration.")
    except ValueError as error:
        parser.error(str(error))
    with tempfile.TemporaryDirectory(dir=OUTPUT.parent) as directory:
        staged = Path(directory) / OUTPUT.name
        staged.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
        staged.replace(OUTPUT)
    print("Firebase client settings written to app/assets/firebase.json.")


if __name__ == "__main__":
    main()
