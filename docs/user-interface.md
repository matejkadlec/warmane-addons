# Warmane Addons (3.3.5a) - UI Notes

## Esc-close behavior for custom frames
- WoW uses `UISpecialFrames` for `Esc` closing.
- If multiple custom frames are open, close order is affected by `UISpecialFrames` membership.
- Practical pattern:
  - Remove all custom frame names from `UISpecialFrames` with `table.remove`: a name set to `nil` leaves a hole in the list that other AddOns use too.
  - Re-add only the topmost frame (WIT: the export dialog, then the table).
  - Recompute this on frame `OnShow` and `OnHide`.

## Button styling in custom frames
- `UIPanelButtonTemplate` gives reliable text centering and consistent 3.3.5a behavior.
- For tinted styles (red button + yellow text):
  - Keep panel textures (`UI-Panel-Button-Up/Down/Highlight`)
  - Apply vertex color on normal/pushed/highlight textures.
  - Color button label font string explicitly.

## Frame modularization approach
- Keep event/combat logic in main addon file.
- Move UI builders into `ui/` modules (stats table, export dialog, settings, special-frame behavior).
- Keep shared constants in `vars/` to avoid repeated hardcoded values.
