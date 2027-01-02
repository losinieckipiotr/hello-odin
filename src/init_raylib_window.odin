package hello

import "core:c"
import "core:log"
import "core:strings"
import rl "vendor:raylib"
import stbsp "vendor:stb/sprintf"

LOG_LEVEL ::
  LOG_LEVEL_RELEASE when ODIN_OPTIMIZATION_MODE == .Speed else LOG_LEVEL_DEBUG
RAYLIB_LOG_LEVEL ::
  rl.TraceLogLevel.NONE when ODIN_OPTIMIZATION_MODE ==
  .Speed else rl.TraceLogLevel.WARNING

init_raylib_window :: proc() {
  // Raylib setup and opening window
  // TODO: set raylib trace log level based on config file
  rl.SetTraceLogLevel(RAYLIB_LOG_LEVEL)

  // save context to global variable for raylib logger
  global_context = context

  rl.SetTraceLogCallback(raylib_trace_cb)

  // TODO: remove WINDOW_TOPMOST for release builds
  flags := rl.ConfigFlags {
    .WINDOW_HIGHDPI,
    .WINDOW_RESIZABLE,
    // .MSAA_4X_HINT,
    .WINDOW_TOPMOST,
    // TODO: vsync should be in release
    // .VSYNC_HINT,
  }
  rl.SetConfigFlags(flags)

  window_width := global_app_config.window_width
  window_height := global_app_config.window_height

  window_title := strings.clone_to_cstring(global_app_config.window_title)
  defer delete(window_title)

  rl.InitWindow(window_width, window_height, window_title)
  rl.SetTargetFPS(global_app_config.target_fps)

  if global_app_config.window_position_x != 0 {
    rl.SetWindowPosition(
      global_app_config.window_position_x,
      global_app_config.window_position_y,
    )
  }

  raylib_trace_cb :: proc "c" (
    rl_level: rl.TraceLogLevel,
    message: cstring,
    args: ^c.va_list,
  ) {
    context = global_context

    logger := log.create_console_logger(
      context.logger.lowest_level,
      log.Options{.Level, .Terminal_Color, .Date, .Time},
    )
    defer log.destroy_console_logger(logger)

    level: log.Level

    switch rl_level {
    case .TRACE, .DEBUG:
      level = .Debug
    case .INFO:
      level = .Info
    case .WARNING:
      level = .Warning
    case .ERROR:
      level = .Error
    case .FATAL:
      level = .Fatal
    case .ALL, .NONE:
      fallthrough
    case:
      log.panicf("unexpected log level %v", rl_level)
    }

    if level < logger.lowest_level {
      return
    }

    buf: [1024]byte
    log_len := stbsp.vsnprintf(
      raw_data(buf[:]),
      auto_cast len(buf),
      message,
      args,
    )

    log_message := string(buf[:log_len])
    with_prefix := strings.concatenate({"[RAYLIB] ", log_message})
    defer delete(with_prefix)

    logger.procedure(logger.data, level, with_prefix, logger.options)
  }
}
