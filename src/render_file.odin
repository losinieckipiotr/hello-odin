package hello

import "core:fmt"
import "core:log"
import "core:os"
import time "core:time"
import timezone "core:time/timezone"
import rl "vendor:raylib"

render_first_file :: proc(
  file: FileEntry,
  font: rl.Font,
  font_size, x, y: f32,
) {
  c_record_info := rl.TextFormat("| %s |", file.name)
  rl.DrawTextEx(font, c_record_info, {x, y}, font_size, 0, global_palette.font)
}

render_file :: proc(file: FileEntry, font: rl.Font, font_size, x, y: f32) {
  text: cstring
  size := format_size(file.size, context.temp_allocator)

  if FileFlags.IMAGE in file.flags &&
     FileFlags.IMAGE_METADATA_LOADED in file.flags {
    MEGA :: 1000 * 1000

    image_width := file.image_metadata.width
    image_height := file.image_metadata.height
    image_time := file.image_metadata.image_time

    resolution := f64(image_width * image_height) / MEGA
    if image_time == {} {
      text = rl.TextFormat(
        "| %s | %s | %d x %d = %.2f Mpx |",
        file.name,
        size,
        image_width,
        image_height,
        resolution,
      )
    } else {
      dd_mm_yyyy, hms := format_time(image_time, context.temp_allocator)

      text = rl.TextFormat(
        "| %s | %s | %s at %s | %d x %d = %.2f Mpx |",
        file.name,
        size,
        dd_mm_yyyy,
        hms,
        image_width,
        image_height,
        resolution,
      )
    }

  } else {
    dd_mm_yyyy, hms := format_time(file.modified, context.temp_allocator)

    if FileFlags.FILE not_in file.flags {
      size = "--"
    }

    text = rl.TextFormat(
      "| %s | %s | %s at %s |",
      file.name,
      size,
      dd_mm_yyyy,
      hms,
    )
  }

  rl.DrawTextEx(font, text, {x, y}, f32(font_size), 0, global_palette.font)
}

// returned values should be deleted by caller
format_time :: proc(
  t: time.Time,
  allocator := context.allocator,
) -> (
  dd_mm_yyyy, hms: string,
) {
  // TODO: global
  zone := global_app_config.local_time_zone

  utc, date_time_ok := time.time_to_datetime(t)
  if !date_time_ok {
    log.error("failed to convert time")
    return "-", "-"
  }

  local, tz_ok := timezone.datetime_to_tz(utc, zone)
  if !tz_ok {
    log.error("failed to convert to local time")
    return "-", "-"
  }

  dd_mm_yyyy = fmt.aprintf(
    "%02d-%02d-%04d",
    local.day,
    local.month,
    local.year,
    allocator = allocator,
  )
  hms = fmt.aprintf(
    "%02d:%02d:%02d",
    local.hour,
    local.minute,
    local.second,
    allocator = allocator,
  )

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
