# Logos

ewe's logo is a ewe made of tiled windows. Three parts, each with a meaning:

- **The windows** — five tiles make the body: the desktop you work in.
- **The head** — ewe itself and its own apps. It wears the accent, so it changes with the theme.
- **The earring** — plugins and add-ons: they hook into ewe, and you put them on or take them off.

It was decided on 2026-12-30 and replaced the line-art sheep in a circle. Use these files as they are: never redraw, stretch or add effects to them.

- `ewe-mark.svg`: the logo in one ink (`fill="currentColor"`). For the top bar, printing and every place under 40 real pixels, where a coloured head stops reading as a sheep.
- `ewe-mark-accent-dark.svg`, `ewe-mark-accent-light.svg`: the same drawing with the head in gold, for a dark and for a light ground. Inside ewe the colours are live instead: the windows and the ring take the text colour, the head takes `accent` (on a light scheme `accent-pressed`; plain gold is too pale there), and the back of the ring is the text colour at 65%. The shell draws that with `dotfiles/quickshell/EweMark.qml`, the dock's Apps button through `bin/ewe-icons` (`icons/apps/ewe.apps.svg`).
- `ewe-logo-dark.png`, `ewe-logo-light.png` (1024 × 1024): the two accent versions as pictures, for the repository page, the sign-in screen and the installer.
- `ewe-logo-256.png` (256 × 256) and `ewe-logo-consent-120.png` (120 × 120, on Ewe Dark's ground, for sign-in consent screens).

One drawing for every size; there is no bold cut any more. The logo stands for the whole system. An app never wears it: apps have their own icons (Papirus, painted by `bin/ewe-icons`).

Construction: a body of 360 × 360 units, gaps of 16 between the windows, 24 around the head, on a 512 grid. The ring is a round hoop seen at an angle, and the ear has a slot around its front half. The boot screen's version, one square that splits into the logo in a loop, is `system/plymouth/loader.js`.

Keep clear space around the logo of at least an eighth of its width.
