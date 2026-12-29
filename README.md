# Better Partner

*[Version française](README.fr.md)*

A free, open source mod for GTA VI (build 1.0.2.1, offline story mode). It gives your partner real orders, in a wheel that looks like the game's own weapon wheel.

> **Alpha.** It has been played a lot on one PC, with a slightly modified VISE. With the original VISE 0.9.7, every order in the table below was seen working in the game, on that same PC, once or twice each. Giving a weapon and watching hostages were only tried with our modified VISE. Back up your save first.

This package holds the mod only: no game file, no game picture, no game sound, and no link to any of them. The spoken lines are the game's own, played by their number.

## What you need

- GTA VI build **1.0.2.1**. On any other build VISE does not start, so the mod stays idle.
- [VISE](https://github.com/letilav0/VISE) **0.9.7** with Luau enabled. Its `scripts/lib` folder is used too.
- A controller, or the keyboard and mouse if your runner turns them into one.
- The game in English or French. Other languages are untested: the mod recognises some of the game's choices by their words.

## Install

1. Back up your save.
2. Copy everything in this package's `scripts` folder into VISE's `scripts` folder, `lib` included.
3. Optional: in `vise.ini`, under `[vise]`, set `max_memory_bytes = 33554432`. The default was enough in our test; this leaves more room.

To remove it, delete `better_partner.luau`, the three `better_partner_*.png` and `lib/partner_*.luau`.

## How to use it

**Hold D-pad right**, as usual. Point with the right stick and let go, or press the button shown. LT and RT switch between two orders in the same place. Back to the middle: nothing happens.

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

Turn it off, or switch the texts between English and French, in VISE's menu, page "Better Partner".

## Known limits

- With the original VISE: the buyer has no name in the bank app after a sale, and the message asking whether to meet up can only be answered with "Meet up" on the wheel, which the game greys out for a moment after the sale.
- With Lucia as partner, her message after a sale cannot be answered in the conversation.
- A PlayStation controller handled by the runner itself may be taken for a keyboard: the mod works but shows keys. The PlayStation marks have not been seen in the game yet.
- In a busy street your partner may end up out of a stolen car. They try again, then give up: the car stays where it is, and you can give the order again.
- Sending your partner after someone you aim at has no button: while you aim, the game shows only its own choices. Another mod can give that order (`kill`).
- A car parked in a private yard can take them a while: they circle a little before leaving by the road.
- After "To the fence", your partner only leaves once you walk away a little. That is the game's doing.
- Reloading the mod cuts the order in progress. The money of a sale already made still comes in.

`vise-patch/` holds our changes to VISE 0.9.7 as source, for those who build it themselves. The mod does not need them.

## Is it safe?

You do not have to take our word for it:

- **Nothing compiled.** The mod is readable Luau text and three small pictures. No `.exe`, no `.dll`, no installer.
- **No internet.** It has no network call at all. Search `scripts/` for `http` or `socket`: nothing comes up.
- **No file of yours is opened.** Its settings go through VISE's own storage. It reads the game's memory through VISE and never writes to it directly.
- **What it does change:** it plays your story game. It orders your partner around, moves bags, and adds the money of loot and sales through the game's own commands. That is why you should back up your save, and use it offline only.
- **The loaded file is the source without its comments.** In the [repository](https://gitlab.com/silvereyes/better-partner), run `python tools/strip_comments.py`, then `git diff`: nothing changes.

VISE itself is a separate project with native code. Get it from its own page.

## Reporting a problem

Open an issue on the [source page](https://gitlab.com/silvereyes/better-partner/-/issues), or leave a comment where you got the mod. Write your VISE version, what you asked, what happened, and the lines of `vise.log` that start with `better partner`. Look through them first, and remove anything you do not want public.

## For developers

- `src/better_partner.luau` is the source with its comments. `scripts/better_partner.luau` is made from it by `python tools/strip_comments.py`, because VISE loads 256 KiB at most.
- `lib/partner_texts.luau` holds the words; copy a block to add a language.
- Tests: `vise-mod-test scripts --tests tests --lib <VISE>/scripts/lib --natives <VISE>/profiles/natives.1.0.2.1.json --seconds 300`, with the files of `scripts/lib` copied into that `lib` folder.
- Other mods can give an order: `vise.events.emit("better_partner:order", { order = "follow" })`.

This mod was written with the help of an AI assistant (Claude).

## License

[GPL-3.0-or-later](LICENSE). Borrowed work is listed in [CREDITS.md](CREDITS.md). This is a fan project, not affiliated with or endorsed by Rockstar Games or Take-Two Interactive.
