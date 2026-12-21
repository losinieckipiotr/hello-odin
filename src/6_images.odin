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

PngImage :: struct {
	image: rl.Image,
}

load_png_from_worker_thread :: proc(path: string) -> (PngImage, bool) {
	log.debugf("loading png: %v", path)
	png_image := PngImage{}

	// TODO: use temp allocator and free it at the end of worker loop
	path_c_temp := strings.clone_to_cstring(path)
	defer delete(path_c_temp)

	// note: allocated on heap by raylib, to free use rl.UnloadImage
	png_image.image = rl.LoadImage(path_c_temp)

	// TODO: check if image is valid?
	if !rl.IsImageValid(png_image.image) {
		return png_image, false
	}

	return png_image, true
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

destroy_jpeg_image :: proc(jpeg_image: JpegImage) {
	jpeg.destroy(jpeg_image.data)
	delete(jpeg_image.converted, jpeg_image.allocator)
}

destory_png_image :: proc(png_image: PngImage) {
	rl.UnloadImage(png_image.image)
}

load_texture_from_image :: proc(image: rl.Image) {
	// TODO: global
	image_texture_ptr := &global_app_config.state.image_texture
	image_mode_ptr := &global_app_config.state.image_mode

	image_texture_ptr^ = rl.LoadTextureFromImage(image)

	if rl.IsTextureValid(image_texture_ptr^) {
		log.debug("texture is valid")
		// TODO: should be changed on some key
		rl.SetTextureFilter(image_texture_ptr^, .BILINEAR)
		image_mode_ptr^ = true
	} else {
		log.error("texture is invalid")
	}
}
