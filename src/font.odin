package hello

import "core:c"
import "core:strings"
import CF "core:sys/darwin/CoreFoundation"
import CT "core:sys/darwin/CoreText"
import rl "vendor:raylib"

// TODO: validate if codepoint is loaded example:
// font_has_codepoint :: proc(font: rl.Font, cp: rune) -> bool {
//     for i in 0 ..< int(font.glyphCount) {
//         if font.glyphs[i].value == cp {
//             return true
//         }
//     }
//     return false
// }

FONT_ASCII_START :: 32
FONT_ASCII_END :: 126
FONT_ASCII_COUNT :: FONT_ASCII_END - FONT_ASCII_START + 1
FONT_POLISH_CODEPOINTS :: [?]rune {
  'ą',
  'ć',
  'ę',
  'ł',
  'ń',
  'ó',
  'ś',
  'ź',
  'ż',
  'Ą',
  'Ć',
  'Ę',
  'Ł',
  'Ń',
  'Ó',
  'Ś',
  'Ź',
  'Ż',
}
POLISH_FONT_LEN :: FONT_ASCII_COUNT + len(FONT_POLISH_CODEPOINTS)

get_font_codepoints_with_polish :: proc() -> [POLISH_FONT_LEN]rune {
  codepoints: [FONT_ASCII_COUNT + len(FONT_POLISH_CODEPOINTS)]rune

  for cp in FONT_ASCII_START ..= FONT_ASCII_END {
    codepoints[cp - FONT_ASCII_START] = rune(cp)
  }

  for cp, i in FONT_POLISH_CODEPOINTS {
    codepoints[FONT_ASCII_COUNT + i] = cp
  }

  return codepoints
}

/*
font should be unloaded with `rl.UnloadFont`
*/
font_load_roboto :: proc(font_size: i32) -> rl.Font {
  scale := get_font_scale()
  codepoints := get_font_codepoints_with_polish()

  roboto_font := rl.LoadFontEx(
    "resources/Roboto-Regular.ttf",
    c.int(f32(font_size) * scale),
    raw_data(codepoints[:]),
    i32(len(codepoints)),
  )

  rl.SetTextureFilter(roboto_font.texture, .BILINEAR)

  return roboto_font
}

/*
font should be unloaded with `rl.UnloadFont`
*/
font_load_courier :: proc(font_size: i32) -> rl.Font {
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
    ct_font := CT.FontCreateCopyWithSymbolicTraits(
      regular,
      0,
      nil,
      {.Bold},
      {.Bold},
    )
    assert(ct_font != nil) // nil if the family has no bold face
    defer CF.Release(ct_font)
  }

  font_path, ok := get_macos_font_path(ct_font)
  assert(ok)
  defer delete(font_path)

  scale := get_font_scale()
  codepoints := get_font_codepoints_with_polish()

  font := rl.LoadFontEx(
    font_path,
    c.int(f32(font_size) * scale),
    raw_data(codepoints[:]),
    i32(len(codepoints)),
  )

  rl.SetTextureFilter(font.texture, .BILINEAR)

  return font
}

/*
font should be unloaded with `rl.UnloadFont`
*/
font_load_default_system :: proc(font_size: i32) -> rl.Font {
  ct_font := CT.FontCreateUIFontForLanguage(.System, 16, nil)
  defer CF.Release(ct_font)

  font_path, ok := get_macos_font_path(ct_font)
  assert(ok)
  defer delete(font_path)

  scale := get_font_scale()
  codepoints := get_font_codepoints_with_polish()

  system_font := rl.LoadFontEx(
    font_path,
    c.int(f32(font_size) * scale),
    raw_data(codepoints[:]),
    i32(len(codepoints)),
  )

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

destroy_font :: proc(font: Maybe(rl.Font)) {
  if font != nil {
    rl.UnloadFont(global_app_config.font.?)
  }
}
