# StayInYourLane 1.6.0

An opinionated, region-focused quest tracker for World of Warcraft. Automatically displays relevant quests, lowest level first, with a collapsible nearby dungeon column. Quest routing uses client-provided objective/map data; TomTom is optional.

## Controls
- Minimap left-click: toggle; shift-left-click: resync; right-click: open About directly; right-drag: move.
- Tracker header: left-click collapse, left-drag move, right-click lock.
- `/siyl help` lists commands; `/siyl about` opens the guide. `/stayinyourlane` is an alias.

- Click a quest item icon to use the associated special item; hover for its tooltip. Works without TomTom. Secure item bindings and tracker layout refresh after combat.

- Quest item and focus buttons occupy fixed columns. Focus is always visible; clicking it without active TomTom integration prints a chat message.

## Installation
Extract the StayInYourLane folder into the target client's Interface/AddOns directory. Restart or reload the game. Existing saved variables are retained.

## Compatibility
Interface 16001 is retained from the supplied source. Confirm the exact target client and interface number before publishing. English dungeon-header aliases are included; other locales are not verified. TomTom is optional.

GitHub:https://github.com/michael-sanderson/StayInYourLane

Optional donations: [PayPal](https://paypal.me/icikle).

## Known limitations
- Quest routing relies on the client's quest and map data. Missing, inaccurate or dynamic markers can affect tracking, especially for multi-region objectives.
- Dungeon recognition is best effort, particularly for unusual headers and class quests. English aliases are provided; other locales are unverified. Completed dungeon quests are not shown inside instances.
- TomTom needs usable waypoint coordinates; a tracked quest may not have an arrow. Secure item and layout updates may wait until combat ends.
- Regional notifications are session-only. Extensive filtering and customisation are deliberately not offered.

## Author and licence
Developed by Michael Matthews, independent developer.

Copyright (c) 2026 Michael Matthews. Licensed under the MIT License; see [LICENSE](LICENSE). This licence covers the addon code and documentation, not Blizzard or third-party assets.

## Quality of life
Headers show active and ready quests. Regional completion and cross-region hand-in notices are session-only and depend on client quest data. Timed quests and special-item cooldowns update while visible; secure layout changes still wait until combat ends. Toggle actions report their state in chat.

### Diagnostic build
`/siyl debug on` enables selectable command output and detailed region checks. Press Ctrl+C to copy, Escape to close. `/siyl debug off` restores normal output. `/siyl debug log` shows recent live routing changes (up to 300 entries). `/siyl check Winterspring verbose`, `/siyl checkq 939 @ Winterspring`, and `/siyl compare Felwood @ Winterspring` are dry runs. The region preview includes dungeon quests even if the dungeon column is hidden. Version 1.5.3-test validates raw marker ownership for ordinary regional quests. Debug command output goes to the copy window only; normal notifications remain in chat. Multi-region objective regression testing is outstanding.
