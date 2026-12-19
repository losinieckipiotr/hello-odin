package hello

import fsw "../vendor/odin-fsw"
import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:log"
import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import AppKit "vendor:darwin/AppKit"
import rl "vendor:raylib"

/* CONSTANT VALUES ************************************************************/

// DEBUGGER :: true // TODO: start debugger from src
TRACK_MEMORY :: true

LOG_LEVEL_RELEASE :: runtime.Logger_Level.Error
LOG_LEVEL_DEBUG :: runtime.Logger_Level.Debug
LOG_LEVEL_RAYLIB_RELEASE :: rl.TraceLogLevel.NONE
LOG_LEVEL_RAYLIB_DEBUG :: rl.TraceLogLevel.ALL
/******************************************************************************/

/* GLOBAL STATE ***************************************************************/
global_context: runtime.Context
global_font: Maybe(rl.Font)
global_watch_source_files := false
global_exit_code: int = 0
global_scroll_mouse_wheel_accumulator: f64 = 0.0
/******************************************************************************/

main :: proc() {
	// TODO: try move it to _main, maybe i can use "when"?
	if TRACK_MEMORY {
		track: mem.Tracking_Allocator
		mem.tracking_allocator_init(&track, context.allocator)
		defer mem.tracking_allocator_destroy(&track)
		context.allocator = mem.tracking_allocator(&track)

		context.logger = log.create_console_logger()
		context.logger.lowest_level = LOG_LEVEL

		_main()

		log.destroy_console_logger(context.logger)

		for _, leak in track.allocation_map {
			fmt.eprintfln("%v leaked %m at %p", leak.location, leak.size, leak.memory)
		}
	} else {
		arena: vmem.Arena
		arena_err := vmem.arena_init_static(&arena)
		ensure(arena_err == nil)
		defer vmem.arena_destroy(&arena)
		arena_alloc := vmem.arena_allocator(&arena)
		context.allocator = arena_alloc

		context.logger = log.create_console_logger()
		context.logger.lowest_level = LOG_LEVEL

		_main()

		log.destroy_console_logger(context.logger)
	}
}

@(fini)
shutdown :: proc "contextless" () {
	context = runtime.default_context()

	os.exit(global_exit_code)
}

_main :: proc() {
	/* config *******************************************************************/
	log.debug("Loading app config")
	app_config_init()
	defer app_config_destroy()
	/****************************************************************************/

	/* workers ******************************************************************/
	worker, task_channel, result_channel := start_worker()
	defer {
		destroy_worker(worker, task_channel, result_channel)
	}
	wait_for_worker(worker, task_channel, result_channel)
	/****************************************************************************/

	/* raylib *******************************************************************/
	init_raylib_window()
	defer rl.CloseWindow()
	/****************************************************************************/

	handler := intrinsics.objc_block(scroll_handler)
	monitor := AppKit.Event_addLocalMonitorForEventsMatchingMask({.ScrollWheel}, handler)
	if monitor == nil {
		log.errorf("Failed to install scroll event monitor")
		os.exit(1)
	}
	defer AppKit.Event_removeMonitor(monitor)


	/* business logic ***********************************************************/
	// TODO: move to proper place
	// TODO: read FS data on separate thread
	{
		{
			dir_left := &global_app_config.state.dirs[PanelSide.Left]
			loaded_files_left := load_directory(dir_left.path)
			move_files(loaded_files_left, &dir_left.files)
		}
		{
			dir_right := &global_app_config.state.dirs[PanelSide.Right]
			loaded_files_right := load_directory(dir_right.path)
			move_files(loaded_files_right, &dir_right.files)
		}
	}
	/****************************************************************************/

	/* watch config *************************************************************/
	log.debug("init config file watcher")
	watcher_config_file := watch_config_file()
	defer {
		fsw.destroy(watcher_config_file)
		// save config when closing app, after main loop exits
		// and file watcher is destroyed
		defer save_app_config()
	}
	/****************************************************************************/

	/* event loop ****************************************************************/
	// TODO: do i need that event loop?
	// it is not very useful right now
	// log.debug("init event loop")
	// err := nbio.acquire_thread_event_loop()
	// defer nbio.release_thread_event_loop()
	// assert(err == nil)
	/****************************************************************************/

	/* font *********************************************************************/
	log.debug("load font")
	// font_load_roboto_nb(global_app_config.font_size)
	global_font = font_load_default_system(global_app_config.font_size)
	defer {
		if global_font != nil {
			rl.UnloadFont(global_font.?)
		}
	}
	/****************************************************************************/

	/* main loop ****************************************************************/
	for !rl.WindowShouldClose() {
		/* event loop *************************************************************/
		// TODO: for now I don't need event loop
		// Note that it is probably not good to run your event loop bound by the
		// frame rate. There is this cool story about GTA5, which does this, and
		// people had to develop a mod that turned off vsync during loading screens
		// (causing much more fps) which would speed up the event loop and make the
		// loading screen go by much faster.
		// if err := nbio.tick(timeout = 0); err != nil {
		// 	log.errorf("nbio.tick error: %v", err)
		// }
		/**************************************************************************/

		handle_config_events(&watcher_config_file)
		handle_window_position()
		handle_resize()
		handle_keyboard()

		render()

		free_all(context.temp_allocator)
	}
	/****************************************************************************/
}


handle_config_events :: proc(watcher: ^fsw.Watcher_File) {
	events := fsw.get_events(watcher, context.temp_allocator)

	for event in events {
		log.debugf("Config file event %v:", event)

		reload_app_config()

		w_w := global_app_config.window_width
		w_h := global_app_config.window_height

		rl.SetWindowSize(w_w, w_h)
		rl.SetTargetFPS(global_app_config.target_fps)
	}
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

scroll_handler :: proc "c" (event: ^AppKit.Event) -> ^AppKit.Event {
	context = runtime.default_context()

	delta := AppKit.Event_scrollingDeltaY(event)
	// note :some inputs may generate coarse events then use `delta * row_height`
	// but for my use case I will skip that
	// precise := AppKit.Event_hasPreciseScrollingDeltas(event)
	// fmt.printf("delta: %v, precise: %v\n", delta, precise)

	// accumulate incoming events, accumulator reset should be done in rendering loop
	global_scroll_mouse_wheel_accumulator = global_scroll_mouse_wheel_accumulator + delta

	// let Raylib receive the event too.
	return event
}
