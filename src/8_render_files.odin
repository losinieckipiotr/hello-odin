package hello

import "core:log"
import rl "vendor:raylib"

// TODO: move to config
DARK_STRIPE_OPACITY :: 0.9

render_files :: proc(
	font: rl.Font,
	font_size: f32,
	files: [dynamic]FileEntry,
	panelId: PanelId,
	panel_rect: PanelRect,
	padding_x: i32,
	padding_y: i32,
) {
	stripe_height := i32(font_size + (font_size / 2)) + padding_y
	entries_len := len(files)
	content_height := f64(stripe_height) * f64(entries_len)

	panel := render_panel_start(panelId, panel_rect, content_height)
	defer render_panel_end(panel)

	scroll_position := panel_get_scroll_position(panel)
	panel_y_plus_scroll := i32(scroll_position) + panel_rect.panel_y
	text_x := f32(panel_rect.panel_x + padding_x)
	stripe_x := text_x - f32(padding_x)

	/* rendering file entries in a loop *****************************************/
	for &file, index in files {
		stripe_y := f32(panel_y_plus_scroll) + f32(stripe_height) * f32(index)
		text_y := stripe_y + (f32(stripe_height) - font_size) / 2.0

		// The entire row is above the panel.
		if stripe_y + f32(stripe_height) <= f32(panel_rect.panel_y) {
			continue
		}

		// The entire row is below the panel.
		if stripe_y >= f32(panel_rect.panel_y + panel_rect.panel_height) {
			break
		}

		is_mouse_enabled := !is_mouse_over_scroll_bar(panel)
		skip_frame := render_stripe(
			panel,
			&file,
			auto_cast index,
			auto_cast stripe_x,
			auto_cast stripe_y,
			stripe_height,
			is_mouse_enabled,
		)
		if skip_frame {
			break
		}

		if index == 0 {
			render_first_file(file, font, font_size, text_x, text_y)
		} else {
			render_file(file, font, font_size, text_x, text_y)
		}
	}

	return
}

/* procedures ***************************************************************/

// we must skip frame if true was returned
@(require_results)
render_stripe :: proc(
	panel: ^PanelData,
	file: ^FileEntry,
	index, stripe_x, stripe_y, stripe_height: i32,
	is_mouse_enabled: bool,
) -> bool {
	// TODO: GLOBAL
	selected_index := global_app_config.state.selected_index

	panel_rect := panel.rect

	rect: rl.Rectangle = {
		auto_cast stripe_x,
		auto_cast stripe_y,
		f32(panel_rect.panel_width),
		f32(stripe_height),
	}

	hover := false
	if is_mouse_enabled {
		mouse_position := rl.GetMousePosition()

		if mouse_position.y < f32(panel_rect.panel_y) ||
		   mouse_position.y >= f32(panel_rect.panel_y + panel_rect.panel_height) {
			hover = false
		} else {
			hover = rl.CheckCollisionPointRec(mouse_position, rect)
		}

		skip_frame := false
		if hover {
			if is_double_clicked(index) {
				skip_frame = open_entry(file^)
			} else if rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
				// TODO: GLOBAL
				global_app_config.state.selected_index = index
			}
		}

		if skip_frame {
			return true
		}
	}

	hover_amount :: proc(animation: ^Hover_Animation, hover: bool) -> f32 {
		duration :: 0.250 // seconds
		now := rl.GetTime()

		t := clamp(f32(now - animation.start_time) / duration, 0, 1)
		eased := rl.EaseCubicOut(t, 0, 1, 1)
		current := animation.from + (animation.target - animation.from) * eased

		target: f32 = 0
		if hover {
			target = 1
		}

		if target != animation.target {
			animation.from = current
			animation.target = target
			animation.start_time = now
		}

		return current
	}

	animation := &file.hover_animation[panel.id]
	amount := hover_amount(animation, hover)
	normal_color := global_pallete.primary

	if index % 2 == 0 {
		normal_color = rl.ColorAlpha(normal_color, DARK_STRIPE_OPACITY)
	}

	color := rl.ColorLerp(normal_color, global_pallete.tertiary, amount)
	if index == selected_index {
		color = global_pallete.accent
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
