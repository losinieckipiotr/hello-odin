/** Simple program to automatically build and run the project. */

package first

import "core:c/libc"
import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "core:time"

LOG_LEVEL :: log.Level.Warning
SOURCE_FILES_CHANGED_EXIT_CODE :: 67

GlobalState :: struct {
	watch: bool,
}

global_state := GlobalState {
	watch = false,
}

main :: proc() {
	context.logger = log.create_console_logger(LOG_LEVEL, log.Options{.Level, .Terminal_Color})
	defer log.destroy_console_logger(context.logger)

	// we must nest the main logic inside another function to get file path
	_main()
}

_main :: proc(loc := #caller_location) {
	file_path := loc.file_path

	cli()

	rebuild_self_if_needed(file_path)

	do_rebuild := true

	for do_rebuild {
		log.info("Build and run project")

		// TODO: in watch mode we should not kill app?
		status: i32
		if global_state.watch {
			status = run_cmd({"odin", "run", "./src", "-debug", "--", "watch"})
		} else {
			status = run_cmd({"odin", "run", "./src", "-debug", "--"})
		}

		log.info("App exited with status:", status)

		if status != SOURCE_FILES_CHANGED_EXIT_CODE {
			do_rebuild = false
		}
	}
}

cli :: proc() {
	print_help_msg :: proc() {
		fmt.printfln("Usage: %v [option]", os.args[0])
		fmt.println()
		fmt.print(
			"Simple meta program to automatically build and start the project.",
			"Running this program without arguments automatically rebuilds this meta program and the project.",
			"Then runs main application.",
			"\n",
		)
		fmt.println()
		fmt.println("Options:")
		fmt.println("    -h, help, -help, --help     Prints this message and exits.")
		fmt.println("    -w, watch, -watch, --watch.     Enables watch mode for development.")
		// TODO: clean
		// TODO: release
	}

	args_length := len(os.args)

	// no args, just build with defaults
	if args_length == 1 {
		return
	}

	option := os.args[1]

	if option == "-h" || option == "help" || option == "-help" || option == "--help" {
		log.debug("printing help because option was:", option)
		print_help_msg()
		os.exit(0)
	}

	if option == "-w" || option == "watch" || option == "-watch" || option == "--watch" {
		log.debug("watch mode enabled")
		global_state.watch = true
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
		log.info("No need to rebuild self")
		return
	}

	binary_path := os.args[0]
	old_binary_path := strings.concatenate({binary_path, ".old"})

	log.info("Renaming", binary_path, "to", old_binary_path)
	// TODO: handle error
	os.rename(binary_path, old_binary_path)

	// TODO: pass current args
	args_len := len(os.args)
	if args_len > 1 {
		log.error("not implemented passing args after rebuild")
		os.exit(1)
	}

	build_cmd := [?]string{"odin", "build", "-file", file_path}

	log.info("Rebuilding with command:", strings.join(build_cmd[:], " "))
	run_cmd(build_cmd[:])

	// TODO: if build failed rename old binary back to original name

	re_run_cmd := [?]string{binary_path}
	log.info("Running rebuilt binary:", strings.join(re_run_cmd[:], " "))

	run_cmd(re_run_cmd[:])

	// TODO
	// log.info("Removing old binary:", old_binary_path)
	// // TODO: handle error
	// os.remove(old_binary_path)

	log.debug("Exiting from parent process after rebuilding self")
	os.exit(0)
}

should_rebuild_self :: proc(source_path: string) -> bool {
	log.debug("should_rebuild_self:", source_path)
	binary_path := os.args[0]

	binary_stat, err := os.stat(binary_path, context.allocator)
	if err != nil {
		log.error("Failed to stat file:", binary_path)
		print_error_and_exit(err)
	}

	source_stat, err_source := os.stat(source_path, context.allocator)
	if err_source != nil {
		log.error("Failed to stat file:", source_path)
		print_error_and_exit(err_source)
	}

	diff := time.diff(source_stat.modification_time, binary_stat.modification_time)

	log.debugf("source_stat: %#v", source_stat.modification_time)
	log.debugf("binary_stat: %#v", binary_stat.modification_time)

	result := source_stat.modification_time._nsec > binary_stat.modification_time._nsec

	return result
}

run_cmd :: proc(command: []string) -> i32 {
	log.debugf("run_cmd command: %#v", command)

	child_pid := posix.fork()

	if child_pid == -1 {
		panic("fork failed")
	} else if child_pid == 0 {
		// child process
		s: cstring = "a"

		binary := strings.clone_to_cstring(command[0])

		cmd_dynamic_array: [dynamic]cstring
		for i in 0 ..< len(command) {
			arg := command[i]
			append(&cmd_dynamic_array, strings.clone_to_cstring(arg))
		}
		append(&cmd_dynamic_array, nil)

		log.debugf("child process - binary %v, args: %#v", binary, cmd_dynamic_array)

		args := raw_data((cmd_dynamic_array[:]))
		status := posix.execvp(binary, args)
		// unreachable - exec function returns only if error occured
		log.error("child process - error:", status)
		os.exit(auto_cast status)
	} else {
		// parent process
		for {
			status: i32
			wpid := posix.waitpid(child_pid, &status, {.UNTRACED, .CONTINUED})
			if wpid == -1 {
				panic("waitpid failure")
			}

			switch {
			case posix.WIFEXITED(status):
				log.debugf("child exited with status=%v", posix.WEXITSTATUS(status))
			case posix.WIFSIGNALED(status):
				log.debugf("child killed (signal %v)", posix.WTERMSIG(status))
			case posix.WIFSTOPPED(status):
				log.debugf("child stopped (signal %v", posix.WSTOPSIG(status))
			case posix.WIFCONTINUED(status):
				log.debugf("child continued")
			case:
				// Should never happen.
				log.warnf("unexpected status (%x)", status)
			}

			if posix.WIFEXITED(status) || posix.WIFSIGNALED(status) {
				return posix.WEXITSTATUS(status)
			}
		}
	}
}

print_error_and_exit :: proc(err: os.Error) {
	log.errorf("Error: %#v", err)
	os.exit(1)
}
