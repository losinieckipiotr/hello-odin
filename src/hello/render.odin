package hello

import    "core:log"
import    "core:c"
import    "core:strings"

import rl "vendor:raylib"

// UI state
show_message_box := false

print_fps_in_window_title :: proc() {
	log.debug("Printing FPS in window title")
	
	fps := rl.GetFPS()
	frame_time_ms := rl.GetFrameTime() * 1000
	fpsText := rl.TextFormat("%s - FPS: %d - %.2f ms", WINDOW_TITLE, fps, frame_time_ms)

	rl.SetWindowTitle(fpsText)
}

clear_bg_and_render_window_border :: proc() {
	log.debug("Clearing background and rendering window border")

	rl.ClearBackground(rl.BLACK)
	window_border := rl.Rectangle{ 0, 0, WINDOW_WIDTH, WINDOW_HEIGHT }
	rl.DrawRectangleRoundedLinesEx(window_border, 0.05, 10, PADDING, rl.WHITE)
}

mainLoop :: proc(files: [dynamic]FileEntry) {
  log.debug("Main loop start")

  rl.BeginDrawing()
  defer rl.EndDrawing()

  print_fps_in_window_title()
  clear_bg_and_render_window_border()

  y : c.int = 0

  for record in files {
    y_pos := PADDING + y * FONT_SIZE
    // c_name := strings.clone_to_cstring(record.name, context.allocator)

    c_name := rl.TextFormat("%s", record.name)

    rl.DrawText(c_name, 2 * PADDING, y_pos, FONT_SIZE, rl.WHITE)
    y += 1
  }

  if rl.GuiButton(
      {
        WINDOW_WIDTH - ( 2 * PADDING) - 120,
        WINDOW_HEIGHT - (2* PADDING) - 30,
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
