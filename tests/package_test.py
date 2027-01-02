import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import zipfile


ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location("better_partner_package", ROOT / "scripts/package.py")
package = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(package)


class PackageTest(unittest.TestCase):
    def test_package_contains_only_vise_payload_and_matching_hashes(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "first.zip"
            staging = Path(directory) / "release"
            manifest = package.write_package(ROOT, output, staging)
            with zipfile.ZipFile(output) as archive:
                expected = set(package.PAYLOAD)
                if (ROOT / package.ADAPTER_BUILD).is_file():
                    expected.add(package.ADAPTER)
                self.assertEqual(set(archive.namelist()), {*expected, "vmod.json"})
                self.assertEqual(archive.namelist(), sorted(archive.namelist()))
                embedded = json.loads(archive.read("vmod.json"))
                self.assertEqual(embedded, manifest)
                self.assertEqual(archive.read("vmod.json"), (staging / "vmod.json").read_bytes())
                self.assertEqual(manifest["schema"], "vise.vmod.v1")
                self.assertEqual(manifest["version"], "1.0.0")
                self.assertEqual(manifest["min_vise_version"], "0.9.7")
                self.assertEqual(manifest["depends"], [])
                self.assertEqual(set(manifest["files"]), expected)
                for name, expected in manifest["files"].items():
                    self.assertEqual(hashlib.sha256(archive.read(name)).hexdigest(), expected)
                for source, target in package.copies():
                    self.assertEqual(archive.read(target), (ROOT / source).read_bytes())
                self.assertEqual(archive.getinfo("vmod.json").date_time, (1980, 1, 1, 0, 0, 0))
            second = Path(directory) / "second.zip"
            package.write_package(ROOT, second, staging)
            self.assertEqual(output.read_bytes(), second.read_bytes())

    def test_source_copies_and_assets_are_explicit(self):
        self.assertEqual(package.check(ROOT, package.read_manifest(ROOT)), 31)
        self.assertEqual(set(package.PAYLOAD), {
            "scripts/better_partner.luau",
            "plugins/BetterPartner.ini",
            *(f"scripts/lib/{name}" for name in package.MODULES),
            *(f"scripts/{name}" for name in package.ASSETS),
        })
        for source, target in package.copies():
            self.assertTrue((ROOT / source).is_file())
            self.assertTrue(target.startswith(("scripts/", "plugins/")))

    def test_stage_restores_runtime_copies_from_authored_sources(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            staging = root / "release"
            for _, target in package.copies():
                (staging / target).parent.mkdir(parents=True, exist_ok=True)
                if target not in ("scripts/lib/partner_config.luau", "plugins/BetterPartner.ini"):
                    (staging / target).write_bytes(b"outdated runtime copy")
            manifest = package.sync(ROOT, staging)
            for source, target in package.copies():
                self.assertEqual((ROOT / source).read_bytes(), (staging / target).read_bytes())
            self.assertEqual(manifest["files"][package.ENTRYPOINT],
                             hashlib.sha256((ROOT / package.RUNTIME).read_bytes()).hexdigest())
            package.sync(ROOT, staging)

    def test_live_config_is_preserved_until_explicitly_reset(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            config = staging / "plugins/BetterPartner.ini"
            config.parent.mkdir(parents=True)
            edited = (ROOT / "config/BetterPartner.ini").read_bytes().replace(b"prompts = true", b"prompts = false")
            config.write_bytes(edited)
            package.sync(ROOT, staging)
            self.assertEqual(config.read_bytes(), edited)
            self.assertIn(b"prompts = false", (staging / "scripts/lib/partner_config.luau").read_bytes())
            package.sync(ROOT, staging, reset_config=True)
            self.assertEqual(config.read_bytes(), (ROOT / "config/BetterPartner.ini").read_bytes())
            self.assertEqual((staging / "scripts/lib/partner_config.luau").read_bytes(),
                             (ROOT / "src/lib/partner_config.luau").read_bytes())

    def test_config_is_generated_from_canonical_defaults(self):
        self.assertEqual(package.generated_config(ROOT),
                         (ROOT / "src/lib/partner_config.luau").read_bytes())
        self.assertEqual(package.config_source(ROOT)["sale_contact"]["default"], False)
        self.assertEqual(package.config_source(ROOT)["prompts"]["default"], True)
        self.assertEqual(package.config_source(ROOT)["raise_vise_source_limit"]["default"], True)
        self.assertEqual(package.config_source(ROOT)["debug_level"]["default"], "off")
        self.assertEqual(package.config_source(ROOT)["vise_ini_notice"]["default"], True)
        self.assertEqual(package.config_source(ROOT)["wheel_icon_style"]["default"], "upstream-original")
        self.assertIn(b"return {", package.generated_config(ROOT))
        self.assertIn(b"sale_contact = false", package.generated_config(ROOT))
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            package.sync(ROOT, staging)
            ini = staging / "plugins/BetterPartner.ini"
            self.assertEqual(ini.read_bytes(), (ROOT / "config/BetterPartner.ini").read_bytes())
            self.assertEqual(package.read_release_ini(ROOT, ini), {
                name: entry["default"] for name, entry in package.config_source(ROOT).items()
            })

    def test_debug_levels_are_validated_generated_and_migrated(self):
        self.assertEqual(package.read_ini("[better_partner]\ndebug_level = 2"), {"debug_level": "verbose"})
        self.assertEqual(package.read_ini("[better_partner]\nwheel_icon_style = native-neutral"),
                         {"wheel_icon_style": "native-neutral"})
        self.assertEqual(package.read_ini("[better_partner]\nwheel_icon_style = upstream-original"),
                         {"wheel_icon_style": "upstream-original"})
        self.assertIn(b'debug_level = "off"', package.generated_config(ROOT))
        self.assertIn(b'wheel_icon_style = "upstream-original"', package.generated_config(ROOT))
        self.assertIn(b'debug_level = "verbose"', package.generated_config(ROOT, {"debug_level": "verbose"}))
        self.assertIn(b'wheel_icon_style = "native-muted"',
                      package.generated_config(ROOT, {"wheel_icon_style": "native-muted"}))
        with self.assertRaisesRegex(ValueError, "debug_level must be"):
            package.read_ini("[better_partner]\ndebug_level = chatty")
        with self.assertRaisesRegex(ValueError, "wheel_icon_style must be"):
            package.read_ini("[better_partner]\nwheel_icon_style = arcade")
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            module = staging / "scripts/lib/partner_config.luau"
            module.parent.mkdir(parents=True)
            module.write_text('return {\n debug_level = "verbose",\n wheel_icon_style = "native-muted",\n}\n', encoding="utf-8")
            self.assertEqual(package.module_values(module)["debug_level"], "verbose")
            self.assertEqual(package.module_values(module)["wheel_icon_style"], "native-muted")
            ini = staging / "plugins/BetterPartner.ini"
            ini.parent.mkdir(parents=True)
            text = (ROOT / "config/BetterPartner.ini").read_text(encoding="utf-8")
            ini.write_text(text.replace("debug_level = off\n", ""), encoding="utf-8")
            package.sync(ROOT, staging)
            self.assertIn(b"debug_level = off", ini.read_bytes())
            ini.write_bytes(ini.read_bytes().replace(b"debug_level = off", b"debug_level = errors"))
            package.sync(ROOT, staging)
            self.assertIn(b'debug_level = "errors"', (staging / "scripts/lib/partner_config.luau").read_bytes())
            self.assertIn(b"debug_level = errors", ini.read_bytes())

    def test_live_ini_adds_new_global_limit_setting_without_losing_edits(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            ini = staging / "plugins/BetterPartner.ini"
            ini.parent.mkdir(parents=True)
            text = (ROOT / "config/BetterPartner.ini").read_text(encoding="utf-8")
            text = text.replace("prompts = true", "prompts = false")
            text = text[:text.index("; Raise VISE")]
            ini.write_text(text, encoding="utf-8")
            package.sync(ROOT, staging)
            self.assertIn(b"prompts = false", ini.read_bytes())
            self.assertIn(b"raise_vise_source_limit = true", ini.read_bytes())
            self.assertIn(b"vise_ini_notice = true", ini.read_bytes())

    def test_runtime_entrypoint_is_generated_from_commented_source(self):
        source = (ROOT / "src/better_partner.luau").read_text(encoding="utf-8")
        runtime = (ROOT / package.RUNTIME).read_bytes()
        self.assertEqual(package.strip_source(source), runtime)

    def test_vise_source_limit_can_be_raised_for_full_comments(self):
        source = "--[[ retained ]]\n" + "-- filler\n" * 30000
        with self.assertRaisesRegex(ValueError, "configured limit"):
            package.strip_source(source, 256 * 1024, True)
        full = package.strip_source(source, 1024 * 1024, True)
        self.assertIn(b"--[[ retained ]]", full)
        self.assertEqual(package.strip_source("\n" * 150 + "x = 1 -- inline\n", 4096),
                         b"\n" * 150 + b"x = 1\n")

    def test_optional_adapter_is_packaged_when_built(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            old = staging / package.LEGACY_ADAPTER
            old.parent.mkdir(parents=True)
            old.write_bytes(b"old adapter")
            package.sync(ROOT, staging)
            self.assertFalse(old.exists())
            if (ROOT / package.ADAPTER_BUILD).is_file():
                self.assertEqual((staging / package.ADAPTER).read_bytes(),
                                 (ROOT / package.ADAPTER_BUILD).read_bytes())
                package.sync(ROOT, staging, require_adapter=True)
            else:
                with self.assertRaisesRegex(ValueError, "is missing"):
                    package.sync(ROOT, staging, require_adapter=True)

    def test_legacy_scripts_ini_moves_without_losing_live_edits(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            old = staging / "scripts/better_partner.ini"
            old.parent.mkdir(parents=True)
            old.write_bytes((ROOT / "config/BetterPartner.ini").read_bytes().replace(b"prompts = true", b"prompts = false")
                            .replace(b"release/plugins/BetterPartner.ini", b"release/scripts/better_partner.ini"))
            package.sync(ROOT, staging)
            new = staging / "plugins/BetterPartner.ini"
            self.assertFalse(old.exists())
            self.assertTrue(new.exists())
            self.assertIn(b"prompts = false", new.read_bytes())
            self.assertIn(b"release/plugins/BetterPartner.ini", new.read_bytes())
            self.assertIn(b"prompts = false", (staging / "scripts/lib/partner_config.luau").read_bytes())
            old.write_bytes(b"conflicting edit")
            with self.assertRaisesRegex(ValueError, "both INI locations"):
                package.sync(ROOT, staging)

    def test_legacy_plugin_ini_renames_without_losing_live_edits(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            old = staging / "plugins/better_partner.ini"
            old.parent.mkdir(parents=True)
            old.write_bytes((ROOT / "config/BetterPartner.ini").read_bytes().replace(b"prompts = true", b"prompts = false"))
            package.sync(ROOT, staging)
            new = staging / "plugins/BetterPartner.ini"
            self.assertFalse(old.exists())
            self.assertIn(b"prompts = false", new.read_bytes())

    def test_old_live_config_migrates_without_losing_boolean_edits(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            config = staging / "scripts/lib/partner_config.luau"
            config.parent.mkdir(parents=True)
            config.write_text("local Config = {\n\tdefaults = {\n\t\tprompts = false,\n"
                              "\t\tsale_contact = true,\n\t},\n}\nreturn Config\n", encoding="utf-8")
            package.sync(ROOT, staging)
            generated = config.read_bytes()
            self.assertIn(b"prompts = false", generated)
            self.assertIn(b"sale_contact = true", generated)
            self.assertNotIn(b"local Config", generated)
            self.assertIn(b"picker_prompts = true", generated)
            ini = staging / "plugins/BetterPartner.ini"
            self.assertIn(b"prompts = false", ini.read_bytes())
            self.assertIn(b"sale_contact = true", ini.read_bytes())

    def test_ini_rejects_unknown_and_invalid_values(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            package.sync(ROOT, staging)
            ini = staging / "plugins/BetterPartner.ini"
            text = ini.read_text(encoding="utf-8")
            ini.write_text(text.replace("prompts = true", "prompts = maybe"), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "must be true or false"):
                package.sync(ROOT, staging)
            ini.write_text(text + "\nunknown = true\n", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "unknown"):
                package.sync(ROOT, staging)
            ini.write_text(text.replace("prompts = true", "prompts = true ; inline comment"), encoding="utf-8")
            self.assertTrue(package.read_release_ini(ROOT, ini)["prompts"])

    def test_archive_contains_all_staged_payloads_but_not_itself(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            staging = root / "release"
            staging.mkdir()
            (staging / "scripts").mkdir()
            (staging / "scripts" / "extra.txt").write_bytes(b"extra staged file")
            output = root / "build" / "package.zip"
            manifest = package.write_package(ROOT, output, staging)
            with zipfile.ZipFile(output) as archive:
                self.assertEqual(archive.read("scripts/extra.txt"), b"extra staged file")
                self.assertEqual(manifest["files"]["scripts/extra.txt"],
                                 hashlib.sha256(b"extra staged file").hexdigest())
                self.assertNotIn("release/", archive.namelist())
                self.assertNotIn("package.zip", archive.namelist())
            with self.assertRaisesRegex(ValueError, "outside release"):
                package.write_package(ROOT, staging / "package.zip", staging)

    def test_invalid_vmod_version_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "vmod.json").write_text(
                '{"schema":"vise.vmod.v1","id":"better-partner","name":"Better Partner",'
                '"author":"SuperEpicFuntime","version":"0.1.0-alpha.1",'
                '"min_vise_version":"0.9.7","depends":[]}', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "dotted numeric"):
                package.read_manifest(root)

    def test_release_uses_only_english(self):
        with tempfile.TemporaryDirectory() as directory:
            staging = Path(directory) / "release"
            package.sync(ROOT, staging)
            for name in ("better_partner.luau", "lib/partner_texts.luau",
                         "lib/partner_notices.luau", "lib/partner_sale.luau",
                         "lib/partner_title.luau", "lib/partner_pick.luau"):
                text = (staging / "scripts" / name).read_text(encoding="utf-8")
                for marker in ("french", "French", "Textes en", "LOCALIZATION::", "N.TEXT.fr",
                               "TEXT.fr", "ANSWERS.fr", "WORDS.fr", "VALIDER", "SOURIS", "ESPACE"):
                    self.assertNotIn(marker, text, name)
                for accent in ("é", "è", "à", "ç", "É", "À"):
                    self.assertNotIn(accent, text, name)
            texts = (staging / "scripts/lib/partner_texts.luau").read_text(encoding="utf-8")
            self.assertIn('sell = "Take this car to sell"', texts)
            self.assertIn('{ "you drive", "drive" }', texts)
            self.assertNotIn("le sac", texts)
            notices = (staging / "scripts/lib/partner_notices.luau").read_text(encoding="utf-8")
            self.assertIn('no_loot = "Nothing to take here."', notices)
            sale = (staging / "scripts/lib/partner_sale.luau").read_text(encoding="utf-8")
            self.assertIn("I sold the car.", sale)
            self.assertIn("Let's meet up!", sale)


if __name__ == "__main__":
    unittest.main()
