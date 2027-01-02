package hello

import "core:log"
import "core:os"
import "core:strconv"
import "core:strings"
import rl "vendor:raylib"

COLOR_BORDER_COLOR_ALPHA :: 0.6

ColorPallette :: struct {
  primary:      rl.Color,
  secondary:    rl.Color,
  tertiary:     rl.Color,
  background:   rl.Color,
  accent:       rl.Color,
  font:         rl.Color,
  border_color: rl.Color,
}

global_palette := ColorPallette{}

get_color_form_string :: proc(color_str: string) -> rl.Color {
  // TODO: do not break just return black?

  if len(color_str) < 7 {
    log.error(color_str, "is not a valid color string")
    os.exit(1)
  }

  hash := color_str[0]

  if hash != '#' {
    log.error(color_str, "is not a valid color string")
    os.exit(1)
  }

  first_hex := color_str[1:3]
  red, red_ok := strconv.parse_uint(first_hex, 16)
  if !red_ok {
    log.error(color_str, "is not a valid color string")
    os.exit(1)
  }

  second_hex := color_str[3:5]
  green, green_ok := strconv.parse_uint(second_hex, 16)
  if !green_ok {
    log.error(color_str, "is not a valid color string")
    os.exit(1)
  }

  third_hex := color_str[5:7]
  blue, blue_ok := strconv.parse_uint(third_hex, 16)
  if !blue_ok {
    log.error(color_str, "is not a valid color string")
    os.exit(1)
  }

  return rl.Color{auto_cast red, auto_cast green, auto_cast blue, 0xFF}
}

init_palette :: proc() {
  // TODO: join with config struct
  global_palette.primary = get_color_form_string(
    global_app_config.color_primary,
  )
  global_palette.secondary = get_color_form_string(
    global_app_config.color_secondary,
  )
  global_palette.tertiary = get_color_form_string(
    global_app_config.color_tertiary,
  )
  global_palette.background = get_color_form_string(
    global_app_config.color_background,
  )
  global_palette.accent = get_color_form_string(global_app_config.color_accent)
  global_palette.font = get_color_form_string(global_app_config.color_font)
  global_palette.border_color = rl.ColorAlpha(
    global_palette.primary,
    COLOR_BORDER_COLOR_ALPHA,
  )
}

render :: proc() {
  render_fps_in_window_title()
  render_background()

  image_mode := global_app_config.state.image_mode
  window_width := global_app_config.window_width
  window_height := global_app_config.window_height
  padding := global_app_config.padding

  render_mode: if image_mode == true {
    if rl.IsKeyPressed(rl.KeyboardKey.ENTER) {
      exit_image_mode(
        &global_app_config.state.image_mode,
        &global_app_config.state.ignore_loaded_images,
        &global_app_config.state.image_texture,
        &global_app_config.state.scroll_to_selected_file,
      )
      break render_mode
    } else if rl.IsKeyPressed(rl.KeyboardKey.RIGHT) ||
       rl.IsKeyPressed(rl.KeyboardKey.DOWN) {
      log.debug("open next image")

      // TODO: global
      selected_file := global_app_config.state.selected_file
      dir_entry := global_app_config.state.dirs[selected_file.side]
      selected_index := &global_app_config.state.selected_file.index

      next_image_index := -1
      files_len := len(dir_entry.files)

      for i := int(selected_file.index + 1); i < files_len; i += 1 {
        file := dir_entry.files[i]

        if is_image(file) {
          next_image_index = i
          break
        }
      }

      if next_image_index == -1 {
        exit_image_mode(
          &global_app_config.state.image_mode,
          &global_app_config.state.ignore_loaded_images,
          &global_app_config.state.image_texture,
          &global_app_config.state.scroll_to_selected_file,
        )
        break render_mode
      } else {
        selected_index^ = auto_cast next_image_index
        file := dir_entry.files[next_image_index]

        skip_frame := open_dir_or_file(
          &global_app_config.state.ignore_loaded_images,
          file,
          &dir_entry,
          nil,
        )
        if skip_frame {
          break render_mode
        }
      }
    } else if rl.IsKeyPressed(rl.KeyboardKey.LEFT) ||
       rl.IsKeyPressed((rl.KeyboardKey.UP)) {
      log.debug("open prev image")

      // TODO: global
      selected_file := global_app_config.state.selected_file
      dir_entry := global_app_config.state.dirs[selected_file.side]
      selected_index := &global_app_config.state.selected_file.index

      next_image_index := -1
      files_len := len(dir_entry.files)

      for i := int(selected_file.index - 1); files_len > 0 && i >= 0; i -= 1 {
        file := dir_entry.files[i]

        if is_image(file) {
          next_image_index = i
          break
        }
      }

      if next_image_index == -1 {
        exit_image_mode(
          &global_app_config.state.image_mode,
          &global_app_config.state.ignore_loaded_images,
          &global_app_config.state.image_texture,
          &global_app_config.state.scroll_to_selected_file,
        )
        break render_mode
      } else {
        selected_index^ = auto_cast next_image_index
        file := dir_entry.files[next_image_index]

        skip_frame := open_dir_or_file(
          &global_app_config.state.ignore_loaded_images,
          file,
          &dir_entry,
          nil,
        )
        if skip_frame {
          break render_mode
        }
      }
    }

    render_image(window_width, window_height)
  } else {
    left_dir := &global_app_config.state.dirs[.Left]
    right_dir := &global_app_config.state.dirs[.Right]

    render_panels(window_width, window_height, padding, left_dir, right_dir)
  }

  return

  /* procedures ***************************************************************/
  render_fps_in_window_title :: proc() {
    fps := rl.GetFPS()
    frame_time_ms := rl.GetFrameTime() * 1000

    window_title := strings.clone_to_cstring(
      global_app_config.window_title,
      context.temp_allocator,
    )

    fpsText := rl.TextFormat(
      "%s - FPS: %d - %.2f ms",
      window_title,
      fps,
      frame_time_ms,
    )

    rl.SetWindowTitle(fpsText)
  }

  render_background :: proc() {
    rl.ClearBackground(global_palette.background)
  }

  render_image :: proc(window_width, window_height: i32) {
    image_texture := global_app_config.state.image_texture
    texture_width := image_texture.width
    texture_height := image_texture.height

    if !rl.IsTextureValid(image_texture) {
      log.error("current image_texture is invalid!")
      os.exit(1)
    }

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
      image_texture,
      {texture_x, texture_y},
      0,
      scale,
      {255, 255, 255, 255},
    )
  }

  render_panels :: proc(
    window_width, window_height, padding: i32,
    left_dir, right_dir: ^DirectoryEntry,
  ) {
    get_panel_layout :: proc(
      window_width, window_height, padding: i32,
    ) -> (
      PanelRect,
      PanelRect,
      PanelRect,
    ) {
      available_width := window_width - 2 * padding
      panel_width := (available_width - max(padding / 2, 1)) / 2
      divider_width := available_width - 2 * panel_width
      panel_height := window_height - 2 * padding

      left := PanelRect{padding, padding, panel_width, panel_height}
      divider := PanelRect {
        padding + panel_width,
        padding,
        divider_width,
        panel_height,
      }
      right := PanelRect {
        divider.panel_x + divider_width,
        padding,
        panel_width,
        panel_height,
      }

      return left, right, divider
    }

    panel_rect_left, panel_rect_right, divider := get_panel_layout(
      window_width,
      window_height,
      padding,
    )

    padding_x := padding
    padding_y := padding / 2

    // TODO: global
    font_size := global_app_config.font_size
    font := global_app_config.font

    if font != nil {
      render_files(
        font.?,
        auto_cast font_size,
        .Left,
        left_dir,
        panel_rect_left,
        padding_x,
        padding_y,
      )

      render_files(
        font.?,
        auto_cast font_size,
        .Right,
        right_dir,
        panel_rect_right,
        padding_x,
        padding_y,
      )
    }

    rl.DrawRectangle(
      divider.panel_x,
      divider.panel_y,
      divider.panel_width,
      divider.panel_height,
      global_palette.border_color,
    )

    render_border()
  }

  render_border :: proc() {
    window_width := global_app_config.window_width
    window_height := global_app_config.window_height
    padding := global_app_config.padding

    border := rl.Rectangle{0, 0, f32(window_width), f32(window_height)}
    middle := window_height / 2
    color := global_palette.border_color

    // Bottom half, including the rounded corners.
    rl.BeginScissorMode(0, middle, window_width, window_height - middle)
    rl.DrawRectangleRoundedLinesEx(border, 0.06, 16, f32(padding), color)
    rl.EndScissorMode()

    // Straight top and upper sides.
    rl.DrawRectangle(0, 0, window_width, padding, color)
    rl.DrawRectangle(0, padding, padding, middle - padding, color)
    rl.DrawRectangle(
      window_width - padding,
      padding,
      padding,
      middle - padding,
      color,
    )
  }
  /* **************************************************************************/
}

enter_image_mode :: proc(
  image_mode: ^bool,
  ignore_loaded_images: bool,
  image_texture: ^rl.Texture2D,
  image: rl.Image,
) {
  if ignore_loaded_images {
    return
  }

  unload_texture(image_texture)
  image_texture^ = rl.LoadTextureFromImage(image)

  if rl.IsTextureValid(image_texture^) {
    log.debug("texture is valid")
    // TODO: should be changed on some key
    rl.SetTextureFilter(image_texture^, .BILINEAR)
    image_mode^ = true
  } else {
    log.error("texture is invalid")
  }
}

exit_image_mode :: proc(
  image_mode: ^bool,
  ignore_loaded_images: ^bool,
  image_texture: ^rl.Texture2D,
  scroll_to_selected_file: ^bool,
) {
  unload_texture(image_texture)

  image_mode^ = false
  ignore_loaded_images^ = true
  scroll_to_selected_file^ = true
}
