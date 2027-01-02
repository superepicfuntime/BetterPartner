# Partner wheel design guide

The mod wheel should feel like GTA VI's native weapon-selection wheel, not a
separate HUD theme. The latest maintainer captures are matched-scene pasted
previews for selected states and an unselected mod state. Earlier captures are
kept for history. Compare shapes and relative contrast, not exact pixels or
scene colors. The native screenshots are visual references only; do not copy
or bundle game artwork.

## Current reference captures

| Reference | Capture | What to inspect |
| --- | --- | --- |
| Latest mod wheel (unselected, pasted preview) | `image-1798746852118.png` / `Pasted Image.png`; SHA-256 `315089a6876bd6bb4ffce4be4a8ca7217f1d2b0db736bf14cf737206ca837b25`; 1365 x 768 | Mod wheel with no tile selected, `PICK AN ORDER`, `JASON IS NOT HERE`, and the native character-switch hint/portraits still visible. |
| Latest native wheel (right selected, pasted preview) | `image-1798746859581.png` / `Pasted Image 2.png`; SHA-256 `1adf4d044ada110607b3512094672f355acf8a4b019546c56b97a8fd85be3961`; 1365 x 768 | Native wheel with the right tile selected, `UNARMED / IN HAND`, thin dark connectors, pale tile fields, and a white selection border. |
| Latest mod wheel (top selected, pasted preview) | `image-1798746899432.png` / `Pasted Image 3.png`; SHA-256 `c1fa7833761c5c41338f4b8a535992cd3be226e9f94918c91621dc64578d5796`; 1365 x 768 | Mod wheel with top tile selected (`MEET UP / YOUR PARTNER`) to compare selected-state treatment directly. |
| Latest native wheel (top selected, pasted preview) | `image-1798746913964.png` / `Pasted Image 4.png`; SHA-256 `0b505822acdc3e365348282430669c57cc26bfeb9941a7cda57d1be2946dafaf`; 1365 x 768 | Native wheel with top tile selected (`DUKE 1922 / SIDEARM`) and full right-side weapon stats panel. |
| Previous mod wheel (pasted preview) | `image-1798694240677.png` / `Pasted Image.png`; SHA-256 `05995c2a935723fc89789354db44138ec2d049801778495a3ef3c57192a469bd`; 1365 x 768 | Earlier reference after the first tuning pass. |
| Previous native wheel (pasted preview) | `image-1798694243584.png` / `Pasted Image 2.png`; SHA-256 `fee1412b532e761e54bab5d44761631b2db03b104afa2c9dbb32cdd2e863b37c`; 1365 x 768 | Earlier native reference after the first tuning pass. |
| Previous full-res mod wheel | `image-1798693708393.png` / `Pasted Image.png`; SHA-256 `fc22351882386a70278072c8c70c0e2544635e5e81bac9e6195d3d485728b6c9`; 2560 x 1440 | Earlier full-resolution mod capture used for the previous tuning pass. Keep as a fallback visual baseline. |
| Previous full-res native wheel | `image-1798693720671.png` / `Pasted Image 2.png`; SHA-256 `ce6fac3391e82d49daba6331afa95b2853310ec5f1b82edba5ff479fb9f30c32`; 2560 x 1440 | Earlier full-resolution native reference with the right tile selected. |
| Earlier mod wheel | `image-1798692835824.png` / `Pasted Image.png`; SHA-256 `97eac2f425e4b2d6a3e8cb072d5d55b8b80692ec907a55ffd47082ebd64a47e8`; 1329 x 1095 | Earlier screenshot that prompted the dimming/ring changes; do not treat it as the current implementation. |
| Earlier native wheel | `image-1798692846783.png` / `Pasted Image 2.png`; SHA-256 `60021922a8a0482d0582c7300ce6c4c8a34f88d60588f5b0e4e2afbe7faf7849`; 1183 x 1023 | Earlier native reference, also with the right tile selected. |

The captures are maintainer-provided reference images, not repository assets.
The latest set includes a matched selected-state pair (top slot selected in
both wheels). The native wheel does not allow an unselected state; the mod
does not allow selecting an empty tile. These are accepted differences, as are
the distinct auxiliary HUDs (character switch vs. stats and money). The latest
attachments are previews; request full-resolution originals for final visual
sign-off if needed.

## Visual priorities

1. **Do not darken character selection.** The native character-switch choice
   and its hint/button are owned by the game. The mod must not add a
   fullscreen darkening layer, tint the switch, or cover it. The native
   interaction is handled as `switch` in `src/better_partner.luau`.
2. **Make the mod ring darker and quieter.** The native wheel has a subdued
   circular structure; the partner wheel's ring looked too light. Keep its
   geometry and thin, segmented strokes. It should guide the eye between tiles
   without becoming a bright outline or a solid halo.
3. **Keep the background transparent.** The mod previously had a fullscreen
   dark veil and stronger center shadow; the veil is removed and the shadow
   reduced. The mod does not request a wheel blur explicitly. The matched
   captures are close, but not proof of an exact scene match. Do not add a
   fullscreen blur or vignette or overwrite native post-effects speculatively.
4. **Match native hierarchy.** Use the same eight-position wheel, tile
   geometry, center text position, controller glyph placement and
   selected/unselected contrast. Keep the native white selection outline and a
   white/grey center title hierarchy; distinguish selection from disabled
   tiles.
5. **Preserve behavior and legibility.** All current labels, counters,
   shortcuts, game choices, disabled explanations, item pictures and controller
   input must still work. No asset redesign should obscure the native
   character-switch hint or change item/order semantics.

## Rendering and asset map

- `src/better_partner.luau`: `TILE_W`, `TILE_H`, `PLACES`, `RING`,
  `draw_tile()`, `draw_wheel()`, `draw_part()`, `draw_icon()`. The wheel is
  centered at `(screen_width / 2, screen_height / 2 - 11)`. Tiles are
  `190 x 121`; the eight slots are positioned relative to that center.
- The ring uses the selected signs atlas: `1712 x 800`, RGBA. Its crop is
  `x=960..1712`, `y=0..752`, drawn at `564 x 564`. The fork's texture has a
  low-opacity dark-grey stroke; upstream art has its own alpha. Do not
  brighten it to compensate for low opacity without testing tint and opacity
  together.
- The ring tint is currently `{66, 65, 72, 0.28}` in `RING`; it was
  `{90, 89, 94, 0.35}` in the previous pass and `{190, 188, 196, 0.4}`
  originally. The fullscreen tint was `{8, 7, 12, 0.38}` and is now removed.
  The central `soft` shape is `{8, 7, 12, 0.14}` in a tighter center area; it
  is not a fullscreen overlay. These values are tuning points, not claims of
  pixel-exact parity.
- Tiles use fill `{214, 211, 205}` at `0.13` normal, `0.07` disabled, and
  `0.2` selected; selected tiles add white `fade_down` at `0.48` (`0.28` when
  disabled), plus a `2.75`-px white frame with `3` px padding. Inner tile
  borders are black at `0.18` (`0.34` selected). Keep these distinct states.
- Icons are in a `5 x 5` atlas of `192 x 144` cells; marks occupy `60 x 60`
  cells at `y=736`. The ring occupies the right side of the same atlas.
  Keep all existing UVs, names and output dimensions; do not move/repack
  cells without changing the Luau coordinates too.
- `src/lib/partner_title.luau` draws the condensed title with a dark shadow.
  `src/lib/partner_pick.luau` draws controller glyphs, including keyboard
  fallback. Preserve them; do not replace with custom lettering.
  `src/lib/partner_wheel_font.luau` polls VISE while idle for its game font.
  If the wheel opens while that atlas is still loading, the geometry and art
  remain visible but wheel text and controller glyphs wait for it; after five
  seconds, or when VISE cannot provide the game atlas, the kit fallback stays
  available.
- The game already owns the character-switch entry. `note_slot()` leaves it
  untouched. `better_partner_badges.png` is not loaded by the wheel renderer;
  it is packaged for compatibility, but is not a ring or switch asset.
- Other authored sheets: `assets/better_partner_badges.png` is `800 x 160`
  RGBA (five `160 x 160` cells); `assets/better_partner_app.png` is
  `256 x 256` RGBA and is the phone icon. Neither is the wheel ring. Keep
  the scope on `better_partner_signs.png` unless another asset is justified.

## Alternate sprite-sheet variants

Alternates live in `assets/alternates/` with the same dimensions, cell geometry
and UV layout as their respective base sheets. The graded variants preserve
the fork atlas alpha; the upstream signs preserve their own source alpha:

- `better_partner_signs.native-muted.png` (`1712 x 800`, SHA-256
  `30de787f78df0b077cc853f1d99ed2b4bdf744229e77ed3927a259d5ed9b1237`)
- `better_partner_signs.native-neutral.png` (`1712 x 800`, SHA-256
  `3496318a36cfdb675ebf0e1526cc3c97267f7c921f5a15cd0c7940cd2000bd27`)
- `better_partner_signs.upstream-original.png` (`1712 x 800`, SHA-256
  `a6bbbab9c7501293038956f355732ca6a7db9d5bab304d10fc77aa4b0fb75db7`)
- `better_partner_badges.native-muted.png` (`800 x 160`, SHA-256
  `e99bad55409269c6f2aaf260bf81d6ff6950ee78f1d9879a77dce43a36c88123`)
- `better_partner_badges.native-neutral.png` (`800 x 160`, SHA-256
  `be497b119a119fa2188abfc71d9d1957b68671366a879248ea8253a43101260d`)
- `better_partner_badges.upstream-original.png` (`800 x 160`, SHA-256
  `5dbcf7e3b7e3651c4fbe5fd059d204dd718ead3f7a0b4946be879a9b387377dd`)

The runtime also supports `wheel_icon_style` (`default`, `native-muted`,
`native-neutral`, `upstream-original`) in `BetterPartner.ini` and in the VISE
menu. `upstream-original` is the shipped default; `default` remains available
to select the fork's existing atlas explicitly. With the native adapter,
switching styles applies live; without it, stage and reload. The menu changes
styles live with or without the adapter; an existing menu override takes
precedence over the INI until reset. The selector loads signs only; badge
variants are packaged alongside their corresponding signs, but are not drawn
by this wheel. No asset swapping is needed for A/B testing.

## Known native and mod behavior

- The mod opens from the game's own interaction list while D-pad right is
  held. `watch_menu()` polls the list; `note_slot()` recognizes `switch` and
  leaves that entry and its hint/button to the game. The mod hides or gives
  back only the interactions it replaces; don't suppress the switch or
  introduce a second character-switch button.
- The mod's wheel uses eight slots: top `split`, then clockwise `loot`,
  `bag`, `boot`, `drive`, `back`, `extra`, `mycar`. `back` can cycle to
  `follow`; `mycar` can cycle to `callcar`. The bag slot can cycle between
  bag/weapon handover entries. LT/RT cycle those entries; LB shortcuts loot
  and RS shortcuts `mycar`. These are functional mappings, not a request to
  redraw the native weapon categories.
- The right stick picks a slot: magnitude above `0.5` is required; the wheel
  clears the selection after `0.4 s` in the middle. Releasing D-pad right
  commits the pointed choice; releasing with no pick closes without choosing.
  The mod's opening fade is `0.12 s`. These are implementation facts, not
  native timings. The native wheel does not allow an unselected state; the
  mod does not allow selecting an empty tile. Keep these accepted differences.
- The mod temporarily suppresses look controls and lowers camera look
  sensitivity while open; it restores it on close. It deliberately leaves
  cover alone because it shares RB with the native switch. Keep camera and
  input restoration intact; do not use a visual fix to change input handling.
- The native weapon screenshot includes item-specific ammo bands and a
  `WEAPONS / ITEMS` header. The mod's dark bands are explanations for
  disabled/in-progress actions; they are not ammo and must remain legible.
  Do not remove them or fake native ammo counters on partner tiles. The two
  menus intentionally show different auxiliary information: the mod leaves the
  game-owned character switch visible; the native wheel shows stats and money.
- The native selected item in the latest reference is `UNARMED / IN HAND` on
  the right tile, with a white border and a light fill. The mod currently
  draws its selected frame `2.75` px thick, white, with a `fade_down` at
  `0.48` (`0.28` when disabled). Preserve a clear selected/disabled distinction.
- The game's native post-effects are not known to be the same as the mod's
  old fullscreen `Draw.rect`. The code only explicitly changes effects
  `0x7C3F462F` and `0x9BF22E99` for the fence/partner-away path, not normal
  wheel opening. The stock native profile also exposes camera motion-blur
  controls; those are not proof of a wheel-specific blur API. Do not call
  them speculatively. Compare a matched scene and identify ownership first.
- The stock VISE 0.9.7 SDK provides `ui_kit_draw` and `ui_kit_font`; those
  are not bundled here. The mod's current fonts and button glyphs use those
  libraries, while `Now.draw_shot()` can request a game's weapon picture
  through VISE. Keep native/game-owned artwork and UI untouched; do not
  extract or trace it. The fork's authored icons may be redesigned.

## Asset and renderer handoff

```text
Update Better Partner's wheel visuals and, where necessary, the Luau renderer.
Use the latest maintainer screenshots: the unselected mod, right-selected
native, and top-selected mod/native pair. The latest attachments are 1365x768
previews; earlier full-resolution references are 2560x1440. Do not bundle
screenshots or copy game artwork. Preserve the mod's GPL-3.0-or-later artwork.

Highest priorities: no darkening of character selection; a darker, quieter
mod ring; and a brighter, more transparent background than the mod capture.
Keep the existing eight-slot geometry, controller glyphs, text hierarchy,
disabled/selected states, and game-owned switch. Do not add a fullscreen tint,
blur, vignette, or halo. Preserve the white selection outline and all behavior.
The fullscreen tint was already removed and the center/ring were darkened;
do not just repeat those edits. The native screenshot shows thin dark
connectors, pale tile fields, a white selection border and ammo bands. Compare
the native and mod in matched states; do not infer exact colors from different
scenes. Do not recolor, redraw, or suppress the game-owned switch/portraits.

Read docs/wheel-design.md and src/better_partner.luau before editing. The
selected signs atlas is 1712x800 RGBA, crop x=960 to 1712, y=0 to 752; the
runtime draws that crop at 564x564. The atlas also contains 192x144 icon cells
and 60x60 marks; preserve coordinates and IDs.
The code knows the wheel is opened through the native interaction list; the
switch entry is game-owned. `watch_wheel`, `note_slot`, `point_wheel`,
`draw_tile`, and `draw_wheel` own input/rendering; preserve their behavior.
The mod's `fade_down`, tile tint, ring tint, text shadow and glyph positions
are separate surfaces; identify which is responsible before editing. If a
Luau tint is enough, prefer it over changing pixels. Do not speculate about
native blur hashes or call camera motion-blur controls to fake a result.

Implement minimal, surgical changes to the asset sheet and/or Luau. Deliver
transparent PNGs at original dimensions and names with UVs unchanged; do not
submit screenshots as assets. Regenerate src/runtime/better_partner.luau via
python scripts/strip_comments.py, run Python and focused VISE tests, and stage
with python scripts/package.py --stage before asking for in-game comparison.
Describe which surfaces changed, why, and what remains unverified. Do not
claim in-game visual parity without an actual game run.
```

## Verification

- Open the native weapon wheel and the mod wheel in the same location,
  lighting and camera angle; capture both at the same resolution. Repeat
  with the partner available and unavailable if possible.
- Check the ring at 1080p and 1440p in valid states: selected in both menus,
  and unselected in the mod only. It should remain thin and subdued, not
  disappear or become a bright outline.
- Compare the native character-switch hint and button: it must stay as
  bright/readable as in the native wheel. Check that the game scene is not
  darkened across the whole screen; the central title must remain legible.
- Check tile selection, disabled states, counters, controller glyphs and
  wheel opening/closing. Verify the mod still responds to the right stick,
  D-pad, LT/RT, and the native character-switch input.
- Reload the mod and open the wheel immediately. Check that labels and
  controller glyphs do not flash VISE's fallback font while the game atlas is
  loading, and that the fallback remains usable when the atlas is unavailable.
- Run `python scripts/strip_comments.py` after Luau edits and
  `python scripts/package.py --stage` before in-game testing. The focused
  Luau tests do not validate visual matching; use the screenshots for that.
