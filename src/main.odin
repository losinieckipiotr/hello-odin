package main

import "base:runtime"

import "core:c"
import "core:fmt"
import "core:log"
import "core:mem"
import vmem "core:mem/virtual"
import "core:strings"

import rl "vendor:raylib"
import stbsp "vendor:stb/sprintf"

import fsw "../vendor/odin-fsw"

TRACK_MEMORY :: true
DEBUGGER :: true

when ODIN_OPTIMIZATION_MODE != .Speed {
	global_context: runtime.Context
}

global_roboto_font: rl.Font

main :: proc() {
	if TRACK_MEMORY {
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		defer mem.tracking_allocator_destroy(&track)
		context.allocator = mem.tracking_allocator(&track)

		_main()

		for _, leak in track.allocation_map {
			fmt.eprintfln("%v leaked %m", leak.location, leak.size)
		}
	} else {
		arena: vmem.Arena
		arena_err := vmem.arena_init_static(&arena)
		ensure(arena_err == nil)
		defer vmem.arena_destroy(&arena)
		arena_alloc := vmem.arena_allocator(&arena)
		context.allocator = arena_alloc

		_main()
	}
}

_main :: proc() {
	// Logger setup
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	when ODIN_OPTIMIZATION_MODE == .Speed {
		context.logger.lowest_level = .Fatal
	} else {
		context.logger.lowest_level = .Debug
	}

	app_config_init()
	defer app_config_destroy()

	files := load_home_directory()
	defer if TRACK_MEMORY {
		destroy_files(files)
	}

	// Raylib setup and opening window
	// TODO: set raylib trace log level based on config file
	when ODIN_OPTIMIZATION_MODE == .Speed {
		rl.SetTraceLogLevel(.NONE)
	} else {
		rl.SetTraceLogLevel(.ALL)

		// save context to global variable for raylib logger
		global_context = context

		rl.SetTraceLogCallback(
			proc "c" (rl_level: rl.TraceLogLevel, message: cstring, args: ^c.va_list) {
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
				log_len := stbsp.vsnprintf(raw_data(buf[:]), i32(len(buf)), message, args)

				log_message := string(buf[:log_len])
				with_prefix := strings.concatenate({"[RAYLIB] ", log_message})
				defer delete(with_prefix)

				logger.procedure(logger.data, level, with_prefix, logger.options)
			},
		)
	}

	w_w := global_app_config.window_width
	w_h := global_app_config.window_height
	w_title := strings.clone_to_cstring(global_app_config.window_title)
	// TODO: remove WINDOW_TOPMOST for release builds
	flags := rl.ConfigFlags{.WINDOW_HIGHDPI, .WINDOW_RESIZABLE, .MSAA_4X_HINT, .WINDOW_TOPMOST}

	rl.SetConfigFlags(flags)

	defer delete(w_title)
	target_fps := global_app_config.target_fps

	log.debug("Initializing window with width:", w_w, "height:", w_h)

	rl.InitWindow(w_w, w_h, w_title)
	defer rl.CloseWindow()

	rl.SetTargetFPS(target_fps)

	config_file_watch := watch_config_file()
	defer {
		fsw.destroy(config_file_watch)
		// save application when closing app, after main loop exits
		// and config file watcher is destroyed
		defer save_app_config()
	}

	font_size := global_app_config.font_size
	// for now load font with double the configured font size
	roboto_font := rl.LoadFontEx("resources/Roboto-Regular.ttf", font_size * 2, nil, 0)
	defer rl.UnloadFont(roboto_font)
	global_roboto_font = roboto_font

	rl.SetTextureFilter(roboto_font.texture, .BILINEAR)

	for !rl.WindowShouldClose() {
		// TODO: move to mainLoop
		// TODO: set temp_allocator as default context allocator?
		events := fsw.get_events(&config_file_watch, context.temp_allocator)

		for event in events {
			log.debug("File event:", event.kind, event.path)

			reload_app_config()
			w_w := global_app_config.window_width
			w_h := global_app_config.window_height

			rl.SetWindowSize(w_w, w_h)
			rl.SetTargetFPS(global_app_config.target_fps)
		}

		global_app_config.window_width = rl.GetScreenWidth()
		global_app_config.window_height = rl.GetScreenHeight()

		if rl.IsKeyPressed(rl.KeyboardKey.F) {
			if rl.IsWindowMaximized() {
				rl.RestoreWindow()

				global_app_config.is_maximized = false
			} else {
				rl.MaximizeWindow()

				global_app_config.is_maximized = true
			}
		}

		mainLoop(files)

		free_all(context.temp_allocator)
	}
}
