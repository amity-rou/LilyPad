# LilyPad security notes

LilyPad runs entirely inside the WoW client. This document says what it does with data, who it trusts, and what it can't protect against.

## What leaves your computer

Only add-on messages on the **GUILD** channel, prefix `LILYPAD1`, visible only to members of your guild:

* a note: id, type, what it's attached to, map position, timestamps, your character name, the title and text you wrote;
* a deletion marker, a "who has newer notes?" request, and the LilyPad version string.

Nothing else: no account or real-name data, no other characters, no telemetry, no web requests. The code contains no
network access, no dynamic code execution (`loadstring`, `RunScript`), no console commands, and never sends chat messages.

## What is stored

`WTF/Account/<account>/SavedVariables/LilyPad.lua`: your guilds' notes, settings, ignore list, and whether you've seen the tour.
Anything with access to your WTF folder (or any other add-on, which can read all saved variables) can read it.

## Trust model: everything from the network is hostile

Every incoming message is treated as attacker-controlled. Before anything is stored or shown:

| Defence | Detail |
|---|---|
| Shape and size | Messages must parse; each field is length-capped (id 40, key 40, title 30, author 24, text 400 bytes). |
| Numbers | Times, coordinates, counts and revisions must be finite and in range (NaN, infinity, hex, negative and huge values are rejected). |
| Text | `\|` and control characters become spaces; invalid UTF-8 becomes `?`; zero-width and text-direction override characters are removed. No note can carry a colour, link or texture code. |
| Maps | Pins must reference a real map id. |
| Authorship | The sender must be the claimed author, or the note is labelled "(via name)". |
| Edits and deletes | Live: author or officer only. Relayed in a sync reply: two different members must send identical content, or an officer must relay it. A deleted note can't be revived. |
| Rate and volume | 300 messages/min per sender; 2,000 notes and 150 notes per author per guild; 3,000 deletion records (kept 90 days); 60 partial notes in flight (5 per sender, 60 s); 400 queued outgoing messages; one sync answer per 20 s; one chat notification per 3 s. |
| Ignore | `/lp ignore <name>` drops a member's messages and hides their notes. |

Saved data is re-validated and re-cleaned on every load, so a damaged or tampered file can't smuggle anything in.

## Reducing exposure to other add-ons

Add-ons share one Lua environment. LilyPad keeps its code in a private table and publishes a global table (`LilyPad`)
with only the five key-binding actions. Its saved variable (`LilyPadDB`) must be global, as for any add-on.
LilyPad only uses `hooksecurefunc` (it never replaces Blizzard functions), never modifies Blizzard's protected frames
(its own badges are separate frames anchored next to them), and ignores "secret" values the game hides from add-ons.

## Known limits (not fixable by an add-on)

* **Names can't be proven.** Any member can post a note naming someone else; it is shown "(via name)", but a reader may not notice.
* **Collusion.** Two colluding members can forge a relayed edit or deletion for notes they didn't write.
* **Replays after expiry.** A deletion record is kept 90 days; an old note replayed after that could reappear.
* **Same-name characters** on connected realms are treated as the same person.
* **Disruptive members.** One member can fill their 150-note allowance with junk. Ignore them; officers can delete.
* **Fake "newer version" notice.** A member can claim a newer version; the notice is harmless text.
* **Officers** are rank 0 and 1; this isn't configurable yet.
* LilyPad can't stop a member screenshotting or copying the notes they can see.

## Verification

The release was checked with 399 automated checks in a simulated WoW environment, including a 40,000-message fuzz run, malformed
numbers and text, tampered saved data, resource-exhaustion tests, failing and missing APIs. It has **not** had an independent
audit and has not yet been run extensively in the real client; the beta test plan is in `TESTING.md`.

## Reporting a problem

Send what you did, what happened, any Lua error text, and the output of `/lp status`. For something that could be abused,
please report it privately first.
