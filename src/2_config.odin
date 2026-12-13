package hello

import "core:encoding/json"
import "core:log"
import "core:os"
import "core:strings"

import fsw "../vendor/odin-fsw"

DEFAULT_WINDOW_WIDTH :: 600
DEFAULT_WINDOW_HEIGHT :: 480
DEFAULT_WINDOW_POSITION_X :: 0
DEFAULT_WINDOW_POSITION_Y :: 0
DEFAULT_WINDOW_TITLE :: "Hello Raylib"
DEFAULT_TARGET_FPS :: 0
DEFAULT_PADDING :: 7
DEFAULT_FONT_SIZE :: 14

CONFIG_FILE_NAME :: "config.json"

App_Config :: struct {
	window_width:      i32,
	window_height:     i32,
	window_position_x: i32,
	window_position_y: i32,
	// TODO: maybe is not needed
	is_maximized:      bool,
	window_title:      string,
	target_fps:        i32,
	padding:           i32,
	font_size:         i32,
}

global_app_config := App_Config{}

load_app_config :: proc() -> App_Config {
	// TODO: check if file exists if not create with default values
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
	json_data, err := json.marshal(global_app_config, {pretty = true})
	defer delete(json_data)

	write_error := os.write_entire_file(CONFIG_FILE_NAME, json_data)
	if write_error != nil {
		log.error("Failed to write", CONFIG_FILE_NAME)
		os.exit(1)
	}
}

app_config_init :: proc(app_config_ptr: ^App_Config = nil) {
	tmp := App_Config{}
	cfg: ^App_Config

	if app_config_ptr == nil {
		tmp = load_app_config()
		cfg = &tmp
	} else {
		cfg = app_config_ptr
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

	global_cfg := &global_app_config

	global_cfg.window_width = def_int(cfg.window_width, DEFAULT_WINDOW_WIDTH)
	global_cfg.window_height = def_int(cfg.window_height, DEFAULT_WINDOW_HEIGHT)
	global_cfg.window_position_x = def_int(cfg.window_position_x, DEFAULT_WINDOW_POSITION_X)
	global_cfg.window_position_y = def_int(cfg.window_position_y, DEFAULT_WINDOW_POSITION_Y)

	global_cfg.is_maximized = def_bool(cfg.is_maximized, false)

	// string to clean up later
	global_cfg.window_title = def_str(cfg.window_title, DEFAULT_WINDOW_TITLE)

	global_cfg.target_fps = def_int(cfg.target_fps, DEFAULT_TARGET_FPS)
	global_cfg.padding = def_int(cfg.padding, DEFAULT_PADDING)
	global_cfg.font_size = def_int(cfg.font_size, DEFAULT_FONT_SIZE)

}

app_config_destroy :: proc() {
	delete(global_app_config.window_title)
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

reload_app_config :: proc() {
	app_config_destroy()
	config := load_app_config()

	log.debug(config)

	app_config_init(&config)
}
