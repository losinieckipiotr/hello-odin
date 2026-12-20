package hello


import "core:image/jpeg"
import "core:log"
import "core:slice"
import "core:strings"
import rl "vendor:raylib"
// import "core:c"
// import stbi "vendor:stb/image"

// TODO: migrate to worker
load_png :: proc(path: string) {
	log.debugf("loading png: %v", path)

	// TODO: global
	image_texture := &global_app_config.state.image_texture
	image_mode := &global_app_config.state.image_mode

	path_c_temp := strings.clone_to_cstring(path, context.temp_allocator)
	// TODO: not checking if image_texture is already loaded
	image_texture^ = rl.LoadTexture(path_c_temp)

	if rl.IsTextureValid(image_texture^) {
		log.debug("texture is valid")
		rl.SetTextureFilter(image_texture^, .BILINEAR)
		image_mode^ = true
	} else {
		log.error("texture is invalid")
	}
}

load_texture_from_image :: proc(image: rl.Image) {
	// TODO: global
	image_texture := &global_app_config.state.image_texture
	image_mode := &global_app_config.state.image_mode

	image_texture^ = rl.LoadTextureFromImage(image)

	if rl.IsTextureValid(image_texture^) {
		log.debug("texture is valid")
		// TODO: should be changed on some key
		rl.SetTextureFilter(image_texture^, .BILINEAR)
		image_mode^ = true
	} else {
		log.error("texture is invalid")
	}
}

load_jpeg_2 :: proc(path: string) -> (rl.Image, bool) {
	log.debugf("loading jpeg: %v", path)
	result := rl.Image{}

	decoded, err := jpeg.load_from_file(path)
	if err != nil {
		log.errorf("failed to decode jpeg %v: %v", path, err)
		return result, false
	}
	defer jpeg.destroy(decoded)

	format: rl.PixelFormat
	switch decoded.channels {
	case 1:
		format = .UNCOMPRESSED_GRAYSCALE
	case 2:
		format = .UNCOMPRESSED_GRAY_ALPHA
	case 3:
		format = .UNCOMPRESSED_R8G8B8
	case 4:
		format = .UNCOMPRESSED_R8G8B8A8
	case:
		log.errorf("unsupported jpeg channel count: %v", decoded.channels)
		return result, false
	}

	pixels := decoded.pixels[:]
	converted: []byte
	defer delete(converted)

	if decoded.depth == 16 {
		samples := slice.reinterpret([]u16, pixels)
		converted = make([]byte, len(samples))

		for sample, i in samples {
			converted[i] = u8(sample >> 8)
		}

		pixels = converted
	} else if decoded.depth != 8 {
		log.errorf("unsupported jpeg bit depth: %v", decoded.depth)
		return result, false
	}

	result = rl.Image {
		data    = raw_data(pixels),
		width   = i32(decoded.width),
		height  = i32(decoded.height),
		mipmaps = 1,
		format  = format,
	}

	return result, true
}

// Example: requires shared raylib to avoid duplicate stb_image symbols.
// load_jpeg_stb_image :: proc(path: string) {
// 	log.debugf("loading jpeg with stb_image: %v", path)

// 	path_c_temp := strings.clone_to_cstring(path, context.temp_allocator)
// 	width, height, channels: c.int
// 	pixels := stbi.load(path_c_temp, &width, &height, &channels, 4)
// 	if pixels == nil {
// 		log.errorf("failed to decode jpeg %v: %v", path, stbi.failure_reason())
// 		return
// 	}
// 	defer stbi.image_free(pixels)

// 	image := rl.Image {
// 		data    = pixels,
// 		width   = width,
// 		height  = height,
// 		mipmaps = 1,
// 		format  = .UNCOMPRESSED_R8G8B8A8,
// 	}
// 	global_texture = rl.LoadTextureFromImage(image)

// 	if rl.IsTextureValid(global_texture) {
// 		log.debug("texture is valid")
// 		rl.SetTextureFilter(global_texture, .BILINEAR)
// 	} else {
// 		log.error("texture is invalid")
// 	}
// }

unload_texture :: proc() {
	// TODO: global
	image_texture := &global_app_config.state.image_texture
	image_mode := &global_app_config.state.image_mode

	if rl.IsTextureValid(image_texture^) {
		log.debug("unloading texture")
		rl.UnloadTexture(image_texture^)
	}

	image_texture^ = {}
	image_mode^ = false
}
