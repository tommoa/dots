"""Check T3 settings updates preserve existing preferences and files."""

import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest


SCRIPT = Path(
    os.environ.get(
        "T3CODE_SETTINGS",
        Path(__file__).resolve().parents[1]
        / "modules/home-manager/profiles/development/ai-tools/t3code-settings.py",
    )
)
spec = importlib.util.spec_from_file_location("t3_settings", SCRIPT)
t3_settings = importlib.util.module_from_spec(spec)
spec.loader.exec_module(t3_settings)


class T3SettingsCompatibilityTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = Path(temporary.name) / ".t3/userdata"
        self.directory.mkdir(parents=True)
        self.managed = {
            "defaultModelSelection": {
                "instanceId": "codex",
                "model": "work-model",
                "options": [{"id": "reasoningEffort", "value": "high"}],
            },
            "desktopSettings": {"localEnvironmentEnabled": False},
        }

    def test_updates_desktop_and_flattens_legacy_client_preferences(self):
        desktop_path = self.directory / "desktop-settings.json"
        desktop_path.write_text(
            json.dumps({"localEnvironmentEnabled": True, "other": "keep"})
        )
        client_path = self.directory / "client-settings.json"
        client_path.write_text(
            json.dumps({"sidebarWidth": 300, "settings": {"fontSizeInterface": 12}})
        )

        t3_settings.apply_settings(self.directory, self.managed)

        self.assertEqual(
            json.loads(desktop_path.read_text()),
            {"localEnvironmentEnabled": False, "other": "keep"},
        )
        self.assertEqual(
            json.loads(client_path.read_text()),
            {"fontSizeInterface": 12, "sidebarWidth": 300},
        )

    def test_merges_models_and_options_without_replacing_unmanaged_preferences(self):
        settings_path = self.directory / "settings.json"
        service_tier = {"id": "serviceTier", "value": "fast"}
        managed_model = {
            "slug": "work-model",
            "capabilities": {"optionDescriptors": []},
        }
        self.managed["customModels"] = [managed_model]
        settings_path.write_text(
            json.dumps(
                {
                    "defaultTheme": "user-theme",
                    "defaultModelSelection": {
                        "instanceId": "codex",
                        "model": "old-model",
                        "options": [
                            service_tier,
                            {"id": "reasoningEffort", "value": "low"},
                        ],
                    },
                    "providerInstances": {
                        "codex": {
                            "config": {"customModels": ["personal-model", "work-model"]}
                        }
                    },
                }
            )
        )

        t3_settings.apply_settings(self.directory, self.managed)
        t3_settings.apply_settings(self.directory, self.managed)

        settings = json.loads(settings_path.read_text())
        self.assertEqual(settings["defaultTheme"], "user-theme")
        self.assertEqual(
            settings["defaultModelSelection"]["options"],
            [
                service_tier,
                {"id": "reasoningEffort", "value": "high"},
            ],
        )
        self.assertEqual(
            settings["providerInstances"]["codex"]["config"]["customModels"],
            [
                "personal-model",
                managed_model,
            ],
        )

    def test_switching_provider_discards_the_previous_providers_options(self):
        (self.directory / "settings.json").write_text(
            json.dumps(
                {
                    "defaultModelSelection": {
                        "instanceId": "opencode",
                        "model": "old-model",
                        "options": [{"id": "opencode-only", "value": True}],
                    },
                }
            )
        )
        t3_settings.apply_settings(self.directory, self.managed)
        selection = json.loads((self.directory / "settings.json").read_text())[
            "defaultModelSelection"
        ]
        self.assertEqual(selection, self.managed["defaultModelSelection"])

    def test_malformed_client_settings_leave_all_settings_unchanged(self):
        (self.directory / "settings.json").write_text('{"custom": true}')
        (self.directory / "client-settings.json").write_text("invalid json")
        with self.assertRaises(ValueError):
            t3_settings.apply_settings(self.directory, self.managed)
        self.assertEqual(
            (self.directory / "settings.json").read_text(), '{"custom": true}'
        )
        self.assertFalse((self.directory / "desktop-settings.json").exists())


if __name__ == "__main__":
    unittest.main()
