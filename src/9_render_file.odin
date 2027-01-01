package hello

import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"
import time "core:time"
import rl "vendor:raylib"

render_first_file :: proc(file: FileEntry, font: rl.Font, font_size, x, y: f32) {
	c_record_info := rl.TextFormat("| %s |", file.name)
	rl.DrawTextEx(font, c_record_info, {x, y}, font_size, 0, global_palette.font)
}

render_file :: proc(file: FileEntry, font: rl.Font, font_size, x, y: f32) {
	text: cstring
	size := format_size(file.size, context.temp_allocator)

	if file.is_image && file.image_metadata_loaded {
		MEGA :: 1000 * 1000
		resolution := f64(file.image_width * file.image_height) / MEGA

		text = rl.TextFormat(
			"| %s | %s | %d x %d = %.2f Mpx |",
			file.name,
			size,
			file.image_width,
			file.image_height,
			resolution,
		)
	} else {
		dd_mm_yyyy, hms := format_time(file.modified, context.temp_allocator)

		if !file.is_file {
			size = "--"
		}

		text = rl.TextFormat("| %s | %s | %s at %s |", file.name, size, dd_mm_yyyy, hms)
	}

	rl.DrawTextEx(font, text, {x, y}, f32(font_size), 0, global_palette.font)
}

// returned values should be deleted by caller
format_time :: proc(t: time.Time, allocator := context.allocator) -> (dd_mm_yyyy, hms: string) {
	buf1: [time.MIN_YYYY_DATE_LEN]u8
	dd_mm_yyyy = time.to_string_dd_mm_yyyy(t, buf1[:])
	dd_mm_yyyy = strings.clone(dd_mm_yyyy, allocator)

	buf2: [time.MIN_HMS_LEN]u8
	hms = time.to_string_hms(t, buf2[:])
	hms = strings.clone(hms, allocator)

	return dd_mm_yyyy, hms
}

// returned string should be freed by caller
format_size :: proc(size: i64, allocator := context.allocator) -> string {
	// note: use base 10 for file sizes
	kilo :: 1000
	mega :: kilo * 1000
	giga :: mega * 1000
	tera :: giga * 1000

	if size < kilo {
		return fmt.aprintf("%v B", size, allocator = allocator)
	}

	if size < mega {
		s_kilo := f32(size) / f32(kilo)
		return fmt.aprintf("%.f KB", s_kilo, allocator = allocator)
	}

	if size < giga {
		s_mega := f32(size) / f32(mega)
		return fmt.aprintf("%.1f MB", s_mega, allocator = allocator)
	}

	if size < tera {
		s_giga := f32(size) / f32(giga)
		return fmt.aprintf("%.2f GB", s_giga, allocator = allocator)
	}

	log.error(size, "is above Tera byte?")
	os.exit(1)
}
