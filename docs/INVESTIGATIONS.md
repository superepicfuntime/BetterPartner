# Optional VISE patch investigation

Status: investigated; stock VISE remains the supported baseline. The patch is
not required, not bundled and not a dependency. No VISE binary or game file
was modified during this investigation.

## Scope and evidence

The mod targets GTA VI `1.0.2.1`. The package currently declares a minimum VISE
version of `0.9.7`; its version history is separate from the game build. The
original author reported that the main orders worked on stock VISE 0.9.7 on
one PC; giving a weapon and watching hostages were only tried with their
patched VISE. That does not establish that these features require the patch.

The [patch](../vise-patch/vise-0.9.7.patch) was compared with the local mod
and upstream VISE `v0.9.7` and `main` source. The upstream files checked were
[cash.cpp](https://github.com/letilav0/VISE/blob/v0.9.7/core/src/cash.cpp),
[phone_comms.cpp](https://github.com/letilav0/VISE/blob/v0.9.7/core/src/phone_comms.cpp),
[game_ui.cpp](https://github.com/letilav0/VISE/blob/v0.9.7/core/src/game_ui.cpp),
[clothing_inventory.cpp](https://github.com/letilav0/VISE/blob/v0.9.7/core/src/clothing_inventory.cpp),
[guarded_read.cpp](https://github.com/letilav0/VISE/blob/v0.9.7/plugins/luau/src/guarded_read.cpp),
[input_pad.cpp](https://github.com/letilav0/VISE/blob/v0.9.7/plugins/luau/src/input_pad.cpp),
and [the Luau native resolver](https://github.com/letilav0/VISE/blob/v0.9.7/plugins/luau/src/plugin.cpp).
The same feature markers were checked on upstream `main` on 2026-12-30; no
exact VISE release after `0.9.7` was verified as having these features. The
patch was not built or applied, and no in-game comparison was run here.
`git apply --check` succeeded against a clean archive of the upstream VISE
`v0.9.7` tag. That confirms the patch's file hunks apply; it does not confirm
compilation or gameplay. At the time of the check, [upstream main](https://github.com/letilav0/VISE)
did not show the exact feature markers; that is not a guarantee about any
other release.

## Findings and decisions

| Patch feature | Stock behavior and decision |
| --- | --- |
| Loot-display bookkeeping (`VISE::_LOOT_DISPLAY_TAKEN`) | The patch marks a shop's internal loot line, clears its scan light and can clear a stuck **Smash** state. The mod already marks the entity fully looted, makes it non-carriable and clears its pickup light through stock game natives. The separate shop light and stuck prompt can remain on stock. Do not recreate the patch's manager pointers, offsets or direct writes in Luau. |
| Named sale credit (`VISE::_BANK_CREDIT`, optional extra arguments) | Stock accepts one argument, the amount. The patch accepts two extra optional fields; the mod uses a buyer label for Pay 'n' Spray and leaves Moses unnamed. The mod falls back to the stock signature when the extended call fails and still pays the sale. The buyer name can be missing. Do not retry the extended call after a successful credit or write transaction fields from Luau. |
| Partner's existing SMS thread (`VISE::_SMS_STORY_THREAD`) | Stock has generic phone notifications and SMS functions, but not this resolver or the patch's story-thread routing. The patch explicitly maps Jason only; Lucia is not supported, even by the patch. On stock, a sale still sends the partner notification; the existing conversation reply is unavailable. The wheel's **Meet up** is the fallback. Do not impersonate an existing conversation, mutate the game's thread from Luau, or add a dependency on a patched VISE. |
| Controller input merging | The patch merges the runner's title GameInput snapshot into an idle controller snapshot; it does not replace the controller's own input when active. Stock VISE 0.9.7 falls back to GameInput when no controller is chosen; the mod already polls VISE's pad API and uses a short keyboard-detection delay. Leave this to VISE; no separate mod-level input hook is justified. |
| Guarded memory-read cache | The patch caches 32 Windows memory-region answers per thread for 500 ms and invalidates a failed copy. The mod already caches object-table pages while scanning and uses VISE's guarded `vise.memory.read`. Do not copy the cache or bypass VISE's read protection. |

## Additional safe alternatives

- **Buyer visibility:** the mod now adds the known buyer to the existing
  partner sale notification (`VISE::_PHONE_NOTIFY`), including on stock VISE.
  Pay 'n' Spray includes the location when known; Moses is shown by name.
  It does not alter the bank entry or create a second contact. The same text
  is used if a patched VISE supports the partner's existing conversation.
- **Loot feedback:** stock entity natives already mark and clear the emptied
  stand. The public profile exposes `ENTITY::_IS_ENTITY_FULLY_LOOTED` as a
  possible verification read, but not a shop-manager light or display-state
  setter. The mod's configurable **Display emptied** notice is on by default;
  it is separate feedback and does not fix the game's light or **Smash** prompt.
- **Partner responses:** stock VISE has generic SMS and a generic messenger
  row. A distinct Better Partner contact would not be Jason's or Lucia's
  existing conversation. The mod implements the opt-in separate contact
  described below. The stock wheel's **Meet up** remains the existing fallback.
- **Bank entry:** `INVENTORY::_INVENTORY_SET_TRANSACTION_INFO` exists in the
  stock game profile, but the mod does not have a verified signature or
  transaction-handle workflow for it. Do not call it speculatively or mutate
  transaction memory; that could affect a real save or duplicate a credit.
- **Stock notification guidance:** when the existing story thread is not
  available (stock VISE or an unsupported partner), the sale notification now
  tells the player to use **Meet up** on the wheel. It does not add a fake
  conversation or claim the phone reply works. Supported story threads keep
  their normal text and replies.
- **Other loot-looking natives:** `MISC::_GET_LOOTED_FLAGS_OF_COMPOUND` and
  `MISC::_SET_LOOTED_FLAGS_OF_COMPOUND` are labeled compound-state natives
  in the stock ABI (`u32->b` and `u32,u8->`, respectively, with medium
  confidence); they are not evidence of a per-display manager API. The patch
  traverses a separate manager and validates a set vtable method, so these
  names are not a safe substitute. `ENTITY::_IS_ENTITY_FULLY_LOOTED` is a
  separate entity read; it does not expose the shop's scan light or prompt.
- **SMS integration:** stock VISE's `phone_sms_send` calls a generic
  messenger upsert hook; its UI creates a separate generic thread and falls
  back to `"Contact"` when no sender is known. The custom phone-contact API
  can allocate IDs, but does not claim existing story-character ownership.
  The mod now provides an opt-in distinct **Better Partner** contact for
  two-way stock interaction. It is not Jason's or Lucia's original thread.
  The contact is transient and removed when disabled or on mod reload.
- **Prompt controls:** `plugins/BetterPartner.ini` and VISE menu overrides
  control mod-owned notices, the sale notification and wheel hint, picker
  instructions, and the opt-in loot diagnostic and SMS contact. The optional
  native adapter watches the INI; without it, stage and reload the mod. The
  master switch leaves essential wheel controls and selection intact.

The mod's loot and sale optional probes now call `vise.native.resolve()` first.
On stock VISE, that API returns `nil` for an unknown native without raising an
error; the optional call is skipped while normal stock actions continue. The
bank native has the same name in stock and patched VISE, so `resolve()` cannot
identify its extended signature. Its existing once-per-sale-instance fallback
remains necessary. No package metadata or dependency changes are needed.

## Risks and open questions

- The loot patch hard-codes game-manager addresses and layout offsets for
  `1.0.2.1`; they are not a portable API. Direct writes in Luau would risk
  wrong targets or game instability across builds.
- The story-thread patch uses game UI memory layouts and an explicit Jason
  mapping. Reimplementing it in Luau would risk overwriting stock chat data;
  generic SMS does not establish compatibility with a story thread.
- The cache and controller changes are VISE runtime behavior, not Better
  Partner features. Reimplementing either in Luau would duplicate VISE and
  could change input priority or memory-read safety.
- The original author only tried giving a weapon and watching hostages with
  their patched VISE. The mod calls stock game natives for these features;
  the patch does not explicitly add either feature. Confirm them on stock
  VISE before changing their status or adding a workaround.
- No VISE version after `0.9.7` was verified in-game; check each intended
  target version before advertising compatibility. The upstream `main` source
  comparison is not a released-version guarantee.

## Verification

- Python packaging tests cover the stock/patched runtime paths and archive
  contents. Focused Luau tests cover stock cleanup without calling the missing
  loot native, patched loot calls, and stock versus supported SMS threads.
- The official VISE 0.9.7 Developer SDK was downloaded and SHA-256 verified
  for the focused Luau suite; see [Development](../DEVELOPMENT.md#validation)
  and [CI](../.github/workflows/ci.yml) for the current test command and
  coverage. The tests include buyer and stock wheel guidance, prompt
  configuration, dedicated SMS, stock loot diagnostics, and mocked hostage
  behavior. The stock native resolver also confirms the weapon and hostage API
  names exist. The optional patch was not compiled or installed. No in-game
  behavior was verified here.
- When testing live: back up the save, use stock VISE 0.9.7, and stage with
  `python scripts/package.py --stage`. Check an emptied display and its scan
  light, a sale and its bank entry, the sale notification and wheel fallback,
  weapon handover/take-back and hostage watching. Use Jason and Lucia for
  separate phone checks. See [Stock VISE and the optional patch](stock-vise.md).
