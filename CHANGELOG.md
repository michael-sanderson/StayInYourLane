## 1.6.0 — Initial Public Release

The first public release of StayInYourLane, an opinionated, lightweight, region-focused quest tracker.

### Features
- Automatic regional quest tracking based on objective and hand-in locations.
- Collapsible neighbouring dungeon quest panel.
- Automatic dungeon tracking when entering instances.
- Quest ordering by level and elite quest indicators.
- Optional TomTom waypoint integration.
- Clickable quest items with cooldown indicators.
- Timed quest countdowns.
- Regional quest progress summaries.
- Regional completion and cross-region hand-in notifications.
- Movable minimap button and structured About window.
- Diagnostic commands with copyable debugging output.

### Tracking improvements
- Protection against cross-region map marker leakage.
- Dungeon entrance and instance differentiation.
- Support for alternate dungeon names.
- Additional dungeon quest detection using map information and objective text.

### Known limitations
Quest routing depends on information provided by the game client. Multi-region objectives and quests with incomplete location data may occasionally require additional handling.

## 1.5.7-test
- Add a structured Known limitations section and diagnostic guidance to About.
- Add the optional PayPal donation link and update the README.
- No changes to tracking, dungeon routing, quest items, elite classification or focus logic.

## 1.5.6-test
- Explicit elite quest tags display a plus after the level and a gold dragon focus surround, with an Elite Quest tooltip.
- Preserve quest routing, numeric level sorting and focus behavior.

## 1.5.5-test
- Active instance quests can match by assigned child map, verified local marker, or explicit dungeon name in objective text, independently of the dungeon flag and header.
- Report fallback routing reasons in diagnostics; preserve outdoor routing and completed quest eligibility.
- Objective text matching is best effort and depends on available client APIs and dungeon names.

## 1.5.4-test
- Match explicit equivalent dungeon names inside instances, including Sunken Temple and Temple of Atal'Hakkar.
- Add The Sunken Temple to outdoor entrance headers; retain regional marker safeguards.

## 1.5.3-test
- Guard ordinary regional eligibility against foreign projected map markers; retain assigned-map fallback and dungeon routing.
- Expose marker ownership and foreign-marker rejection in diagnostics.
- Debug command output is window-only; debug off confirms in chat.

## 1.5.1
- Larger structured About window with section headings, aligned commands and copyable support fields.
- Right-click opens About directly; right-drag still moves the icon.
- Includes the custom compass texture.

## 1.5.0
- Regional progress summaries, completion and cross-region hand-in notices.
- Native quest item cooldowns and timed quest countdowns.
- Header polish and chat feedback for toggles.

## 1.4.4

- Replace segmented focus rings with native radio-button textures for smoother edges.

# 1.4.3

- Fixed item, focus and quest text alignment across both tracker columns.
- Keep focus buttons visible regardless of TomTom availability; report missing or disabled integration on click.

# 1.4.2

- Replaced bracketed TomTom focus glyphs with a grey ring and gold bullseye, drawn using native UI textures. No new assets or focus logic changes.

# 1.4.1

- Added secure clickable quest special-item icons to both tracker columns, independent of TomTom.
- Added item tooltips and deferred protected tracker layout changes until combat ends.

# 1.4.0
- Added minimap right-click About menu and /siyl about, preserving right-drag.
- Resolve outdoor entrance submaps to their containing region, with a unique dungeon-name fallback.
- Reject remote dungeon coordinates as evidence of local eligibility; prefer local objective evidence over assigned map.
- Correct stale dungeon-column toggle visibility and retain availability during focus redraws.
- Avoid unnecessary quest-watch removal/readdition.
- Declare TomTom as an optional dependency.

- Added MIT licence and developer attribution.

## 1.5.2-debug
Diagnostic build only: raw/stored map IDs, actual routing branch and waypoint probes, remote quest inspection, region comparison, bounded live routing history and selectable command output. Routing rules unchanged. Ctrl+C is required to copy.
