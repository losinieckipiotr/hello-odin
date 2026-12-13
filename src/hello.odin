package hello

import fsw "../vendor/odin-fsw"
import "base:runtime"
import "core:c"
import "core:container/xar"
import "core:fmt"
import "core:log"
import "core:mem"
import vmem "core:mem/virtual"
import "core:nbio"
import "core:os"
import "core:strings"
import "core:sync"
import "core:sync/chan"
import "core:thread"
import "core:time"
import rl "vendor:raylib"
import stbsp "vendor:stb/sprintf"

/* CONSTANT VALUES ************************************************************/

// DEBUGGER :: true // TODO: start debugger from src
SOURCE_FILES_CHANGED_EXIT_CODE :: 67
TRACK_MEMORY :: true
LOG_LEVEL_RELEASE :: runtime.Logger_Level.Error
LOG_LEVEL_DEBUG :: runtime.Logger_Level.Debug
LOG_LEVEL :: LOG_LEVEL_RELEASE when ODIN_OPTIMIZATION_MODE == .Speed else LOG_LEVEL_DEBUG
RAYLIB_LOG_LEVEL: rl.TraceLogLevel : rl.TraceLogLevel.WARNING
/******************************************************************************/

/* GLOBAL STATE ***************************************************************/

global_context: runtime.Context
global_font: Maybe(rl.Font)
global_watch_source_files := false
global_exit_code: int = 0
global_files: [dynamic]FileEntry = {}
/******************************************************************************/

Server :: struct {
	socket:      nbio.TCP_Socket,
	// Xar is used in favor of `[dynamic]Connection` so pointers are stable.
	connections: xar.Array(Connection, 4),
}

Connection :: struct {
	server:       ^Server,
	sock:         nbio.TCP_Socket,
	buf:          [1024]byte,
	disconnected: bool,
}

main :: proc() {
	// TODO: try move it to _main, maybe i can use "when"?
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

@(fini)
shutdown :: proc "contextless" () {
	context = runtime.default_context()

	os.exit(global_exit_code)
}

_main :: proc() {
	context.logger = log.create_console_logger()
	defer log.destroy_console_logger(context.logger)
	context.logger.lowest_level = LOG_LEVEL

	if len(os.args) == 2 && os.args[1] == "watch" {
		log.warn("WATCH MODE ENABLED")
		global_watch_source_files = true
	}

	err := nbio.acquire_thread_event_loop()
	defer nbio.release_thread_event_loop()
	assert(err == nil)

	// note: this stays sync for now because we must get data before mainLoop
	app_config_init()
	defer app_config_destroy()

	init_raylib_window()
	defer rl.CloseWindow()

	// TODO: load non blocking
	// it would be nice to just read it in other thread
	global_files = load_home_directory()
	defer if TRACK_MEMORY {
		destroy_files(global_files)
	}

	// TODO: use single event loop?
	/* file watchers ************************************************************/
	watcher_config_file := watch_config_file()
	defer {
		fsw.destroy(watcher_config_file)
		// save application when closing app, after main loop exits
		// and config file watcher is destroyed
		defer save_app_config()
	}

	when ODIN_OPTIMIZATION_MODE != .Speed {
		watcher_src_files: Maybe(fsw.Watcher_Recursive)
		defer if watcher_src_files != nil {
			fsw.destroy(watcher_src_files.?)
		}

		if global_watch_source_files {
			watcher_src_files = watch_src_files()
		}

		PORT :: 1234
		server: Server
		defer {
			xar.array_destroy(&server.connections)
		}
		if global_watch_source_files {
			socket, listen_err := nbio.listen_tcp({nbio.IP4_Any, PORT})
			fmt.assertf(listen_err == nil, "Error listening on localhost:1234: %v", listen_err)

			server.socket = socket

			nbio.accept_poly(socket, &server, on_accept)
		}

		on_accept :: proc(op: ^nbio.Operation, server: ^Server) {
			fmt.assertf(op.accept.err == nil, "Error accepting a connection: %v", op.accept.err)

			log.debug("New connection")

			nbio.accept_poly(server.socket, server, on_accept)

			connection, alloc_err := xar.push_back_elem_and_get_ptr(
				&server.connections,
				Connection{server = server, sock = op.accept.client},
			)
			assert(alloc_err == nil)

			// TODO: do i need to listen to client?
			nbio.recv_poly(op.accept.client, {connection.buf[:]}, connection, on_recv)
		}

		on_recv :: proc(op: ^nbio.Operation, connection: ^Connection) {
			fmt.assertf(op.recv.err == nil, "Error receiving from client: %v", op.recv.err)

			log.debug("Recived data size:", op.recv.received)

			if op.recv.received == 0 {
				// NOTE: leaking `connection`.
				log.debug("Disconnected")
				nbio.close(connection.sock)
				connection.disconnected = true
				return
			}

			nbio.send_poly(
				connection.sock,
				{connection.buf[:op.recv.received]},
				connection,
				on_sent,
			)
		}

		on_sent :: proc(op: ^nbio.Operation, connection: ^Connection) {
			fmt.assertf(op.send.err == nil, "Error sending to client: %v", op.send.err)

			log.debug("Sent data back:", op.send.sent)

			// Accept the next message, to then ultimately echo back again.
			nbio.recv_poly(connection.sock, {connection.buf[:]}, connection, on_recv)
		}
	}
	/****************************************************************************/


	font_load_roboto_nb(global_app_config.font_size)
	defer {
		if global_font != nil {
			rl.UnloadFont(global_font.?)
		}
	}

	log.debug("main current_thread_id", sync.current_thread_id())

	for !rl.WindowShouldClose() {
		// TODO: set temp_allocator as default context allocator?

		// Note that it is probably not good to run your event loop bound by the frame rate.
		// There is this cool story about GTA5, which does this, and people had to develop a mod
		// that turned off vsync during loading screens (causing much more fps) which would speed
		// up the event loop and make the loading screen go by much faster.
		if err := nbio.tick(timeout = 0); err != nil {
			log.errorf("nbio.tick error: %v", err)
		}

		handle_config_events(&watcher_config_file)
		when ODIN_OPTIMIZATION_MODE != .Speed {
			if watcher_src_files != nil {
				source_files_changed := handle_src_files_events(&watcher_src_files.?)
				if source_files_changed {
					global_exit_code = 67
					break
				}
			}
		}

		handle_window_position()
		handle_resize()
		handle_keyboard()

		render()

		free_all(context.temp_allocator)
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

	rl.InitWindow(w_w, w_h, w_title)

	rl.SetTargetFPS(target_fps)

	if global_app_config.window_position_x != 0 {
		rl.SetWindowPosition(
			global_app_config.window_position_x,
			global_app_config.window_position_y,
		)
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

/*
Checks if source files changed.

Returns:
- true when source files changed and we should exit with special code.
- false whe there were no events
*/
handle_src_files_events :: proc(watcher: ^fsw.Watcher_Recursive) -> bool {
	events := fsw.get_events(watcher, context.temp_allocator)

	for event in events {
		log.debugf("Src files event %#v:", event)
		return true
	}

	return false
}

handle_window_position :: proc() {
	window_position := rl.GetWindowPosition()

	global_app_config.window_position_x = auto_cast window_position.x
	global_app_config.window_position_y = auto_cast window_position.y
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
