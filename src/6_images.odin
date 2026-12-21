package hello


import "core:image/jpeg"
import "core:log"
import "core:mem"
import "core:slice"
import "core:strings"
import rl "vendor:raylib"
JpegImage :: struct {
	data:      ^jpeg.Image,
	converted: []byte,
	image:     rl.Image,
	// allocator that should be used to free converted array
	allocator: mem.Allocator,
}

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

load_texture_from_jpeg :: proc(jpeg_image: JpegImage) {
	// TODO: global
	image_texture := &global_app_config.state.image_texture
	image_mode := &global_app_config.state.image_mode

	image_texture^ = rl.LoadTextureFromImage(jpeg_image.image)
	defer destroy_jpeg_image(jpeg_image)

	if rl.IsTextureValid(image_texture^) {
		log.debug("texture is valid")
		// TODO: should be changed on some key
		rl.SetTextureFilter(image_texture^, .BILINEAR)
		image_mode^ = true
	} else {
		log.error("texture is invalid")
	}
}

destroy_jpeg_image :: proc(jpeg_image: JpegImage) {
	jpeg.destroy(jpeg_image.data)
	delete(jpeg_image.converted, jpeg_image.allocator)
}

// call `destroy_jpeg_image` to free memory
load_jpeg_from_worker_thread :: proc(path: string) -> (JpegImage, bool) {
	log.debugf("loading jpeg: %v", path)
	jpeg_image := JpegImage{}
	jpeg_image.allocator = context.allocator

	// TODO: MEMORY LEAK
	// I should also destroy decoded on decode errors or unsupported channel/depth paths

	decoded, err := jpeg.load_from_file(path)
	jpeg_image.data = decoded
	if err != nil {
		log.errorf("failed to decode jpeg %v: %v", path, err)
		return jpeg_image, false
	}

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
		return jpeg_image, false
	}

	pixels := decoded.pixels[:]

	if decoded.depth == 16 {
		samples := slice.reinterpret([]u16, pixels)
		jpeg_image.converted = make([]byte, len(samples))

		for sample, i in samples {
			jpeg_image.converted[i] = u8(sample >> 8)
		}

		pixels = jpeg_image.converted
	} else if decoded.depth != 8 {
		log.errorf("unsupported jpeg bit depth: %v", decoded.depth)
		return jpeg_image, false
	}

	jpeg_image.image = rl.Image {
		data    = raw_data(pixels),
		width   = i32(decoded.width),
		height  = i32(decoded.height),
		mipmaps = 1,
		format  = format,
	}

	return jpeg_image, true
}

unload_texture :: proc() {
	// TODO: global - move to config
	image_texture := &global_app_config.state.image_texture
	image_mode := &global_app_config.state.image_mode

	if rl.IsTextureValid(image_texture^) {
		log.debug("unloading texture")
		rl.UnloadTexture(image_texture^)
	}

	image_texture^ = {}
	image_mode^ = false
}
