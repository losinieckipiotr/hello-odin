package hello

import "core:c"
import "core:nbio"
import "core:strings"
import CF "core:sys/darwin/CoreFoundation"
import CT "core:sys/darwin/CoreText"
import rl "vendor:raylib"

/*
font should be unloaded with `rl.UnloadFont`
*/
font_load_roboto :: proc(font_size: i32) -> rl.Font {
	scale := get_font_scale()

	roboto_font := rl.LoadFontEx(
		"resources/Roboto-Regular.ttf",
		c.int(f32(font_size) * scale),
		nil,
		0,
	)

	rl.SetTextureFilter(roboto_font.texture, .BILINEAR)

	return roboto_font
}

/*
Font is loaded to global variable `global_font`. It should be unloaded with `rl.UnloadFont`.
*/
font_load_roboto_nb :: proc(font_size: i32) {
	nbio.read_entire_file(
		"resources/Roboto-Regular.ttf",
		new_clone(font_size),
		proc(user_data: rawptr, data: []byte, err: nbio.Read_Entire_File_Error) {
			font_size := (^i32)(user_data)
			defer free(user_data)

			length := i32(len(data))
			defer delete(data)

			scale := get_font_scale()
			font_size_scaled := i32(f32(font_size^) * scale)

			font := rl.LoadFontFromMemory(
				".ttf",
				raw_data((data)),
				length,
				font_size_scaled,
				nil,
				0,
			)
			rl.SetTextureFilter(font.texture, .BILINEAR)

			global_font = font
		},
	)
}

/*
font should be unloaded with `rl.UnloadFont`
*/
font_load_courier :: proc(font_size: i32) -> rl.Font {
	scale := get_font_scale()

	name := CF.StringCreateWithCString(
		nil,
		"Courier New",
		CF.StringEncoding(CF.StringBuiltInEncodings.UTF8),
	)
	defer CF.Release(name)

	REGULAR :: true

	regular := CT.FontCreateWithName(name, auto_cast font_size, nil)
	assert(regular != nil)
	defer CF.Release(regular)

	when REGULAR {
		ct_font := regular
	} else {
		ct_font := CT.FontCreateCopyWithSymbolicTraits(regular, 0, nil, {.Bold}, {.Bold})
		assert(ct_font != nil) // nil if the family has no bold face
		defer CF.Release(ct_font)
	}

	font_path, ok := get_macos_font_path(ct_font)
	assert(ok)
	defer delete(font_path)

	font := rl.LoadFontEx(font_path, c.int(f32(font_size) * scale), nil, 0)

	rl.SetTextureFilter(font.texture, .BILINEAR)

	return font
}


/*
font should be unloaded with `rl.UnloadFont`
*/
font_load_default_system :: proc(font_size: i32) -> rl.Font {
	scale := get_font_scale()

	ct_font := CT.FontCreateUIFontForLanguage(.System, 16, nil)
	defer CF.Release(ct_font)

	font_path, ok := get_macos_font_path(ct_font)
	assert(ok)
	defer delete(font_path)

	system_font := rl.LoadFontEx(font_path, c.int(f32(font_size) * scale), nil, 0)

	rl.SetTextureFilter(system_font.texture, .BILINEAR)

	return system_font
}

get_font_scale :: proc() -> f32 {
	dpi := rl.GetWindowScaleDPI()
	return dpi.x
}

get_macos_font_path :: proc(
	font: CT.FontRef,
	allocator := context.allocator,
) -> (
	path: cstring,
	ok: bool,
) {
	url := CF.URLRef(CT.FontCopyAttribute(font, CT.kFontURLAttribute))
	if url == nil do return
	defer CF.Release(url)

	buf: [1024]u8
	if !CF.URLGetFileSystemRepresentation(url, true, &buf[0], len(buf)) do return
	return strings.clone_to_cstring(string(cstring(&buf[0])), allocator), true
}
