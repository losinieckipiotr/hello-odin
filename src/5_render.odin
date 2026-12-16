package hello

import "base:runtime"
import "core:c"
import "core:strings"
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

// TODO: move to config file
COLOR_PRIMARY :: rl.Color{0x1A, 0x30, 0x37, 0xFF}
COLOR_SECONDARY :: rl.Color{0x42, 0x57, 0x61, 0xFF}
COLOR_TERTIARY :: rl.Color{0x45, 0x21, 0x44, 0xFF}
COLOR_BACKGROUND :: rl.Color{0x0C, 0x09, 0x10, 0xFF}
COLOR_ACCENT :: rl.Color{0xCC, 0x55, 0x00, 0xFF}
COLOR_FONT :: rl.Color{0xFF, 0xFF, 0xFF, 0xFF}

// TODO: getter?
PALETTE :: ColorPallette {
	PRIMARY    = COLOR_PRIMARY,
	SECONDARY  = COLOR_SECONDARY,
	TERTIARY   = COLOR_TERTIARY,
	BACKGROUND = COLOR_BACKGROUND,
	ACCENT     = COLOR_ACCENT,
	FONT       = COLOR_FONT,
}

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

		font := global_font
		font_size := global_app_config.font_size
		if font != nil {
			render_entries(
				font.?,
				auto_cast font_size,
				files,
				panel_x,
				panel_y,
				panel_width,
				panel_height,
				padding,
				padding_y,
			)
		}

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


	render_border :: proc() {
		window_width := global_app_config.window_width
		window_height := global_app_config.window_height
		padding := global_app_config.padding
		window_border := rl.Rectangle{0, 0, f32(window_width), f32(window_height)}

		rl.DrawRectangleLinesEx(window_border, f32(padding), PALETTE.FONT)
	}
	/* **************************************************************************/
}
