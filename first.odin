package first

import fsw "./vendor/odin-fsw"
import "core:fmt"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:path/slashpath"
import "core:strings"
import "core:sys/posix"
import "core:time"

FILE_PATH :: #file

LOG_LEVEL :: log.Level.Warning

BUILD_DIR_NAME :: "build"
SOURCE_FILES_DIR_NAME :: "src"
APP_BIN_NAME :: "hello"

CLEAN_BUILD_DIR :: true

CliOptions :: struct {
  help:    bool,
  watch:   bool,
  build:   bool,
  release: bool,
}

cli_options: CliOptions = {
  help    = false,
  watch   = false,
  build   = false,
  release = false,
}

main :: proc() {
  /****************************************************************************/
  context.logger = log.create_console_logger(
    LOG_LEVEL,
    log.Options{.Level, .Terminal_Color, .Short_File_Path, .Line},
  )
  defer log.destroy_console_logger(context.logger)

  cli()

  build_dir := resolve_build_dir()
  defer delete(build_dir)
  prepare_build_dir(build_dir, CLEAN_BUILD_DIR)

  rebuild_self_if_needed(FILE_PATH)

  if cli_options.watch {
    watch_mode(build_dir)
    return
  }

  status := build_application(build_dir)

  if status != 0 {
    log.debug("build failed")
  }

  if !cli_options.build {
    status_maybe, _ := run_application(false)
    assert(
      status_maybe != nil,
      "we should always get child exit status when not in watch mode",
    )
    log.info("App exited with status:", status_maybe.?)
  } else {
    log.debug("build mode enabled, not running application")
  }

  defer os.exit(auto_cast status)
  /****************************************************************************/

  cli :: proc() {
    // TODO: there is standard odin lib for this
    print_help_msg :: proc() {
      fmt.printf("Usage: %v [option]\n", os.args[0])
      fmt.println()
      fmt.println(
        "Simple meta program to automatically build and start the project. Inspired by `nob.h` project in C.",
      )
      fmt.println()
      fmt.println(
        "Running this program without arguments automatically rebuilds this meta program and the project, then runs main application.",
      )
      fmt.println()
      fmt.println("Options:")
      fmt.println(
        "    -h, help,  -help,  --help",
        "     Prints this message and exits. Default: false",
      )
      fmt.println(
        "    -w, watch, -watch, --watch",
        "    Enables watch mode for development. Default: false",
      )
      fmt.println(
        "    -b, build  -build  --build",
        "    Only build applications without running. Default: false",
      )
      fmt.println(
        "    -r, release  -release  --release",
        "    Build application in release mode with all optimizations. Default: false",
      )
      // TODO: clean
    }

    args_length := len(os.args)

    // no args, just build with defaults
    if args_length == 1 {
      return
    }

    // TODO: fix parsing multiple options
    option := os.args[1]

    if option == "-h" ||
       option == "help" ||
       option == "-help" ||
       option == "--help" {
      log.debug("printing help because option was:", option)
      print_help_msg()
      os.exit(0)
    }

    if option == "-w" ||
       option == "watch" ||
       option == "-watch" ||
       option == "--watch" {
      log.debug("watch mode enabled")
      cli_options.watch = true
      return
    }

    if option == "-b" ||
       option == "build" ||
       option == "-build" ||
       option == "--build" {
      log.debug("build mode enabled")
      cli_options.build = true
      return
    }

    if option == "-r" ||
       option == "release" ||
       option == "-release" ||
       option == "--release" {
      log.debug("release mode enabled")
      cli_options.release = true
      return
    }

    // unknown argument
    fmt.printfln("Unknown argument: \"%v\"", option)
    fmt.println()
    print_help_msg()

    os.exit(0)
  }

  rebuild_self_if_needed :: proc(file_path: string) {
    log.debug("rebuild_self_if_needed")

    if !should_rebuild_self(file_path) {
      log.debug("No need to rebuild self")
      return
    }

    binary_path := os.args[0]
    // TODO: check if current binary ends with .old to recover gracefully
    old_binary_path := strings.concatenate({binary_path, ".old"})

    log.info("Renaming", binary_path, "to", old_binary_path)
    // TODO: handle error
    os.rename(binary_path, old_binary_path)

    bin_name := slashpath.name(binary_path)
    out_arg := strings.concatenate({"-out:../", bin_name})

    log.debugf("binary_path: %v", binary_path)
    log.debugf("bin_name: %v", bin_name)

    build_cmd := [?]string {
      "odin",
      "build",
      "-vet",
      "-debug",
      "-file",
      out_arg,
      file_path,
    }

    log.info("Rebuilding with command:", strings.join(build_cmd[:], " "))
    status, _ := run_cmd(build_cmd[:], false, BUILD_DIR_NAME)
    if status == nil {
      log.error("run_cmd must return status in wait mode")
      os.exit(1)
    }

    if status != 0 {
      log.error("Rebuilding self failed")
      log.info("Renaming old binary back to original name")
      // TODO: handle error
      os.rename(old_binary_path, binary_path)
      os.exit(1)
    }

    re_run_cmd: [dynamic]string = {}
    os_args := os.args
    for arg in os_args {
      append(&re_run_cmd, arg)
    }

    log.info("Running rebuilt binary:", strings.join(re_run_cmd[:], " "))

    run_cmd(re_run_cmd[:])

    log.info("Removing old binary:", old_binary_path)
    // TODO: handle error
    os.remove(old_binary_path)

    log.debug("Exiting from parent process after rebuilding self")
    os.exit(0)

    /**************************************************************************/

    should_rebuild_self :: proc(source_path: string) -> bool {
      log.debug("should_rebuild_self:", source_path)
      binary_path := os.args[0]

      binary_stat, err := os.stat(binary_path, context.allocator)
      if err != nil {
        log.errorf("Failed to stat file: %v with error: %v", binary_path, err)
        os.exit(1)
      }

      source_stat, err_source := os.stat(source_path, context.allocator)
      if err_source != nil {
        log.errorf("Failed to stat file: %v with error: %v", source_path, err)
        os.exit(1)
      }

      log.debugf("source_stat: %v", source_stat.modification_time)
      log.debugf("binary_stat: %v", binary_stat.modification_time)

      result :=
        source_stat.modification_time._nsec >
        binary_stat.modification_time._nsec

      return result
    }
  }

  // remember to delete resolved_path
  resolve_build_dir :: proc() -> string {
    cwd, cwd_err := os.get_working_directory(context.allocator)
    defer delete(cwd)
    if cwd_err != nil {
      log.error("failed to get working directory")
      os.exit(1)
    }

    resolved_path, alloc_err := strings.join({cwd, BUILD_DIR_NAME, ""}, "/")
    if alloc_err != nil {
      log.error("failed to allocate memory %#c", alloc_err)
      os.exit(1)
    }

    return resolved_path
  }

  prepare_build_dir :: proc(build_dir: string, clean: bool) {
    if !os.is_dir(build_dir) {
      create_build_dir(build_dir)
    } else if clean {
      log.infof("removing build directory: %v", build_dir)
      err := os.remove_all(build_dir)
      if err != nil {
        log.error("Failed to clean build directory")
        os.exit(1)
      }

      create_build_dir(build_dir)
    }

    create_build_dir :: proc(build_dir: string) {
      log.infof("creating build directory: %v", build_dir)
      err := os.make_directory(build_dir)

      if (err != nil) {
        log.error("failed to create build directory")
        os.exit(1)
      }
    }
  }

  watch_mode :: proc(build_dir: string) {
    fmt.println("WATCH MODE")

    app_pid: Maybe(posix.pid_t)

    for {
      fmt.println("building application in watch mode...")
      build_status := build_application(build_dir)

      if build_status != 0 {
        log.debug("Build failed")
      } else {
        if app_pid == nil {
          log.debug("first application start")
          status_maybe, pid := run_application(true)
          assert(
            status_maybe == nil,
            "run_application should not wait for child process",
          )

          app_pid = pid
        } else {
          log.debug("kill current child process and restart")
          if posix.kill(app_pid.?, .SIGTERM) == .FAIL {
            log.error("Failed to signal child")
            os.exit(1)
          }

          log.debug("wait for child process to exit")
          app_status: i32
          wait_pid := posix.waitpid(
            app_pid.?,
            &app_status,
            {.UNTRACED, .CONTINUED},
          )
          if wait_pid == -1 {
            log.error("waitpid failure")
            os.exit(1)
          }
          switch {
          case posix.WIFEXITED(app_status):
            log.debugf(
              "Child exited with status: %v",
              posix.WEXITSTATUS(app_status),
            )
          case posix.WIFSIGNALED(app_status):
            log.debugf("Child killed signal: %v", posix.WTERMSIG(app_status))
          case posix.WIFSTOPPED(app_status):
            log.debugf("Child stopped signal: %v", posix.WSTOPSIG(app_status))
          case posix.WIFCONTINUED(app_status):
            log.debugf("Child continued")
          case:
            // Should never happen.
            log.warnf("unexpected status: %x", app_status)
          }

          log.debug("run application again")
          status_maybe, pid := run_application(true)
          assert(
            status_maybe == nil,
            "run_application should not wait for child process",
          )
          app_pid = pid
        }
      }

      event := watch_source_files_or_app_exit(app_pid)

      if event == WatchModeEvent.AppExited {
        // TODO: print status?
        fmt.println("application process stopped")
        return
      }
    }

    WatchModeEvent :: enum {
      FilesChanged,
      AppExited,
    }

    watch_source_files_or_app_exit :: proc(
      app_pid: Maybe(posix.pid_t),
    ) -> WatchModeEvent {
      working_dir, working_dir_err := os.get_working_directory(
        context.allocator,
      )
      defer delete(working_dir)

      if working_dir_err != nil {
        log.error("failed to get working directory")
        os.exit(1)
      }

      src_files_path, join_err := filepath.join(
        {working_dir, SOURCE_FILES_DIR_NAME},
        context.allocator,
      )
      defer delete(src_files_path)

      if join_err != nil {
        log.errorf("failed to join working directory and source file names")
      }

      fmt.println("watching source files at:", src_files_path)

      watcher := watch_src_files(src_files_path)
      defer fsw.destroy(watcher)

      watch_src_files :: proc(path: string) -> fsw.Watcher_Recursive {
        watcher, err := fsw.watch_dir_recursive(path)
        if err != nil {
          log.error("Failed to watch src directory:", err)
          os.exit(1)
        }

        return watcher
      }

      for {
        log.debug("checking if we have file events")
        events := fsw.get_events(&watcher, context.temp_allocator)

        changed := false
        for event in events {
          log.debugf("Src files event %v:", event)
          changed = true
          return WatchModeEvent.FilesChanged
        }

        if app_pid != nil {
          log.debug("Checking if application exited")
          status: i32
          result := posix.waitpid(app_pid.?, &status, {.NOHANG})

          switch result {
          case 0:
            log.debug("The child has not exited")
          case -1:
            log.error("'waitpid' failure")
            os.exit(1)
          case:
            if posix.WIFEXITED(status) {
              log.debugf("Child exited: %v", posix.WEXITSTATUS(status))
              return WatchModeEvent.AppExited
            } else if posix.WIFSIGNALED(status) {
              log.debugf("Child killed by signal: %v", posix.WTERMSIG(status))
              return WatchModeEvent.AppExited
            }
          }
        }

        time.sleep(time.Millisecond * 250)
      }
    }
  }

  build_application :: proc(build_dir: string) -> i32 {
    compiler_bin := "odin"
    build_cmd := "build"
    extra_checks := "-vet"
    show_timings := "-show-timings"

    out_arg := strings.concatenate({"-out:", APP_BIN_NAME})
    src_arg := strings.concatenate({"../", SOURCE_FILES_DIR_NAME})

    // TODO: doc all options and flags
    status: Maybe(i32) = nil
    if cli_options.release {
      // TODO: lto?
      optimization := "-o:speed"
      // TODO: make a flag for aggresive
      // optimization := "-o:aggressive"
      cmd_status, _ := run_cmd(
        {
          compiler_bin,
          build_cmd,
          src_arg,
          optimization,
          out_arg,
          extra_checks,
          show_timings,
        },
        false,
        BUILD_DIR_NAME,
      )
      status = cmd_status
    } else {
      debug_symbols := "-debug"
      cmd_status, _ := run_cmd(
        {
          compiler_bin,
          build_cmd,
          src_arg,
          debug_symbols,
          out_arg,
          extra_checks,
          show_timings,
        },
        false,
        BUILD_DIR_NAME,
      )
      status = cmd_status
    }

    if status == nil {
      log.error("run_cmd should always return status when waiting")
      os.exit(1)
    }

    return status.?
  }

  run_application :: proc(watch_mode: bool) -> (Maybe(i32), posix.pid_t) {
    bin_path := strings.concatenate({"./", BUILD_DIR_NAME, "/", APP_BIN_NAME})

    status, app_pid := run_cmd({bin_path}, watch_mode)

    if !watch_mode && status == nil {
      log.error("run_cmd should always return status when waiting")
      os.exit(1)
    }

    return status, app_pid
  }
}

// Returns the exit status of the child process and its PID. If do_not_wait is true, returns nil for the status and the child PID immediately.
run_cmd :: proc(
  command: []string,
  do_not_wait: bool = false,
  cwd: string = "",
) -> (
  Maybe(i32),
  posix.pid_t,
) {
  log.debugf("run_cmd command: %v", command)
  wait_for_child_process := !do_not_wait

  child_pid := posix.fork()

  if child_pid == -1 {
    log.error("fork failed")
    os.exit(1)
  } else if child_pid == 0 {
    // child process

    if cwd != "" {
      err := os.change_directory(cwd)
      if err != nil {
        log.errorf("couldn't change working directory: %v", err)
        os.exit(1)
      }
    }

    binary := strings.clone_to_cstring(command[0])

    cmd_dynamic_array: [dynamic]cstring
    for i in 0 ..< len(command) {
      arg := command[i]
      append(&cmd_dynamic_array, strings.clone_to_cstring(arg))
    }
    append(&cmd_dynamic_array, nil)

    log.debugf(
      "child process - binary %v, args: %v",
      binary,
      cmd_dynamic_array,
    )

    args := raw_data((cmd_dynamic_array[:]))
    status := posix.execvp(binary, args)
    // unreachable - exec function returns only if error occurred
    log.error("child process - error:", status)
    os.exit(auto_cast status)
  } else if wait_for_child_process {
    // parent process
    for {
      status: i32
      wait_pid := posix.waitpid(child_pid, &status, {.UNTRACED, .CONTINUED})
      if wait_pid == -1 {
        log.error("waitpid failure")
        os.exit(1)
      }

      switch {
      case posix.WIFEXITED(status):
        log.debugf("Child exited with status: %v", posix.WEXITSTATUS(status))
      case posix.WIFSIGNALED(status):
        log.debugf("Child killed signal: %v", posix.WTERMSIG(status))
      case posix.WIFSTOPPED(status):
        log.debugf("Child stopped signal: %v", posix.WSTOPSIG(status))
      case posix.WIFCONTINUED(status):
        log.debugf("Child continued")
      case:
        // Should never happen.
        log.warnf("unexpected status: %x", status)
      }

      if posix.WIFEXITED(status) || posix.WIFSIGNALED(status) {
        return posix.WEXITSTATUS(status), child_pid
      }
    }
  } else {
    return nil, child_pid
  }
}
