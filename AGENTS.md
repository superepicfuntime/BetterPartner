# Agent guide

## Workflow

- Read [Development](DEVELOPMENT.md) before changing code, running tests, or
  packaging. The [documentation index](docs/README.md) links project guides.
- Follow [Moonpool Mod Manager instructions](docs/MOONPOOL.md) for staging,
  deploying, or switching test versions; see [Testing deployments](TODO.md#testing-deployments).
- Keep `src/runtime/better_partner.luau` and `src/better_partner.luau`
  aligned for behavior changes. Run `python scripts/strip_comments.py` after
  editing the source; `--check` verifies the generated runtime.
- `src/lib/` and `assets/` own the runtime modules and icons; run
  `python scripts/package.py --stage` to refresh `release/`. It is also the
  live deploy directory: refresh it before asking the user to test in-game;
  the game picks up updates when the user clicks the deploy button. Keep
  `scripts/` utility tooling out of the release.
- Keep [vmod.json](vmod.json) as the package metadata source and run
  `python -m unittest discover -s tests -p package_test.py` for packaging changes.
- Run the focused VISE tests when the tool is available; state what could not
  run. Do not claim in-game behavior has been verified without a game run.
- Update [README.md](README.md) for user-facing changes,
  [CHANGELOG.md](CHANGELOG.md) for notable changes, and
  [TODO.md](TODO.md) when planned work changes.

## Project rules

- Preserve the original author, **silvereyes**, in [Credits](CREDITS.md).
  The current maintainer is **SuperEpicFuntime**.
- Keep the mod under [GPL-3.0-or-later](LICENSE); `vise-patch/` is an
  independent VISE patch under its own [MIT license](vise-patch/LICENSE).
- Do not require the optional VISE patch for the mod. Preserve stock VISE
  compatibility and explicitly document optional native behavior.
- This is an offline, single-player mod. Do not add game binaries, assets, or
  sounds to the repository; spoken lines are referenced by game IDs.
- Do not publish releases without maintainer approval.
