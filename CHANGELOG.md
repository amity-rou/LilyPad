# Changelog

## 1.0.0-beta.1

First public beta. Renamed from GuildNotes (notes, settings and the ignore list migrate automatically).

### New
* Notes up to 400 characters, sent in several parts automatically.
* Editing your own notes (everyone's copy updates).
* Redesigned lily-pad themed interface: notes window with search, filters and a quick-note bar; one-step new-note dialog that
  picks the note type from context; settings in one scrolling page.
* First-run guided tour (skippable, replayable from Settings or `/lp tour`).
* Lily pad and lotus artwork, and the Poppins heading font.
* Alerts are opt-in (off by default).

### Security and reliability
* All data from other players is validated: types, lengths, ranges, finite numbers, well-formed UTF-8.
* Notes cannot contain colour codes, links, texture codes, control characters, or invisible / text-direction characters.
* Only the author (or an officer) can edit or delete a note; edits and deletions relayed second-hand need two members to agree.
* Per-sender rate limits, size caps on notes, deletion records, partial messages and the send queue.
* Saved data is re-validated on every load; settings are clamped back into range.
* Only a five-function table is exposed globally (for key bindings); the rest of the add-on is private.
* Handles Midnight "secret" values, chat lockdown, throttled and refused sends (and tells you once if sending is impossible).
* Loads even if a single event is unavailable on the client.

### Known limits
See `SECURITY.md`.
