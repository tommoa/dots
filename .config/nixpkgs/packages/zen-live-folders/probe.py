"""Check the native Zen provider twice with the same temporary profile."""

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path


def launch(app, resources, profile, live, folder=""):
    env = dict(
        os.environ,
        HOME=str(profile.parent),
        MOZ_NO_REMOTE="1",
        MOZ_HEADLESS="1",
        MOZ_CRASHREPORTER_DISABLE="1",
        ZEN_PROBE_LIVE="1" if live else "0",
        ZEN_PROBE_FOLDER=folder,
        ZEN_PROBE_PROFILE=str(profile),
    )
    # XUL_APP_FILE would take precedence over -app, which must be first.
    env.pop("XUL_APP_FILE", None)
    result = subprocess.run(
        [
            app / "Contents/MacOS/zen", "-app", resources / "application.ini",
            "-headless", "-no-remote", "-profile", profile, "about:blank",
        ],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        timeout=120,
        text=True,
        errors="replace",
    )
    # The native panel can work even when sandboxed children fail to load.
    output = result.stdout.splitlines()
    markers = ("exited on signal", "Missing chrome or resource URL", "Failed to load resource://")
    failures = [line for line in output if any(marker in line for marker in markers)]
    if failures:
        raise RuntimeError("Zen child process or resource failure:\n" + "\n".join(failures[:5]))
    lines = [line for line in output if line.startswith("PROBE: ")]
    print(*lines, sep="\n", flush=True)
    if result.returncode or "PROBE: PASS" not in lines:
        if not live:
            print(result.stdout[-2000:], file=sys.stderr)
        raise RuntimeError(f"Zen probe failed (exit {result.returncode})")
    if folder:
        if f"PROBE: restored {folder}" not in lines:
            raise RuntimeError("Zen did not restore the original folder")
    else:
        [created] = [line for line in lines if line.startswith("PROBE: created ")]
        return created.removeprefix("PROBE: created ")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=Path)
    parser.add_argument("resources", type=Path)
    parser.add_argument("prefs", type=Path)
    parser.add_argument("--live", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="zen-provider-") as temp:
        profile = Path(temp).resolve() / "profile"
        profile.mkdir()
        prefs = args.prefs.read_text()
        if args.live:
            prefs += (
                '\nuser_pref("network.proxy.no_proxies_on", '
                '"reviewboard.infra.corp.arista.io, bitbucket.metamako.com");\n'
            )
        (profile / "user.js").write_text(prefs)
        folder = launch(args.app, args.resources, profile, args.live)
        launch(args.app, args.resources, profile, args.live, folder)


if __name__ == "__main__":
    main()
