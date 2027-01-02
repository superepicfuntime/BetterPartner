# Changelog

## Unreleased

- No unreleased changes yet.

## 1.0.1 - 2027-01-02

- Add Windows file notifications to the native INI adapter, with a two-second
  periodic read as a fallback for missed or unavailable notifications and a
  100 ms settle time to avoid intermediate editor writes, including when a
  fallback read coincides with a notification.
- Distinguish a missing INI from an empty one and cap reads at 16 KiB plus
  one byte to detect oversized files without reading the remainder.
- Document the Moonpool development deployment workflow and the dev mod
  display name.

## 1.0.0 - 2027-01-01

- Document SuperEpicFuntime as the maintainer and retain credit for original
  author silvereyes; add contributor, development, and roadmap guides.
- Introduce VISE managed-mod metadata and deterministic packaging for this
  release. The main mod remains Luau; stock VISE manual installation is still
  supported. The native adapter version tracks the same manifest.
- Organize authored modules and icons under `src/lib/` and `assets/`, with
  synchronized copies in VISE's required layout under `release/scripts/`.
- Publishable builds use a `.zip` archive of `release/`, with `vmod.json`,
  `scripts/` and `plugins/` at its root; VISE's managed CLI requires renaming
  it to `.vmod`.
- Remove French support, including the language toggle and French game-choice
  recognition and leftover French controller labels. The mod now uses English
  text and requires the game in English.
- Skip unavailable optional VISE loot and story-thread natives without calling
  them; stock cleanup and sale notifications remain in place.
- Show the known buyer in the partner's sale notification on stock VISE, where
  the bank entry itself cannot show a buyer name.
- Point stock sale notifications to **Meet up** on the wheel when the partner's
  conversation cannot take a reply.
- Add configurable mod prompts, opt-in stock loot diagnostics, a jewelry
  display-emptied notice, and an opt-in separate Better Partner SMS contact
  when the original partner conversation cannot take a reply.
- Include a pre-generated editable `plugins/BetterPartner.ini` in the release;
  staging imports it into the runtime config while preserving live edits.
- Add an optional native config adapter that watches the INI live and publishes
  changes to the Luau mod without restarting it.
- Restore the original comment-stripping workflow and verify the runtime
  entrypoint is generated from source during packaging checks.
- Document stock VISE's configurable source-size limit and add opt-in tooling
  for full-comment runtimes without changing the stock-safe release default.
- The ASI now raises VISE's global source limit to 1 MiB by default, with an
  opt-out, backup and documented first-launch/restart behavior.
- Add a weekly GitHub check for GitLab upstream changes, with a single issue
  reminder and no automatic merges.
- Add GitHub CI for Python packaging checks, the Windows adapter, and the
  focused Luau suite against the official VISE 0.9.7 SDK.
- Add opt-in `debug_level` logging for order failures and native errors, plus
  verbose order stages and retries; it is configurable live and in the VISE menu.
- Show a configurable VISE in-game restart notice when the adapter changes
  `vise.ini`, using VISE's existing popup, hint, or subtitle UI; add a menu
  preview that does not change the file or acknowledge a real change.
- Rebuild `make_scenes.py` from the existing dialogue data with editable TSV
  and byte-identical runtime generation; no spoken lines are changed.
- Reduce the partner wheel ring tint and remove fullscreen dimming so the
  native character switch stays undimmed; document the visual design guide.
- Further tune wheel parity toward native visuals by darkening/subduing the
  ring connectors, lightening tile fills and borders, reducing center shadow,
  and using a white/grey center title hierarchy.
- Add selectable sprite-sheet variants under `assets/alternates/`: the
  preserved upstream originals and two graded versions of the fork's art.
- Add `wheel_icon_style` (`default`, `native-muted`, `native-neutral`,
  `upstream-original`) in INI and the VISE menu, with live style switching
  when the native adapter is present; use the upstream original art by default.
- Prewarm VISE's game font while idle. On the first wheel opening, wait up to
  five seconds for labels and button glyphs while keeping the wheel art visible;
  use the kit fallback if the game font is unavailable.

## 0.1.0-alpha.1

First public version by silvereyes. Since the last private build:

- A car sale is paid with the original VISE too. Before, the car would have gone without the money.
- A sold car is only taken away when the bank can take the money; if the bank stops answering, no other sale is accepted.
- A sale is paid before the mod is reloaded.
- A game call that is refused once is tried again later, instead of staying off until the game is restarted.
- The marks of a PlayStation controller.
- During a mission the wheel says so, instead of "no car around".
- Taking back a bag you gave: it is set down, then picked up. Before, nothing happened when your partner had only one.
- "Follow me by car" finds a car nearby even when you aim at none.
- A partner who drives in circles in a closed yard goes round by the road.
- Getting in a car calls your partner back while they are still looking the shop over, too.
- "Take out" (order `kill`) ends once the target is knocked out. Its button is gone: the game never showed it, and it could take the place of the game's own "Rob".
- "Drive to the fence": a bag on your partner's shoulder goes in the boot first. The game keeps its own choice greyed out otherwise, and the order used to end without a word.
- "Drive to the fence" asks the game again when its choice is not ready yet.
- "Drive to the fence" keeps the car until you are together again. A car of the street used to vanish on the way, and your partner could not come back.
- Getting in a car far from your partner: they stood still for two minutes before coming. They now come at once.
- "Car to sell": a drive with many stops (crossings, lights) is no longer given up while your partner still gets closer, and they wait up to four minutes in a queue.
