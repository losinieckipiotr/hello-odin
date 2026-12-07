package hello

import "core:log"
import "core:os"
import "core:strings"

load_files :: proc() -> [dynamic]FileEntry {
	log.debug("Loading files from \"/Users/piotrlosiniecki\"")

	f, open_err := os.open("/Users/piotrlosiniecki")
	if open_err != nil {
		log.errorf("Could not open directory for reading: %v", open_err)
		os.exit(1)
	}
	defer os.close(f)

	entries, read_err := os.read_all_directory(f, context.allocator)
	defer delete(entries)

	file_entries: [dynamic]FileEntry

	for entry, index in entries {

		if entry.type == os.File_Type.Regular {
			new_entry : = FileEntry{}

			// skip hidden files
			if strings.starts_with(entry.name, ".") {
				continue
			}

			new_entry.name = entry.name
			new_entry.is_file = true
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)

			
		} else if entry.type == os.File_Type.Directory {
			new_entry : = FileEntry{}

			// skip hidden directories
			if strings.starts_with(entry.name, ".") {
				continue
			}

			new_entry.name = entry.name
			new_entry.is_file = false
			new_entry.size = entry.size
			new_entry.modified = entry.modification_time

			append(&file_entries, new_entry)
		}
	}

	return file_entries
}
