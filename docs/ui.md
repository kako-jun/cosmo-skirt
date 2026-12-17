# UI scale and settings

## UI scale (HUD and settings follow the screen)

The HUD, the gear and the settings popup are laid out in "UI units". `main.gd` sets the window's content scale factor to `devicePixelRatio`, so normally one unit is one CSS pixel on the web, but never more than `short side / 360` (`UI_MIN_SHORT`): the HUD blocks need a short side of at least 360 units, so on a screen whose short side is under 360 CSS px one unit is slightly under one CSS px. A dpr-1 desktop stays at 1.0; a dpr-3 phone gets about 3, so text and the gear are readable and touch targets are 44+ CSS px. It is re-applied on resize and once after the first frame (the web canvas size is not final in `_ready`). On a short landscape screen (height under 480 units) the HUD goes compact (smaller minimap). It is independent of the 3D render scale (`SCALE_3D`, [performance.md](performance.md)).

Because input positions and deltas arrive in UI units, the look / move / swipe maths in `player.gd` multiplies by `_ui_px()` to keep touch and mouse-look feel in physical pixels, and `settings_ui.gd` converts back to window pixels when it replays a claimed touch as a mouse click. The cheat-sheet (above the empty 64-unit bottom band reserved for hand-tool icons, [hud-view.md](hud-view.md)) is icons plus short words and follows the last input kind ([hud.md](hud.md)).

## Settings (gear icon, top-left)

A gear icon is always shown in the top-left corner (52 units, 8 from the left edge, 6 from the top, inside the safe-area inset; clear of the HUD). Pressing it opens a popup over the running game, no scene change, hanging under the gear from the left edge (kept on screen; `settings_ui.popup_rect()`). It holds two toggles, **camera up/down invert** and **camera left/right invert**, and a close button (clicking the dimmed area or pressing Esc also closes it). The inversions apply to every look input.

- While the popup is open the game ignores look, move and key input, and on PC the pointer is released so the popup can be clicked. Closing it does not re-capture the pointer: click the game view to resume, as after Esc. (While the pointer is captured, press Esc first, then click the gear.)
- Touch: taps on the gear and the popup never reach the look/move zones.
- Settings are saved immediately: browser `localStorage` (`cosmo-skirt.settings`) on the Web, `user://settings.cfg` elsewhere (`settings.gd`; UI in `settings_ui.gd`).
- The popup fades 0.2 s ([fades.md](fades.md)).
