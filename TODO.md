# Roadmap

## Active milestones/issues

No active milestones are recorded.

## Later milestones

- [ ] Recover or replace `make_scenes.py` and its inputs if generated dialogue
  data needs to change. The current checkout has only the generated data under
  `src/lib/partner_talk_scenes.luau`.
- [ ] Confirm the release tag convention and artifact naming before the next
  release. The fork's issue tracker is
  [GitHub Issues](https://github.com/superepicfuntime/BetterPartner/issues).
- [ ] Verify stock VISE behavior in-game: sale bank entry and wheel fallback,
  loot-display lights, weapon handover and hostage watching. See the
  [optional patch investigation](docs/INVESTIGATIONS.md).

## Completed

- The original public release is recorded in [CHANGELOG.md](CHANGELOG.md).
- Supplementary guides are indexed in [docs/README.md](docs/README.md).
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
- [x] Added a weekly GitHub check for GitLab upstream changes and a
  deduplicated issue reminder; upstream merges remain manual.
