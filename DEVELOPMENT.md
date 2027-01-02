# Development

Better Partner is a Luau mod for VISE 0.9.7 and GTA VI build 1.0.2.1. This
checkout includes the runtime package, commented source for the main entrypoint,
authored modules and icons, focused tests, and an optional native adapter. An
optional VISE source patch is also retained separately. Python 3 is used for
package validation and staging; a compiler is needed only for the adapter.

This checkout is an independent GitHub fork of
[silvereyes/better-partner on GitLab](https://gitlab.com/silvereyes/better-partner).
The GitHub repository is [superepicfuntime/BetterPartner](https://github.com/superepicfuntime/BetterPartner).
Its `main` branch retains the upstream history; `origin` is GitHub and
`upstream` is GitLab.

## Watching upstream

The [GitHub workflow](.github/workflows/upstream-watch.yml) checks GitLab `main`
every Monday at 12:17 UTC, on pushes to GitHub `main`, and on manual dispatch.
It opens or updates one [GitHub issue](https://github.com/superepicfuntime/BetterPartner/issues)
when upstream commits are missing; it closes an open reminder when `main`
contains the upstream tip. It never merges automatically. Closing a reminder
suppresses it for that exact upstream commit; a later commit reopens it.
GitHub can disable scheduled workflows after 60 days of repository inactivity;
use **Actions > Watch GitLab upstream > Run workflow** to re-enable it.

To check locally without touching GitHub issues:

```powershell
python scripts/check_upstream.py --dry-run
python -m unittest discover -s tests -p upstream_test.py
```

## Layout

| Path | Purpose |
| --- | --- |
| `src/better_partner.luau` | Commented source for the main mod entrypoint. |
| `src/lib/partner_*.luau` | Authored runtime modules: routing, loot, cars, sales, deliveries, partner interactions, drawing and text. |
| `config/BetterPartner.ini` | Canonical INI defaults and descriptions. |
| `src/lib/partner_config.luau` | Generated runtime defaults; `release/scripts/lib/partner_config.luau` is rebuilt from the live INI on staging. |
| `release/plugins/BetterPartner.ini` | Pre-generated editable INI beside the adapter; preserved on live refresh unless `--reset-config` is passed. |
| `release/plugins/BetterPartner.asi` | Optional native adapter that watches the INI and publishes changes to the Luau mod. |
| `src/lib/partner_settings.luau` | Settings logic and VISE menu overrides. |
| `src/lib/partner_wheel_font.luau` | Waits for VISE's game font and provides a timed fallback for the wheel. |
| `src/runtime/better_partner.luau` | Compact runtime entrypoint; kept separately because the commented source exceeds VISE's size limit. |
| `assets/` | Three base images and selectable atlas variants in `alternates/`. |
| `docs/` | Supplementary guides and the [documentation index](docs/README.md). |
| `scripts/package.py` | Utility for staging the release and building a ZIP archive. |
| `src/data/partner_talk_scenes.tsv` | Editable dialogue rows; regenerated Luau is `src/lib/partner_talk_scenes.luau`. |
| `scripts/make_scenes.py` | Rebuilt dialogue generator; reproduces upstream's generated module byte-for-byte. |
| `tests/` | Focused Luau tests, Python package/tool tests and native adapter tests. |
| `vmod.json` | Managed-package metadata: ID, name, version, maintainer, minimum VISE version and package dependencies. |
| `release/` | Ignored staging and live deploy directory: `scripts/`, `plugins/` and generated `vmod.json` at its root. |
| `build/` | Ignored, generated ZIP artifacts. |
| `vise-patch/` | Optional source patch for VISE 0.9.7 and its separate MIT license; not needed by the mod. |

The current entrypoint follows the existing Luau style: tabs in the main file,
`snake_case` file and module names, and descriptive local functions. Keep
changes local to the module that owns the behavior. The VISE loader and drawing
library are external: `menu_bridge`, `ui_kit_draw`, and `ui_kit_font` are
required but are not `vmod.json` dependencies: VISE ships them as libraries,
not separate managed mod IDs. Do not bundle them.

## Editing and synchronization

Edit `src/better_partner.luau` for main-entrypoint changes, then run
`python scripts/strip_comments.py` to regenerate `src/runtime/better_partner.luau`.
The tool keeps the first 150 lines and removes later comments to stay below
VISE's stock 256 KiB limit. Use `python scripts/strip_comments.py --check` to verify
the runtime is current; packaging checks it too. The runtime is the file VISE
loads, so do not edit it independently. Keep the version and credit headers
aligned when editing the source.

Stock VISE 0.9.7 supports `max_source_bytes = 1048576` (1 MiB) in `[luau]`
or `[vise]` in the runner's `vise.ini`. The default is 262144 bytes; it
applies to each top-level script and each `require()` module. It is distinct
from `max_memory_bytes`, which controls VM memory. Restart VISE after changing
its INI. The shipped runtime stays below the stock default so ordinary installs
do not need a VISE setting.

The native adapter also raises the runner's global `max_source_bytes` to
1048576 when `raise_vise_source_limit = true` (the shipped default). It writes
the runner `vise.ini`, not `plugins/BetterPartner.ini`; it preserves existing
values at or above the target, backs up once to `vise.ini.betterpartner.bak`,
and uses an atomic replacement. VISE reads the limit when the Luau plugin
starts, so the first launch can still use the old limit. Pre-set the value
manually to avoid that, or set `raise_vise_source_limit = false` to opt out.
The ASI logs failures and leaves locked/read-only files unchanged.
When it changes the file, it emits a change ID with the config event. The
Luau mod shows a VISE toast, stock hint, or subtitle once, and stores that ID
to avoid repeats on mod reload. `vise_ini_notice` and the master `prompts`
setting can suppress it. **Preview restart notice** in the VISE menu uses the
same UI path without changing `vise.ini` or acknowledging a real change.

To keep comments in the runtime for local debugging, explicitly opt in:

```powershell
python scripts/strip_comments.py --keep-comments --max-source-bytes 1048576
python scripts/package.py --stage --max-source-bytes 1048576
```

Use `--keep-comments --max-source-bytes 1048576` with `--check` to verify that
mode. Run `python scripts/strip_comments.py` again to restore the stock-safe
stripped runtime before publishing. Splitting independent logic into
`scripts/lib/` modules is another stock-safe option; it does not require a
larger limit for the main script.

Edit modules under `src/lib/` and icons under `assets/`; run
`python scripts/package.py --stage` to refresh their byte-identical VISE runtime
copies under `release/scripts/`. The script also checks entrypoint headers and
size. This directory is also the live deploy target for in-game testing. Refresh
it before handing off changes for the user to test; the game picks up updates
when the user clicks the deploy button. `partner_texts.luau` holds the English
wheel text and game-choice recognition; `partner_notices.luau` holds English
notices. The mod does not support other languages. `partner_talk_scenes.luau`
is generated from the editable TSV by `scripts/make_scenes.py`. The original
generator and inputs were not published upstream; this tool imports the
existing generated data without assuming their original format. The TSV
contains speech hashes and variation numbers only, not spoken text or audio.
Stock VISE does not expose arbitrary INI-file reads to Luau. The optional
adapter watches the INI directory with Windows file notifications and reads
the INI every two seconds as a fallback. It waits 100 ms after the last
notification to avoid intermediate writes, including at a fallback boundary,
and emits a VISE event only when content changes; missing and empty files
remain distinguishable. The packager
also imports it into a generated Luau module as a fallback. VISE's persisted
menu overrides still take precedence; see
[Prompts and SMS](README.md#prompts-and-sms).
Run `python scripts/package.py --generate-config` after editing the canonical
INI to regenerate the source module. `--check` verifies it is current.
`--stage` includes the INI in `release/`, preserves live edits and imports them
into `release/scripts/lib/partner_config.luau`; `--stage --reset-config`
restores the shipped defaults. Older live Luau configs are migrated to INI
while preserving their boolean edits.

To edit dialogue data, edit `src/data/partner_talk_scenes.tsv`, then run
`python scripts/make_scenes.py`. Run `python scripts/make_scenes.py --check`
to verify it; packaging checks it too. The TSV has one row per scene
variant: `context`, `id`, `tone`, `player`, `weight`, `cooldown`, `pick`,
`needs`, and `lines`. Keep context and row order; multiple rows can share an ID
for different contexts, tones or players. `p` is the player and `b` is the
partner; `J`/`L` select Jason/Lucia; a line looks like `pL32AC18A8:2,3`.
Use `--import-runtime` only to explicitly import upstream-generated Luau back
into the TSV: it replaces local TSV edits. The default command writes Luau from
TSV and does not change the current dialogue.

The non-boolean settings are `debug_level` and `wheel_icon_style`.
`debug_level` accepts `off` (default), `errors`, or `verbose`; `0`, `1`, and
`2` are aliases. `wheel_icon_style` accepts `upstream-original` (default),
`default` (the fork's existing atlas), `native-muted`, and `native-neutral`.
Both are parsed by the packager and native adapter, and can be changed live
or cycled in the VISE menu. The diagnostics are log-only and independent of
`prompts`; preserve that behavior when adding new failure paths.

Build the adapter with Windows, CMake 3.24+, Ninja, MSVC and the VISE SDK:

```powershell
cmake -S . -B build -G Ninja "-DVISE_SDK_INCLUDE_DIR=<path to VISE sdk\include>"
cmake --build build --config Release
ctest --test-dir build --output-on-failure
python scripts/package.py --stage --require-adapter
```

The adapter is staged when `build/dist/BetterPartner.asi` exists.
`--require-adapter` fails explicitly if it is not available. The Luau mod
still works without it using the generated defaults and menu overrides.

## Validation

GitHub [CI](.github/workflows/ci.yml) runs on pushes and pull requests. It runs
the Python tests and package checks on Ubuntu, then builds and tests the native
adapter on Windows and runs the focused Luau suite with the official VISE
0.9.7 SDK. The SDK ZIP is pinned by SHA-256; its offline runner, libraries and
native profile are supplied by VISE, not bundled in this repository. The
workflow also builds a ZIP containing the adapter; it does not publish a
release. Run it manually from **Actions > CI > Run workflow** if needed.

Use Python 3 for a quick manifest and runtime check from the repository root:

```powershell
python scripts/package.py --check
python scripts/strip_comments.py --check
python -m unittest discover -s tests -p "*_test.py"
```

The test command uses VISE's external `vise-mod-test` executable, VISE's
libraries and the native profile for GTA VI build 1.0.2.1. This checkout does
not include them. To avoid modifying your VISE installation, first copy VISE's
three required libraries, the SDK's `vise_test.luau` helper and the mod's
`src/lib` files into a temporary directory. From the repository root in
PowerShell (use the SDK's `bin/` executable path if it is not on `PATH`):

```powershell
$vise = '<path to VISE>'
$lib = Join-Path $env:TEMP 'better-partner-test-lib'
New-Item -ItemType Directory -Force $lib | Out-Null
Copy-Item "$vise/scripts/lib/*" $lib
Copy-Item src/lib/*.luau $lib
python scripts/package.py --stage
& "$vise/bin/vise-mod-test.exe" release/scripts --tests tests --lib $lib --natives "$vise/profiles/natives.1.0.2.1.json" --seconds 300
```

The tests cover call retries and signatures, fallback car selection, partner
return and bag behavior, loot routing, sale stop handling, seat swapping,
configuration, diagnostics and wheel font loading. The Python tests cover packaging, hashes,
deterministic archives, version validation, dialogue generation and upstream
monitoring. They do not replace an offline in-game check. If changing
behavior, test the affected orders in offline story mode on a backed-up save,
with stock VISE 0.9.7 as the baseline. The patch is optional; document when a
feature needs it. See [Stock VISE and the optional patch](docs/stock-vise.md).

## Releases

Use Semantic Versioning and retain prerelease suffixes for alpha, beta or
release candidates in project history. VISE's `.vmod` format accepts dotted
numeric versions only; the original `0.1.0-alpha.1` history is retained.
Keep [vmod.json](vmod.json) and both entrypoint version headers aligned and
record user-facing changes in [CHANGELOG.md](CHANGELOG.md). Obtain maintainer
approval before publishing. GitHub tags use `v<version>` (for example,
`v1.0.1`); the managed manifest uses the numeric version without `v`.

```powershell
python scripts/package.py
```

The default output is `build/BetterPartner-1.0.1-GTA-VI-1.0.2.1.zip`;
use `--output <path>` to override it. The archive is outside `release/` so it
cannot include itself. `release/` is the staging root: `scripts/`, `plugins/`
and `vmod.json` are archive top-level entries (no enclosing folder).
`python scripts/package.py --stage` stages without building; `--sync`
is an alias. The checkout's root `vmod.json` omits `files`: staging computes
SHA-256 hashes and embeds them in `release/vmod.json`. The archive contains
exactly the staged contents and excludes tooling, source, tests, VISE's own
libraries and the optional patch. The archive is deterministic.

For manual installation, extract the ZIP and copy its `scripts/` contents
into VISE's `scripts/` directory and its `plugins/` contents into VISE's
`plugins/` directory. VISE's managed CLI requires a `.vmod`
extension; rename the ZIP to `.vmod` before using `mod install`, or explicitly
run `python scripts/package.py --output <path.vmod>` to generate that name.
Stock VISE 0.9.7 manual installation remains supported. The mod stays under
[GPL-3.0-or-later](LICENSE); see [Credits](CREDITS.md) for attribution and the
optional VISE patch's separate [license](vise-patch/LICENSE).

For a GitHub release, build and test the optional adapter first, then package
with `python scripts/package.py --require-adapter`. Attach both the default ZIP
and a `.vmod` copy for VISE's managed CLI. Do not include the optional VISE
source patch in either archive.
