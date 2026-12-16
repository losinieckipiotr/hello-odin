package hello

import "base:runtime"
import "core:c"
import "core:c/libc"
import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:strings"
import time "core:time"
import rl "vendor:raylib"

// UI state
show_message_box := false

ColorPallette :: struct {
	PRIMARY:    rl.Color,
	SECONDARY:  rl.Color,
	TERTIARY:   rl.Color,
	BACKGROUND: rl.Color,
	ACCENT:     rl.Color,
	FONT:       rl.Color,
}

COLOR_PRIMARY :: rl.Color{0x1A, 0x30, 0x37, 0xFF}
COLOR_SECONDARY :: rl.Color{0x42, 0x57, 0x61, 0xFF}
COLOR_TERTIARY :: rl.Color{0x45, 0x21, 0x44, 0xFF}
COLOR_BACKGROUND :: rl.Color{0x0C, 0x09, 0x10, 0xFF}
COLOR_ACCENT :: rl.Color{0xCC, 0x55, 0x00, 0xFF}
COLOR_FONT :: rl.Color{0xFF, 0xFF, 0xFF, 0xFF}

SCROLL_TRACK_OPACITY :: 0.3
MIN_THUMB_HEIGHT :: 20.0

PALETTE :: ColorPallette {
	PRIMARY    = COLOR_PRIMARY,
	SECONDARY  = COLOR_SECONDARY,
	TERTIARY   = COLOR_TERTIARY,
	BACKGROUND = COLOR_BACKGROUND,
	ACCENT     = COLOR_ACCENT,
	FONT       = COLOR_FONT,
}

SCROLL_BAR_WIDTH :: 16

// TODO: refactor scrolling state somewhere

_scroll_position: f64 = 0

get_scroll_position :: proc() -> f64 {
	return _scroll_position
}

set_scroll_positon :: proc(scroll_position: f64) {
	_scroll_position = scroll_position
}

_is_dragging_scroll := false

render :: proc() {
	rl.BeginDrawing()
	defer rl.EndDrawing()
	// reset custom scroll events accumulator
	defer {
		mouse_wheel_move := global_scroll_mouse_wheel_accumulator
		if mouse_wheel_move != 0 {
			global_scroll_mouse_wheel_accumulator = 0
		}
	}

	render_fps_in_window_title()
	render_background()

	when !IMAGE_POC {
		files := global_app_config.state.files

		window_width := global_app_config.window_width
		window_height := global_app_config.window_height
		padding := global_app_config.padding
		panel_x: i32 = padding
		panel_y: i32 = padding
		panel_width := window_width - 2 * padding
		panel_height := window_height - 2 * padding
		padding_x := padding
		padding_y := padding / 2

		// render_panel_start()
		// TODO: implement border
		render_entries(files, panel_x, panel_y, panel_width, panel_height, padding, padding_y)
		// render_panel_end()
	}


	// render_border()

	return

	/* procedures ***************************************************************/

	PanelId :: distinct int

	render_panel_start :: proc(x: int, y: int, width: int, height: int, scroll: bool) -> PanelId {
		return 1
	}

	render_panel_end :: proc(panel_id: int) {
	}

	render_fps_in_window_title :: proc() {
		fps := rl.GetFPS()
		frame_time_ms := rl.GetFrameTime() * 1000

		window_title := strings.clone_to_cstring(
			global_app_config.window_title,
			context.temp_allocator,
		)

		fpsText := rl.TextFormat("%s - FPS: %d - %.2f ms", window_title, fps, frame_time_ms)

		rl.SetWindowTitle(fpsText)
	}

	render_background :: proc() {
		rl.ClearBackground(PALETTE.BACKGROUND)

		when !IMAGE_POC {
			return

		} else {
			render_test_texture()
			return

			render_test_texture :: proc() {
				window_width := global_app_config.window_width
				window_height := global_app_config.window_height
				texture_width := global_test_texture.width
				texture_height := global_test_texture.height

				scale: f32
				if (window_height < window_width) {
					scale = f32(window_height) / f32(texture_height)
				} else {
					scale = f32(window_width) / f32(texture_width)
				}


				texture_x: f32 = 0
				texture_y: f32 = 0

				scaled_texture_w := f32(texture_width) * scale

				if f32(window_width) > scaled_texture_w {
					texture_x = f32(window_width / 2) - f32(scaled_texture_w / 2)
				}

				scaled_texture_h := f32(texture_height) * scale

				if f32(window_height) > scaled_texture_h {
					texture_y = f32(window_height / 2) - f32(scaled_texture_h / 2)
				}

				rl.DrawTextureEx(
					global_test_texture,
					{texture_x, texture_y},
					0,
					scale,
					{255, 255, 255, 255},
				)
			}
		}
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
				rl.DrawTextEx(
					font,
					c_record_info,
					{text_x, text_y},
					f32(font_size),
					0,
					PALETTE.FONT,
				)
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

			if _is_dragging_scroll && rl.IsMouseButtonDown(.LEFT) {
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

		is_mouse_over_scroll_bar :: proc(
			panel_x, panel_y, panel_width, panel_height: i32,
		) -> bool {
			mouse_position := rl.GetMousePosition()
			scroll_bar_rect := get_scroll_bar_track_rect(
				panel_x,
				panel_y,
				panel_width,
				panel_height,
			)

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
					_is_dragging_scroll = true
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
				_is_dragging_scroll = false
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

				if mouse_position.y < f32(panel_y) ||
				   mouse_position.y >= f32(panel_y + panel_height) {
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
		/**************************************************************************/
	}

	render_border :: proc() {
		window_width := global_app_config.window_width
		window_height := global_app_config.window_height
		padding := global_app_config.padding
		window_border := rl.Rectangle{0, 0, f32(window_width), f32(window_height)}

		rl.DrawRectangleLinesEx(window_border, f32(padding), PALETTE.FONT)
	}
	/* **************************************************************************/
}
