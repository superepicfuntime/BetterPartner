#!/usr/bin/env python3
"""Rebuild the partner dialogue module from its editable TSV source."""

import argparse
import csv
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "src" / "data" / "partner_talk_scenes.tsv"
OUTPUT = ROOT / "src" / "lib" / "partner_talk_scenes.luau"
HEADER = (
    "-- Made by make_scenes.py; do not edit. Row: id, tone, player, weight, cooldown, "
    "k = picked by the user, needs, lines.\n-- SPDX-License-Identifier: GPL-3.0-or-later\n"
)
FIELDS = ("context", "id", "tone", "player", "weight", "cooldown", "pick", "needs", "lines")
TONES = {"calm", "lowkey", "stealth", "intense", "combat"}
KINDS = {"order", "answer", "during", "done", "fail", "event", "idle"}
NEEDS = {
    "police", "enemies", "hurt", "partner_hurt", "indoors", "on_foot", "driving",
    "passenger", "same_car", "partner_driving", "partner_in_car", "partner_on_foot",
    "speed", "near", "far", "apart", "water", "night", "day", "partner_bag",
    "stolen_car", "loot", "cash", "pieces", "full", "purse", "target_male",
    "target_female", "bag_cash", "goods", "smashed", "locked", "resumed",
    "picking", "give", "take", "seconds", "reason",
}
WITH_VALUE = {"goods", "give", "take", "reason"}
ENTRY = re.compile(r'\["([a-z_]+\|[a-z_]+)"\] = "((?:[^"\\]|\\.)*)",')
NEED = re.compile(r"(!?)([a-z_]+)(?:(>=|<|=)([0-9]+)|:([a-z_]+))?")
LINE = re.compile(r"([pb])([JL])([0-9A-F]{8}):([0-9]+(?:,[0-9]+)*)")


def escape(value):
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\t", "\\t").replace("\n", "\\n")


def unescape(value):
    if re.search(r"\\(?![\\\"tn])", value):
        raise ValueError("unknown Luau escape in dialogue data")
    return re.sub(r"\\([\\\"tn])", lambda match: {"\\": "\\", '"': '"', "t": "\t", "n": "\n"}[match.group(1)], value)


def parse_runtime(data):
    text = data.decode("utf-8")
    if not text.startswith(HEADER + "return {\n") or not text.endswith("}\n"):
        raise ValueError("unexpected dialogue module header or footer")
    groups = {}
    for line in text[len(HEADER + "return {\n"):-2].splitlines():
        match = ENTRY.fullmatch(line)
        if not match:
            raise ValueError(f"invalid dialogue context: {line[:80]}")
        context, encoded = match.groups()
        if context in groups:
            raise ValueError(f"duplicate context: {context}")
        groups[context] = unescape(encoded).split("\n")
    if not groups:
        raise ValueError("dialogue module has no contexts")
    rows = []
    for context, data in groups.items():
        for row in data:
            parts = row.split("\t")
            if len(parts) != 8:
                raise ValueError(f"{context}: expected 8 fields, got {len(parts)}")
            rows.append([context, *parts])
    return rows


def validate(rows):
    if not rows:
        raise ValueError("dialogue source has no rows")
    contexts, seen = set(), set()
    for n, row in enumerate(rows, 2):
        if len(row) != len(FIELDS):
            raise ValueError(f"row {n}: expected {len(FIELDS)} columns, got {len(row)}")
        context, scene, tone, player, weight, cooldown, pick, needs, lines = row
        if not re.fullmatch(r"[a-z_]+\|[a-z_]+", context) or context.split("|")[1] not in KINDS:
            raise ValueError(f"row {n}: invalid context: {context}")
        if not re.fullmatch(r"[A-Za-z0-9_]+", scene) or tone not in TONES or player not in {"J", "L", "any"}:
            raise ValueError(f"row {n}: invalid scene, tone or player")
        if not re.fullmatch(r"[0-9]+", weight) or not re.fullmatch(r"[0-9]+", cooldown) or pick not in {"", "k"}:
            raise ValueError(f"row {n}: invalid weight, cooldown or pick flag")
        if (context, scene, tone, player) in seen:
            raise ValueError(f"row {n}: duplicate scene, tone and player in {context}: {scene}")
        seen.add((context, scene, tone, player))
        if needs:
            for word in needs.split(","):
                match = NEED.fullmatch(word)
                if not match or match.group(2) not in NEEDS:
                    raise ValueError(f"row {n}: unknown condition: {word}")
                name, operator, value = match.group(2), match.group(3), match.group(5)
                if (name in WITH_VALUE) != (value is not None) or (name in WITH_VALUE and operator):
                    raise ValueError(f"row {n}: invalid condition value: {word}")
        if not lines:
            raise ValueError(f"row {n}: scene has no lines")
        for line in lines.split(";"):
            match = LINE.fullmatch(line)
            if not match or any(int(v) <= 0 for v in match.group(4).split(",")):
                raise ValueError(f"row {n}: invalid speech line: {line}")
        contexts.add(context)
    return contexts


def read_source(path):
    with path.open(encoding="utf-8", newline="") as source:
        reader = csv.reader(source, delimiter="\t", strict=True)
        if next(reader, None) != list(FIELDS):
            raise ValueError("dialogue TSV header does not match the expected columns")
        rows = list(reader)
    validate(rows)
    return rows


def render_source(rows):
    from io import StringIO
    output = StringIO(newline="")
    writer = csv.writer(output, delimiter="\t", lineterminator="\n")
    writer.writerow(FIELDS)
    writer.writerows(rows)
    return output.getvalue().encode("utf-8")


def render_runtime(rows):
    validate(rows)
    groups = {}
    for row in rows:
        groups.setdefault(row[0], []).append("\t".join(row[1:]))
    lines = [HEADER.rstrip("\n"), "return {"]
    for context, group in groups.items():
        lines.append(f'["{context}"] = "{escape(chr(10).join(group))}",')
    lines.append("}")
    return ("\n".join(lines) + "\n").encode("utf-8")


def write(path, data):
    if path.is_file() and path.read_bytes() == data:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.is_file() and (getattr(path.stat(), "st_file_attributes", 0) & 1 or not path.stat().st_mode & 0o200):
        path.chmod(path.stat().st_mode | 0o200)
    path.write_bytes(data)


def check(source=SOURCE, output=OUTPUT):
    rows = read_source(source)
    if not output.is_file() or output.read_bytes() != render_runtime(rows):
        raise ValueError("dialogue runtime differs; run python scripts/make_scenes.py")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--check", action="store_true", help="verify TSV and generated Luau are in sync")
    action.add_argument("--import-runtime", action="store_true", help="explicitly import upstream Luau into TSV, replacing local edits")
    args = parser.parse_args()
    try:
        if args.import_runtime:
            rows = parse_runtime(OUTPUT.read_bytes())
            validate(rows)
            write(SOURCE, render_source(rows))
        elif args.check:
            check()
        else:
            write(OUTPUT, render_runtime(read_source(SOURCE)))
    except (OSError, ValueError, csv.Error) as error:
        parser.exit(1, f"error: {error}\n")
    if not args.check:
        print(f"{len(read_source(SOURCE))} dialogue rows")


if __name__ == "__main__":
    main()
