# Roadmap

## Active milestones/issues

No active milestone is recorded. Ongoing verification work is listed below.

## Later milestones

- [ ] Verify stock VISE behavior in-game: sale bank entry and wheel fallback,
  loot-display lights, weapon handover, hostage watching, and the opt-in
  separate SMS contact. See [Stock VISE and the optional patch](docs/stock-vise.md).
- [ ] Compare the wheel atlas styles in-game, including `upstream-original`
  and the fork's `default` atlas. See the [wheel design guide](docs/wheel-design.md).
- [ ] Check that the first wheel opening uses VISE's game font when available,
  including immediately after mod reload; confirm that the fallback remains
  usable when the font is unavailable.

## Testing deployments

- Use [Moonpool Mod Manager](docs/MOONPOOL.md) to deploy development builds.
  The target display name is **~ Better Partner Dev**. Confirm its exact ID,
  version and active profile in Moonpool before staging or deploying.
- If **Better Partner** is enabled and linked to this Git repository, switch
  it out before enabling **~ Better Partner Dev**; do not leave both enabled.
  Verify the resulting deployment in Moonpool. Keep this as a conditional
  switch, not a standing instruction to disable unrelated mods.

The fork's issue tracker is [GitHub Issues](https://github.com/superepicfuntime/BetterPartner/issues).

## Completed

- The original public release is recorded in [CHANGELOG.md](CHANGELOG.md).
- Supplementary guides are indexed in [docs/README.md](docs/README.md).
- [x] Set the release convention to `v<version>` and documented ZIP and
  `.vmod` artifact naming for v1.0.0.
- [x] Normalized project documentation, metadata and package layout; retained
  credit for silvereyes and documented SuperEpicFuntime as maintainer.
- [x] Investigated stock VISE workarounds and the optional patch; documented
  decisions and risks in [docs/INVESTIGATIONS.md](docs/INVESTIGATIONS.md).
- [x] Added buyer information to the existing stock sale notification and
  documented other safe alternatives and their limits.
- [x] Investigated stock native and generic SMS alternatives again; documented
  their boundaries and added explicit wheel guidance to stock sale notifications.
- [x] Added configurable prompts, stock loot diagnostics and display notices,
  an opt-in separate SMS contact, and offline stock checks for weapon and
  hostage behavior. In-game verification remains listed above.
- [x] Recovered the original comment stripper and wired it to the runtime
  path, with a reproducible check; see [Development](DEVELOPMENT.md).
- [x] Documented stock VISE's configurable source limit and added opt-in
  tooling for full-comment runtime generation and larger validation limits.
- [x] Added a native adapter that raises VISE's global Luau source limit by
  default, backs up `vise.ini`, and reports changes through a VISE notice.
- [x] Added configurable diagnostics, an in-game restart notice preview and
  GitHub CI for Python, native adapter and focused VISE tests.
- [x] Added a weekly GitHub check for GitLab upstream changes and a
  deduplicated issue reminder; upstream merges remain manual.
- [x] Rebuilt `make_scenes.py` and recovered editable TSV from the generated
  dialogue; the generated Luau remains byte-identical to upstream.
- [x] Tuned wheel rendering to preserve the native character switch and
  added live-selectable icon styles, with the upstream original art as default.
- [x] Added idle polling for VISE's game font and a bounded fallback for
  first-open wheel labels and controller glyphs.
- [x] Added Windows file notifications to the INI adapter with periodic reads
  as a fallback; it still applies valid settings live.
