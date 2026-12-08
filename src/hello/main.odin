package hello

import       "base:runtime"

import vmem  "core:mem/virtual"
import       "core:mem"
import       "core:fmt"
import       "core:strings"
import       "core:c"
import       "core:log"

import rl    "vendor:raylib"
import stbsp "vendor:stb/sprintf"

TRACK_MEMORY :: true

WINDOW_WIDTH  :: 800
WINDOW_HEIGHT :: 600
WINDOW_TITLE  :: "Hello Raylib"
TARGET_FPS    :: 60
PADDING       :: 5
FONT_SIZE     :: 16

g_ctx: runtime.Context

_main :: proc() {
	// Logger setup
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)

	when ODIN_OPTIMIZATION_MODE == .Speed {
		context.logger.lowest_level = .Fatal
	} else {
		context.logger.lowest_level = .Debug
	}

	// save context to global variable for raylib logger
	g_ctx = context

	files := load_home_directory()
	defer if TRACK_MEMORY {
		destroy_files(files)
	}

	// Raylib setup and opening window
	when ODIN_OPTIMIZATION_MODE == .Speed {
		rl.SetTraceLogLevel(.NONE)
	} else {
		rl.SetTraceLogLevel(.ALL)
		rl.SetTraceLogCallback(proc "c" (
			rl_level: rl.TraceLogLevel,
			message: cstring,
			args: ^c.va_list
		) {
			context = g_ctx

			logger := log.create_console_logger(
				context.logger.lowest_level,
				log.Options{.Level, .Terminal_Color, .Date, .Time}
			)
			defer log.destroy_console_logger(logger)

			level: log.Level

			switch rl_level {
				case .TRACE, .DEBUG: level = .Debug
				case .INFO:          level = .Info
				case .WARNING:       level = .Warning
				case .ERROR:         level = .Error
				case .FATAL:         level = .Fatal
				case .ALL, .NONE:    fallthrough
				case:                log.panicf("unexpected log level %v", rl_level)
			}

			if level < logger.lowest_level {
				return
			}

			buf: [1024]byte
			log_len := stbsp.vsnprintf(raw_data(buf[:]), i32(len(buf)), message, args)

			log_message := string(buf[:log_len])
			with_prefix := strings.concatenate({ "[RAYLIB] ", log_message })
			defer delete(with_prefix)

			logger.procedure(logger.data, level, with_prefix, logger.options)
		})
	}
	rl.SetConfigFlags(rl.ConfigFlags{.VSYNC_HINT, .WINDOW_HIGHDPI})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE)
	rl.SetTargetFPS(TARGET_FPS)
	defer rl.CloseWindow()

	for !rl.WindowShouldClose() {
		mainLoop(files)
	}
}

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
