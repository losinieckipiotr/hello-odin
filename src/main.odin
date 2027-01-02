package hello

import fsw "../vendor/odin-fsw"
import "base:runtime"
import "core:fmt"
import "core:log"
import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import "core:slice"
import "core:time"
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
global_watch_source_files := false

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
      fmt.eprintfln(
        "%v leaked %m at %p",
        leak.location,
        leak.size,
        leak.memory,
      )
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

  os.exit(0)
}

_main :: proc() {
  start_worker(&global_worker)
  defer destroy_worker(&global_worker)

  app_config_init()
  defer app_config_destroy()

  init_raylib_window()
  defer rl.CloseWindow()

  monitor := init_scroll_monitor()
  defer destroy_scroll_monitor(monitor)

  // TODO: move to proper place
  read_current_directories(&global_worker)

  watcher_config_file := watch_config_file()
  defer {
    fsw.destroy(watcher_config_file)
    // save config when closing app, after main loop exits
    // and file watcher is destroyed
    defer save_app_config()
  }

  // global_app_config.font = font_load_roboto(global_app_config.font_size)
  // global_app_config.font = font_load_courier(global_app_config.font_size)
  global_app_config.font = font_load_default_system(
    global_app_config.font_size,
  )
  defer destroy_font(global_app_config.font)

  // TODO: set scroll_to_selected_file after first loop

  /* main loop ****************************************************************/
  for !rl.WindowShouldClose() {
    handle_worker(&global_worker)
    handle_config_events(&watcher_config_file)
    handle_window_position()
    handle_keyboard()
    handle_resize()

    rl.BeginDrawing()
    render()
    handle_scroll() // this must be done before `rl.EndDrawing` call
    rl.EndDrawing()

    free_all(context.temp_allocator)
  }

  return
  /****************************************************************************/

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

      log.debugf(
        "received result on main thread, results in queue: %v",
        results_in_queue,
      )

      // TODO: measure how long it takes to load metadata for whole dir

      load_metadata_for_dir :: proc(dir: DirectoryEntry, side: PanelSide) {
        MAX_TASKS_TO_PUSH :: 8

        loading_files := slice.count_proc(
          dir.files[:],
          proc(file: FileEntry) -> bool {
            if FileFlags.IMAGE in file.flags &&
               FileFlags.IMAGE_METADATA_LOADING in file.flags {
              return true
            } else {
              return false
            }
          },
        )

        tasks_to_push := [dynamic]string{}
        defer delete(tasks_to_push)

        for &file in dir.files {
          if loading_files >= MAX_TASKS_TO_PUSH {
            break
          }

          if FileFlags.IMAGE in file.flags &&
             FileFlags.IMAGE_METADATA_LOADING not_in file.flags &&
             FileFlags.IMAGE_METADATA_LOADED not_in file.flags {

            file.flags += {.IMAGE_METADATA_LOADING}

            append(&tasks_to_push, file.name)

            if len(tasks_to_push) == MAX_TASKS_TO_PUSH {
              break
            }
          }
        }

        // push tasks
        if len(tasks_to_push) > 0 {
          for t in tasks_to_push {
            worker_push_load_metadata_for_file(
              &global_worker,
              dir.path,
              t,
              side,
            )
          }
        } else if loading_files == 0 {
          all_metadata_loaded := true

          for file in dir.files {
            if FileFlags.IMAGE in file.flags &&
               FileFlags.IMAGE_METADATA_LOADED not_in file.flags {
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

        load_metadata_from_cache(
          current_dir,
          global_app_config.state.files_metadata_cache,
        )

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
        enter_image_mode(
          &global_app_config.state.image_mode,
          global_app_config.state.ignore_loaded_images,
          &global_app_config.state.image_texture,
          value.jpeg_image.image,
        )
        destroy_jpeg_image(value.jpeg_image)
      case LoadPngResult:
        enter_image_mode(
          &global_app_config.state.image_mode,
          global_app_config.state.ignore_loaded_images,
          &global_app_config.state.image_texture,
          value.png_image.image,
        )
        destory_png_image(value.png_image)
      case LoadHeicResult:
        enter_image_mode(
          &global_app_config.state.image_mode,
          global_app_config.state.ignore_loaded_images,
          &global_app_config.state.image_texture,
          value.heic_image.image,
        )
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

    if rl.IsKeyPressed(rl.KeyboardKey.P) {
      texture := global_app_config.state.image_texture

      if rl.IsTextureValid(texture) {
        rl.SetTextureFilter(texture, .POINT)
      }
    }
    if rl.IsKeyReleased(rl.KeyboardKey.P) {
      texture := global_app_config.state.image_texture

      if rl.IsTextureValid(texture) {
        rl.SetTextureFilter(texture, .TRILINEAR)
      }
    }
  }

  handle_resize :: proc() {
    if (rl.IsWindowResized()) {
      global_app_config.window_width = rl.GetScreenWidth()
      global_app_config.window_height = rl.GetScreenHeight()
    }
  }

  // reset custom scroll events accumulator
  handle_scroll :: proc() {
    mouse_wheel_move := global_scroll_mouse_wheel_accumulator

    if mouse_wheel_move != 0 {
      global_scroll_mouse_wheel_accumulator = 0
    }
  }

  sort_all_files :: proc() {
    left_files := global_app_config.state.dirs[.Left].files[:]
    right_files := global_app_config.state.dirs[.Right].files[:]
    sort_mode := global_app_config.state.sort_mode

    sort_files(left_files, sort_mode)
    sort_files(right_files, sort_mode)
  }
}
