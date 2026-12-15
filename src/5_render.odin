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

PALETTE :: ColorPallette {
	PRIMARY    = COLOR_PRIMARY,
	SECONDARY  = COLOR_SECONDARY,
	TERTIARY   = COLOR_TERTIARY,
	BACKGROUND = COLOR_BACKGROUND,
	ACCENT     = COLOR_ACCENT,
	FONT       = COLOR_FONT,
}


scroll_position: f64 = 0

render :: proc() {
	rl.BeginDrawing()
	defer rl.EndDrawing()

	render_fps_in_window_title()
	render_background()

	font_size := global_app_config.font_size

	get_stripe_height :: proc(font_size: f32) -> i32 {
		return i32(font_size + (font_size / 2))
	}

	// scroll_start = (get_stripe_height(auto_cast font_size) * 40) * -1

	when !IMAGE_POC {
		files := global_app_config.state.files
		render_entries(files, scroll_position)
	}

	stripe_height := get_stripe_height(auto_cast font_size)
	window_height := global_app_config.window_height
	files_len := len(files)
	padding := global_app_config.padding

	// note: we must reset accumulator if it is non zero
	mouse_wheel_move := global_scroll_mouse_wheel_accumulator
	if mouse_wheel_move != 0 {
		global_scroll_mouse_wheel_accumulator = 0 // here is reset
	}

	max_scroll := f64(stripe_height * i32(files_len) - (window_height - 2 * padding)) * -1.0
	scroll_position = math.max(max_scroll, math.min(scroll_position + mouse_wheel_move, 0))
	// log.debugf("mouse_wheel_move: %v", mouse_wheel_move)

	render_border()

	return

	/* procedures ***************************************************************/

	render_border :: proc() {
		window_width := global_app_config.window_width
		window_height := global_app_config.window_height
		padding := global_app_config.padding
		window_border := rl.Rectangle{0, 0, f32(window_width), f32(window_height)}

		rl.DrawRectangleLinesEx(window_border, f32(padding), PALETTE.BACKGROUND)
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

	render_entries :: proc(entries: [dynamic]FileEntry, start_x: f64) {
		if global_font == nil {
			return
		}

		font := global_font.?
		padding := global_app_config.padding
		font_size := f32(global_app_config.font_size)
		window_height := global_app_config.window_height

		for &record, index in entries {
			// TODO: not needed as procedure?
			get_text_y :: proc(start_x: i32, padding: i32, font_size: f32, index: int) -> f32 {
				// return f32(2 * padding) + (f32(index) * font_size * LINE_HEIGHT)
				return f32(
					f32(start_x + padding) + f32(get_stripe_height(font_size) * auto_cast index),
				)
				// return f32(f32(index) * font_size) + auto_cast padding
			}

			text_y := get_text_y(auto_cast start_x, padding, font_size, index)

			// we are outside of screen, stop rendering
			if text_y >= f32(window_height) {
				return
			}


			// we are outside of screen from the other side, skip this line
			y_plus_height: i32 = auto_cast text_y + get_stripe_height(font_size)
			if y_plus_height < 0 {
				log.debugf("skipping: %v", index)
				continue
			}

			window_width := global_app_config.window_width
			skip_frame := render_record_bg(record, auto_cast index, text_y, window_width)
			if skip_frame {
				break
			}

			text_x := f32(2 * padding)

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
		}

		/* procedures *************************************************************/


		// we must skip frame if true was returned
		@(require_results)
		render_record_bg :: proc(
			record: FileEntry,
			index: i32,
			text_y: f32,
			window_height: c.int,
		) -> bool {
			window_width := global_app_config.window_width
			padding := global_app_config.padding
			font_size := f32(global_app_config.font_size)
			selected_index := global_app_config.state.selected_index
			stripe_height := get_stripe_height(font_size)

			rect: rl.Rectangle = {
				auto_cast padding,
				f32(text_y) - (f32(padding) / 2.0),
				f32(window_width - 2 * padding),
				f32(stripe_height),
			}

			mouse_position := rl.GetMousePosition()
			hover := rl.CheckCollisionPointRec(mouse_position, rect)

			is_double_clicked :: proc(hovered_index: i32) -> bool {
				if !rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
					return false
				}

				now := rl.GetTime()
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

			skip_frame := false
			if hover {
				if is_double_clicked(index) {
					skip_frame = open_entry(record)
				} else if rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
					global_app_config.state.selected_index = index
				}
			}

			if skip_frame {
				return true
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

	/* **************************************************************************/
}
