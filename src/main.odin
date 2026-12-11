package main

import "base:runtime"

import "core:c"
import "core:fmt"
import "core:log"
import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import "core:strings"

import rl "vendor:raylib"
import stbsp "vendor:stb/sprintf"

import fsw "../vendor/odin-fsw"

TRACK_MEMORY :: true

when ODIN_OPTIMIZATION_MODE == .Speed {
	LOG_LEVEL: runtime.Logger_Level : runtime.Logger_Level.Error
} else {
	LOG_LEVEL: runtime.Logger_Level : runtime.Logger_Level.Debug
}

RAYLIB_LOG_LEVEL: rl.TraceLogLevel : rl.TraceLogLevel.WARNING

// TODO: start debugger from src
// DEBUGGER :: true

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

init_raylib_window :: proc() {
	// Raylib setup and opening window
	// TODO: set raylib trace log level based on config file
	when ODIN_OPTIMIZATION_MODE == .Speed {
		rl.SetTraceLogLevel(.NONE)
	} else {
		rl.SetTraceLogLevel(RAYLIB_LOG_LEVEL)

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

	// TODO: remove WINDOW_TOPMOST for release builds
	flags := rl.ConfigFlags{.WINDOW_HIGHDPI, .WINDOW_RESIZABLE, .MSAA_4X_HINT, .WINDOW_TOPMOST}
	rl.SetConfigFlags(flags)

	w_w := global_app_config.window_width
	w_h := global_app_config.window_height

	w_title := strings.clone_to_cstring(global_app_config.window_title)
	defer delete(w_title)

	target_fps := global_app_config.target_fps

	log.debug(
		"Initializing window with width:",
		w_w,
		"height:",
		w_h,
		"title:",
		global_app_config.window_title,
	)
	rl.InitWindow(w_w, w_h, w_title)
	rl.SetTargetFPS(target_fps)
}

_main :: proc() {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	context.logger.lowest_level = LOG_LEVEL

	app_config_init()
	defer app_config_destroy()

	files := load_home_directory()
	defer if TRACK_MEMORY {
		destroy_files(files)
	}

	init_raylib_window()
	defer rl.CloseWindow()

	// file watchers /////////////////////////////////////////////////////////////
	watcher_config_file := watch_config_file()
	defer {
		fsw.destroy(watcher_config_file)
		// save application when closing app, after main loop exits
		// and config file watcher is destroyed
		defer save_app_config()
	}
	watcher_src_files := watch_src_files()
	defer fsw.destroy(watcher_src_files)
	//////////////////////////////////////////////////////////////////////////////

	global_roboto_font = load_font()
	defer rl.UnloadFont(global_roboto_font)

	for !rl.WindowShouldClose() {
		// TODO: set temp_allocator as default context allocator?
		handle_config_events(&watcher_config_file)
		handle_src_files_events(&watcher_src_files)
		handle_resize()
		handle_keyboard()
		render(files)
		free_all(context.temp_allocator)
	}
}

watch_src_files :: proc() -> fsw.Watcher_Recursive {
	watcher, err := fsw.watch_dir_recursive("src")
	if err != nil {
		log.error("Failed to watch src directory:", err)
		os.exit(1)
	}

	return watcher
}

load_font :: proc() -> rl.Font {
	font_size := global_app_config.font_size
	// for now load font with double the configured font size
	roboto_font := rl.LoadFontEx("resources/Roboto-Regular.ttf", font_size * 2, nil, 0)

	rl.SetTextureFilter(roboto_font.texture, .BILINEAR)

	return roboto_font
}

handle_config_events :: proc(watcher: ^fsw.Watcher_File) {
	events := fsw.get_events(watcher, context.temp_allocator)

	for event in events {
		log.debugf("Config file event %#v:", event)

		reload_app_config()

		w_w := global_app_config.window_width
		w_h := global_app_config.window_height

		rl.SetWindowSize(w_w, w_h)
		rl.SetTargetFPS(global_app_config.target_fps)
	}
}

handle_src_files_events :: proc(watcher: ^fsw.Watcher_Recursive) {
	events := fsw.get_events(watcher, context.temp_allocator)

	for event in events {
		log.debugf("Src files event %#v:", event)
	}
}

handle_resize :: proc() {
	if (rl.IsWindowResized()) {
		global_app_config.window_width = rl.GetScreenWidth()
		global_app_config.window_height = rl.GetScreenHeight()
	}
}

handle_keyboard :: proc() {
	if rl.IsKeyPressed(rl.KeyboardKey.F) {
		if rl.IsWindowMaximized() {
			rl.RestoreWindow()

			global_app_config.is_maximized = false
		} else {
			rl.MaximizeWindow()

			global_app_config.is_maximized = true
		}
	}
}
