"""Exercise update-nix under sh and Dash with isolated, non-activating commands.

Run with: python3 -m unittest discover -s tests -p 'test_update_nix.py'
Nix, host detection, and external services are mocked. Pin tests run the real
package updaters against a fake npm command.
"""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "update-nix"
CURSOR_PSEUDO = "cursor-opencode-provider"
CURSOR_VERSION = "0.10.0"
INPUTS = [
    "nixpkgs", "nixpkgs-darwin", "nix-darwin", "home-manager",
    "zen-browser", "llm-agents", "fresh-input",
]
PSEUDOS = {"arista-browser-extension", CURSOR_PSEUDO, "obsidian-headless"}

# The fake metadata deliberately uses a non-default root node and a fresh input
# absent from the on-disk lock. This catches accidental stale-lock discovery.
FAKE_COMMAND = r'''
import json
import os
from pathlib import Path
import signal
import sys

name = Path(sys.argv[0]).name
args = sys.argv[1:]
if name == "jq":
    if "--raw-input" in args:
        if os.environ["TEST_JQ_FAILURE"] == "interrupt":
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            os.kill(os.getpid(), signal.SIGINT)
        sys.exit(2)
    os.execv(os.environ["TEST_REAL_JQ"], [name, *args])
if name in ("uname", "whoami", "hostname"):
    values = {
        "uname": os.environ["TEST_SYSTEM"],
        "whoami": os.environ["TEST_USER"],
        "hostname": "arbitrary-host-492",
    }
    print(values[name])
    sys.exit(0)

if name == "nix":
    stage = args[1] if args[0] == "flake" else args[0]
elif name == "update.sh":
    stage = Path(sys.argv[0]).parent.name
elif name == "npm":
    if args[:2] == ["pkg", "set"]:
        package = Path(os.environ["HOME"]) / ".config/nixpkgs/packages/obsidian-headless"
        for filename in ("package.json", "package-lock.json", "default.nix"):
            (package / filename).write_text("partial write")
        print("simulated partial write", file=sys.stderr)
        sys.exit(75)
    stage = args[-2].split("@")[0]
    assert args == ["view", "--json", "--fetch-retries=0", "--fetch-timeout=10000",
                    "--", stage + "@latest", "version"], args
else:
    stage = "activate"
with open(os.environ["TEST_LOG"], "a") as log:
    log.write(json.dumps({
        "stage": stage,
        "command": name,
        "args": args,
    }) + "\n")
if stage == os.environ.get("TEST_FAIL"):
    if name == "npm":
        print(json.dumps({"error": {"code": os.environ.get("TEST_NPM_ERROR", "ENOTFOUND")}}))
    print("simulated " + stage + " failure", file=sys.stderr)
    sys.exit(42)

if stage == "metadata":
    inputs = json.loads(os.environ["TEST_INPUTS"])
    print(json.dumps({"locks": {"root": "flake-root", "nodes": {
        "flake-root": {"inputs": {key: key for key in inputs}},
    }}}))
elif stage == "eval":
    print(os.environ["TEST_CONFIGS"])
elif stage == "lock":
    lock = Path(os.environ["HOME"]) / ".config/nixpkgs/flake.lock"
    lock.write_text('{"updated_by_mock": true}\n')
elif name == "npm":
    print(os.environ["TEST_NPM_OUTPUT"])
'''


class UpdateNixScenarios:
    """Behavioral cases shared by the supported shell executables."""

    def setUp(self):
        jq = shutil.which("jq")
        if jq is None:
            self.skipTest("jq is required by update-nix")
        self.temp = tempfile.TemporaryDirectory(prefix="update-nix-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.home = self.root / "home with spaces"
        self.flake = self.home / ".config/nixpkgs"
        self.flake.mkdir(parents=True)
        (self.flake / "flake.nix").write_text("{}\n")
        self.lock = self.flake / "flake.lock"
        self.original_lock = '{"nodes":{"root":{"inputs":{"stale-input":"stale"}}}}\n'
        self.lock.write_text(self.original_lock)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.log = self.root / "commands.jsonl"
        self.env = os.environ.copy()
        self.env.pop("NIX_FLAGS", None)
        self.env.update({
            "HOME": str(self.home),
            "PATH": str(self.bin),
            "TEST_LOG": str(self.log),
            "TEST_SYSTEM": "Linux",
            "TEST_USER": "toma",
            "TEST_INPUTS": json.dumps(INPUTS),
            "TEST_CONFIGS": json.dumps([
                "arbitrary-host-492", "apollo", "toma@server",
                "custom@server", 'config with "quotes"',
            ]),
        })
        for name in ("nix", "uname", "whoami", "hostname", "sudo", "home-manager"):
            self.make_command(self.bin / name)
        (self.bin / "jq").symlink_to(jq)
        (self.bin / "cat").symlink_to(shutil.which("cat"))
        (self.bin / "tr").symlink_to(shutil.which("tr"))
        for package in PSEUDOS:
            self.make_command(self.flake / "packages" / package / "update.sh")

    def make_command(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!" + sys.executable + "\n" + FAKE_COMMAND)
        path.chmod(0o755)

    def use_npm_updater(self, package):
        for path in (
            Path("packages/npm-version.sh"),
            Path("packages") / package / "update.sh",
        ):
            shutil.copy2(SCRIPT.parent / path, self.flake / path)
        self.make_command(self.bin / "npm")
        for name in ("dirname", "mktemp", "cp", "mv", "rm"):
            (self.bin / name).symlink_to(shutil.which(name))
        return self.flake / "packages" / package

    def use_real_cursor_updater(self):
        metadata = self.use_npm_updater(CURSOR_PSEUDO) / "metadata.json"
        metadata.write_text(
            json.dumps({"name": CURSOR_PSEUDO, "version": CURSOR_VERSION})
        )
        self.env["TEST_NPM_OUTPUT"] = json.dumps(CURSOR_VERSION)
        return metadata

    def run_script(self, *args, success=True):
        self.log.write_text("")
        self.result = subprocess.run(
            [self.shell, str(SCRIPT), *args], env=self.env,
            capture_output=True, text=True, timeout=15,
        )
        self.events = [json.loads(line) for line in self.log.read_text().splitlines()]
        output = self.result.stdout + self.result.stderr
        if success:
            self.assertEqual(self.result.returncode, 0, output)
        else:
            self.assertNotEqual(self.result.returncode, 0, output)
        return output

    def stages(self):
        return [event["stage"] for event in self.events]

    def selected_inputs(self):
        updates = [event for event in self.events if event["stage"] == "update"]
        self.assertLessEqual(len(updates), 1)
        if not updates:
            return set()
        return set(updates[0]["args"]) & set(INPUTS)

    def assert_no_updates(self):
        self.assertFalse(set(self.stages()) & {"lock", "update", "activate", *PSEUDOS})
        self.assertEqual(self.lock.read_text(), self.original_lock)

    def test_system_default_includes_integrated_home_only_once(self):
        for platform, rebuild in (("Darwin", "darwin-rebuild"), ("Linux", "nixos-rebuild")):
            with self.subTest(platform=platform):
                self.env["TEST_SYSTEM"] = platform
                self.make_command(self.bin / rebuild)
                self.run_script()
                activations = [e for e in self.events if e["stage"] == "activate"]
                self.assertEqual(len(activations), 1)
                self.assertEqual(activations[0]["command"], "sudo")
                self.assertEqual(activations[0]["args"][0], rebuild)
                self.assertIn(str(self.flake) + "#arbitrary-host-492", activations[0]["args"])
                excluded = {"nix-darwin", "nixpkgs-darwin"} if platform == "Linux" else set()
                self.assertEqual(self.selected_inputs(), set(INPUTS) - excluded)
                self.assertEqual(set(self.stages()) & PSEUDOS, {CURSOR_PSEUDO})
                (self.bin / rebuild).unlink()

    def test_linux_home_defaults_to_current_users_server(self):
        self.env["TEST_USER"] = "custom"
        self.run_script()
        self.assertIn(str(self.flake) + "#custom@server", self.events[-1]["args"])
        self.assertEqual(
            self.selected_inputs(),
            set(INPUTS)
            - {
                "nixpkgs-darwin",
                "nix-darwin",
                "zen-browser",
            },
        )
        self.assertEqual(set(self.stages()) & PSEUDOS, {CURSOR_PSEUDO})

    def test_darwin_home_never_defaults_to_linux_server(self):
        self.env["TEST_SYSTEM"] = "Darwin"
        self.run_script("home", success=False)
        self.assert_no_updates()

    def test_system_without_home_manager_cli(self):
        (self.bin / "home-manager").unlink()
        self.make_command(self.bin / "nixos-rebuild")
        self.run_script("--none")
        self.assertEqual(self.events[-1]["args"][0], "nixos-rebuild")

    def test_server_substring_filter_is_preserved(self):
        self.env["TEST_CONFIGS"] = json.dumps(["toma@server-special"])
        self.run_script("home", "toma@server-special")
        self.assertNotIn("zen-browser", self.selected_inputs())

    def test_explicit_home_and_config_override(self):
        self.make_command(self.bin / "nixos-rebuild")
        self.run_script("home", "custom@server")
        self.assertEqual(self.events[-1]["command"], "home-manager")
        self.assertIn(str(self.flake) + "#custom@server", self.events[-1]["args"])
        self.assertNotIn("zen-browser", self.selected_inputs())

    def test_quoted_config_name_is_passed_intact(self):
        self.run_script("home", 'config with "quotes"', "--none")
        self.assertIn(str(self.flake) + '#config with "quotes"', self.events[-1]["args"])

    def test_explicit_include_overrides_server_and_platform_defaults(self):
        self.run_script("--zen-browser", "--nix-darwin")
        self.assertIn("zen-browser", self.selected_inputs())
        self.assertIn("nix-darwin", self.selected_inputs())

    def test_exclusion_wins_regardless_of_order_or_repetition(self):
        for flags in (
            ("--no-nixpkgs", "--nixpkgs"),
            ("--nixpkgs", "--no-nixpkgs"),
            ("--no-nixpkgs", "--nixpkgs", "--no-nixpkgs", "--nixpkgs"),
        ):
            with self.subTest(flags=flags):
                output = self.run_script(*flags)
                self.assertNotIn("nixpkgs", self.selected_inputs())
                self.assertIn("WARNING", output)

    def test_none_wins_over_all_but_explicit_include_still_works(self):
        for flags in (("--all", "--none"), ("--none", "--all")):
            with self.subTest(flags=flags):
                output = self.run_script(*flags, "--fresh-input")
                self.assertEqual(self.selected_inputs(), {"fresh-input"})
                self.assertFalse(set(self.stages()) & PSEUDOS)
                self.assertIn("WARNING", output)

    def test_all_bypasses_filters_and_runs_pseudos_before_activation(self):
        self.run_script("--all", "--no-nixpkgs")
        self.assertEqual(self.selected_inputs(), set(INPUTS) - {"nixpkgs"})
        stages = self.stages()
        self.assertEqual(
            stages[stages.index("update") + 1 :],
            [CURSOR_PSEUDO, "obsidian-headless", "activate"],
        )

    def test_none_reconciles_lock_but_does_not_refresh_inputs(self):
        self.run_script("--none")
        self.assertIn("lock", self.stages())
        self.assertNotIn("update", self.stages())
        self.assertFalse(set(self.stages()) & PSEUDOS)
        self.assertEqual(self.stages()[-1], "activate")

    def test_new_package_is_discovered_and_selectable(self):
        self.make_command(self.flake / "packages/fresh-package/update.sh")
        self.run_script()
        self.assertEqual(self.stages().count("fresh-package"), 1)
        self.run_script("--none", "--fresh-package")
        self.assertEqual(self.stages()[-3:], ["lock", "fresh-package", "activate"])
        self.run_script("--all", "--no-fresh-package")
        self.assertNotIn("fresh-package", self.stages())

    def test_cursor_keeps_pin_and_activates_when_automatic_lookup_fails(self):
        metadata = self.use_real_cursor_updater()
        original = metadata.read_text()
        for flags, failure in (((), "offline"), (("--all",), "malformed")):
            with self.subTest(flags=flags, failure=failure):
                self.env["TEST_FAIL"] = CURSOR_PSEUDO if failure == "offline" else ""
                # A stream of two JSON strings isn't one stable version.
                self.env["TEST_NPM_OUTPUT"] = '"0.10.1"\n"0.10.2"'
                output = self.run_script("home", "toma@server", *flags)
                self.assertIn("keeping the current pin", output)
                self.assertEqual(metadata.read_text(), original)
                self.assertEqual(self.stages().count(CURSOR_PSEUDO), 1)
                self.assertEqual(self.stages()[-1], "activate")

    def test_cursor_stops_activation_when_explicit_lookup_fails(self):
        metadata = self.use_real_cursor_updater()
        original = metadata.read_text()
        self.env["TEST_FAIL"] = CURSOR_PSEUDO
        output = self.run_script("--all", "--cursor-opencode-provider", success=False)
        self.assertIn("Failed to update package 'cursor-opencode-provider'", output)
        self.assertEqual(metadata.read_text(), original)
        self.assertEqual(self.stages()[-1], CURSOR_PSEUDO)
        self.assertNotIn("activate", self.stages())

    def test_cursor_invalid_local_pin_is_fatal_even_for_automatic_refresh(self):
        metadata = self.use_real_cursor_updater()
        metadata.write_text('{"name":"cursor-opencode-provider","version":"0.10.0-beta"}')
        output = self.run_script(success=False)
        self.assertIn("Could not read a stable Cursor plugin version", output)
        self.assertNotIn(CURSOR_PSEUDO, self.stages())
        self.assertNotIn("activate", self.stages())

    def test_local_npm_errors_are_not_registry_outages(self):
        self.use_real_cursor_updater()
        self.env.update(TEST_FAIL=CURSOR_PSEUDO, TEST_NPM_ERROR="EACCES")
        self.run_script(success=False)
        self.assertNotIn("activate", self.stages())
        (self.bin / "npm").unlink()
        self.run_script(success=False)
        self.assertNotIn("activate", self.stages())

    def test_obsidian_lookup_failure_is_optional_only_with_all(self):
        package = self.use_npm_updater("obsidian-headless")
        pin = package / "package.json"
        pin.write_text('{"dependencies":{"obsidian-headless":"1.0.0"}}')
        self.env["TEST_FAIL"] = "obsidian-headless"
        self.assertIn("keeping the current pin", self.run_script("--all"))
        self.assertEqual(self.stages()[-1], "activate")
        self.run_script("--obsidian-headless", success=False)
        self.assertEqual(self.stages()[-1], "obsidian-headless")

    def test_obsidian_write_failure_restores_files_and_stops_activation(self):
        package = self.use_npm_updater("obsidian-headless")
        original = {
            "package.json": '{"dependencies":{"obsidian-headless":"1.0.0"}}',
            "package-lock.json": "lock",
            "default.nix": "original",
        }
        for filename, contents in original.items():
            (package / filename).write_text(contents)
        self.env["TEST_NPM_OUTPUT"] = '"1.1.0"'
        output = self.run_script("--all", success=False)
        self.assertIn("simulated partial write", output)
        self.assertNotIn("activate", self.stages())
        self.assertNotIn("keeping the current pin", output)
        for filename, contents in original.items():
            self.assertEqual((package / filename).read_text(), contents)

    def test_cursor_local_parser_failure_or_interrupt_is_fatal(self):
        metadata = self.use_real_cursor_updater()
        original = metadata.read_text()
        self.env["TEST_REAL_JQ"] = str((self.bin / "jq").resolve())
        (self.bin / "jq").unlink()
        self.make_command(self.bin / "jq")
        for failure in ("system error", "interrupt"):
            with self.subTest(failure=failure):
                self.env["TEST_JQ_FAILURE"] = failure
                output = self.run_script(success=False)
                self.assertIn("Could not parse the cursor-opencode-provider version with jq", output)
                self.assertNotIn("keeping the current pin", output)
                self.assertEqual(metadata.read_text(), original)
                self.assertEqual(self.stages()[-1], CURSOR_PSEUDO)
                self.assertNotIn("activate", self.stages())

    def test_cursor_updates_only_when_a_stable_pin_changes(self):
        metadata = self.use_real_cursor_updater()
        original = metadata.read_text()
        flags = ("--none", "--cursor-opencode-provider")
        self.assertIn("is already at 0.10.0", self.run_script(*flags))
        self.assertEqual(metadata.read_text(), original)

        self.env["TEST_NPM_OUTPUT"] = '"0.10.1"'
        self.assertIn("Updated cursor-opencode-provider from 0.10.0 to 0.10.1", self.run_script(*flags))
        self.assertEqual(json.loads(metadata.read_text()), {"name": CURSOR_PSEUDO, "version": "0.10.1"})

    def test_arista_is_explicit_only_even_with_all(self):
        self.env["TEST_SYSTEM"] = "Darwin"
        self.make_command(self.bin / "darwin-rebuild")
        self.run_script("system", "apollo", "--all")
        self.assertNotIn("arista-browser-extension", self.stages())

        self.run_script("system", "apollo", "--all", "--arista-browser-extension")
        self.assertEqual(self.stages().count("arista-browser-extension"), 1)

    def test_arista_rejects_non_work_targets_before_updates(self):
        self.env["TEST_CONFIGS"] = json.dumps([
            "toma@server", "custom@server", "other-host",
        ])
        cases = (
            (("--arista-browser-extension",), "Linux"),
            (("home", "custom@server", "--arista-browser-extension"), "Darwin"),
            (("system", "other-host", "--arista-browser-extension"), "Darwin"),
        )
        for args, platform in cases:
            with self.subTest(args=args, platform=platform):
                self.env["TEST_SYSTEM"] = platform
                if args[0] == "system":
                    self.make_command(self.bin / "darwin-rebuild")
                self.run_script(*args, success=False)
                self.assert_no_updates()
                rebuild = self.bin / "darwin-rebuild"
                if rebuild.exists():
                    rebuild.unlink()

    def test_explicit_pseudo_exclusion_wins_over_all_and_include(self):
        self.run_script("--all", "--no-obsidian-headless", "--obsidian-headless")
        self.assertNotIn("obsidian-headless", self.stages())
        self.assertEqual(self.selected_inputs(), set(INPUTS))

    def test_custom_nix_flags_are_forwarded(self):
        self.env["NIX_FLAGS"] = "--option sandbox false"
        self.run_script("--none")
        for event in self.events:
            if event["command"] in ("nix", "home-manager"):
                args = event["args"]
                self.assertIn("--option", args)
                offset = args.index("--option")
                self.assertEqual(args[offset:offset + 3], ["--option", "sandbox", "false"])

    def test_preflight_discovers_fresh_input_without_writing_lock(self):
        self.run_script("--none", "--fresh-input")
        self.assertEqual(self.selected_inputs(), {"fresh-input"})
        for event in self.events:
            if event["stage"] in ("metadata", "eval"):
                self.assertIn("--no-write-lock-file", event["args"])
                self.assertLess(self.stages().index(event["stage"]), self.stages().index("lock"))

    def test_bad_arguments_and_unknown_resources_fail_before_updates(self):
        for args in (("both",), ("invalid",), ("home", "toma@server", "extra"),
                     ("--",), ("--no-",),
                     ("--missing-input",), ("--no-missing-input",),
                     ("home", "missing-config"), ("system",)):
            with self.subTest(args=args):
                self.run_script(*args, success=False)
                self.assert_no_updates()

    def test_no_available_target_fails_before_updates(self):
        (self.bin / "home-manager").unlink()
        self.run_script(success=False)
        self.assert_no_updates()

    def test_non_executable_selected_updater_fails_before_updates(self):
        (self.flake / "packages/obsidian-headless/update.sh").chmod(0o644)
        self.run_script("--all", success=False)
        self.assert_no_updates()

    def test_conflicting_or_invalid_package_name_fails_before_updates(self):
        for name in ("fresh-input", "all", "no-foo", "two words"):
            with self.subTest(name=name):
                script = self.flake / "packages" / name / "update.sh"
                self.make_command(script)
                self.run_script(success=False)
                self.assert_no_updates()
                script.unlink()

    def test_missing_arista_updater_source_fails_before_updates(self):
        self.env["TEST_SYSTEM"] = "Darwin"
        self.make_command(self.bin / "darwin-rebuild")
        (self.flake / "packages/arista-browser-extension/update.sh").unlink()
        self.run_script("system", "apollo", "--arista-browser-extension", success=False)
        self.assert_no_updates()

    def test_preflight_failures_do_not_mutate_lock(self):
        for stage in ("metadata", "eval"):
            with self.subTest(stage=stage):
                self.env["TEST_FAIL"] = stage
                self.run_script(success=False)
                self.assert_no_updates()

    def test_update_failures_stop_later_actions(self):
        for stage in ("lock", "update", "obsidian-headless"):
            with self.subTest(stage=stage):
                self.env["TEST_FAIL"] = stage
                self.run_script("--all", success=False)
                self.assertEqual(self.stages()[-1], stage)
                self.assertNotIn("activate", self.stages())

        self.env["TEST_SYSTEM"] = "Darwin"
        self.make_command(self.bin / "darwin-rebuild")
        self.env["TEST_FAIL"] = "arista-browser-extension"
        self.run_script("system", "apollo", "--arista-browser-extension", success=False)
        self.assertEqual(self.stages()[-1], "arista-browser-extension")
        self.assertNotIn("activate", self.stages())

    def test_activation_failure_propagates(self):
        self.env["TEST_FAIL"] = "activate"
        output = self.run_script("--none", success=False)
        self.assertNotIn("SUCCESS", output)

    def test_help_needs_no_available_commands(self):
        for name in ("nix", "home-manager", "uname", "whoami", "hostname", "jq"):
            (self.bin / name).unlink()
        output = self.run_script("--help")
        self.assertIn("Usage:", output)
        self.assertEqual(self.events, [])


class ShTests(UpdateNixScenarios, unittest.TestCase):
    shell = "/bin/sh"


@unittest.skipUnless(shutil.which("dash"), "Dash is not installed")
class DashTests(UpdateNixScenarios, unittest.TestCase):
    shell = shutil.which("dash")


if __name__ == "__main__":
    unittest.main()
