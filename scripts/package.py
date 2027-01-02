#!/usr/bin/env python3
"""Stage or ZIP the Better Partner VISE Luau release."""

import argparse
import configparser
import hashlib
import json
from pathlib import Path
import re
import shutil
import zipfile

try:
    from strip_comments import DEFAULT_MAX_SOURCE_BYTES, MAX_SOURCE_BYTES, strip_source
    from make_scenes import check as check_scenes
except ModuleNotFoundError:
    from scripts.strip_comments import DEFAULT_MAX_SOURCE_BYTES, MAX_SOURCE_BYTES, strip_source
    from scripts.make_scenes import check as check_scenes


ROOT = Path(__file__).resolve().parent.parent
VERSION = re.compile(r"[0-9]{1,8}(?:\.[0-9]{1,8}){1,3}")
ENTRYPOINT = "scripts/better_partner.luau"
RUNTIME = "src/runtime/better_partner.luau"
GAME_BUILD = "1.0.2.1"
CONFIG = "config/BetterPartner.ini"
RELEASE_CONFIG = "plugins/BetterPartner.ini"
LEGACY_RELEASE_CONFIG = "scripts/better_partner.ini"
LEGACY_PLUGIN_CONFIG = "plugins/better_partner.ini"
CONFIG_MODULE = "src/lib/partner_config.luau"
RELEASE_CONFIG_MODULE = "scripts/lib/partner_config.luau"
DEBUG_LEVELS = {"off": "off", "errors": "errors", "verbose": "verbose", "0": "off", "1": "errors", "2": "verbose"}
WHEEL_ICON_STYLES = {
    "default": "default",
    "native-muted": "native-muted",
    "native-neutral": "native-neutral",
    "upstream-original": "upstream-original",
}
ADAPTER = "plugins/BetterPartner.asi"
LEGACY_ADAPTER = "plugins/BetterPartnerConfig.asi"
ADAPTER_BUILD = "build/dist/BetterPartner.asi"
ASSETS = (
    "better_partner_app.png",
    "better_partner_badges.png",
    "better_partner_signs.png",
    "alternates/better_partner_badges.native-muted.png",
    "alternates/better_partner_badges.native-neutral.png",
    "alternates/better_partner_badges.upstream-original.png",
    "alternates/better_partner_signs.native-muted.png",
    "alternates/better_partner_signs.native-neutral.png",
    "alternates/better_partner_signs.upstream-original.png",
)
MODULES = (
    "partner_cars.luau",
    "partner_cash.luau",
    "partner_config.luau",
    "partner_debug.luau",
    "partner_delivery.luau",
    "partner_grid.luau",
    "partner_guard.luau",
    "partner_notices.luau",
    "partner_pick.luau",
    "partner_popup.luau",
    "partner_return.luau",
    "partner_route.luau",
    "partner_sale.luau",
    "partner_settings.luau",
    "partner_swap.luau",
    "partner_talk.luau",
    "partner_talk_scenes.luau",
    "partner_texts.luau",
    "partner_title.luau",
    "partner_wheel_font.luau",
)
PAYLOAD = (ENTRYPOINT, RELEASE_CONFIG, *(f"scripts/lib/{name}" for name in MODULES),
           *(f"scripts/{name}" for name in ASSETS))


def read_manifest(root):
    manifest = json.loads((root / "vmod.json").read_text(encoding="utf-8"))
    if not isinstance(manifest, dict):
        raise ValueError("vmod.json must be an object")
    if "files" in manifest:
        raise ValueError("leave vmod.json files out; the packager calculates SHA-256 hashes")
    allowed = {"schema", "id", "name", "version", "author", "min_vise_version", "depends"}
    if set(manifest) - allowed:
        raise ValueError(f"unknown vmod.json fields: {', '.join(sorted(set(manifest) - allowed))}")
    if manifest.get("schema") != "vise.vmod.v1":
        raise ValueError("vmod.json schema must be vise.vmod.v1")
    if not isinstance(manifest.get("id"), str) or not re.fullmatch(
            r"[a-z0-9]+(?:-[a-z0-9]+)*", manifest["id"]) or len(manifest["id"]) > 64:
        raise ValueError("vmod.json id must be a lowercase hyphenated ID")
    for field in ("name", "author"):
        value = manifest.get(field)
        if (not isinstance(value, str) or not 1 <= len(value) <= 120 or value.strip() != value
                or any(ord(char) < 32 or ord(char) == 127 for char in value)):
            raise ValueError(f"vmod.json {field} must be nonempty trimmed text")
    for field in ("version", "min_vise_version"):
        if not isinstance(manifest.get(field), str) or not VERSION.fullmatch(manifest[field]):
            raise ValueError(f"vmod.json {field} must be a dotted numeric version")
    depends = manifest.get("depends", [])
    if (not isinstance(depends, list) or len(depends) > 32 or
            any(not isinstance(dep, str) or len(dep) > 64 or
                not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", dep) for dep in depends) or
            len(set(depends)) != len(depends) or manifest["id"] in depends):
        raise ValueError("vmod.json depends must be distinct managed mod IDs, excluding itself")
    return manifest


def copies():
    yield RUNTIME, ENTRYPOINT
    yield CONFIG, RELEASE_CONFIG
    for name in MODULES:
        yield f"src/lib/{name}", f"scripts/lib/{name}"
    for name in ASSETS:
        yield f"assets/{name}", f"scripts/{name}"


def config_source(root):
    text = (root / CONFIG).read_text(encoding="utf-8")
    values = read_ini(text)
    data = {}
    comments = []
    for line in text.splitlines():
        line = line.strip()
        if line.startswith(";"):
            comments.append(line[1:].strip())
        elif "=" in line:
            name = line.split("=", 1)[0].strip()
            data[name] = {"default": values[name], "description": " ".join(comments)}
            comments = []
        elif line:
            comments = []
    return data


def read_ini(text):
    if text.startswith("\ufeff"):
        text = text[1:]
    parser = configparser.ConfigParser(interpolation=None, strict=True, inline_comment_prefixes=(";", "#"))
    parser.optionxform = str
    parser.read_string(text)
    if parser.sections() != ["better_partner"]:
        raise ValueError("BetterPartner.ini must contain only [better_partner]")
    values = {}
    for name, value in parser["better_partner"].items():
        if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
            raise ValueError(f"invalid config setting: {name}")
        if name == "debug_level":
            if value.lower() not in DEBUG_LEVELS:
                raise ValueError("config setting debug_level must be off, errors or verbose (or 0, 1, 2)")
            values[name] = DEBUG_LEVELS[value.lower()]
            continue
        if name == "wheel_icon_style":
            if value.lower() not in WHEEL_ICON_STYLES:
                raise ValueError("config setting wheel_icon_style must be default, native-muted, native-neutral "
                                 "or upstream-original")
            values[name] = WHEEL_ICON_STYLES[value.lower()]
            continue
        if value.lower() not in ("true", "false", "yes", "no", "1", "0", "on", "off"):
            raise ValueError(f"config setting {name} must be true or false")
        values[name] = value.lower() in ("true", "yes", "1", "on")
    return values


def read_release_ini(root, path):
    defaults = config_source(root)
    values = read_ini(path.read_text(encoding="utf-8"))
    unknown = set(values) - set(defaults)
    missing = set(defaults) - set(values)
    if unknown or missing:
        raise ValueError(f"BetterPartner.ini settings differ; unknown: {sorted(unknown)}, missing: {sorted(missing)}")
    return values


def upgrade_ini(root, path):
    if not path.exists():
        return
    defaults = config_source(root)
    values = read_ini(path.read_text(encoding="utf-8"))
    unknown = set(values) - set(defaults)
    if unknown:
        raise ValueError(f"BetterPartner.ini settings differ; unknown: {sorted(unknown)}")
    missing = [name for name in defaults if name not in values]
    if not missing:
        return
    data = path.read_bytes()
    newline = b"\r\n" if b"\r\n" in data else b"\n"
    if data and not data.endswith(b"\n"):
        data += newline
    for name in missing:
        data += newline + b"; " + defaults[name]["description"].encode("utf-8") + newline
        value = defaults[name]["default"]
        data += name.encode("utf-8") + b" = " + str(value).lower().encode("utf-8") + newline
    write_file(path, data)


def generated_config(root, overrides=None):
    lines = [
        "-- Generated from config/BetterPartner.ini. Edit release/plugins/BetterPartner.ini for live defaults.",
        "-- Reload the mod after editing; VISE menu overrides take precedence until reset.",
        "-- SPDX-License-Identifier: GPL-3.0-or-later",
        "return {",
    ]
    for name, entry in config_source(root).items():
        lines.append(f"\t-- {entry['description']}")
        value = (overrides or {}).get(name, entry["default"])
        lines.append(f"\t{name} = {json.dumps(value, ensure_ascii=False)},")
    lines.append("}")
    return ("\n".join(lines) + "\n").encode("utf-8")


def generate_config(root):
    write_file(root / CONFIG_MODULE, generated_config(root))


def module_values(path):
    data = path.read_bytes()
    text = data.decode("utf-8")
    block = re.search(r"defaults\s*=\s*\{(.*?)\n[ \t]*\}", text, re.S)
    if block:
        text = block.group(1)
    overrides = {}
    for match in re.finditer(r'(?m)^[ \t]*([a-z][a-z0-9_]*)[ \t]*=[ \t]*(true|false|"[^"\n]+")[ \t]*,?', text):
        value = match.group(2)
        overrides[match.group(1)] = value.strip('"') if value.startswith('"') else value == "true"
    return overrides


def render_ini(root, overrides=None):
    text = (root / CONFIG).read_bytes().decode("utf-8")
    for name, value in (overrides or {}).items():
        if name not in config_source(root):
            continue
        text = re.sub(rf"(?m)^({re.escape(name)}[ \t]*=[ \t]*)[^;\r\n#]+",
                      lambda match: match.group(1) + str(value).lower(), text)
    return text.encode("utf-8")


def migrate_config(root, target):
    module = target / RELEASE_CONFIG_MODULE
    if module.exists():
        values = module_values(module)
        known = set(config_source(root))
        values = {key: value for key, value in values.items() if key in known}
    else:
        values = {}
    write_file(target / RELEASE_CONFIG, render_ini(root, values))


def normalize_ini_comments(path):
    if not path.exists():
        return
    data = path.read_bytes()
    data = data.replace(b"release/scripts/better_partner.ini", b"release/plugins/BetterPartner.ini")
    data = data.replace(b"release/plugins/better_partner.ini", b"release/plugins/BetterPartner.ini")
    data = data.replace(b"; Run python scripts/package.py --stage after editing, then reload/deploy the mod.",
                        b"; The native adapter watches this file; reload/deploy the mod if the adapter is not installed.")
    write_file(path, data)


def write_file(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_bytes() == data:
        return
    if path.exists() and (getattr(path.stat(), "st_file_attributes", 0) & 1 or
                          not path.stat().st_mode & 0o200):
        path.chmod(path.stat().st_mode | 0o200)
    path.write_bytes(data)


def check(root, manifest, max_source_bytes=DEFAULT_MAX_SOURCE_BYTES):
    source = root / "src/better_partner.luau"
    runtime = root / RUNTIME
    if not 4 * 1024 <= max_source_bytes <= MAX_SOURCE_BYTES:
        raise ValueError("VISE max_source_bytes must be between 4096 and 1048576")
    if not source.is_file() or not runtime.is_file():
        raise ValueError("runtime entrypoint differs from source; run python scripts/strip_comments.py")
    text, data = source.read_text(encoding="utf-8"), runtime.read_bytes()
    if data != strip_source(text, MAX_SOURCE_BYTES) and data != strip_source(text, MAX_SOURCE_BYTES, True):
        raise ValueError("runtime entrypoint differs from source; run python scripts/strip_comments.py")
    if len(data) > max_source_bytes:
        raise ValueError(f"{RUNTIME} exceeds VISE's configured {max_source_bytes}-byte source limit")
    source = root / CONFIG_MODULE
    if not source.is_file() or source.read_bytes() != generated_config(root):
        raise ValueError("src/lib/partner_config.luau is stale; run --generate-config")
    check_scenes(root / "src/data/partner_talk_scenes.tsv", root / "src/lib/partner_talk_scenes.luau")
    for source, _ in copies():
        if not (root / source).is_file():
            raise ValueError(f"missing release source: {source}")
    version = manifest["version"]
    for entry in ("src/better_partner.luau", RUNTIME):
        lines = (root / entry).read_text(encoding="utf-8").splitlines()
        if not lines or not lines[0].startswith(f"-- Better Partner {version} "):
            raise ValueError(f"{entry} version differs from vmod.json ({version})")
        if GAME_BUILD not in lines[0]:
            raise ValueError(f"{entry} game build differs from {GAME_BUILD}")
    return len(PAYLOAD)


def sync(root, staging, reset_config=False, require_adapter=False, max_source_bytes=DEFAULT_MAX_SOURCE_BYTES):
    manifest = read_manifest(root)
    check(root, manifest, max_source_bytes)
    ini = staging / RELEASE_CONFIG
    normalize_ini_comments(ini)
    for legacy in (LEGACY_PLUGIN_CONFIG, LEGACY_RELEASE_CONFIG):
        old_ini = staging / legacy
        normalize_ini_comments(old_ini)
        if old_ini.exists():
            if ini.exists() and ini.read_bytes() != old_ini.read_bytes() and not reset_config:
                raise ValueError("both INI locations exist with different edits; keep the desired file in release/plugins/BetterPartner.ini")
            if not ini.exists():
                write_file(ini, old_ini.read_bytes())
            old_ini.unlink()
    if reset_config or not ini.exists():
        if reset_config:
            write_file(ini, render_ini(root))
        else:
            migrate_config(root, staging)
    upgrade_ini(root, ini)
    values = read_release_ini(root, ini)
    for source, target in copies():
        target = staging / target
        target.parent.mkdir(parents=True, exist_ok=True)
        if source == CONFIG:
            continue
        if source == CONFIG_MODULE:
            write_file(target, generated_config(root, values))
            continue
        if target.exists() and target.read_bytes() == (root / source).read_bytes():
            continue
        if target.exists() and (getattr(target.stat(), "st_file_attributes", 0) & 1 or
                                not target.stat().st_mode & 0o200):
            target.chmod(target.stat().st_mode | 0o200)
        shutil.copyfile(root / source, target)
    adapter = root / ADAPTER_BUILD
    if adapter.is_file():
        write_file(staging / ADAPTER, adapter.read_bytes())
    old_adapter = staging / LEGACY_ADAPTER
    if old_adapter.exists():
        old_adapter.unlink()
    if require_adapter and not (staging / ADAPTER).is_file():
        raise ValueError("BetterPartner.asi is missing; build the adapter before packaging")
    files = dict(payload(staging))
    manifest["files"] = {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}
    write_file(staging / "vmod.json", canonical(manifest))
    return manifest


def canonical(data):
    return (json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False)
            + "\n").encode("utf-8")


def payload(staging):
    if not staging.is_dir():
        raise ValueError(f"missing release staging directory: {staging}")
    for file in sorted(staging.rglob("*")):
        if file.is_symlink():
            raise ValueError(f"refusing symlink in release staging: {file.relative_to(staging)}")
        if not file.is_file():
            continue
        path = file.relative_to(staging).as_posix()
        if path == "vmod.json":
            continue
        if path in (LEGACY_RELEASE_CONFIG, LEGACY_PLUGIN_CONFIG):
            raise ValueError(f"legacy {path} found; run --stage to move it to {RELEASE_CONFIG}")
        if path == LEGACY_ADAPTER:
            raise ValueError("legacy plugins/BetterPartnerConfig.asi found; run --stage to remove it")
        if not path.startswith("scripts/") and path not in (ADAPTER, RELEASE_CONFIG):
            raise ValueError(f"unexpected release staging path: {path}; expected scripts/, vmod.json, {RELEASE_CONFIG} or {ADAPTER}")
        yield path, file.read_bytes()


def staged_files(staging):
    files = dict(payload(staging))
    missing = set(PAYLOAD) - set(files)
    if missing:
        raise ValueError(f"missing staged release files: {', '.join(sorted(missing))}")
    return files


def write_package(root, output, staging=None, require_adapter=False, max_source_bytes=DEFAULT_MAX_SOURCE_BYTES):
    staging = staging or root / "release"
    output = output.resolve()
    staging = staging.resolve()
    if output == staging or staging in output.parents:
        raise ValueError("the ZIP must be outside release/ so it cannot include itself")
    manifest = read_manifest(root)
    manifest = sync(root, staging, require_adapter=require_adapter, max_source_bytes=max_source_bytes)
    files = staged_files(staging)
    manifest["files"] = {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}
    files["vmod.json"] = (staging / "vmod.json").read_bytes()
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 0
            info.create_version = 20
            info.extract_version = 20
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compresslevel=9)
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--stage", "--sync", dest="stage", action="store_true", help="stage release/ contents without creating a ZIP")
    action.add_argument("--check", action="store_true", help="validate sources and runtime without staging")
    parser.add_argument("--reset-config", action="store_true", help="restore the shipped config file when staging")
    parser.add_argument("--generate-config", action="store_true", help="regenerate src/lib/partner_config.luau from config/BetterPartner.ini")
    parser.add_argument("--require-adapter", action="store_true", help="fail if the optional native config adapter is not staged or built")
    parser.add_argument("--max-source-bytes", type=int, default=DEFAULT_MAX_SOURCE_BYTES,
                        help="VISE source limit in bytes (default: 262144; maximum: 1048576)")
    parser.add_argument("--output", type=Path, help="output ZIP (default: build/BetterPartner-<version>-GTA-VI-<build>.zip)")
    args = parser.parse_args()
    if args.reset_config and not args.stage:
        parser.error("--reset-config requires --stage")
    if args.generate_config and (args.check or args.output):
        parser.error("--generate-config cannot be combined with --check or --output")
    if args.generate_config:
        generate_config(ROOT)
        if not args.stage:
            print("Generated src/lib/partner_config.luau.")
            return
    if args.stage:
        if args.output:
            parser.error("--output cannot be combined with --stage")
        manifest = sync(ROOT, ROOT / "release", args.reset_config, args.require_adapter, args.max_source_bytes)
        print(f"Staged {len(manifest['files'])} payload files and vmod.json in {ROOT / 'release'}.")
        return
    manifest = read_manifest(ROOT)
    count = check(ROOT, manifest, args.max_source_bytes)
    if args.check:
        if args.output:
            parser.error("--output cannot be combined with --check")
        if args.require_adapter and not (ROOT / ADAPTER_BUILD).is_file() and not (ROOT / "release" / ADAPTER).is_file():
            parser.error("BetterPartner.asi is missing; build the adapter before validation")
        print(f"Checked {count} payload files; version {manifest['version']}.")
        return
    output = args.output or ROOT / "build" / f"BetterPartner-{manifest['version']}-GTA-VI-{GAME_BUILD}.zip"
    if output.suffix.lower() not in (".zip", ".vmod"):
        parser.error("--output must end in .zip or .vmod")
    manifest = write_package(ROOT, output, require_adapter=args.require_adapter, max_source_bytes=args.max_source_bytes)
    print(f"Packed {len(manifest['files'])} files: {output}")


if __name__ == "__main__":
    main()
