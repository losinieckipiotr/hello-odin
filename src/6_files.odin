package hello

import "core:fmt"
import "core:log"
import "core:nbio"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"


AppState :: struct {
	show_hidden_files: bool,
	path:              string,
	files:             [dynamic]FileEntry,
}

// global_state: AppState = {
// 	show_hidden_files = false,
// 	path              = "",
// 	files             = {},
// }

FileEntry :: struct {
	name:     string,
	is_file:  bool,
	size:     i64,
	modified: time.Time,
}

destroy_files :: proc(files: [dynamic]FileEntry) {
	for file in files {
		delete(file.name)
	}
	delete(files)
}

load_home_directory :: proc() -> [dynamic]FileEntry {
	directory :: "/Users/piotrlosiniecki"
	log.debug("Loading files from\"", directory, "\"")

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
		new_entry := FileEntry{}

		if entry.type == os.File_Type.Regular {
			// skip hidden files
			// TODO: refactor - NIE ZAPOMNIEC O FOLDERACH NIZEJ
			if !global_app_config.state.show_hidden_files {
				if strings.starts_with(entry.name, ".") {
					continue
				}
			}

			name := strings.clone(entry.name)
			// name := entry.name

			new_entry.name = name
			new_entry.is_file = true
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)
			// log.warnf("&new_entry: %p", &new_entry)

		} else if entry.type == os.File_Type.Directory {

			// skip hidden directories
			if !global_app_config.state.show_hidden_files {
				if strings.starts_with(entry.name, ".") {
					continue
				}
			}

			name := strings.clone(entry.name)
			// name := entry.name

			new_entry.name = name
			new_entry.is_file = false
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)
		}
	}

	slice.sort_by(file_entries[:], sort_entries_first_dirs_by_name_asc)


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
