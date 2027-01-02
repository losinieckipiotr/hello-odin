package hello

import "core:c/libc"
import "core:fmt"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:time"

// TODO: read FS data on separate thread
read_current_directories :: proc(worker: ^Worker) {

  dir_left := global_app_config.state.dirs[PanelSide.Left].path
  dir_right := global_app_config.state.dirs[PanelSide.Right].path

  worker_push_read_directory(worker, dir_left, PanelSide.Left)
  worker_push_read_directory(worker, dir_right, PanelSide.Right)
}

set_directory_to_render :: proc(
  result: ReadDirectoryResult,
  current_dir: ^DirectoryEntry,
) {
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

load_metadata_from_cache :: proc(
  current_dir: ^DirectoryEntry,
  files_metadata_cache: map[string]Metadata,
) {
  files := current_dir.files

  for &file in files {
    if FileFlags.IMAGE in file.flags {
      key := strings.join(
        {current_dir.path, file.name},
        "/",
        context.temp_allocator,
      )
      metadata, ok := files_metadata_cache[key]
      if ok {
        // TODO: check mtime
        log.debugf("cache hit %v", key)

        file.image_metadata = metadata
        file.flags += {.IMAGE_METADATA_LOADED}
        file.flags -= {.IMAGE_METADATA_LOADING}
      } else {
        log.debugf("cache miss %v", key)
      }
    }
  }
}

set_metadata_from_result :: proc(
  result: LoadMetadataResult,
  state: ^AppState,
) {
  log.debugf(
    "set_metadata_from_result path: %v, side: %v",
    result.path,
    result.side,
  )

  side := result.side
  current_dir := &state.dirs[side]

  if current_dir.path != result.path {
    log.debugf("path was changed")
    return
  }

  // TODO: hash map
  // for now just linear serach
  for &file in current_dir.files {
    if FileFlags.IMAGE in file.flags &&
       FileFlags.IMAGE_METADATA_LOADED not_in file.flags &&
       file.name == result.name {

      file.image_metadata = result.metadata
      file.flags += {.IMAGE_METADATA_LOADED}
      file.flags -= {.IMAGE_METADATA_LOADING}

      key := strings.join({current_dir.path, file.name}, "/")
      if key in state.files_metadata_cache {
        // note: remember to delete key if we do not exit
        log.errorf("overwritting exsisting cache value")
        os.exit(1)
      }
      state.files_metadata_cache[key] = result.metadata

      break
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
    new_file.size = entry.size
    new_file.modified = entry.modification_time
    // TODO: filter files and directories?
    if entry.type == os.File_Type.Regular {
      new_file.flags += {.FILE}
    }

    if is_image(new_file) {
      new_file.flags += {.IMAGE}
    }

    append(&files, new_file)
  }

  // add parent dir entry always at the beginning
  inject_at(&files, 0, {name = strings.clone_from("..")})

  // now we can shrink array to save memory
  shrink(&files)

  return files, true
}

find_first_file :: proc(files: []FileEntry) -> int {
  for file, index in files {
    if FileFlags.FILE in file.flags {
      return index
    }
  }

  return -1
}

find_first_not_image :: proc(files: []FileEntry) -> int {
  for file, index in files {
    if FileFlags.IMAGE not_in file.flags {
      return index
    }
  }

  return -1
}

sort_files :: proc(files: []FileEntry, mode: SortMode) {
  slice.sort_by_cmp(files, folders_first_cmp)
  first_file_index := find_first_file(files)

  folders_slice, files_slice: []FileEntry

  if first_file_index == -1 {
    folders_slice = files
    files_slice = files[0:0]
    assert(len(files_slice) == 0)
  } else {
    folders_slice = files[:first_file_index]
    files_slice = files[first_file_index:]
  }

  switch mode {
  case .NameAsc:
    sort_by_name(folders_slice, files_slice, false)
  case .NameDsc:
    sort_by_name(folders_slice, files_slice, true)
  case .TimeAsc:
    sort_by_image_time(folders_slice, files_slice, false)
  case .TimeDsc:
    sort_by_image_time(folders_slice, files_slice, true)
  case .ResolutionAsc:
    sort_by_resolution(folders_slice, files_slice, false)
  case .ResolutionDsc:
    sort_by_resolution(folders_slice, files_slice, true)
  }
}

sort_by_name :: proc(
  folders_slice: []FileEntry,
  files_slice: []FileEntry,
  reverse: bool,
) {
  if reverse {
    slice.reverse_sort_by(folders_slice, file_name_less)
    slice.sort_by_cmp(folders_slice, parent_folder_first_cmp)

    slice.reverse_sort_by(files_slice, file_name_less)
  } else {
    slice.sort_by(folders_slice, file_name_less)
    slice.sort_by_cmp(folders_slice, parent_folder_first_cmp)

    slice.sort_by(files_slice, file_name_less)
  }
}

sort_by_image_time :: proc(
  folders_slice: []FileEntry,
  files_slice: []FileEntry,
  reverse: bool,
) {
  if reverse {
    slice.reverse_sort_by(folders_slice, file_name_less)
    slice.sort_by_cmp(folders_slice, parent_folder_first_cmp)

    slice.reverse_sort_by(files_slice, mtime_or_itime_less)
  } else {
    slice.sort_by(folders_slice, file_name_less)
    slice.sort_by_cmp(folders_slice, parent_folder_first_cmp)

    slice.sort_by(files_slice, mtime_or_itime_less)
  }
}

sort_by_resolution :: proc(
  folders_slice: []FileEntry,
  files_slice: []FileEntry,
  reverse: bool,
) {
  // sort folders
  if reverse {
    slice.reverse_sort_by(folders_slice, file_name_less)
    slice.sort_by_cmp(folders_slice, parent_folder_first_cmp)
  } else {
    slice.sort_by(folders_slice, file_name_less)
    slice.sort_by_cmp(folders_slice, parent_folder_first_cmp)
  }

  // sort images first
  slice.sort_by_cmp(files_slice, images_first_cmp)
  first_not_image_index := find_first_not_image(files_slice)

  images_slice, not_image_slice: []FileEntry

  if first_not_image_index == -1 {
    images_slice = files_slice
    not_image_slice = files_slice[0:0]
    assert(len(not_image_slice) == 0)
  } else {
    images_slice = files_slice[:first_not_image_index]
    not_image_slice = files_slice[first_not_image_index:]
  }

  if reverse {
    slice.reverse_sort_by(images_slice, file_name_less)
    slice.reverse_sort_by(images_slice, image_resolution_less)
    slice.reverse_sort_by(not_image_slice, file_name_less)
  } else {
    slice.sort_by(images_slice, file_name_less)
    slice.sort_by(images_slice, image_resolution_less)
    slice.sort_by(not_image_slice, file_name_less)
  }
}

folders_first_cmp :: proc(a, b: FileEntry) -> slice.Ordering {
  b_is_file := FileFlags.FILE in b.flags
  a_is_file := FileFlags.FILE in a.flags

  if a_is_file != b_is_file {
    if a_is_file {
      return slice.Ordering.Greater
    } else {
      return slice.Ordering.Less
    }
  }

  return slice.Ordering.Equal
}

images_first_cmp :: proc(a, b: FileEntry) -> slice.Ordering {
  a_is_image := FileFlags.IMAGE in a.flags
  b_is_image := FileFlags.IMAGE in b.flags

  if a_is_image != b_is_image {
    if a_is_image {
      return slice.Ordering.Less
    } else {
      return slice.Ordering.Greater
    }
  }

  return slice.Ordering.Equal
}

parent_folder_first_cmp :: proc(a, b: FileEntry) -> slice.Ordering {
  if a.name == ".." && b.name != ".." {
    return .Less
  }
  if a.name != ".." && b.name == ".." {
    return .Greater
  }
  return .Equal
}

file_name_less :: proc(a, b: FileEntry) -> bool {
  return a.name < b.name
}

mtime_or_itime_less :: proc(a, b: FileEntry) -> bool {
  get_mtime_or_itime :: proc(f: FileEntry) -> time.Time {
    if FileFlags.IMAGE in f.flags &&
       FileFlags.IMAGE_METADATA_LOADED in f.flags {
      nano_s := time.to_unix_nanoseconds(f.image_metadata.image_time)
      if nano_s != 0 {
        return f.image_metadata.image_time
      }
    }

    return f.modified
  }

  a_time := get_mtime_or_itime(a)
  b_time := get_mtime_or_itime(b)

  a_nano_s := time.to_unix_nanoseconds(a_time)
  b_nano_s := time.to_unix_nanoseconds(b_time)

  return a_nano_s < b_nano_s
}

image_resolution_less :: proc(a, b: FileEntry) -> bool {
  a_resolution, b_resulution: int = max(int), max(int)

  if FileFlags.IMAGE_METADATA_LOADED in a.flags {
    a_resolution = a.image_metadata.width * a.image_metadata.height
  }
  if FileFlags.IMAGE_METADATA_LOADED in b.flags {
    b_resulution = b.image_metadata.width * b.image_metadata.height
  }

  return a_resolution < b_resulution
}

is_png :: proc(ext: string) -> bool {
  return ext == ".png"
}

is_jpeg :: proc(ext: string) -> bool {
  return ext == ".jpg" || ext == ".jpeg"
}

is_heic :: proc(ext: string) -> bool {
  return ext == ".heic" || ext == ".avif"
}

is_image :: proc(file: FileEntry) -> bool {
  if FileFlags.FILE not_in file.flags {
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
  ignore_loaded_images: ^bool,
  file: FileEntry,
  dir_entry: ^DirectoryEntry,
  panel: Maybe(^PanelData),
) -> bool {
  current_path := dir_entry.path
  path_to_open_temp, err := os.join_path(
    {current_path, file.name},
    context.temp_allocator,
  )
  if err != nil {
    log.errorf("failed to join paths: %v", err)
    os.exit(1)
  }

  if FileFlags.FILE in file.flags {
    ext := filepath.ext(file.name)
    log.debugf("file ext: %v", ext)

    ext = strings.to_lower(ext, context.temp_allocator)

    if is_png(ext) {
      ignore_loaded_images^ = false
      worker_push_load_png(&global_worker, path_to_open_temp)

      return false
    }

    if is_jpeg(ext) {
      ignore_loaded_images^ = false
      worker_push_load_jpeg(&global_worker, path_to_open_temp)

      return false
    }

    if is_heic(ext) {
      ignore_loaded_images^ = false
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
      abs_path, err := os.get_absolute_path(
        path_to_open_temp,
        context.temp_allocator,
      )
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
