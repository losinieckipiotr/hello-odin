package hello

import "core:fmt"
import "core:log"
import "core:nbio"
import "core:os"
import "core:strings"
import "core:time"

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

		if entry.type == os.File_Type.Regular {
			new_entry := FileEntry{}

			// skip hidden files
			if strings.starts_with(entry.name, ".") {
				continue
			}

			name := strings.clone(entry.name)

			new_entry.name = name
			new_entry.is_file = true
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)
		} else if entry.type == os.File_Type.Directory {
			new_entry := FileEntry{}

			// skip hidden directories
			if strings.starts_with(entry.name, ".") {
				continue
			}

			name := strings.clone(entry.name)

			new_entry.name = name
			new_entry.is_file = false
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)
		}
	}

	return file_entries
}
