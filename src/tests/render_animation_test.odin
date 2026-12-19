#+test
package hello

import "core:testing"

@(test)
selection_animation_reverses_smoothly :: proc(t: ^testing.T) {
	animation: Animation
	testing.expect(t, animation_amount(&animation, true, 1) == 0)
	testing.expect(t, animation_amount(&animation, true, 1.125) == 0.875)
	testing.expect(t, animation_amount(&animation, false, 1.125) == 0.875)
	testing.expect(t, animation_amount(&animation, false, 1.25) == 0.109375)
	testing.expect(t, animation_amount(&animation, false, 1.375) == 0)
}

@(test)
offscreen_row_resets_animations_per_panel :: proc(t: ^testing.T) {
	file: FileEntry
	panel := PanelData {
		id           = PANEL_LEFT_ID,
		render_frame = 1,
	}
	prepare_file_animations(&file, &panel, false)
	file.hover_animation[0].target = 1
	file.selection_animation[0].target = 1
	file.hover_animation[1].target = 1

	panel.render_frame = 3
	prepare_file_animations(&file, &panel, false)
	testing.expect(t, file.hover_animation[0].target == 0)
	testing.expect(t, file.selection_animation[0].target == 0)
	testing.expect(t, file.hover_animation[1].target == 1)

	panel.render_frame = 5
	prepare_file_animations(&file, &panel, true)
	testing.expect(t, file.selection_animation[0].from == 1)
	testing.expect(t, file.selection_animation[0].target == 1)
}
