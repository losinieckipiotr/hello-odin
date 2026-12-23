package hello

import "core:c/libc"
import "core:fmt"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

// TODO: read FS data on separate thread
read_current_directories :: proc() {
	{
		// TODO: global
		dir_left := &global_app_config.state.dirs[PanelSide.Left]
		loaded_files_left := load_directory(dir_left.path)
		move_files(loaded_files_left, &dir_left.files)
	}
	{
		// TODO: global
		dir_right := &global_app_config.state.dirs[PanelSide.Right]
		loaded_files_right := load_directory(dir_right.path)
		move_files(loaded_files_right, &dir_right.files)
	}
}

// TODO: move to worker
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

	files := make([dynamic]FileEntry)

	for &entry in entries {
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

		new_file := copy_file_info_to_entry(entry)
		append(&files, new_file)
	}

	slice.sort_by(files[:], sort_entries_first_dirs_by_name_asc)

	// add parent dir entry always at the beginning
	inject_at(&files, 0, {name = strings.clone_from(".."), is_file = false})

	return files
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

is_png :: proc(ext: string) -> bool {
	return ext == ".png"
}

is_jpeg :: proc(ext: string) -> bool {
	return ext == ".jpg" || ext == ".jpeg"
}

is_heic :: proc(ext: string) -> bool {
	return ext == ".heic"
}

is_image :: proc(file: FileEntry) -> bool {
	if !file.is_file {
		return false
	}

	ext := filepath.ext(file.name)
	ext = strings.to_lower(ext, context.temp_allocator)

	return is_png(ext) || is_jpeg(ext) || is_heic(ext)
}

// returns true after opening new dir then we must skip frame because memory
// for old files is invalid
@(require_results)
open_dir_or_file :: proc(
	entry: FileEntry,
	dir_entry: ^DirectoryEntry,
	panel: Maybe(^PanelData),
) -> bool {
	current_path := dir_entry.path
	path_to_open_temp, err := os.join_path({current_path, entry.name}, context.temp_allocator)
	if err != nil {
		log.errorf("failed to join paths: %v", err)
		os.exit(1)
	}

	if entry.is_file {
		ext := filepath.ext(entry.name)
		log.debugf("file ext: %v", ext)

		ext = strings.to_lower(ext, context.temp_allocator)

		if is_png(ext) {
			worker_push_load_png(&global_worker, path_to_open_temp)

			return false
		}

		if is_jpeg(ext) {
			worker_push_load_jpeg(&global_worker, path_to_open_temp)

			return false
		}

		if is_heic(ext) {
			worker_push_load_heic(&global_worker, path_to_open_temp)

			return false
		}

		cmd := fmt.tprintf("open \"%v\"", path_to_open_temp)
		cmd_c_temp := strings.clone_to_cstring(cmd, context.temp_allocator)

		log.debugf("opening file: '%v'", cmd_c_temp)
		// TODO: open task on separate thread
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
		move_files(loaded_files, &dir_entry.files)

		delete(dir_entry.path)
		dir_entry.path = strings.clone_from(path_to_open_temp)

		dir_entry.last_click_time = 0
		dir_entry.last_clicked_row = -1


		if panel != nil {
			// TODO: global state
			global_app_config.state.selected_file = SelectedFile {
				side  = panel.?.side,
				index = 0,
			}
			panel.?.scroll_position = 0
		}

		return true
	}
}
