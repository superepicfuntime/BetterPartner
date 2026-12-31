"""Generate src/runtime/better_partner.luau from src/better_partner.luau."""
import argparse
import pathlib
import re


ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "src" / "better_partner.luau"
OUTPUT = ROOT / "src" / "runtime" / "better_partner.luau"
DEFAULT_MAX_SOURCE_BYTES = 256 * 1024
MAX_SOURCE_BYTES = 1024 * 1024


def strip_source(source, max_source_bytes=DEFAULT_MAX_SOURCE_BYTES, keep_comments=False):
    source = source.replace("\r\n", "\n")
    if not 4 * 1024 <= max_source_bytes <= MAX_SOURCE_BYTES:
        raise ValueError("VISE max_source_bytes must be between 4096 and 1048576")
    if keep_comments:
        data = source.encode("utf-8")
        if len(data) > max_source_bytes:
            raise ValueError(f"runtime entrypoint exceeds VISE's configured limit: {len(data)} bytes")
        return data
    if "--[[" in source or "--[=" in source:
        raise ValueError("a comment over several lines")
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
    if len(data) > max_source_bytes:
        raise ValueError(f"runtime entrypoint exceeds VISE's configured limit: {len(data)} bytes")
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the runtime matches generated source")
    parser.add_argument("--keep-comments", action="store_true", help="copy the full source; requires a sufficient VISE limit")
    parser.add_argument("--max-source-bytes", type=int, default=DEFAULT_MAX_SOURCE_BYTES,
                        help="VISE source limit in bytes (default: 262144; maximum: 1048576)")
    args = parser.parse_args()
    data = strip_source(SOURCE.read_bytes().decode("utf-8"), args.max_source_bytes, args.keep_comments)
    if args.check:
        if not OUTPUT.is_file() or OUTPUT.read_bytes() != data:
            parser.exit(1, "runtime entrypoint differs; run python scripts/strip_comments.py\n")
    else:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        if not OUTPUT.exists() or OUTPUT.read_bytes() != data:
            mode = OUTPUT.stat().st_mode if OUTPUT.exists() else None
            readonly = mode is not None and (getattr(OUTPUT.stat(), "st_file_attributes", 0) & 1 or not mode & 0o200)
            if readonly:
                OUTPUT.chmod(mode | 0o200)
            try:
                OUTPUT.write_bytes(data)
            finally:
                if readonly:
                    OUTPUT.chmod(mode)
    print(len(data), "bytes")


if __name__ == "__main__":
    main()
