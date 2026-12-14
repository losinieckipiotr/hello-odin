package hello

import "core:c"
import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"
import time "core:time"

import rl "vendor:raylib"

LINE_HEIGHT :: 1.5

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

render_fps_in_window_title :: proc() {
	fps := rl.GetFPS()
	frame_time_ms := rl.GetFrameTime() * 1000

	window_title := strings.clone_to_cstring(global_app_config.window_title)
	defer delete(window_title)

	fpsText := rl.TextFormat("%s - FPS: %d - %.2f ms", window_title, fps, frame_time_ms)

	rl.SetWindowTitle(fpsText)
}

render_background :: proc() {
	rl.ClearBackground(PALETTE.BACKGROUND)
}

get_text_y :: proc(padding: i32, index: i32, font_size: f32) -> f32 {
	// return f32(2 * padding) + (f32(index) * font_size * LINE_HEIGHT)
	return f32((f32(padding) * LINE_HEIGHT) + f32(get_stripe_height(font_size) * index))
	// return f32(f32(index) * font_size) + auto_cast padding
}

render_records :: proc(files: [dynamic]FileEntry) {
	if global_font == nil {
		return
	}
	font := global_font.?

	padding := global_app_config.padding
	font_size := f32(global_app_config.font_size)
	window_width := rl.GetScreenWidth()
	window_height := rl.GetScreenHeight()

	// line_idx: c.int = 0
	for record, index in files {
		renderStripe(auto_cast index)

		size := format_size(record.size)
		dd_mm_yyyy, hms := format_time(record.modified)
		defer {
			delete(dd_mm_yyyy)
			delete(hms)
		}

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

		text_x := f32(2 * padding)
		text_y := get_text_y(padding, auto_cast index, font_size)

		rl.DrawTextEx(font, c_record_info, {text_x, text_y}, f32(font_size), 0, PALETTE.FONT)
	}

	renderStripe :: proc(index: i32) {
		window_width := rl.GetScreenWidth()
		window_height := rl.GetScreenHeight()
		padding := global_app_config.padding
		font_size := f32(global_app_config.font_size)


		text_y := get_text_y(padding, index, font_size)
		next_text_y := get_text_y(padding, index + 1, font_size)

		stripe_height := get_stripe_height(font_size)

		rect: rl.Rectangle = {
			auto_cast padding,
			f32(text_y) - (f32(padding) / 2.0),
			f32(window_width - 2 * padding),
			f32(stripe_height),
		}

		mouse_position := rl.GetMousePosition()
		hover := rl.CheckCollisionPointRec(mouse_position, rect)

		if hover {
			if rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
				log.debugf("CLICKED ON LINE: %v", index)
			}
		}

		color: rl.Color
		if hover {
			color = PALETTE.ACCENT
		} else if index == 0 {
			color = PALETTE.TERTIARY
		} else if index % 2 == 0 {
			color = PALETTE.PRIMARY
		} else {
			color = rl.ColorAlpha(PALETTE.PRIMARY, 0.9)
		}

		rl.DrawRectangleRec(rect, color)

	}

	format_time :: proc(t: time.Time) -> (dd_mm_yyyy, hms: string) {
		buf1: [time.MIN_YYYY_DATE_LEN]u8
		dd_mm_yyyy = time.to_string_dd_mm_yyyy(t, buf1[:])
		dd_mm_yyyy = strings.clone(dd_mm_yyyy)

		buf2: [time.MIN_HMS_LEN]u8
		hms = time.to_string_hms(t, buf2[:])
		hms = strings.clone(hms)

		return
	}

	format_size :: proc(size: i64) -> string {
		// note: use base 10 for file sizes
		kilo :: 1000
		mega :: kilo * 1000
		giga :: mega * 1000
		tera :: giga * 1000

		if size < kilo {
			return fmt.tprint(size, "B")
		}

		if size < mega {
			s_kilo := f32(size) / f32(kilo)
			return fmt.tprintf("%.f KB", s_kilo)
		}

		if size < giga {
			s_mega := f32(size) / f32(mega)
			return fmt.tprintf("%.1f MB", s_mega)
		}

		if size < tera {
			s_giga := f32(size) / f32(giga)
			return fmt.tprintf("%.2f GB", s_giga)
		}

		log.error(size, "is above Tera byte?")
		os.exit(1)
	}
}

get_stripe_height :: proc(font_size: f32) -> i32 {
	return i32(font_size + (font_size / 2))
}

render :: proc() {
	rl.BeginDrawing()
	defer rl.EndDrawing()

	window_width := rl.GetScreenWidth()
	window_height := rl.GetScreenHeight()

	render_fps_in_window_title()
	render_background()

	files := global_app_config.state.files

	stripe_height := get_stripe_height(f32(global_app_config.font_size))
	max_screen_stripes := min(window_height / stripe_height, i32(len(files)))
	// max_screen_stripes := window_height / stripe_height

	render_records(files)


	padding := global_app_config.padding

	window_border := rl.Rectangle{0, 0, f32(window_width), f32(window_height)}

	rl.DrawRectangleLinesEx(window_border, f32(padding), PALETTE.BACKGROUND)

	if rl.GuiButton(
		{
			f32(window_width - (2 * padding) - 120),
			f32(window_height - (2 * padding) - 30),
			120,
			30,
		},
		"#191#Show Message",
	) {
		show_message_box = true
	}

	if show_message_box {
		btn_active: c.int = -1
		rl.GuiMessageBox(
			{85, 70, 250, 100},
			"#191#Message Box",
			"Hi! This is a message!",
			"Ok;Cancel",
			&btn_active,
		)

		if btn_active >= 0 {
			show_message_box = false

			switch btn_active {
			case 0:
				log.info("X clicked")
			case 1:
				log.info("Ok clicked")
			case 2:
				log.info("Cancel clicked")
			}
		}
	}
}
