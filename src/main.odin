package hello

import fsw "../vendor/odin-fsw"
import "base:intrinsics"
import "base:runtime"
import "core:fmt"
import "core:log"
import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import "core:slice"
import "core:time"
import AppKit "vendor:darwin/AppKit"
import rl "vendor:raylib"

/* CONSTANT VALUES ************************************************************/

// DEBUGGER :: true // TODO: start debugger from src
TRACK_MEMORY :: true

LOG_LEVEL_RELEASE :: runtime.Logger_Level.Warning
LOG_LEVEL_DEBUG :: runtime.Logger_Level.Info
LOG_LEVEL_RAYLIB_RELEASE :: rl.TraceLogLevel.NONE
LOG_LEVEL_RAYLIB_DEBUG :: rl.TraceLogLevel.ALL
/******************************************************************************/

/* GLOBAL STATE ***************************************************************/
global_context: runtime.Context
global_font: Maybe(rl.Font)
global_watch_source_files := false
global_exit_code: int = 0
global_scroll_mouse_wheel_accumulator: f64 = 0.0
global_worker := Worker{}
// TODO: temp for perf testing
global_load_metadata_start: [PanelSide]time.Tick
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
	/* workers ******************************************************************/
	start_worker(&global_worker)
	defer destroy_worker(&global_worker)
	/****************************************************************************/

	/* config *******************************************************************/
	log.debug("Loading app config")
	app_config_init()
	defer app_config_destroy()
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
	read_current_directories(&global_worker)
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

	/* font *********************************************************************/
	log.debug("load font")
	// global_font = font_load_roboto(global_app_config.font_size)
	global_font = font_load_default_system(global_app_config.font_size)
	// global_font = font_load_courier(global_app_config.font_size)
	defer {
		if global_font != nil {
			rl.UnloadFont(global_font.?)
		}
	}
	/****************************************************************************/

	// TODO: set scroll_to_selected_file after first loop

	/* main loop ****************************************************************/
	for !rl.WindowShouldClose() {
		handle_worker(&global_worker)
		handle_config_events(&watcher_config_file)
		handle_window_position()
		handle_keyboard()
		handle_resize()

		render()

		free_all(context.temp_allocator)
	}
	/****************************************************************************/
}

// TODO: global state changes like handling image mode should be pushed as event
// here? We probably should make state machine... We also don't know if pushed
// task was lost. We need to implement some bookkeeping for that
handle_worker :: proc(worker: ^Worker) {
	for {
		results_in_queue := worker_get_result_len(worker)
		if results_in_queue == 0 {
			return
		}
		result, _ := worker_get_result(worker)

		log.debugf("received result on main thread, results in queue: %v", results_in_queue)

		// TODO: measure how long it takes to load metadata for whole dir

		load_metadata_for_dir :: proc(dir: DirectoryEntry, side: PanelSide) {
			MAX_TASKS_TO_PUSH :: 8

			loading_files := slice.count_proc(dir.files[:], proc(file: FileEntry) -> bool {
				return file.is_image && file.image_metadata_loading
			})

			tasks_to_push := [dynamic]string{}
			defer delete(tasks_to_push)

			for &file in dir.files {
				if loading_files >= MAX_TASKS_TO_PUSH {
					break
				}

				if file.is_image && !file.image_metadata_loaded && !file.image_metadata_loading {
					file.image_metadata_loading = true

					append(&tasks_to_push, file.name)

					if len(tasks_to_push) == MAX_TASKS_TO_PUSH {
						break
					}
				}
			}

			// push tasks
			if len(tasks_to_push) > 0 {
				for t in tasks_to_push {
					worker_push_load_metadata_for_file(&global_worker, dir.path, t, side)
				}
			} else if loading_files == 0 {
				all_metadata_loaded := true

				for file in dir.files {
					if file.is_image && !file.image_metadata_loaded {
						all_metadata_loaded = false
						break
					}
				}

				if all_metadata_loaded {
					start := global_load_metadata_start[side]
					elapsed := time.tick_since(start)

					log.debugf(
						"loading metadata for '%v' took %v ms",
						dir.path,
						time.duration_milliseconds(elapsed),
					)
				}
			}
		}

		switch &value in result {
		case ReadDirectoryResult:
			current_dir := &global_app_config.state.dirs[value.side]
			set_directory_to_render(value, current_dir)

			global_load_metadata_start[value.side] = time.tick_now()
			load_metadata_for_dir(current_dir^, value.side)
			sort_all_files()
		case LoadMetadataResult:
			set_metadata_from_result(value, &global_app_config.state)
			defer delete_metadata_result(&value)

			current_dir := global_app_config.state.dirs[value.side]
			load_metadata_for_dir(current_dir, value.side)
			sort_all_files()
		case LoadJpegResult:
			enter_image_mode(value.jpeg_image.image)
			destroy_jpeg_image(value.jpeg_image)
		case LoadPngResult:
			enter_image_mode(value.png_image.image)
			destory_png_image(value.png_image)
		case LoadHeicResult:
			enter_image_mode(value.heic_image.image)
			destroy_heic_image(value.heic_image)
		}
	}
}

handle_config_events :: proc(watcher: ^fsw.Watcher_File) {
	events := fsw.get_events(watcher, context.temp_allocator)

	for event in events {
		log.debugf("Config file event %v:", event)

		reload_app_config(&global_worker)

		window_width := global_app_config.window_width
		window_height := global_app_config.window_height

		rl.SetWindowSize(window_width, window_height)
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
		} else {
			rl.MaximizeWindow()
		}
	} else if rl.IsKeyPressed(rl.KeyboardKey.ONE) {
		global_app_config.state.sort_mode = .NameAsc
		sort_all_files()
	} else if rl.IsKeyPressed(rl.KeyboardKey.TWO) {
		global_app_config.state.sort_mode = .NameDsc
		sort_all_files()
	} else if rl.IsKeyPressed(rl.KeyboardKey.THREE) {
		global_app_config.state.sort_mode = .TimeAsc
		sort_all_files()
	} else if rl.IsKeyPressed(rl.KeyboardKey.FOUR) {
		global_app_config.state.sort_mode = .TimeDsc
		sort_all_files()
	} else if rl.IsKeyPressed(rl.KeyboardKey.FIVE) {
		global_app_config.state.sort_mode = .ResolutionAsc
		sort_all_files()
	} else if rl.IsKeyPressed(rl.KeyboardKey.SIX) {
		global_app_config.state.sort_mode = .ResolutionDsc
		sort_all_files()
	}
}

sort_all_files :: proc() {
	left_files := global_app_config.state.dirs[.Left].files[:]
	right_files := global_app_config.state.dirs[.Right].files[:]
	sort_mode := global_app_config.state.sort_mode

	sort_files(left_files, sort_mode)
	sort_files(right_files, sort_mode)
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
