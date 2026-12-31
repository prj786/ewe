# Changelog

The system's version is the `version` field in `tokens.json`. The repositories say which version they follow (in `design/tokens.css` and each app's `src/tokens.css` header), so it's always clear what still has to be done.

## Versioning

- **Raise the version** when a token is added, renamed, removed or changes value, or when a component's anatomy, states or behavior change.
- Wording, examples and preview-only changes don't raise it.
- Every version gets an entry here: what changed, and what an implementation has to do about it.
- Renamed or removed tokens stay listed in Migration until no repository uses them.

## Next version (draft)

**Components (1 new):**
- File picker: Open, Save as, Select folder and Open with for every app, through the desktop portal (RFC-011). No new tokens. Implementations add `FilePicker.qml` and `AppChooser.qml` and route the portal's FileChooser and AppChooser to ewe.

**Glass:** panels, menus, notifications and the companion follow the bar opacity too (never below 50%); only dialogs, Welcome and the Overview stay solid. Implementations answer `surface-*` translucent while Glass is on, keep the solid values as `solidRaised`, `solidOverlay` and `solidSunken`, drop `shadow-float` under glass, and blur every shell layer but those. No new tokens.

**Dock:** an icon that can moves a little under the pointer (States). No new tokens.

**Pointer:** it shrinks a little while a button is down (`[desktop.cursor] click_effect`). ewe has two cursor themes of its own, Delta Sight and Facet Spine, each in white and black (`[desktop.cursor] theme`, package `ewe-cursor-theme`); Mocu stays the default. No new tokens.

## Version 3

**Components (15 new):**
- Glass.
- Toast.
- Overview.
- Launcher panel.
- Places.
- Authentication prompt.
- Bluetooth pairing.
- Share picker.
- Wi-Fi picker.
- Agenda.
- Welcome.
- Desktop widgets.
- Screensaver.
- Accessibility modes.
- Look presets.

**Tokens:**
- Added `focus-width` (1px). Every focus ring now uses it; Increase contrast raises it to 2px.
- Added the `glass-*` roles, `blur-glass` and the `opacity-*` tokens.

**Bar and dock:**
- They follow the shipped shell layout.
- The bar's Quick settings button holds the status indicators, in a fixed order.
- The dock has launchers and workspace groups.

**Glass:**
- Translucency is specified for the bar, the dock and the lock card.
- The Glass preset is 80% (it was 72%).

**Side navigation:** the selected item is an `accent-subtle` fill, with no edge bar.

**Badge:** labels are centered on cap height, so they sit right in every browser and at fractional scales.

**Look presets:**
- `corner` is none, small, medium or large; medium is the default (the old `round` becomes large).
- `stroke` defaults to thin.

**Schemes:**
- Scheme files are Base24 YAML with ewe keys (`slug`, `variant`, `accent`, `semantic`, `overrides`, `builtin`).
- They come in through `ewe-theme scheme import` or the Import button in Settings. There is no scheme editor screen.
- The Sheet example is now the Import scheme sheet.

**Accessibility modes:** reduce motion, reduce transparency, increase contrast and text size, stored under `[desktop.accessibility]`.

**Motion:** a fixed table (fast 150, base 200, slow 250, dim 1500 ms). No overshoot.

**Guides:**
- Writing (voice, word list, formats, Georgian).
- Implementation (work plan, token-to-QML map, file-to-card map, settings keys).
- This changelog.

**To do in the repos:** everything in the Implementation guide. Nothing has been implemented yet.

### Amended 2026-10-23 (no token changes)

**Overview:** rebuilt after macOS Mission Control. The windows fly from their real places into a spread that keeps their proportions and relative sizes, and back on close; the workspaces sit along the top as labels and slide down into thumbnails on hover or while dragging a window. No search (the app launcher has it), no workspace pager at the bottom, no blur on the backdrop. See the Overview card.

**Dock:** the Pen is gone. After the workspace groups come the minimized windows (one tile each with the window's picture, like macOS — Dock 1.2.1; 1.2.0 had a group with a thumbnail panel) and Downloads (the ewe browser's, with a progress ring and a list). See the Dock card.

**Workspaces on several displays:** every display numbers its own workspaces 1, 2, 3 … (macOS's separate Spaces); a Shared setting makes it one set across all displays. The Dock's workspace groups and the Overview's strip follow (ewe 0.35, Dock 1.3.0). See the two cards.

**To do in the repos:** ewe 0.34 and Dock 1.2.0 implement both. The two cards' `preview.html` still show the old designs.

## Version 2 and earlier

**Foundations:**
- Palette built on ewellow (#eeb407) and near-black.
- Geist and Geist Mono with a Georgian fallback.
- The type scale and weights.
- Spacing, radius, border, size, shadow and gradient tokens.
- The Ewe look (8px / 10px radii, 28px controls, 1px outlines).
- A 1px focus ring.
- The UX values, based on Nielsen's heuristics.

**Color:**
- Ewe Dark and Ewe Light as built-in schemes.
- The user scheme model.
- Role derivation and its contrast guarantees.

**Components:** the first 70, from Button to Wallpaper picker.

**Migration:** the map from today's Fluent 2 token names.
