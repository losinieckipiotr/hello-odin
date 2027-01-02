package hello

import fsw "../vendor/odin-fsw"
import "core:encoding/json"
import "core:log"
import "core:mem"
import "core:os"
import "core:strings"
import "core:time"
import datetime "core:time/datetime"
import timezone "core:time/timezone"
import NS "vendor:darwin/AppKit"
import rl "vendor:raylib"

DEFAULT_WINDOW_WIDTH :: 600
DEFAULT_WINDOW_HEIGHT :: 480
DEFAULT_WINDOW_POSITION_X :: 0
DEFAULT_WINDOW_POSITION_Y :: 0
DEFAULT_WINDOW_TITLE :: "Hello Raylib"
DEFAULT_TARGET_FPS :: 0
DEFAULT_PADDING :: 0
DEFAULT_FONT_SIZE :: 14
DEFAULT_COLOR_PRIMARY :: "#1A3037"
DEFAULT_COLOR_SECONDARY :: "#425761"
DEFAULT_COLOR_TERTIARY :: "#452144"
DEFAULT_COLOR_BACKGROUND :: "#0C0910"
DEFAULT_COLOR_ACCENT :: "#CC5500"
DEFAULT_COLOR_FONT :: "#FFFFFF"
DEFAULT_STATE_PATH :: "/Users/piotrlosiniecki"

CONFIG_FILE_NAME :: "config.json"

App_Config :: struct {
  window_width:      i32,
  window_height:     i32,
  window_position_x: i32,
  window_position_y: i32,
  window_title:      string,
  target_fps:        i32,
  padding:           i32,
  font_size:         i32,
  font:              Maybe(rl.Font) `json:"-"`,
  color_primary:     string,
  color_secondary:   string,
  color_tertiary:    string,
  color_background:  string,
  color_accent:      string,
  color_font:        string,
  state:             AppState,
  local_time_zone:   ^datetime.TZ_Region `json:"-"`,
}

PanelSide :: enum {
  Left,
  Right,
}

SortMode :: enum {
  NameAsc       = 1,
  NameDsc       = 2,
  TimeAsc       = 3,
  TimeDsc       = 4,
  ResolutionAsc = 5,
  ResolutionDsc = 6,
}

AppState :: struct {
  image_mode:              bool `json:"-"`,
  ignore_loaded_images:    bool `json:"-"`,
  image_texture:           rl.Texture2D `json:"-"`,
  show_hidden_files:       bool,
  dirs:                    [PanelSide]DirectoryEntry,
  selected_file:           SelectedFile,
  sort_mode:               SortMode,
  scroll_to_selected_file: bool `json:"-"`,
  // TODO: should have separate memory pool to simplify deallocation
  files_metadata_cache:    map[string]Metadata `json:"-"`,
}

SelectedFile :: struct {
  side:  PanelSide,
  index: i32,
}

DirectoryEntry :: struct {
  path:                  string,
  files:                 [dynamic]FileEntry `json:"-"`,
  last_click_time:       f64 `json:"-"`,
  last_clicked_row:      i32 `json:"-"`,
  // 	Seconds, matching rl.GetTime()
  double_click_interval: f64 `json:"-"`,
  // allocator that should be used to free files array
  allocator:             mem.Allocator `json:"-"`,
}

FileFlags :: enum {
  FILE,
  IMAGE,
  IMAGE_METADATA_LOADING,
  IMAGE_METADATA_LOADED,
}
FileFlagsSet :: bit_set[FileFlags]

FileEntry :: struct {
  name:                string,
  size:                i64,
  modified:            time.Time,
  flags:               FileFlagsSet,
  image_metadata:      Metadata,
  // TODO: move animation and render data to panel
  hover_animation:     [2]Animation,
  // TODO: I don't like selection animation, to remove
  selection_animation: [2]Animation,
  last_render_frame:   [2]u64,
}

Metadata :: struct {
  width:      int,
  height:     int,
  image_time: time.Time,
}

Animation :: struct {
  from:       f32,
  target:     f32,
  start_time: f64,
}

global_app_config := App_Config{}

load_app_config :: proc() -> Maybe(App_Config) {
  log.debug("load_app_config")

  file_name := CONFIG_FILE_NAME

  if !os.exists(file_name) {
    log.warn("no config file")
    return nil
  }

  log.debug("loading config form disc")
  data, read_err := os.read_entire_file(CONFIG_FILE_NAME, context.allocator)
  if read_err != nil {
    log.error("Failed to read", CONFIG_FILE_NAME)
    os.exit(1)
  }
  defer delete(data)

  app_config: App_Config
  unmarshal_err := json.unmarshal(data, &app_config)
  if unmarshal_err != nil {
    log.error("Failed to unmarshal", CONFIG_FILE_NAME)
    os.exit(1)
  }

  return app_config
}

save_app_config :: proc() {
  log.debug("save_app_config")

  json_data, err := json.marshal(global_app_config, {pretty = true})
  if err != nil {
    log.errorf("Failed to marshal global_app_config, err: %v", err)
    os.exit(1)
  }
  defer delete(json_data)

  write_error := os.write_entire_file(CONFIG_FILE_NAME, json_data)
  if write_error != nil {
    log.error("Failed to write", CONFIG_FILE_NAME)
    os.exit(1)
  }
}

/*
Initialized `global_cfg` variable based on passed pointer.

Checks all values whether they are initialized. If don't they will be set to
default.

If passed pointer is nil then all values will be set to default ones.
*/
app_config_init :: proc(app_config_ptr: ^App_Config = nil) {
  log.debugf("app_config_init")

  cfg: ^App_Config
  save_because_load_failed := false
  tmp: App_Config = {}
  if app_config_ptr == nil {
    cfg_from_disc := load_app_config()
    if (cfg_from_disc != nil) {
      tmp = cfg_from_disc.?
    }
    cfg = &tmp
    save_because_load_failed = true
  } else {
    cfg = app_config_ptr
  }

  g := &global_app_config

  g.window_width = def_int(cfg.window_width, DEFAULT_WINDOW_WIDTH)
  g.window_height = def_int(cfg.window_height, DEFAULT_WINDOW_HEIGHT)
  g.window_position_x = def_int(
    cfg.window_position_x,
    DEFAULT_WINDOW_POSITION_X,
  )
  g.window_position_y = def_int(
    cfg.window_position_y,
    DEFAULT_WINDOW_POSITION_Y,
  )

  // string to clean up later
  g.window_title = def_str(cfg.window_title, DEFAULT_WINDOW_TITLE)

  g.target_fps = def_int(cfg.target_fps, DEFAULT_TARGET_FPS)
  g.padding = def_int(cfg.padding, DEFAULT_PADDING)
  // TODO: we should load / re-load font texture
  g.font_size = def_int(cfg.font_size, DEFAULT_FONT_SIZE)

  g.color_primary = def_str(cfg.color_primary, DEFAULT_COLOR_PRIMARY)
  g.color_secondary = def_str(cfg.color_secondary, DEFAULT_COLOR_SECONDARY)
  g.color_tertiary = def_str(cfg.color_tertiary, DEFAULT_COLOR_TERTIARY)
  g.color_background = def_str(cfg.color_background, DEFAULT_COLOR_BACKGROUND)
  g.color_accent = def_str(cfg.color_accent, DEFAULT_COLOR_ACCENT)
  g.color_font = def_str(cfg.color_font, DEFAULT_COLOR_FONT)

  init_palette()

  // g.state.image_mode = false
  // g.state.image_texture = {}
  g.state.show_hidden_files = def_bool(cfg.state.show_hidden_files, false)

  g.state.selected_file = cfg.state.selected_file
  g.state.sort_mode = cfg.state.sort_mode
  init_directory(&g.state.dirs[.Left], cfg.state.dirs[.Left])
  init_directory(&g.state.dirs[.Right], cfg.state.dirs[.Right])

  g.state.scroll_to_selected_file = false

  local_time_zone, zone_ok := timezone.region_load("local")
  if !zone_ok {
    log.error("failed to load local time zone")
    os.exit(1)
  }
  g.local_time_zone = local_time_zone

  log.debugf("global_cfg initialized")

  if save_because_load_failed {
    log.debug("saving default config file")
    save_app_config()
  }
}

def_int :: proc(val: i32, def: i32) -> i32 {
  return val == 0 ? def : val
}

def_str :: proc(val: string, def: string) -> string {
  return len(val) == 0 ? strings.clone(def) : val
}

def_bool :: proc(val: bool, def: bool) -> bool {
  return val == false ? def : val
}

init_directory :: proc(
  dir_entry: ^DirectoryEntry,
  loaded_dir: DirectoryEntry,
) {
  dir_entry.path = def_str(loaded_dir.path, DEFAULT_STATE_PATH)
  dir_entry.files = loaded_dir.files // should be empty because they are not serialized
  dir_entry.allocator = context.allocator
  dir_entry.last_clicked_row = -1 // not serialized and cannot be 0 by default
  dir_entry.double_click_interval = f64(NS.Event.doubleClickInterval()) // not serialized
}

app_config_destroy :: proc() {
  delete(global_app_config.window_title)

  delete(global_app_config.color_primary)
  delete(global_app_config.color_secondary)
  delete(global_app_config.color_tertiary)
  delete(global_app_config.color_background)
  delete(global_app_config.color_accent)
  delete(global_app_config.color_font)

  destroy_state(&global_app_config.state)

  timezone.region_destroy(global_app_config.local_time_zone)
}

destroy_state :: proc(state: ^AppState) {
  unload_texture(&state.image_texture)

  destroy_directory(&state.dirs[.Left])
  destroy_directory(&state.dirs[.Right])

  for key, _ in state.files_metadata_cache {
    delete(key)
  }
  delete(state.files_metadata_cache)
}

destroy_directory :: proc(dir_entry: ^DirectoryEntry) {
  delete(dir_entry.path, dir_entry.allocator)
  delete_files(&dir_entry.files, dir_entry.allocator)
}

delete_files :: proc(files: ^[dynamic]FileEntry, allocator: mem.Allocator) {
  for &file in files {
    delete(file.name, allocator)
  }

  delete(files^)
  files^ = nil
}

/*
Returns a file watcher for the config file.

Watcher should be destroyed using `fsw.destroy(w)`.
*/
watch_config_file :: proc() -> fsw.Watcher_File {
  watcher, err := fsw.watch_file(CONFIG_FILE_NAME)
  if err != nil {
    log.error("Failed to watch", CONFIG_FILE_NAME)
    os.exit(1)
  }

  return watcher
}

reload_app_config :: proc(worker: ^Worker) {
  log.debugf("reload_app_config")

  app_config_destroy()

  config := load_app_config()

  app_config_init(&config.?)

  // load files (they are not serialized)
  read_current_directories(worker)
}
