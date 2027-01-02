# Stock VISE and the optional patch

The mod is intended for GTA VI build `1.0.2.1` in offline story mode. The
original author's stock baseline was [VISE](https://github.com/letilav0/VISE)
`0.9.7`; the mod does not require a patched VISE. The mod's own text and
recognition of game choices are English-only.

## Stock behavior and limitations

- The original author reported seeing each order in the
  [order table](../README.md#how-to-use-it) work once or twice on one PC
  with stock VISE 0.9.7. Giving a weapon and watching hostages were only
  tried with the original author's modified VISE.
- With stock VISE, the buyer has no name in the bank app after a sale. The
  partner's sale notification includes the known buyer instead. The message
  asking whether to meet up points to **Meet up** on the wheel when the
  existing conversation cannot take a reply; the game greys it out briefly
  after the sale.
- With Lucia as partner, her message after a sale cannot be answered in the
  conversation. The opt-in **Better Partner SMS contact** offers a separate
  conversation on stock VISE; it is not Lucia's original thread.
- The optional source patch is in [vise-patch/](../vise-patch/). It is
  separate from the mod and remains under its own [MIT license](../vise-patch/LICENSE).
  The mod itself is [GPL-3.0-or-later](../LICENSE).
- Stock loot diagnostics and a **Display emptied** notice are configurable.
  The notice does not claim the shop's own scan light was cleared. See
  [Prompts and SMS](../README.md#prompts-and-sms).
- See the [optional patch investigation](INVESTIGATIONS.md) for stock
  behavior by feature, risks, and the workarounds that were ruled out.
- The optional `BetterPartner.asi` automatically raises the runner's global
  Luau source limit to 1 MiB unless disabled in `plugins/BetterPartner.ini`.
  VISE reads the limit at startup: pre-set it manually to avoid a first-launch
  issue, or restart after the ASI updates it. It also watches the mod's INI
  for live settings using Windows file notifications, a 100 ms settle time,
  and a two-second periodic read as fallback. See [Install](../README.md#install).

## In-game testing

Back up your save and test offline. For this checkout, `release/` is both
the package staging directory and the maintainer's live deploy directory.
Run this from the repository root before handing off changes for testing:

```powershell
python scripts/package.py --stage
```

The game picks up updates when the maintainer clicks the deploy button. The
command stages the runtime files and regenerates `release/vmod.json`; it does
not publish a release. The adapter is staged if it was built. See
[Development](../DEVELOPMENT.md) for focused tests and ZIP packaging.

To verify the remaining stock behaviors, use a backed-up offline save:

1. Enable **Loot display diagnostics** and **Loot display notices** in the
   Better Partner menu. Empty a jewelry display and compare `vise.log` with
   the game's scan light and **Smash** prompt.
2. Sell a stolen car, check the buyer in the partner notification, and use
   **Meet up** on the wheel. The stock bank entry may still show no buyer.
3. Enable **Better Partner SMS contact**; sell another car with Lucia, open
   the separate contact, and try both replies. It is not Lucia's original chat.
4. Try giving and taking back a shoulder weapon, and have the partner hold
   the door while a hostage flees. These were only tried with the original
   author's patched VISE; the offline suite verifies native names and mocked
   hostage behavior, not live gameplay.
5. Reload the mod and open the partner wheel immediately. Check that labels
   and button glyphs use VISE's game font when available and do not flash the
   fallback font while it is loading.
6. With the adapter installed, edit `plugins/BetterPartner.ini` in place and
   then replace it via an editor's atomic save. Check that valid edits apply
   without reloading and that unchanged files do not repeat events or logs.
