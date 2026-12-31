#+test
package hello

import "core:testing"

@(test)
selected_file_scrolls_into_view :: proc(t: ^testing.T) {
	cases := [?]struct {
		position: f64,
		index: int,
		expected: f64,
	}{
		{0, 3, 0},
		{0, 4, -20},
		{-100, 2, -40},
		{-100, 9, -120},
		{-100, 0, 0},
	}

	for tc in cases {
		panel := PanelData {
			rect = {panel_y = 10, panel_height = 80},
			content_height = 200,
			scroll_position = tc.position,
		}
		scroll_file_into_view(&panel, tc.index, 20)
		testing.expect_value(t, panel.scroll_position, tc.expected)
	}
}

@(test)
selected_file_scroll_handles_oversized_row :: proc(t: ^testing.T) {
	panel := PanelData {
		rect = {panel_y = 10, panel_height = 10},
		content_height = 100,
	}
	scroll_file_into_view(&panel, 2, 20)
	testing.expect_value(t, panel.scroll_position, -40)
}
