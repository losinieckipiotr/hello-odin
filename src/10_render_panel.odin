package hello

import "core:math"
import rl "vendor:raylib"

// TODO: move to config file
SCROLL_TRACK_OPACITY :: 0.3
MIN_THUMB_HEIGHT :: 20.0
SCROLL_BAR_WIDTH :: 16

_scroll_position: f64 = 0

get_scroll_position :: proc() -> f64 {
	return _scroll_position
}

set_scroll_positon :: proc(new_scroll_position: f64) {
	_scroll_position = new_scroll_position
}

is_dragging_scroll := false

PanelRect :: struct {
	panel_x, panel_y, panel_width, panel_height: i32,
}

render_panel_start :: proc(panel_rect: PanelRect, content_height: f64) -> f64 {
	handle_scroll_events(content_height, panel_rect.panel_height)

	scroll_position := get_scroll_position()

	// Clip both the row and its text to the panel bounds.
	rl.BeginScissorMode(
		panel_rect.panel_x,
		panel_rect.panel_y,
		panel_rect.panel_width,
		panel_rect.panel_height,
	)

	return scroll_position

	handle_scroll_events :: proc(content_height: f64, panel_height: i32) {
		max_scroll := (content_height - f64(panel_height)) * -1.0
		min_position := math.min(max_scroll, 0)

		// handle mouse wheel scroll
		// TODO: GLOBAL
		mouse_wheel_move := global_scroll_mouse_wheel_accumulator
		set_scroll_positon(
			math.max(min_position, math.min(get_scroll_position() + mouse_wheel_move, 0)),
		)

		if is_dragging_scroll && rl.IsMouseButtonDown(.LEFT) {
			scroll_range := content_height - f64(panel_height)

			if panel_height > 0 && scroll_range > 0 {
				thumb_height := get_thumb_height(panel_height, content_height)
				travel := panel_height - thumb_height

				if travel > 0 {
					delta := f64(rl.GetMouseDelta()[1])
					new_position := get_scroll_position() - delta * scroll_range / f64(travel)
					set_scroll_positon(math.max(min_position, math.min(new_position, 0)))
				}
			}
		}
	}
}

render_panel_end :: proc(panel_rect: PanelRect, content_height: f64) {
	render_scroll_bar(panel_rect, content_height, get_scroll_position())
	rl.EndScissorMode()

	render_scroll_bar :: proc(panel_rect: PanelRect, content_height, scroll_offset: f64) {
		if panel_rect.panel_height <= 0 || content_height <= f64(panel_rect.panel_height) {
			return // No scrolling needed.
		}

		panel_x := panel_rect.panel_x
		panel_y := panel_rect.panel_y
		panel_height := panel_rect.panel_height
		panel_width := panel_rect.panel_width

		track_height := f64(panel_height)
		scroll_range := content_height - track_height
		thumb_height := get_thumb_height(panel_height, content_height)
		progress := math.max(0.0, math.min(1.0, -scroll_offset / scroll_range))

		bar_width: i32 = SCROLL_BAR_WIDTH
		bar_x := panel_x + panel_width - bar_width
		bar_y := panel_y + i32(progress * f64(panel_height - thumb_height))

		track_rect := get_scroll_bar_track_rect(panel_rect)

		thumb_rect := rl.Rectangle {
			auto_cast bar_x,
			auto_cast bar_y,
			auto_cast bar_width,
			auto_cast thumb_height,
		}

		if rl.IsMouseButtonPressed(.LEFT) {
			mouse_position := rl.GetMousePosition()

			if rl.CheckCollisionPointRec(mouse_position, thumb_rect) {
				is_dragging_scroll = true
			} else if rl.CheckCollisionPointRec(mouse_position, track_rect) {
				travel := panel_height - thumb_height
				if travel > 0 {
					thumb_top := f64(mouse_position.y) - f64(panel_y) - f64(thumb_height) / 2.0
					clicked_progress := math.max(0.0, math.min(1.0, thumb_top / f64(travel)))
					set_scroll_positon(-clicked_progress * scroll_range)
				}
			}
		}
		if rl.IsMouseButtonReleased(.LEFT) {
			is_dragging_scroll = false
		}

		// render track
		rl.DrawRectangleRec(track_rect, rl.ColorAlpha(PALETTE.SECONDARY, SCROLL_TRACK_OPACITY))
		// render thumb
		rl.DrawRectangleRec(thumb_rect, PALETTE.SECONDARY)
	}
}

is_mouse_over_scroll_bar :: proc(panel_rect: PanelRect) -> bool {
	mouse_position := rl.GetMousePosition()
	scroll_bar_rect := get_scroll_bar_track_rect(panel_rect)

	return rl.CheckCollisionPointRec(mouse_position, scroll_bar_rect)
}

get_thumb_height :: proc(panel_height: i32, content_height: f64) -> i32 {
	track_height := f64(panel_height)

	return i32(
		math.min(
			track_height,
			math.max(MIN_THUMB_HEIGHT, track_height * track_height / content_height),
		),
	)
}

get_scroll_bar_track_rect :: proc(panel_rect: PanelRect) -> rl.Rectangle {
	scroll_bar_x := panel_rect.panel_x + panel_rect.panel_width - SCROLL_BAR_WIDTH
	return rl.Rectangle {
		auto_cast scroll_bar_x,
		auto_cast panel_rect.panel_y,
		auto_cast SCROLL_BAR_WIDTH,
		auto_cast panel_rect.panel_height,
	}
}
