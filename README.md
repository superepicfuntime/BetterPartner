# Better Partner

A free, open source mod for GTA VI (build 1.0.2.1, offline story mode). It gives
your partner real orders, in a wheel that looks like the game's own weapon wheel.
Originally created by [silvereyes](CREDITS.md); now maintained by
**SuperEpicFuntime** as an independent
[GitHub fork](https://github.com/superepicfuntime/BetterPartner) of the
[original GitLab project](https://gitlab.com/silvereyes/better-partner).

> **Back up your save first.** The original author played it a lot on one PC,
> with a slightly modified VISE. With stock VISE 0.9.7, every order in the
> table below was seen working in the game on that PC, once or twice each.
> Giving a weapon and watching hostages were only tried with the original
> author's modified VISE.

The package does not include game files, extracted game artwork or sounds.
Spoken lines are referenced by game ID; weapon previews can be requested from
the game at runtime.

## What you need

- GTA VI build **1.0.2.1**. On any other build VISE does not start, so the mod stays idle.
- [VISE](https://github.com/letilav0/VISE) **0.9.7** with Luau enabled. Its `scripts/lib` folder is used too.
- A controller, or the keyboard and mouse if your runner turns them into one.
- The game in English. Other languages are unsupported: the mod recognises
  some of the game's choices by their words.

## Install

1. Back up your save.
2. Download the [latest GitHub release](https://github.com/superepicfuntime/BetterPartner/releases/latest).
   Extract `BetterPartner-1.0.1-GTA-VI-1.0.2.1.zip` and copy its `scripts/`
   contents into VISE's `scripts/` folder, including `lib/` and `alternates/`.
   Keep VISE's own libraries alongside the mod's `partner_*.luau` files; do not
   replace `lib/` wholesale. Copy `plugins/BetterPartner.ini` to VISE's
   `plugins/` folder; copy `plugins/BetterPartner.asi` too if it is included
   and you want live INI edits and the source-limit adjustment. The ZIP also
   includes `vmod.json`; VISE's managed CLI requires a `.vmod` extension, so
   rename the ZIP to `.vmod` before using `mod install`.
3. Optional: in `vise.ini`, under `[vise]`, set `max_memory_bytes = 33554432`.
   The default was enough in the original author's test; this leaves more room.

The optional `plugins/BetterPartner.asi` automatically raises VISE's global
`max_source_bytes` to `1048576` (1 MiB) when it starts, unless
`raise_vise_source_limit = false` is set in `plugins/BetterPartner.ini`.
It preserves existing values at or above that limit, backs up `vise.ini` once
as `vise.ini.betterpartner.bak`, and does not lower a higher value. This
affects all Luau scripts in that runner. Disabling the setting later does not
undo a prior change. When it changes the file, it also requests a VISE in-game
restart notice; the notice is shown once and can be disabled separately.

**First-launch warning:** VISE may already have read its old source limit
before the ASI runs. A large script can fail to load on the first launch;
restart VISE/the game after the ASI updates the file. The shipped stripped
runtime fits the stock limit, so ordinary installs should still load. To avoid
first-launch issues, set the limit manually before launching, or opt out with
`raise_vise_source_limit = false` in `plugins/BetterPartner.ini`. If the file
is locked or read-only, the ASI logs the failure and leaves it unchanged.

The manual equivalent in the runner's `vise.ini` (not Better Partner's INI) is:

```ini
[luau]
max_source_bytes = 1048576
```

Stock VISE 0.9.7 defaults to 256 KiB and accepts up to 1 MiB (1,048,576 bytes)
per script or `require()` module. `max_memory_bytes` is separate: it controls
VM memory, not source size. Restart VISE after editing `vise.ini`.

To remove a manual install, delete `better_partner.luau`, the
`better_partner_*.png` files, the mod's `alternates/` directory,
`lib/partner_*.luau`, and `plugins/BetterPartner.ini` and
`plugins/BetterPartner.asi` if present. For a managed install, use the same
manager to uninstall it. VISE's `menu_bridge`, `ui_kit_draw` and
`ui_kit_font` libraries are prerequisites, not bundled files.

## How to use it

**Hold D-pad right**, as usual. Point with the right stick and let go, or press the button shown. LT and RT switch between two orders in the same place. Back to the middle: nothing happens.

If VISE is still loading the game's font on the first opening, the wheel art
appears immediately; its labels and button glyphs wait up to five seconds for
that font. The fallback is shown immediately if VISE does not provide the game
font API, or after that wait if the font is still unavailable.

| Order | What your partner does |
| --- | --- |
| Grab the loot | Takes a bag, breaks the glass and empties the shop you are in, then comes back. Never unlocks a door, a safe or a till. |
| Store the bags | Puts the bags in the boot of your car. |
| Bring my car | Fetches your car and drives it to you. |
| Order my car | Orders it on Scooter Bros and brings it. Only with the premium subscription and a delivery left. |
| Follow me by car | Pick a car; your partner takes it and stays behind you. |
| Drive to the fence | Pick the car; your partner leaves with the bags. They go in the boot first: the game refuses the trip with a bag on the shoulder only. The money comes after a few minutes: it is a real drive. An ordinary street car can stay behind, and your partner comes back in another one. |
| Car to sell | Pick a **stolen** car; your partner sells it alone and the money comes in. Your own cars are always refused. The price rules and the daily limit are copied from the shop's. |
| Take the wheel | You are driving and stopped: your partner gets out, you slide over, they drive. |
| Come back to me | Drops everything and returns. |

- **Giving things**: the bag or the weapon can be given and taken back from the wheel.
- **Hostages**: your partner watches the door and sends runners back.
- **Get in a car** while they loot and they join you by themselves.
- The game's own choices stay in the wheel, on their own buttons.
- During a mission the game offers nothing for your partner, so the orders are off.

Turn it off in VISE's menu, page "Better Partner". The mod's text is English
only; there is no language toggle.

## Prompts and SMS

In VISE's **Better Partner** menu, you can disable all mod prompts, or
configure them individually. This section also covers diagnostics and wheel
artwork. The pre-generated INI is included at `plugins/BetterPartner.ini`.
Edit `release/plugins/BetterPartner.ini` in this checkout and deploy it. The
optional `plugins/BetterPartner.asi` adapter watches the INI and applies valid
edits live, without restarting the mod. It reacts to Windows file notifications
after a 100 ms settle time and also reads the INI every two seconds as a
fallback. Stock VISE cannot read arbitrary INI files from Luau; without the
adapter, run `python scripts/package.py --stage`
to import edits, then reload the mod. For a manual installation, copy both
`scripts/` and `plugins/` from the release to VISE.

Menu changes override file defaults until **Reset Better Partner settings** is
used. Staging preserves an edited live INI; use `--stage --reset-config` to
restore the shipped defaults.

| Setting | Default | Effect |
| --- | --- | --- |
| `prompts` | `true` | Master switch for mod notices, sale notifications, status titles and picker instructions; does not hide essential wheel controls. |
| `loot_notice` | `true` | Shows **Display emptied** when a jewelry stand is emptied; does not clear the game's scan light. |
| `loot_diagnostic` | `false` | Logs stock cleanup and optional native availability in `vise.log`. |
| `debug_level` | `off` | `off` adds no diagnostics; `errors` logs order failures and native errors; `verbose` also logs order stages and task retries. Also accepts `0`, `1`, `2`. |
| `sale_notice` | `true` | Shows the partner's sale notification, including the known buyer. |
| `wheel_hint` | `true` | Adds **Use Meet up on the wheel** when the original conversation cannot take a reply, including when the separate contact is enabled as a fallback. |
| `wheel_icon_style` | `upstream-original` | `upstream-original` is silvereyes' original art; `default` explicitly selects the fork's existing atlas. `native-muted` and `native-neutral` are graded versions of that fork atlas. The menu changes styles live; INI edits are live with the adapter, otherwise stage and reload. |
| `sale_contact` | `false` | Opts in to a separate **Better Partner** SMS contact when the existing partner conversation is unavailable. It is not Jason's or Lucia's original chat. |
| `picker_prompts` | `true` | Shows car-picker instructions; hiding them does not disable selection or highlighting. |
| `raise_vise_source_limit` | `true` | Lets the ASI raise the runner's global `max_source_bytes` to 1 MiB; restart VISE for it to take effect. Set false to opt out. |
| `vise_ini_notice` | `true` | Shows a VISE in-game restart notice when the adapter changes `vise.ini`. Also respects the master `prompts` setting. |

The separate contact is transient and is removed when disabled or when the mod
is reloaded; it does not modify story conversations or saves. The existing
wheel's **Meet up** remains available.

The VISE menu labels the fork atlas **Fork atlas**; its INI value remains
`default` for compatibility. The default selection is now **Upstream original**.
If you previously selected a style in the menu, it overrides the INI until
you reset settings.

Use **Preview restart notice** in the VISE **Better Partner** menu to test the
notice without changing `vise.ini`. It respects **All mod prompts** and
**VISE restart notice**, and does not mark a real change as acknowledged.

## Debugging

Set `debug_level = errors` or `debug_level = verbose` in
`plugins/BetterPartner.ini`, or cycle **Debug: Off / Errors / Verbose** in the
VISE **Better Partner** menu. The menu override takes precedence until reset.
The adapter applies INI edits live; without it, stage and reload the mod.

Diagnostics go to `vise.log` as `better partner: debug:`. They are independent
of `prompts`: disabling on-screen prompts does not hide diagnostics. `errors`
records refused/failed orders, known failure reasons, and native errors with
their signatures; `verbose` also records order starts, stages, task retries and
endings. Repeated identical messages are throttled. `off` is the default and
adds no diagnostic lines; existing baseline logs remain unchanged.

## Known limits

- With stock VISE: the buyer has no name in the bank app after a sale, but
  appears in your partner's sale notification when known. The message asking
  whether to meet up points to "Meet up" on the wheel; the game greys it out
  for a moment after the sale.
- With Lucia as partner, her original conversation cannot take a sale reply;
  the separate Better Partner contact can be enabled for replies.
- A PlayStation controller handled by the runner itself may be taken for a keyboard: the mod works but shows keys. The PlayStation marks have not been seen in the game yet.
- In a busy street your partner may end up out of a stolen car. They try again, then give up: the car stays where it is, and you can give the order again.
- Sending your partner after someone you aim at has no button: while you aim, the game shows only its own choices. Another mod can give that order (`kill`).
- A car parked in a private yard can take them a while: they circle a little before leaving by the road.
- After "To the fence", your partner only leaves once you walk away a little. That is the game's doing.
- Reloading the mod cuts the order in progress. The money of a sale already made still comes in.

`vise-patch/` holds the original author's changes to VISE 0.9.7 as source, for
those who build it themselves. The mod does not need them. See
[Stock VISE and the optional patch](docs/stock-vise.md) for compatibility and
testing details.

## Is it safe?

You do not have to take our word for it:

- **Readable mod.** The main mod is Luau text and PNG artwork. The optional
  `BetterPartner.asi` is a native adapter; its source is included. The
  package contains no `.exe`, `.dll`, or installer.
- **No internet.** The mod has no network call. Search the authored Luau in
  `src/` for `http` or `socket`: nothing comes up.
- **Files:** mod settings use VISE's own storage. The optional adapter reads `plugins/BetterPartner.ini` and, unless disabled, writes the runner's `vise.ini` as described above. The mod reads the game's memory through VISE and never writes to it directly.
- **What it does change:** it plays your story game. It orders your partner around, moves bags, and adds the money of loot and sales through the game's own commands. That is why you should back up your save, and use it offline only.
- **The loaded file is readable too.** `src/runtime/better_partner.luau` is
  generated from `src/better_partner.luau` by `python scripts/strip_comments.py`
  and staged as `scripts/better_partner.luau`. The source retains its comments.
  See [Development](DEVELOPMENT.md) before editing it.

VISE itself is a separate project with native code. Get it from its own page.

## Reporting a problem

Use the [fork's GitHub issue tracker](https://github.com/superepicfuntime/BetterPartner/issues)
for this maintained copy. The [original GitLab project](https://gitlab.com/silvereyes/better-partner)
is upstream, not the support tracker for this fork. Write your
VISE version, what you asked, what happened, and the lines of `vise.log` that
start with `better partner`. Look through them first, and remove anything you
do not want public.

## For developers

- `src/better_partner.luau` is the commented source; `src/runtime/` holds the
  compact runtime copy, and `scripts/` holds project tooling. `src/lib/partner_texts.luau`
  holds the English wheel text; `assets/` holds the three base images and
  `assets/alternates/` holds selectable atlas variants.
- Other mods can give an order:
  `vise.events.emit("better_partner:order", { order = "follow" })`.
- See [Development](DEVELOPMENT.md) for the layout, tests, and release
  guidance, [Roadmap](TODO.md) for open work, and [Changelog](CHANGELOG.md)
  for version history. [vmod.json](vmod.json) is the managed-package metadata.
- The [documentation index](docs/README.md) links supplementary guides.

See [Credits](CREDITS.md) for the original author and other acknowledgments.

## License

[GPL-3.0-or-later](LICENSE). Borrowed work is listed in
[Credits](CREDITS.md). This is a fan project, not affiliated with or endorsed
by Rockstar Games or Take-Two Interactive.
