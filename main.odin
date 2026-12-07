package hello

import      "base:runtime"

import vmem "core:mem/virtual"
import      "core:os"
import      "core:fmt"
import      "core:strings"
import      "core:time"
import      "core:c"
import      "core:log"

import rl    "vendor:raylib"
import stbsp "vendor:stb/sprintf"

WINDOW_WIDTH :: 800;
WINDOW_HEIGHT :: 600;
PADDING :: 5;
FONT_SIZE :: 16;

g_ctx: runtime.Context

FileEntry :: struct {
	name: string,
	is_file: bool,
	size: i64,
	modified: time.Time,
}

load_files :: proc() -> [dynamic]FileEntry {
	log.debug("Loading files from \"/Users/piotrlosiniecki\"")

	f, open_err := os.open("/Users/piotrlosiniecki")
	if open_err != nil {
		fmt.eprintfln("Could not open directory for reading: %v", open_err)
		os.exit(1)
	}
	defer os.close(f)

	entries, read_err := os.read_all_directory(f, context.allocator)
	defer delete(entries)

	file_entries: [dynamic]FileEntry

	for entry, index in entries {
		// fmt.println("name: \"", entry.name, "\"", sep="")

		if entry.type == os.File_Type.Regular {
			new_entry : = FileEntry{}

			// skip hidden files
			if strings.starts_with(entry.name, ".") {
				continue
			}

			new_entry.name = entry.name
			new_entry.is_file = true
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)

			
		} else if entry.type == os.File_Type.Directory {
			new_entry : = FileEntry{}

			// skip hidden directories
			if strings.starts_with(entry.name, ".") {
				continue
			}

			new_entry.name = entry.name
			new_entry.is_file = false
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)
		}
	}

	return file_entries
}

rl_trace_log_callback :: proc "c" (rl_level: rl.TraceLogLevel, message: cstring, args: ^c.va_list) {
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

	logger.procedure(logger.data, level, string(buf[:log_len]), logger.options)
}

print_fps_in_window_title :: proc() {
	fps := rl.GetFPS()
	frame_time_ms := rl.GetFrameTime() * 1000;
	fpsText := rl.TextFormat("Hello Raylib - FPS: %d - %.2f ms", fps, frame_time_ms);

	rl.SetWindowTitle(fpsText);
}

main :: proc() {
	arena: vmem.Arena
	arena_err := vmem.arena_init_growing(&arena)
	ensure(arena_err == nil)
	arena_alloc := vmem.arena_allocator(&arena)
	context.allocator = arena_alloc

	context.logger = log.create_console_logger()
	context.logger.lowest_level = .Debug

	g_ctx = context

	files := load_files()

	rl.SetTraceLogLevel(.ALL)
	rl.SetTraceLogCallback(rl_trace_log_callback)

	rl.SetConfigFlags(rl.ConfigFlags{.VSYNC_HINT, .WINDOW_HIGHDPI})
	rl.InitWindow(WINDOW_WIDTH, WINDOW_HEIGHT, "Hello Raylib!")
	defer rl.CloseWindow()

	rl.SetTargetFPS(60);

	show_message_box := false

	for !rl.WindowShouldClose() {
		rl.BeginDrawing()
		defer rl.EndDrawing()

		print_fps_in_window_title()

		rl.ClearBackground(rl.BLACK)

		y : c.int = 0
		for record in files {
			y_pos := PADDING + y * FONT_SIZE
			c_name := strings.clone_to_cstring(record.name, context.allocator)

			rl.DrawText(c_name, 2 * PADDING, y_pos, FONT_SIZE, rl.WHITE)
			y += 1
		}

		window_border := rl.Rectangle{ 0, 0, WINDOW_WIDTH, WINDOW_HEIGHT }
		rl.DrawRectangleRoundedLinesEx(window_border, 0.05, 10, PADDING, rl.WHITE);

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
				"Hi! This is a message!", "Nice;Cool", &btn_active
			)

			if btn_active >= 0 {
				show_message_box = false
				fmt.println("Button", btn_active, "clicked")
			}
		}
	}

	vmem.arena_destroy(&arena)
}
