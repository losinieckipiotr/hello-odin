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

STYLE_FILE_NAME :: "style.json"

App_Style :: struct {
	window_width: i32,
	window_height: i32,
	window_title: string,
	target_fps: i32,
	padding: i32,
	font_size: i32
}

global_app_style := App_Style{}

load_app_style :: proc() -> App_Style {
	// Read json style file
	style_data, read_style_err := os.read_entire_file("style.json", context.allocator)
	if read_style_err != nil {
		log.error("Failed to read", STYLE_FILE_NAME)
		os.exit(1)
	}
	defer delete(style_data)

	// Load json style file
	app_style: App_Style
	unmarshal_err := json.unmarshal(style_data, &app_style)
	if unmarshal_err != nil {
		log.error("Failed to unmarshal", STYLE_FILE_NAME)
		os.exit(1)
	}

	return app_style
}

save_app_style :: proc() {
	json_data, err := json.marshal(global_app_style, {
		pretty = true,
	})

	werr := os.write_entire_file(STYLE_FILE_NAME, json_data)
	if werr != nil {
		log.error("Failed to write", STYLE_FILE_NAME)
		os.exit(1)
	}
}

app_style_init :: proc(app_style: ^App_Style = nil) {
	tmp := App_Style{}

	s : ^App_Style

	if app_style == nil {
		tmp = load_app_style()
		s = &tmp
	} else {
		s = app_style
	}

	def_int :: proc(val: i32, def: i32) -> i32 {
		return val == 0 ? def : val
	}

	def_str :: proc(val: string, def: string) -> string {
		return len(val) == 0 ? strings.clone(def) : val
	}

	g := &global_app_style

	g.window_width =  def_int(s.window_width, DEFAULT_WINDOW_WIDTH)
	g.window_height = def_int(s.window_height, DEFAULT_WINDOW_HEIGHT)

	// string to clean up later
	g.window_title =  def_str(s.window_title, DEFAULT_WINDOW_TITLE)

	g.target_fps =    def_int(s.target_fps, DEFAULT_TARGET_FPS)
	g.padding =       def_int(s.padding, DEFAULT_PADDING)
	g.font_size =     def_int(s.font_size, DEFAULT_FONT_SIZE)
}

app_style_destory :: proc() {
	delete(global_app_style.window_title)
}

// Returns a file watcher for the style file.
//
// Watcher should be destroyed using `fsw.destroy(w)`.
watch_style_file :: proc() -> fsw.Watcher_File {
  w, err := fsw.watch_file(STYLE_FILE_NAME)
	if err != nil {
    log.error("Failed to watch", STYLE_FILE_NAME)
		os.exit(1)
	}

  return w
}

reload_app_style :: proc() {
	app_style_destory()
	s := load_app_style()
	app_style_init(&s)
}