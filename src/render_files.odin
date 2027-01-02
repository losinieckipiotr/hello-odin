package hello

import "core:log"
import rl "vendor:raylib"

// TODO: move to config
DARK_STRIPE_OPACITY :: 0.9
ANIMATION_TIME :: 0.125 // seconds

render_files :: proc(
  font: rl.Font,
  font_size: f32,
  side: PanelSide,
  dir_entry: ^DirectoryEntry,
  panel_rect: PanelRect,
  padding_x: i32,
  padding_y: i32,
) {
  files := dir_entry.files[:]

  stripe_height := i32(font_size + (font_size / 2)) + padding_y
  entries_len := len(files)
  content_height := f64(stripe_height) * f64(entries_len)

  panel := render_panel_start(side, panel_rect, content_height)
  defer render_panel_end(panel)

  scroll_position := panel_get_scroll_position(panel)
  offset := i32(scroll_position) + panel_rect.panel_y
  text_x := f32(panel_rect.panel_x + padding_x)
  stripe_x := text_x - f32(padding_x)

  if handle_keyboard_input(panel, dir_entry, stripe_x, offset, stripe_height) {
    return
  }

  /* rendering file entries in a loop *****************************************/
  for &file, index in files {
    stripe_y := get_stripe_y(offset, stripe_height, index)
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
      dir_entry,
      &file,
      auto_cast index,
      stripe_x,
      stripe_y,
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

get_scroll_margin :: proc(stripe_height: i32) -> f32 {
  return f32(2 * stripe_height)
}

handle_keyboard_input :: proc(
  panel: ^PanelData,
  dir_entry: ^DirectoryEntry,
  stripe_x: f32,
  offset: i32,
  stripe_height: i32,
) -> bool {
  // TODO: global
  selected_file := global_app_config.state.selected_file

  if selected_file.side != panel.side {
    return false
  }

  index := selected_file.index
  scroll_to_selected_file := &global_app_config.state.scroll_to_selected_file

  // TODO: it is not keyboard handling, move to separate func
  if scroll_to_selected_file^ {
    log.debug("scrolling to currently selected file")

    if index >= 0 && int(index) < len(dir_entry.files) {
      scroll_file_into_view(panel, int(index), stripe_height)
    } else {
      log.warnf("cannot scroll to invalid file index %v", index)
    }

    scroll_to_selected_file^ = false
  }

  if rl.IsKeyPressed(rl.KeyboardKey.ENTER) {
    if index > -1 && int(index) < len(dir_entry.files) {
      entry := dir_entry.files[index]
      skip_frame := open_dir_or_file(
        &global_app_config.state.ignore_loaded_images,
        entry,
        dir_entry,
        panel,
      )

      return skip_frame
    }
  } else if rl.IsKeyPressed(rl.KeyboardKey.DOWN) ||
     rl.IsKeyPressedRepeat(rl.KeyboardKey.DOWN) {
    log.debug("DOWN pressed")

    next_index := uint(index) + 1
    if next_index < len(dir_entry.files) {
      // TODO: global
      global_app_config.state.selected_file.index = auto_cast next_index

      panel_bottom := f32(panel.rect.panel_y + panel.rect.panel_height)
      stripe_y := get_stripe_y(offset, stripe_height, auto_cast next_index)
      rect := get_stripe_rect(
        stripe_x,
        stripe_y,
        panel.rect.panel_width,
        stripe_height,
      )
      rect_bottom := rect.y + rect.height
      diff := panel_bottom - rect_bottom - get_scroll_margin(stripe_height)

      if diff < 0 {
        scroll_by(panel, -f64(diff))
      }
    }

  } else if rl.IsKeyPressed(rl.KeyboardKey.UP) ||
     rl.IsKeyPressedRepeat(rl.KeyboardKey.UP) {
    log.debug("UP pressed")

    prev_index := uint(index) - 1
    if prev_index < len(dir_entry.files) {
      // TODO: global
      global_app_config.state.selected_file.index = auto_cast prev_index

      panel_top := f32(panel.rect.panel_y)
      stripe_y := get_stripe_y(offset, stripe_height, auto_cast prev_index)
      diff := stripe_y - panel_top - get_scroll_margin(stripe_height)

      if diff < 0 {
        scroll_by(panel, f64(diff))
      }
    }

  } else if rl.IsKeyPressed(rl.KeyboardKey.TAB) {
    // TODO: no scrolling, also save last selected index
    if !_tab_was_pressed {
      log.debug("TAB pressed")
      _tab_was_pressed = true
      // TODO: global
      if selected_file.side == .Left {
        global_app_config.state.selected_file = {.Right, 0}
      } else {
        global_app_config.state.selected_file = {.Left, 0}
      }
    }
  }

  if rl.IsKeyReleased(rl.KeyboardKey.TAB) {
    log.debug("TAB released")

    _tab_was_pressed = false
  }

  return false
}

scroll_file_into_view :: proc(
  panel: ^PanelData,
  index: int,
  stripe_height: i32,
) {
  panel_top := f32(panel.rect.panel_y)
  panel_bottom := f32(panel.rect.panel_y + panel.rect.panel_height)
  offset := i32(panel_get_scroll_position(panel)) + panel.rect.panel_y
  stripe_top := get_stripe_y(offset, stripe_height, index)
  stripe_bottom := stripe_top + f32(stripe_height)

  if stripe_top < panel_top || stripe_height > panel.rect.panel_height {
    scroll_by(
      panel,
      f64(stripe_top - panel_top) - auto_cast get_scroll_margin(stripe_height),
    )
  } else if stripe_bottom > panel_bottom {
    scroll_by(
      panel,
      f64(stripe_bottom - panel_bottom) +
      auto_cast get_scroll_margin(stripe_height),
    )
  }
}

// we must skip frame if true was returned
@(require_results)
render_stripe :: proc(
  panel: ^PanelData,
  dir_entry: ^DirectoryEntry,
  file: ^FileEntry,
  index: i32,
  stripe_x, stripe_y: f32,
  stripe_height: i32,
  is_mouse_enabled: bool,
) -> bool {
  panel_rect := panel.rect
  rect := get_stripe_rect(
    stripe_x,
    stripe_y,
    panel_rect.panel_width,
    stripe_height,
  )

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
      if is_double_clicked(index, dir_entry) {
        skip_frame = open_dir_or_file(
          &global_app_config.state.ignore_loaded_images,
          file^,
          dir_entry,
          panel,
        )
      } else if rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
        // TODO: global
        global_app_config.state.selected_file = {
          index = index,
          side  = panel.side,
        }
      }
    }

    if skip_frame {
      return true
    }
  }

  is_selected := false
  // TODO: global
  if global_app_config.state.selected_file.side == panel.side &&
     global_app_config.state.selected_file.index == index {
    is_selected = true
  }

  prepare_file_animations(file, panel, is_selected)

  now := rl.GetTime()
  hover_mix := animation_amount(
    &file.hover_animation[panel.side],
    hover,
    now,
    ANIMATION_TIME,
  )
  selection_mix := animation_amount(
    &file.selection_animation[panel.side],
    is_selected,
    now,
    0,
  )
  normal_color := global_palette.primary

  if index % 2 == 0 {
    normal_color = rl.ColorAlpha(normal_color, DARK_STRIPE_OPACITY)
  }

  hover_color := rl.ColorLerp(normal_color, global_palette.tertiary, hover_mix)
  color := rl.ColorLerp(hover_color, global_palette.accent, selection_mix)

  rl.DrawRectangleRec(rect, color) // render

  return false
  /****************************************************************************/

  is_double_clicked :: proc(
    hovered_index: i32,
    dir_entry: ^DirectoryEntry,
  ) -> bool {
    if !rl.IsMouseButtonPressed(rl.MouseButton.LEFT) {
      return false
    }

    now := rl.GetTime()
    double_click_interval := dir_entry.double_click_interval
    last_click_time := &dir_entry.last_click_time
    last_clicked_row := &dir_entry.last_clicked_row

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

  prepare_file_animations :: proc(
    file: ^FileEntry,
    panel: ^PanelData,
    is_selected: bool,
  ) {
    last_frame := file.last_render_frame[panel.side]
    render_frame := panel.render_frame

    // check whether the row was skipped in rendering
    // - `last_frame != 0` the row has been drawn before
    // - `last_frame != render_frame - 1` it wasn’t drawn on the previous frame.
    if last_frame != 0 && last_frame != render_frame - 1 {
      // reset animation
      file.hover_animation[panel.side] = {}
      selection: f32 = 0

      if is_selected {
        selection = 1
      }

      file.selection_animation[panel.side] = {
        from   = selection,
        target = selection,
      }
    }

    file.last_render_frame[panel.side] = render_frame
  }

  animation_amount :: proc(
    animation: ^Animation,
    active: bool,
    now: f64,
    duration: f32,
  ) -> f32 {
    t := clamp(f32(now - animation.start_time) / duration, 0, 1)
    eased := rl.EaseCubicOut(t, 0, 1, 1)
    current := animation.from + (animation.target - animation.from) * eased

    target: f32 = 0
    if active {
      target = 1
    }

    if target != animation.target {
      animation.from = current
      animation.target = target
      animation.start_time = now
    }

    return current
  }
}

get_stripe_rect :: proc(
  stripe_x: f32,
  stripe_y: f32,
  panel_width: i32,
  stripe_height: i32,
) -> rl.Rectangle {
  return {stripe_x, stripe_y, f32(panel_width), f32(stripe_height)}
}

get_stripe_y :: proc(offset: i32, stripe_height: i32, index: int) -> f32 {
  return f32(offset) + f32(stripe_height) * f32(index)
}
