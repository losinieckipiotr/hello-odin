package hello

import "core:fmt"
import "core:image/jpeg"
import "core:log"
import "core:mem"
import "core:slice"
import "core:strings"
import CF "core:sys/darwin/CoreFoundation"
import CG "core:sys/darwin/CoreGraphics"
import "core:time"
import dt "core:time/datetime"
import rl "vendor:raylib"

foreign import ImageIO "system:ImageIO.framework"

@(default_calling_convention = "c")
foreign ImageIO {
  kCGImagePropertyPixelWidth: CF.StringRef
  kCGImagePropertyPixelHeight: CF.StringRef

  kCGImagePropertyExifDateTimeOriginal: CF.StringRef
  kCGImagePropertyExifSubsecTimeOriginal: CF.StringRef
  kCGImagePropertyExifOffsetTimeOriginal: CF.StringRef

  kCGImagePropertyExifDictionary: CF.StringRef

  kCGImageSourceCreateThumbnailFromImageAlways: CF.StringRef
  kCGImageSourceCreateThumbnailWithTransform: CF.StringRef

  CGImageSourceCreateWithURL :: proc(url: CF.URLRef, options: CF.DictionaryRef) -> rawptr ---
  CGImageSourceGetPrimaryImageIndex :: proc(source: rawptr) -> uint ---
  CGImageSourceCreateThumbnailAtIndex :: proc(source: rawptr, index: uint, options: CF.DictionaryRef) -> CG.ImageRef ---
  CGImageSourceCopyPropertiesAtIndex :: proc(source: rawptr, index: uint, options: CF.DictionaryRef) -> CF.DictionaryRef ---
}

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

HeicImage :: struct {
  image:     rl.Image,
  pixels:    []byte,
  allocator: mem.Allocator,
}

// Caller must release the returned dictionary with `destroy_image_metadata`.
//
// Example usage:
// ```
// properties := read_image_metadata("/path/to/photo.heic")
// defer destroy_image_metadata(properties)
// if properties != nil {
//    CF.Show(properties) // Prints the dictionary, including available metadata.
// }
// ```
// Image properties doc: https://developer.apple.com/documentation/imageio/image-properties
read_image_metadata :: proc(path: string) -> CF.DictionaryRef {
  if len(path) == 0 || strings.contains(path, "\x00") {
    log.errorf("invalid image path: %q", path)
    return nil
  }

  url := CF.URLCreateFromFileSystemRepresentation(
    nil,
    raw_data(path),
    CF.Index(len(path)),
    false,
  )
  if url == nil {
    log.errorf("failed to create URL: %v", path)
    return nil
  }
  defer CF.Release(url)

  source := CGImageSourceCreateWithURL(url, nil)
  if source == nil {
    log.errorf("failed to open image: %v", path)
    return nil
  }
  defer CF.Release(source)

  index := CGImageSourceGetPrimaryImageIndex(source)
  properties := CGImageSourceCopyPropertiesAtIndex(source, index, nil)
  if properties == nil {
    log.errorf("failed to read image properties: %v", path)
  }

  return properties
}

destroy_image_metadata :: proc(properties: CF.DictionaryRef) {
  if properties != nil {
    CF.Release(properties)
  }
}

show_exif :: proc(name: string, properties: CF.DictionaryRef) {
  print_exif_entry :: proc "c" (key, value, user_data: rawptr) {
    CF.Show(key)
    CF.Show(value)
  }

  exif := CF.DictionaryGetValue(properties, kCGImagePropertyExifDictionary)
  if exif == nil || CF.GetTypeID(exif) != CF.DictionaryGetTypeID() {
    log.debug("no EXIF dictionary")
    return
  }

  fmt.printf("%v --------------------------------------------\n", name)
  CF.DictionaryApplyFunction(CF.DictionaryRef(exif), print_exif_entry, nil)
  fmt.printf("--------------------------------------------\n")
}

@(require_results)
get_image_width_and_height :: proc(
  properties: CF.DictionaryRef,
) -> (
  width: int,
  height: int,
  ok: bool,
) {
  width = 0
  height = 0
  ok = false

  width, ok = get_dimention(properties, .Width)
  if !ok {
    return
  }

  height, ok = get_dimention(properties, .Height)
  if !ok {
    return
  }

  return
  /****************************************************************************/

  ImageDimention :: enum {
    Width,
    Height,
  }

  @(require_results)
  get_dimention :: proc(
    properties: CF.DictionaryRef,
    dimention: ImageDimention,
  ) -> (
    int,
    bool,
  ) {
    result: int = 0
    key :=
      kCGImagePropertyPixelWidth if dimention == .Width else kCGImagePropertyPixelHeight

    width_value := CF.DictionaryGetValue(properties, key)
    if width_value == nil {
      log.warn("failed to get value form dictionary")
      return result, false
    }

    if CF.GetTypeID(width_value) != CF.NumberGetTypeID() {
      log.warn("value is not a number")
      return result, false
    }

    result_i64: i64 = 0
    if !CF.NumberGetValue(
      CF.NumberRef(width_value),
      .SInt64Type,
      &result_i64,
    ) {
      log.warn("failed to convert value to number")
      return result, false
    }
    result = auto_cast result_i64

    return result, true
  }
}

// TODO: return datetime instead of time?
// Returns the EXIF capture time as a UTC instant. A missing offset is assumed to be UTC.
@(require_results)
get_image_time :: proc(properties: CF.DictionaryRef) -> (time.Time, bool) {
  if properties == nil {
    log.debug("image properties are missing")
    return {}, false
  }

  exif_value := CF.DictionaryGetValue(
    properties,
    kCGImagePropertyExifDictionary,
  )
  if exif_value == nil ||
     CF.GetTypeID(exif_value) != CF.DictionaryGetTypeID() {
    log.debug("image EXIF dictionary is missing or invalid")
    return {}, false
  }
  exif := CF.DictionaryRef(exif_value)

  read_string :: proc(
    dict: CF.DictionaryRef,
    key: CF.StringRef,
    allocator: mem.Allocator,
  ) -> (
    value: string,
    present, ok: bool,
  ) {
    raw := CF.DictionaryGetValue(dict, key)
    if raw == nil {
      return "", false, true
    }
    if CF.GetTypeID(raw) != CF.StringGetTypeID() {
      return "", true, false
    }
    value, ok = CF.StringCopyToOdinString(CF.StringRef(raw), allocator)
    return value, true, ok
  }

  date, has_date, date_ok := read_string(
    exif,
    kCGImagePropertyExifDateTimeOriginal,
    context.temp_allocator,
  )

  subsec, has_subsec, subsec_ok := read_string(
    exif,
    kCGImagePropertyExifSubsecTimeOriginal,
    context.temp_allocator,
  )

  offset, has_offset, offset_ok := read_string(
    exif,
    kCGImagePropertyExifOffsetTimeOriginal,
    context.temp_allocator,
  )

  if !has_date || !date_ok || !subsec_ok || !offset_ok {
    log.debug("image EXIF capture time is missing or invalid")
    return {}, false
  }

  // The RFC parser validates the calendar fields; EXIF uses colons in the date.
  if len(date) != 19 || date[4] != ':' || date[7] != ':' || date[10] != ' ' {
    log.warn("invalid EXIF capture date")
    return {}, false
  }
  date_buf: [20]byte
  copy(date_buf[:], transmute([]byte)date)
  date_buf[4], date_buf[7], date_buf[10], date_buf[19] = '-', '-', 'T', 'Z'
  moment, _, leap, consumed := time.rfc3339_to_components(string(date_buf[:]))
  if consumed != len(date_buf) || leap {
    log.warn("invalid EXIF capture date")
    return {}, false
  }

  if has_subsec {
    if len(subsec) == 0 {
      log.warn("invalid EXIF capture subseconds")
      return {}, false
    }
    nanos: i32
    for digit, i in subsec {
      if digit < '0' || digit > '9' {
        log.warn("invalid EXIF capture subseconds")
        return {}, false
      }
      if i < 9 {
        nanos = nanos * 10 + i32(digit - '0')
      }
    }
    for _ in len(subsec) ..< 9 {
      nanos *= 10
    }
    moment.nano = nanos
  }

  if has_offset && offset != "   :  " && strings.trim_space(offset) != "" {
    if len(offset) != 6 ||
       (offset[0] != '+' && offset[0] != '-') ||
       offset[3] != ':' ||
       offset[1] < '0' ||
       offset[1] > '9' ||
       offset[2] < '0' ||
       offset[2] > '9' ||
       offset[4] < '0' ||
       offset[4] > '9' ||
       offset[5] < '0' ||
       offset[5] > '9' {
      log.warn("invalid EXIF capture time offset")
      return {}, false
    }
    hours := int(offset[1] - '0') * 10 + int(offset[2] - '0')
    minutes := int(offset[4] - '0') * 10 + int(offset[5] - '0')
    if hours > 23 || minutes > 59 {
      log.warn("invalid EXIF capture time offset")
      return {}, false
    }
    seconds := i64(hours * 3600 + minutes * 60)
    if offset[0] == '+' {
      seconds = -seconds
    }
    utc, err := dt.add(moment, dt.Delta{seconds = seconds})
    if err == nil {
      if result, ok := time.datetime_to_time(utc); ok {
        return result, true
      }
    }
  } else if result, ok := time.datetime_to_time(moment); ok {
    return result, true
  }

  log.warn("EXIF capture time cannot be represented")
  return {}, false
}

// Upload image on the main thread, then call destroy_heic_image (not rl.UnloadImage).
load_heic_form_worker_thread :: proc(path: string) -> (HeicImage, bool) {
  log.debugf("loading heic: %v", path)
  result := HeicImage{}

  if len(path) == 0 || strings.contains(path, "\x00") {
    log.errorf("invalid heic path: %q", path)
    return result, false
  }

  url := CF.URLCreateFromFileSystemRepresentation(
    nil,
    raw_data(path),
    CF.Index(len(path)),
    false,
  )
  if url == nil {
    log.errorf("failed to create URL for heic: %v", path)
    return result, false
  }
  defer CF.Release(url)

  source := CGImageSourceCreateWithURL(url, nil)
  if source == nil {
    log.errorf("failed to open heic: %v", path)
    return result, false
  }
  defer CF.Release(source)

  options := CF.DictionaryCreateMutable(nil, 0, nil, nil)
  if options == nil {
    log.errorf("failed to create heic decoding options: %v", path)
    return result, false
  }
  defer CF.Release(options)
  CF.DictionarySetValue(
    options,
    kCGImageSourceCreateThumbnailFromImageAlways,
    CF.kBooleanTrue,
  )
  CF.DictionarySetValue(
    options,
    kCGImageSourceCreateThumbnailWithTransform,
    CF.kBooleanTrue,
  )

  // Without a maximum thumbnail size, ImageIO decodes at full resolution.
  image := CGImageSourceCreateThumbnailAtIndex(
    source,
    CGImageSourceGetPrimaryImageIndex(source),
    options,
  )
  if image == nil {
    log.errorf("failed to decode heic: %v", path)
    return result, false
  }
  defer CG.ImageRelease(image)

  width, height := CG.ImageGetWidth(image), CG.ImageGetHeight(image)
  if width == 0 ||
     height == 0 ||
     width > uint(max(i32)) ||
     height > uint(max(i32)) ||
     width > uint(max(int) / 4) / height {
    log.errorf("unsupported heic dimensions %v x %v: %v", width, height, path)
    return result, false
  }

  color_space := CG.ColorSpaceCreateWithName(CG.ColorSpaceSRGB)
  if color_space == nil {
    log.errorf("failed to create color space for heic: %v", path)
    return result, false
  }
  defer CG.ColorSpaceRelease(color_space)

  pixels, err := make([]byte, int(width * height * 4))
  if err != nil {
    log.errorf("failed to allocate pixels for heic %v: %v", path, err)
    return result, false
  }

  bitmap_info := CG.BitmapInfo(
    u32(CG.BitmapInfo.ByteOrder32Big) |
    u32(CG.ImageAlphaInfo.PremultipliedLast),
  )
  bitmap := CG.BitmapContextCreate(
    raw_data(pixels),
    width,
    height,
    8,
    width * 4,
    color_space,
    bitmap_info,
  )
  if bitmap == nil {
    delete(pixels)
    log.errorf("failed to create bitmap for heic: %v", path)
    return result, false
  }
  defer CG.ContextRelease(bitmap)

  CG.ContextDrawImage(
    bitmap,
    {{0, 0}, {CG.Float(width), CG.Float(height)}},
    image,
  )

  // CoreGraphics returns premultiplied alpha; Raylib expects straight RGBA.
  for i := 0; i < len(pixels); i += 4 {
    alpha := u32(pixels[i + 3])
    if alpha > 0 && alpha < 255 {
      for channel := 0; channel < 3; channel += 1 {
        pixels[i + channel] = u8(
          min(255, (u32(pixels[i + channel]) * 255 + alpha / 2) / alpha),
        )
      }
    }
  }

  result.pixels = pixels
  result.allocator = context.allocator
  result.image = {
    data    = raw_data(pixels),
    width   = i32(width),
    height  = i32(height),
    mipmaps = 1,
    format  = .UNCOMPRESSED_R8G8B8A8,
  }
  return result, true
}

destroy_heic_image :: proc(image: HeicImage) {
  delete(image.pixels, image.allocator)
}

load_png_from_worker_thread :: proc(path: string) -> (PngImage, bool) {
  log.debugf("loading png: %v", path)
  png_image := PngImage{}

  path_c_temp := strings.clone_to_cstring(path, context.temp_allocator)

  // TODO: use `core:image/png` instead of raylib (we can use our efficient
  // allocator and better error handling)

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

unload_texture :: proc() {
  // TODO: global - move to config
  image_texture := &global_app_config.state.image_texture

  if rl.IsTextureValid(image_texture^) {
    log.debug("unloading texture")
    rl.UnloadTexture(image_texture^)
  }

  image_texture^ = {}
}
