package hello

import "core:c/libc"
import "core:fmt"
import "core:log"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"

// TODO: refactor, this should be in config
AppState :: struct {
	show_hidden_files:     bool,
	path:                  string,
	// TODO needs to be save for hot reloading config file, but in release it is not needed
	files:                 [dynamic]FileEntry,
	selected_index:        i32,
	last_click_time:       f64 `json:"-"`,
	last_clicked_row:      i32 `json:"-"`,
	// 	Seconds, matching rl.GetTime()
	double_click_interval: f64 `json:"-"`,
}

FileEntry :: struct {
	name:            string,
	is_file:         bool,
	size:            i64,
	modified:        time.Time,
	hover_animation: [2]Hover_Animation `json:"-"`,
}

Hover_Animation :: struct {
	from:       f32,
	target:     f32,
	start_time: f64,
}

destroy_files :: proc(files: [dynamic]FileEntry) {
	for file in files {
		delete(file.name)
	}
	delete(files)
}

load_directory :: proc(directory: string) -> [dynamic]FileEntry {
	assert(os.is_absolute_path(directory), directory)
	log.debugf("loading files from %v", directory)

	dir_handle, open_err := os.open(directory)
	if open_err != nil {
		log.errorf("Could not open directory for reading: %v", open_err)
		os.exit(1)
	}
	defer os.close(dir_handle)

	entries: []os.File_Info
	defer os.file_info_slice_delete(entries, context.allocator)

	read_err: os.Error
	entries, read_err = os.read_all_directory(dir_handle, context.allocator)

	file_entries := make([dynamic]FileEntry)

	for entry, index in entries {
		should_skip_hidden_entry :: proc(entry: os.File_Info) -> bool {
			if !global_app_config.state.show_hidden_files {
				if strings.starts_with(entry.name, ".") {
					return true
				}
			}

			return false
		}


		if should_skip_hidden_entry(entry) {
			continue
		}

		copy_file_info_to_entry :: proc(file_info: os.File_Info) -> FileEntry {
			new_entry := FileEntry{}

			name := strings.clone(file_info.name)
			new_entry.name = name
			new_entry.is_file = file_info.type == os.File_Type.Regular
			new_entry.size = file_info.size
			new_entry.modified = file_info.modification_time

			return new_entry
		}

		new_entry := copy_file_info_to_entry(entry)
		append(&file_entries, new_entry)
	}

	slice.sort_by(file_entries[:], sort_entries_first_dirs_by_name_asc)

	// add parent dir entry always at the beginning
	inject_at(&file_entries, 0, {name = strings.clone_from(".."), is_file = false})

	return file_entries
}

sort_entries_by_name_asc :: proc(a, b: FileEntry) -> bool {
	return a.name < b.name
}

sort_entries_by_name_desc :: proc(a, b: FileEntry) -> bool {
	return a.size > b.size
}

sort_entries_first_dirs_by_name_asc :: proc(a, b: FileEntry) -> bool {
	// put folders before files
	// if a, b are both files / folders only then sort them by name
	if a.is_file != b.is_file {
		// if a is file it goes first -> true
		// if b is file b goes first -> false
		return !a.is_file
	}

	return sort_entries_by_name_asc(a, b)
}

delete_files :: proc(files: ^[dynamic]FileEntry) {
	for &file in files {
		delete(file.name)
	}
	clear(files)
	delete(files^)

	files^ = nil
}

move_files :: proc(src: [dynamic]FileEntry, dest: ^[dynamic]FileEntry) {
	delete_files(dest)

	dest^ = src
}

// returns after opening new dir, we must skip frame because memory for old
// files is invalid
@(require_results)
open_entry :: proc(entry: FileEntry) -> bool {
	current_path := global_app_config.state.path

	path_to_open_temp, err := os.join_path({current_path, entry.name}, context.temp_allocator)
	if err != nil {
		log.errorf("failed to join paths: %v", err)
		os.exit(1)
	}

	if entry.is_file {
		// TODO: open task on separate thread
		path_top_open_c_temp := strings.clone_to_cstring(path_to_open_temp, context.temp_allocator)
		cmd := fmt.tprintf("open \"%v\"", path_to_open_temp)
		cmd_c_temp := strings.clone_to_cstring(cmd, context.temp_allocator)

		log.debugf("opening file: '%v'", cmd_c_temp)

		libc.system(cmd_c_temp)

		return false
	} else {
		log.debugf("opening directory: %v", path_to_open_temp)
		path_to_open_abs, err := os.get_absolute_path(path_to_open_temp, context.temp_allocator)
		if err != nil {
			log.errorf("failed to get abs path: %v", err)
			os.exit(1)
		}
		loaded_files := load_directory(path_to_open_abs)
		move_files(loaded_files, &global_app_config.state.files)

		delete(global_app_config.state.path)
		global_app_config.state.path = strings.clone_from(path_to_open_temp)

		global_app_config.state.selected_index = 0
		global_app_config.state.last_click_time = 0
		global_app_config.state.last_clicked_row = -1

		return true
	}
}
