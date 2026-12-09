package hello

import      "core:log"
import      "core:c"
import      "core:strings"
import time "core:time"
import      "core:fmt"
import      "core:os"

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

  window_width := rl.GetScreenWidth()
  window_height := rl.GetScreenHeight()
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
  window_width := rl.GetScreenWidth()
  window_height := rl.GetScreenHeight()

  LINE_HEIGHT :: 1.25

  for record in files {
    y_pos := f32(2 * padding) + (f32(y * font_size) * LINE_HEIGHT)

    format_time :: proc(t: time.Time) -> (dd_mm_yyyy, hms: string) {
      buf1       : [time.MIN_YYYY_DATE_LEN]u8
      dd_mm_yyyy = time.to_string_dd_mm_yyyy(t, buf1[:])
      dd_mm_yyyy = strings.clone(dd_mm_yyyy)

      buf2       : [time.MIN_HMS_LEN]u8
      hms        = time.to_string_hms(t, buf2[:])
      hms        = strings.clone(hms)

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

    c_name: cstring
    if (record.is_file) {
      size := format_size(record.size)

      dd_mm_yyyy, hms :=  format_time(record.modified)
      defer {
        delete(dd_mm_yyyy)
        delete(hms)
      }

      c_name = rl.TextFormat(
        "%s | %s | %s at %s",
        record.name, size, dd_mm_yyyy, hms
      )
      
    } else {
      // TODO: print "--" instead of a size for directories
      size := format_size(record.size)

      dd_mm_yyyy, hms :=  format_time(record.modified)
      defer {
        delete(dd_mm_yyyy)
        delete(hms)
      }

      c_name = rl.TextFormat(
        "%s | %s | %s at %s",
        record.name, size, dd_mm_yyyy, hms
      )
    }

    rl.DrawText(c_name, 2 * padding, i32(y_pos), font_size, rl.WHITE)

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
