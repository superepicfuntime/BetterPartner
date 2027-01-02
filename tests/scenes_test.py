import hashlib
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location("better_partner_scenes", ROOT / "scripts/make_scenes.py")
scenes = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = scenes
SPEC.loader.exec_module(scenes)


class ScenesTest(unittest.TestCase):
    def test_recovered_tsv_reproduces_upstream_bytes(self):
        rows = scenes.read_source(scenes.SOURCE)
        self.assertEqual(len(rows), 1458)
        self.assertEqual(len(scenes.validate(rows)), 84)
        self.assertEqual(len({row[1] for row in rows}), 908)
        self.assertEqual(scenes.render_runtime(rows), scenes.OUTPUT.read_bytes())
        self.assertEqual(hashlib.sha1(b"blob " + str(len(scenes.OUTPUT.read_bytes())).encode() + b"\0" +
                                     scenes.OUTPUT.read_bytes()).hexdigest(), "406b56eea8d6a87da2fa00797e915c819b2d366c")
        self.assertEqual(scenes.parse_runtime(scenes.OUTPUT.read_bytes()), rows)
        self.assertEqual(scenes.render_source(rows), scenes.SOURCE.read_bytes())

    def test_import_check_and_generation_work_with_temporary_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source, output = root / "scenes.tsv", root / "scenes.luau"
            rows = scenes.parse_runtime(scenes.OUTPUT.read_bytes())
            source.write_bytes(scenes.render_source(rows))
            output.write_bytes(scenes.render_runtime(rows))
            scenes.check(source, output)
            output.write_bytes(b"stale")
            with self.assertRaisesRegex(ValueError, "runtime differs"):
                scenes.check(source, output)
            scenes.write(output, scenes.render_runtime(scenes.read_source(source)))
            scenes.check(source, output)

    def test_rejects_invalid_structure_without_rewriting(self):
        row = ["loot|order", "g999", "calm", "L", "5", "120", "", "police>=2", "pL32AC18A8:1,2;bJ1FDB06E6:1"]
        scenes.validate([row])
        for index, invalid in ((0, "loot|bogus"), (2, "invalid"), (3, "X"), (4, "-1"), (6, "yes"),
                               (7, "unknown"), (7, "police:2"), (8, "pL32AC18A8:0"), (8, "xL32AC18A8:1")):
            changed = row.copy()
            changed[index] = invalid
            with self.subTest(index=index, invalid=invalid), self.assertRaises(ValueError):
                scenes.validate([changed])
        with self.assertRaisesRegex(ValueError, "duplicate"):
            scenes.validate([row, row.copy()])
        with self.assertRaisesRegex(ValueError, "unknown Luau escape"):
            scenes.unescape(r"bad\q")

    def test_keeps_context_order_and_repeated_ids_in_other_contexts(self):
        base = ["loot|order", "g001", "calm", "L", "5", "120", "", "", "pL32AC18A8:1"]
        second = base.copy()
        second[2] = "intense"
        third = base.copy()
        third[0] = "loot|answer"
        rows = [base, second, third]
        encoded = scenes.render_runtime(rows)
        self.assertEqual(scenes.parse_runtime(encoded), rows)
        self.assertEqual([row[0] for row in rows], ["loot|order", "loot|order", "loot|answer"])


if __name__ == "__main__":
    unittest.main()
