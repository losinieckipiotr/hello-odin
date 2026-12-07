package hello

import       "base:runtime"

import vmem  "core:mem/virtual"
import       "core:strings"
import       "core:time"
import       "core:c"
import       "core:log"

import rl    "vendor:raylib"
import stbsp "vendor:stb/sprintf"

WINDOW_WIDTH  :: 800
WINDOW_HEIGHT :: 600
PADDING       :: 5
FONT_SIZE     :: 16
WINDOW_TITLE  :: "Hello Raylib"
TARGET_FPS    :: 60

g_ctx: runtime.Context

FileEntry :: struct {
	name: string,
	is_file: bool,
	size: i64,
	modified: time.Time,
}

raylib_logger :: proc "c" (rl_level: rl.TraceLogLevel, message: cstring, args: ^c.va_list) {
	context = g_ctx

	logger := log.create_console_logger(context.logger.lowest_level, log.Options{.Level, .Terminal_Color, .Date, .Time})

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

	logger.procedure(logger.data, level, with_prefix, logger.options)
}



setup_raylib_and_open_window :: proc() {
	log.debug("Setting up Raylib")

	rl.SetTraceLogLevel(.ALL)
	rl.SetTraceLogCallback(raylib_logger)
	rl.SetConfigFlags(rl.ConfigFlags{.VSYNC_HINT, .WINDOW_HIGHDPI})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, WINDOW_TITLE)
	rl.SetTargetFPS(TARGET_FPS)
}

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

main :: proc() {
	// For now use a growing arena for memory allocation
	arena: vmem.Arena
	arena_err := vmem.arena_init_growing(&arena)
	ensure(arena_err == nil)
	defer vmem.arena_destroy(&arena)
	arena_alloc := vmem.arena_allocator(&arena)
	context.allocator = arena_alloc

	// setup logger
	context.logger = log.create_console_logger()
	context.logger.lowest_level = .Info

	// save context to global variable for raylib logger
	g_ctx = context

	files := load_files()

	setup_raylib_and_open_window()
	defer rl.CloseWindow()

	// UI state
	show_message_box := false

	// Main loop
	for !rl.WindowShouldClose() {
		rl.BeginDrawing()
		defer rl.EndDrawing()

		print_fps_in_window_title()
		clear_bg_and_render_window_border()

		y : c.int = 0
		for record in files {
			y_pos := PADDING + y * FONT_SIZE
			c_name := strings.clone_to_cstring(record.name, context.allocator)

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
					case 0: log.debug("X clicked")
					case 1: log.debug("Ok clicked")
					case 2: log.debug("Cancel clicked")
				}
			}
		}
	}
}
