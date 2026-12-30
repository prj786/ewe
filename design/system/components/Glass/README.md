# Glass

Glass is how Ewe makes the whole shell translucent — the bar, the dock, the panels that open from them, and the lock-screen card — and how windows fade when transparency is on.

## Settings
| Setting | Range | Default | Effect |
| --- | --- | --- | --- |
| Bar opacity | 0–100 | 100 | The fill of every shell surface: the bar, the dock, the lock-screen card, and the panels, menus and notifications over the windows (those never below 50). Between 10 and 99 what is behind is blurred. The Glass preset sets 80. |
| App blur | on / off | off | Every window at `opacity-app` (85%) with the blur behind; fullscreen windows stay solid. |
| Window transparency | on / off | off | Unfocused windows at `opacity-inactive` (97%). |

## What turns translucent
- Only the fill. Text, glyphs, badges, app icons and the accent fills stay solid.
- Glass surfaces keep their outline (as `glass-border`) so their edge reads over any wallpaper. The bar keeps its line below. No `shadow-float` under glass: it would show through the fill as a grey stain.
- Panels, popups, menus, tooltips, toasts, notifications and the companion follow the same setting, so nothing that opens from a glass bar is a solid slab. They sit over windows, not only the wallpaper, so their fill never goes below 50% (`panelAlphaMin`).
- Two layers of glass do not stack: a card, field or tile inside a glass panel is drawn as a tint of it.
- What asks for a decision or covers the screen stays solid: dialogs (sign-in, pairing, file picker, share picker, Open with), Welcome, the Overview and the in-shell Settings and Komble.

## Roles inside glass
A glass surface remaps the roles its content uses, so components need no glass variants:

| Role | Becomes | Why |
| --- | --- | --- |
| surface fill | `glass-base` (bar) or `glass-raised` (dock, lock card, panels) | the surface at 80%, followed by the setting |
| `accent-subtle` | itself at the panel's opacity | a lit tile is glass like the ones beside it |
| `surface-hover` · `surface-pressed` | `glass-hover` · `glass-pressed` | tint the glass instead of covering it |
| `border-subtle` | `glass-border` | visible on light and dark wallpapers |
| `accent-text` | `glass-accent` | a deeper gold in Ewe Light, so accent text keeps 4.5:1 |
| `text-muted` | `text-secondary` | muted text can't hold 4.5:1 over a bright wallpaper |

Status colors on glass are used for glyphs only, never for text.

## Contrast
- From 80% up, `text-primary`, `text-secondary` and `glass-accent` hold 4.5:1, and status glyphs 3:1, over any wallpaper (checked against white, black, gold and mid-grey) in both built-in schemes. Custom schemes get the same check.
- Below 80%, the Settings slider shows a note: “Text can be hard to read on bright wallpapers.” Nothing is blocked.
- Where blur is unavailable (virtual machines, some NVIDIA setups), the fill is still translucent but sharp; the note suggests 90% or more.

## Blur
- `blur-glass` (about 24px): Hyprland blur size 6, 3 passes, with slight noise, applied to every shell layer except the ones that stay solid.
- The layers' transparent shadow margin is not blurred.
- Blur turns on only when something needs it (bar opacity 10–99, or app blur).

## Do and don't
- Do keep the whole surface on the same opacity; never mix a solid module into a glass bar.
- Don't give a panel an opacity of its own, and don't lower opacity to make something look disabled.
- Don't add color to the glass. The wallpaper already does that.

## What a build provides
`barOpacity` (0–100) · `appBlur` · `windowTransparency` · `blurAvailable`.
