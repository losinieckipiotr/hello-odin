package hello

import "core:c/libc"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"

// TODO: read FS data on separate thread
read_current_directories :: proc(worker: ^Worker) {

	dir_left := global_app_config.state.dirs[PanelSide.Left].path
	dir_right := global_app_config.state.dirs[PanelSide.Right].path

	worker_push_read_directory(worker, dir_left, PanelSide.Left)
	worker_push_read_directory(worker, dir_right, PanelSide.Right)
}


set_directory_to_render :: proc(result: ReadDirectoryResult, current_dir: ^DirectoryEntry) {
	// free old path string
	delete(current_dir.path, current_dir.allocator)
	// save new path
	current_dir.path = result.path

	// remove old files with current allocator
	delete_files(&current_dir.files, current_dir.allocator)
	// move new files
	current_dir.files = result.files

	// save allocator for new files
	current_dir.allocator = result.allocator
}

set_metadata_from_result :: proc(result: ^LoadMetadataResult, state: ^AppState) {
	defer {
		delete(result.path, result.allocator)
		delete_files(&result.files, result.allocator)
	}

	log.debugf("set_metadata_from_result path: %v, side: %v", result.path, result.side)

	side := result.side
	current_dir := &state.dirs[side]

	if current_dir.path != result.path {
		log.warn("path was changed")
		return
	}

	for image in result.files {
		// TODO: hash map
		// for now just linear serach
		for &file in current_dir.files {
			if file.is_image && file.name == image.name {
				file.image_width = image.image_width
				file.image_height = image.image_height
				break
			}
		}
	}
}

@(require_results)
load_directory_on_worker :: proc(path: string) -> ([dynamic]FileEntry, bool) {
	files := make([dynamic]FileEntry)

	if !os.is_absolute_path(path) {
		log.error("path to directory is expected to be absolute")
		return files, false
	}

	dir_handle, open_err := os.open(path)
	if open_err != nil {
		log.errorf("Could not open directory for: %v, error: %v", path, open_err)
		os.exit(1)
	}
	defer os.close(dir_handle)

	entries: []os.File_Info
	defer os.file_info_slice_delete(entries, context.allocator)

	read_err: os.Error
	entries, read_err = os.read_all_directory(dir_handle, context.allocator)
	// TODO: check read_err!!!

	reserve(&files, len(entries) + 1)

	for entry in entries {
		// skip hidden files
		// TODO: global
		if !global_app_config.state.show_hidden_files {
			if strings.starts_with(entry.name, ".") {
				continue
			}
		}

		new_file := FileEntry{}
		new_file.name = strings.clone(entry.name)
		// TODO: filter files and directories?
		new_file.is_file = entry.type == os.File_Type.Regular
		new_file.size = entry.size
		new_file.modified = entry.modification_time

		if is_image(new_file) {
			new_file.is_image = true
		}

		append(&files, new_file)
	}

	slice.sort_by(files[:], sort_entries_first_dirs_by_name_asc)

	// add parent dir entry always at the beginning
	inject_at(&files, 0, {name = strings.clone_from(".."), is_file = false})

	// now we can shrink array to save memory
	shrink(&files)

	return files, true
}

sort_entries_by_name_asc :: proc(a, b: FileEntry) -> bool {
	return a.name < b.name
}

sort_entries_first_dirs_by_name_asc :: proc(a, b: FileEntry) -> bool {
	// put folders before files
	// if a, b are both files / folders only then sort them
	if a.is_file != b.is_file {
		// if a is folder it goes first -> (!is_file) -> (!false) -> true
		// if b is folder then a is file and b goes first -> (!is_file) -> (!true) -> false
		return !a.is_file
	}

	// TODO: how to handle async sorting?
	// // put images before files
	// if a.is_image != b.is_image {
	// 	return a.is_image
	// }

	// if a.is_image && b.is_image {
	// 	a_resolution := a.image_width * a.image_height
	// 	b_resulution := b.image_width * b.image_height

	// 	// desc
	// 	return b_resulution < a_resolution
	// }

	return sort_entries_by_name_asc(a, b)
}

clone_file :: proc(file: FileEntry, allocator: mem.Allocator) -> FileEntry {
	new_file := file
	new_file.name = strings.clone(file.name, allocator)

	return new_file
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
		if panel == nil {
			return false
		}

		log.debugf("opening directory: %v", path_to_open_temp)

		path_to_open_abs := path_to_open_temp
		if !os.is_absolute_path(path_to_open_temp) {
			abs_path, err := os.get_absolute_path(path_to_open_temp, context.temp_allocator)
			if err != nil {
				log.errorf("failed to get abs path: %v", err)
				os.exit(1)
			}
			path_to_open_abs = abs_path
		}

		worker_push_read_directory(&global_worker, path_to_open_abs, panel.?.side)

		dir_entry.last_click_time = 0
		dir_entry.last_clicked_row = -1

		// TODO: global state
		global_app_config.state.selected_file = SelectedFile {
			side  = panel.?.side,
			index = 0,
		}
		panel.?.scroll_position = 0

		return true
	}
}
