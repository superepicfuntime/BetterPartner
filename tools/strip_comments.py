"""python tools/strip_comments.py : makes scripts/better_partner.luau from src/better_partner.luau.

VISE reads at most 256 KiB per script, so the comments stay in src. The first 150 lines (header, settings) keep theirs.
"""
import pathlib, re

root = pathlib.Path(__file__).resolve().parent.parent
source = (root / "src" / "better_partner.luau").read_bytes().decode("utf-8").replace("\r\n", "\n")
assert "--[[" not in source and "--[=" not in source, "a comment over several lines"
out = []
for n, line in enumerate(source.split("\n")):
    if n >= 150:
        if line.lstrip().startswith("--") and not line.lstrip().startswith("--!"):
            continue
        m = re.match(r"""^((?:[^"'`]|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*')*?)\s+-- [^"'`]*$""", line)
        if m and m[1].strip():
            line = m[1]
    out.append(line)
data = "\n".join(out).encode("utf-8")
assert len(data) < 256 * 1024, len(data)
(root / "scripts" / "better_partner.luau").write_bytes(data)
print(len(data), "bytes")
