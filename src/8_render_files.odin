package hello

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:strings"
import time "core:time"
import rl "vendor:raylib"

// TODO: move to config file
SCROLL_TRACK_OPACITY :: 0.3
MIN_THUMB_HEIGHT :: 20.0
SCROLL_BAR_WIDTH :: 16

@(private)
scroll_position: f64 = 0

@(private)
is_dragging_scroll := false


get_scroll_position :: proc() -> f64 {
	return scroll_position
}

set_scroll_positon :: proc(new_scroll_position: f64) {
	scroll_position = new_scroll_position
}

render_entries :: proc(
	entries: [dynamic]FileEntry,
	panel_x: i32,
	panel_y: i32,
	panel_width: i32,
	panel_height: i32,
	padding_x: i32,
	padding_y: i32,
) {
	// TODO: move down
	get_stripe_height :: proc(font_size: f32, padding_y: i32) -> i32 {
		return i32(font_size + (font_size / 2)) + padding_y
	}

	// TODO: GLOBAL
	if global_font == nil {
		return
	}
	font := global_font.?
	font_size := f32(global_app_config.font_size)

	stripe_height := get_stripe_height(font_size, padding_y)
	entries_len := len(entries)

	handle_scroll_events(stripe_height, entries_len, panel_height)
	scroll_position := get_scroll_position()

	// TODO: do not use global padding
	panel_y_plus_scroll := i32(scroll_position) + panel_y

	for &record, index in entries {
		text_x := f32(panel_x + padding_x)

		stripe_x := text_x - f32(padding_x)
		stripe_y := f32(panel_y_plus_scroll) + f32(stripe_height) * f32(index)
		text_y := stripe_y + (f32(stripe_height) - font_size) / 2.0

		// The entire row is above the panel.
		if stripe_y + f32(stripe_height) <= f32(panel_y) {
			continue
		}

		// The entire row is below the panel.
		if stripe_y >= f32(panel_y + panel_height) {
			break
		}

		// TODO: looks like scissor mode is very heavy, try to optimize later
		// Clip both the row and its text to the panel bounds.
		rl.BeginScissorMode(panel_x, panel_y, panel_width, panel_height)

		skip_frame := render_stripe(
			record,
			auto_cast index,
			auto_cast stripe_x,
			auto_cast stripe_y,
			panel_width,
			panel_height,
			panel_x,
			panel_y,
			stripe_height,
		)
		if skip_frame {
			rl.EndScissorMode()
			break
		}

		if index == 0 {
			c_record_info := rl.TextFormat("| %s |", record.name)
			rl.DrawTextEx(font, c_record_info, {text_x, text_y}, f32(font_size), 0, PALETTE.FONT)
			rl.EndScissorMode()
			continue
		}

		size := format_size(record.size, context.temp_allocator)
		dd_mm_yyyy, hms := format_time(record.modified, context.temp_allocator)

		if !record.is_file {
			size = "--"
		}

		c_record_info := rl.TextFormat(
			"| %s | %s | %s at %s |",
			record.name,
			size,
			dd_mm_yyyy,
			hms,
		)

		rl.DrawTextEx(font, c_record_info, {text_x, text_y}, f32(font_size), 0, PALETTE.FONT)
		rl.EndScissorMode()
	}

	render_scroll_bar(
		panel_x,
		panel_y,
		panel_width,
		panel_height,
		f64(stripe_height) * f64(entries_len),
		scroll_position,
	)

	/* procedures *************************************************************/

	handle_scroll_events :: proc(stripe_height: i32, entries_len: int, panel_height: i32) {
		max_scroll := f64(stripe_height * i32(entries_len) - panel_height) * -1.0
		min_position := math.min(max_scroll, 0)

		// handle mouse wheel scroll
		// TODO: GLOBAL
		mouse_wheel_move := global_scroll_mouse_wheel_accumulator
		set_scroll_positon(
			math.max(min_position, math.min(get_scroll_position() + mouse_wheel_move, 0)),
		)

		if is_dragging_scroll && rl.IsMouseButtonDown(.LEFT) {
			content_height := f64(stripe_height) * f64(entries_len)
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

	get_scroll_bar_x :: proc(panel_x, panel_width: i32) -> i32 {
		return panel_x + panel_width - SCROLL_BAR_WIDTH
	}

	get_scroll_bar_track_rect :: proc(
		panel_x, panel_y, panel_width, panel_height: i32,
	) -> rl.Rectangle {
		return rl.Rectangle {
			auto_cast get_scroll_bar_x(panel_x, panel_width),
			auto_cast panel_y,
			auto_cast SCROLL_BAR_WIDTH,
			auto_cast panel_height,
		}
	}

	is_mouse_over_scroll_bar :: proc(panel_x, panel_y, panel_width, panel_height: i32) -> bool {
		mouse_position := rl.GetMousePosition()
		scroll_bar_rect := get_scroll_bar_track_rect(panel_x, panel_y, panel_width, panel_height)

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

	render_scroll_bar :: proc(
		panel_x, panel_y, panel_width, panel_height: i32,
		content_height, scroll_offset: f64,
	) {
		if panel_height <= 0 || content_height <= f64(panel_height) {
			return // No scrolling needed.
		}

		track_height := f64(panel_height)
		scroll_range := content_height - track_height
		thumb_height := get_thumb_height(panel_height, content_height)
		progress := math.max(0.0, math.min(1.0, -scroll_offset / scroll_range))

		bar_width: i32 = SCROLL_BAR_WIDTH
		bar_x := panel_x + panel_width - bar_width
		bar_y := panel_y + i32(progress * f64(panel_height - thumb_height))

		track_rect := get_scroll_bar_track_rect(panel_x, panel_y, panel_width, panel_height)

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

	// we must skip frame if true was returned
	@(require_results)
	render_stripe :: proc(
		record: FileEntry,
		index: i32,
		stripe_x: i32,
		stripe_y: i32,
		panel_width: i32,
		panel_height: i32,
		panel_x: i32,
		panel_y: i32,
		stripe_height: i32,
	) -> bool {
		// TODO: GLOBAL			
		selected_index := global_app_config.state.selected_index
		rect: rl.Rectangle = {
			auto_cast stripe_x,
			auto_cast stripe_y,
			f32(panel_width),
			f32(stripe_height),
		}

		hover := false
		if !is_mouse_over_scroll_bar(panel_x, panel_y, panel_width, panel_height) {
			mouse_position := rl.GetMousePosition()

			if mouse_position.y < f32(panel_y) || mouse_position.y >= f32(panel_y + panel_height) {
				hover = false
			} else {
				hover = rl.CheckCollisionPointRec(mouse_position, rect)
			}

			skip_frame := false
			if hover {
				if is_double_clicked(index) {
					skip_frame = open_entry(record)
				} else if rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
					// TODO: GLOBAL
					global_app_config.state.selected_index = index
				}
			}

			if skip_frame {
				return true
			}
		}

		color: rl.Color

		// selected
		if index == selected_index {
			color = PALETTE.TERTIARY
			// hover
		} else if hover {
			color = PALETTE.ACCENT
			// darker stripe
		} else if index % 2 == 0 {
			color = rl.ColorAlpha(PALETTE.PRIMARY, 0.9)
			// default stripe
		} else {
			color = PALETTE.PRIMARY
		}

		// ACTUAL RENDER
		rl.DrawRectangleRec(rect, color)

		return false
		/************************************************************************/

		is_double_clicked :: proc(hovered_index: i32) -> bool {
			if !rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
				return false
			}

			now := rl.GetTime()
			// TODO: GLOBAL
			double_click_interval := global_app_config.state.double_click_interval
			last_click_time := &global_app_config.state.last_click_time
			last_clicked_row := &global_app_config.state.last_clicked_row

			if hovered_index >= 0 &&
			   hovered_index == last_clicked_row^ &&
			   now - last_click_time^ <= double_click_interval {
				log.debugf("double clicked index %v", hovered_index)
				last_clicked_row^ = -1
				return true
			} else {
				last_clicked_row^ = hovered_index
				last_click_time^ = now
				return false
			}
		}
	}

	// returned values should be deleted by caller
	format_time :: proc(
		t: time.Time,
		allocator := context.allocator,
	) -> (
		dd_mm_yyyy, hms: string,
	) {
		buf1: [time.MIN_YYYY_DATE_LEN]u8
		dd_mm_yyyy = time.to_string_dd_mm_yyyy(t, buf1[:])
		dd_mm_yyyy = strings.clone(dd_mm_yyyy, allocator)

		buf2: [time.MIN_HMS_LEN]u8
		hms = time.to_string_hms(t, buf2[:])
		hms = strings.clone(hms, allocator)

		return dd_mm_yyyy, hms
	}

	// returned string should be freed by caller
	format_size :: proc(size: i64, allocator := context.allocator) -> string {
		// note: use base 10 for file sizes
		kilo :: 1000
		mega :: kilo * 1000
		giga :: mega * 1000
		tera :: giga * 1000

		if size < kilo {
			return fmt.aprintf("%v B", size, allocator = allocator)
		}

		if size < mega {
			s_kilo := f32(size) / f32(kilo)
			return fmt.aprintf("%.f KB", s_kilo, allocator = allocator)
		}

		if size < giga {
			s_mega := f32(size) / f32(mega)
			return fmt.aprintf("%.1f MB", s_mega, allocator = allocator)
		}

		if size < tera {
			s_giga := f32(size) / f32(giga)
			return fmt.aprintf("%.2f GB", s_giga, allocator = allocator)
		}

		log.error(size, "is above Tera byte?")
		os.exit(1)
	}
}
