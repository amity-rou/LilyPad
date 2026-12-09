# LilyPad 1.0.0-beta.1

Shared guild notes for places, NPCs, players, items and anything else, for **WoW Forever**.
(Formerly GuildNotes.) This is a beta: please report anything odd.

## Install

1. Copy this **LilyPad** folder into your `Interface/AddOns` folder.
2. Start the game (a full restart the first time, so the key bindings are picked up).
3. Log in. A short guided tour starts by itself; skip it or replay it any time from Settings or with `/lp tour`.

Everyone in your guild who wants to see the notes needs LilyPad too.

## Using it

* `/lp` opens your notes. Type in the bar at the bottom for a one-step note (about your target, or general).
* **+ New note** picks the type for you (target if you have one, otherwise general). Enter saves.
* Ctrl+click the world map or minimap to drop a pin. Alt+click an item to note it. All shortcuts are changeable in Settings.
* Click a pin, an alert or a row to read the whole note. Edit and Delete appear on your own notes.
* Notes can be up to 400 characters; longer ones are sent in several parts automatically.
* Alerts (a small card when you're near a pin or meet a noted NPC or item) are **off by default**.
* `/lp help` lists every command.

## Moving over from GuildNotes

Enable **both** add-ons for one login. LilyPad copies your notes, settings and ignore list ("Brought over N notes"),
then you can disable GuildNotes. LilyPad uses a different message channel, so it can't exchange notes with GuildNotes users.

## Privacy and safety

* Notes are only shared with members of your own guild, over the guild add-on channel. LilyPad never contacts the internet.
* It stores your notes, settings and ignore list in `WTF/Account/<account>/SavedVariables/LilyPad.lua`.
* Everything received from other players is validated and cleaned before use. See `SECURITY.md` for the details and limits.
* Don't like someone's notes? `/lp ignore <name>`. Officers can delete any note.

## Troubleshooting

* **Nothing shows up for guildmates:** they need LilyPad. Trial accounts can't send add-on messages at all (LilyPad tells you once).
* **Keys not working:** restart the game fully once; check Esc > Options > Key Bindings > AddOns > LilyPad.
* **A Lua error:** please send the full text (BugSack/BugGrabber helps) plus `/lp status`.

LilyPad is MIT licensed (`LICENSE.txt`). The Poppins font is bundled under the SIL Open Font License.
