#+test
package hello

import "core:testing"

@(test)
panel_layout_respects_border :: proc(t: ^testing.T) {
	cases := [?]struct {
		window_width, padding, panel_width, divider_width: i32,
	}{
		{566, 7, 274, 4},
		{567, 7, 275, 3},
		{566, 0, 282, 2},
		{567, 0, 283, 1},
	}

	for tc in cases {
		left, right, divider := get_panel_layout(tc.window_width, 424, tc.padding)
		testing.expect(t, left.panel_x == tc.padding)
		testing.expect(t, left.panel_width == tc.panel_width)
		testing.expect(t, right.panel_width == tc.panel_width)
		testing.expect(t, divider.panel_width == tc.divider_width)
		testing.expect(t, left.panel_x + left.panel_width == divider.panel_x)
		testing.expect(t, divider.panel_x + divider.panel_width == right.panel_x)
		testing.expect(t, right.panel_x + right.panel_width == tc.window_width - tc.padding)
		testing.expect(t, 2 * divider.panel_x + divider.panel_width == tc.window_width)
		testing.expect(t, left.panel_y == tc.padding && left.panel_height == 424 - 2 * tc.padding)
		testing.expect(t, right.panel_y == left.panel_y && right.panel_height == left.panel_height)
		testing.expect(t, divider.panel_y == left.panel_y && divider.panel_height == left.panel_height)
	}
}
