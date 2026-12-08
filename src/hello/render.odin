package hello

import    "core:log"
import    "core:c"
import    "core:strings"

import rl "vendor:raylib"

// UI state
show_message_box := false

print_fps_in_window_title :: proc() {
	fps := rl.GetFPS()
	frame_time_ms := rl.GetFrameTime() * 1000

  window_title := strings.clone_to_cstring(global_app_config.window_title)
  defer delete(window_title)

	fpsText := rl.TextFormat(
    "%s - FPS: %d - %.2f ms",
    window_title, fps, frame_time_ms
  )

	rl.SetWindowTitle(fpsText)
}

clear_bg_and_render_window_border :: proc() {
	rl.ClearBackground(rl.BLACK)

  window_width := global_app_config.window_width
  window_height := global_app_config.window_height
  window_padding := global_app_config.padding

  window_border := rl.Rectangle{ 0, 0, f32(window_width), f32(window_height) }

	// rl.DrawRectangleRoundedLinesEx(window_border, 0.05, 10, f32(window_padding), rl.WHITE)
  rl.DrawRectangleLinesEx(window_border, f32(window_padding), rl.WHITE)
}

mainLoop :: proc(files: [dynamic]FileEntry) {
  rl.BeginDrawing()
  defer rl.EndDrawing()

  print_fps_in_window_title()
  clear_bg_and_render_window_border()

  y : c.int = 0

  padding := global_app_config.padding
  font_size := global_app_config.font_size
  window_width := global_app_config.window_width
  window_height := global_app_config.window_height

  for record in files {
    y_pos := (2 *padding) + y * font_size

    c_name := rl.TextFormat("%s", record.name)

    rl.DrawText(c_name, 2 * padding, y_pos, font_size, rl.WHITE)
    y += 1
  }

  if rl.GuiButton(
      {
        f32(window_width -  (2 * padding) - 120),
        f32(window_height - (2 * padding) - 30),
        120,
        30
      },
      "#191#Show Message"
    ) {
    show_message_box = true
  }

  if show_message_box {
    btn_active : c.int= -1
    rl.GuiMessageBox(
      { 85, 70, 250, 100 },
      "#191#Message Box",
      "Hi! This is a message!", "Ok;Cancel", &btn_active
    )

    if btn_active >= 0 {
      show_message_box = false

      switch btn_active {
        case 0: log.info("X clicked")
        case 1: log.info("Ok clicked")
        case 2: log.info("Cancel clicked")
      }
    }
  }
}
