package hello

import     "core:strings"
import     "core:log"
import     "core:os"
import     "core:encoding/json"

import fsw "../../vendor/odin-fsw"

DEFAULT_WINDOW_WIDTH  :: 800
DEFAULT_WINDOW_HEIGHT :: 600
DEFAULT_WINDOW_TITLE  :: "Hello Raylib"
DEFAULT_TARGET_FPS    :: 60
DEFAULT_PADDING       :: 5
DEFAULT_FONT_SIZE     :: 16

CONFIG_FILE_NAME :: "config.json"

App_Config :: struct {
	window_width: i32,
	window_height: i32,
	window_title: string,
	target_fps: i32,
	padding: i32,
	font_size: i32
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
	json_data, err := json.marshal(global_app_config, {
		pretty = true,
	})
	defer delete(json_data)

	werr := os.write_entire_file(CONFIG_FILE_NAME, json_data)
	if werr != nil {
		log.error("Failed to write", CONFIG_FILE_NAME)
		os.exit(1)
	}
}

app_config_init :: proc(app_config_ptr: ^App_Config = nil) {
	tmp := App_Config{}

	s : ^App_Config

	if app_config_ptr == nil {
		tmp = load_app_config()
		s = &tmp
	} else {
		s = app_config_ptr
	}

	def_int :: proc(val: i32, def: i32) -> i32 {
		return val == 0 ? def : val
	}

	def_str :: proc(val: string, def: string) -> string {
		return len(val) == 0 ? strings.clone(def) : val
	}

	g := &global_app_config

	g.window_width =  def_int(s.window_width, DEFAULT_WINDOW_WIDTH)
	g.window_height = def_int(s.window_height, DEFAULT_WINDOW_HEIGHT)

	// string to clean up later
	g.window_title =  def_str(s.window_title, DEFAULT_WINDOW_TITLE)

	g.target_fps =    def_int(s.target_fps, DEFAULT_TARGET_FPS)
	g.padding =       def_int(s.padding, DEFAULT_PADDING)
	g.font_size =     def_int(s.font_size, DEFAULT_FONT_SIZE)
}

app_config_destroy :: proc() {
	delete(global_app_config.window_title)
}

/*
Returns a file watcher for the config file.

Watcher should be destroyed using `fsw.destroy(w)`.
*/
watch_config_file :: proc() -> fsw.Watcher_File {
  w, err := fsw.watch_file(CONFIG_FILE_NAME)
	if err != nil {
    log.error("Failed to watch", CONFIG_FILE_NAME)
		os.exit(1)
	}

  return w
}

reload_app_config :: proc() {
	app_config_destroy()
	s := load_app_config()
	app_config_init(&s)
}
