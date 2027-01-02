package hello

import "core:math"
import rl "vendor:raylib"

// TODO: move to config file
SCROLL_TRACK_OPACITY :: 0.3
MIN_THUMB_HEIGHT :: 20.0
SCROLL_BAR_WIDTH :: 16

PanelData :: struct {
  side:               PanelSide,
  rect:               PanelRect,
  content_height:     f64,
  scroll_position:    f64,
  is_dragging_scroll: bool,
  render_frame:       u64,
}

PanelRect :: struct {
  panel_x, panel_y, panel_width, panel_height: i32,
}

// TODO: move to better place
_panels_data: [PanelSide]PanelData = {
  .Left = {side = PanelSide.Left},
  .Right = {side = PanelSide.Right},
}

// TODO: move to better place
_tab_was_pressed := false

init_panel_data :: proc(
  side: PanelSide,
  panel_rect: PanelRect,
  panel_content_height: f64,
) -> ^PanelData {
  panel_data := &_panels_data[side]
  panel_data^.rect = panel_rect
  panel_data^.content_height = panel_content_height
  // panel_data.scroll_position is persistent between frames

  return panel_data
}

panel_get_scroll_position :: proc(panel: ^PanelData) -> f64 {
  return panel.scroll_position
}

get_max_scroll_position :: proc(panel: ^PanelData) -> f64 {
  return (panel.content_height - f64(panel.rect.panel_height)) * -1.0
}

set_scroll_position :: proc(panel: ^PanelData, value: f64) {
  panel^.scroll_position = value
}

set_is_dragging_scroll :: proc(panel: ^PanelData, value: bool) {
  panel^.is_dragging_scroll = value
}

scroll_by :: proc(panel: ^PanelData, value: f64) {
  max_scroll := get_max_scroll_position(panel)
  min_position := math.min(max_scroll, 0)

  set_scroll_position(
    panel,
    math.max(
      min_position,
      math.min(panel_get_scroll_position(panel) - value, 0),
    ),
  )
}

render_panel_start :: proc(
  side: PanelSide,
  panel_rect: PanelRect,
  content_height: f64,
) -> ^PanelData {
  panel := init_panel_data(side, panel_rect, content_height)
  handle_scroll_events(panel)

  // Clip both the row and its text to the panel bounds.
  rl.BeginScissorMode(
    panel_rect.panel_x,
    panel_rect.panel_y,
    panel_rect.panel_width,
    panel_rect.panel_height,
  )

  panel.render_frame += 1

  return panel

  handle_scroll_events :: proc(panel: ^PanelData) {
    content_height := panel.content_height
    panel_height := panel.rect.panel_height

    mouse_position := rl.GetMousePosition()

    // handle mouse wheel scroll
    // TODO: GLOBAL
    mouse_wheel_move := global_scroll_mouse_wheel_accumulator
    max_scroll := get_max_scroll_position(panel)
    min_position := math.min(max_scroll, 0)

    if mouse_wheel_move != 0 {
      mouse_rect := rl.Rectangle {
        auto_cast panel.rect.panel_x,
        auto_cast panel.rect.panel_y,
        auto_cast panel.rect.panel_width,
        auto_cast panel.rect.panel_height,
      }
      // do not handle events if mouse is not above this panel
      if !rl.CheckCollisionPointRec(mouse_position, mouse_rect) {
        return
      }

      set_scroll_position(
        panel,
        math.max(
          min_position,
          math.min(panel_get_scroll_position(panel) + mouse_wheel_move, 0),
        ),
      )
    }

    if panel.is_dragging_scroll && rl.IsMouseButtonDown(.LEFT) {
      scroll_range := content_height - f64(panel_height)

      if panel_height > 0 && scroll_range > 0 {
        thumb_height := get_thumb_height(panel_height, content_height)
        travel := panel_height - thumb_height

        if travel > 0 {
          delta := f64(rl.GetMouseDelta()[1])
          new_position :=
            panel_get_scroll_position(panel) -
            delta * scroll_range / f64(travel)
          set_scroll_position(
            panel,
            math.max(min_position, math.min(new_position, 0)),
          )
        }
      }
    }
  }
}

render_panel_end :: proc(panel: ^PanelData) {
  render_scroll_bar(panel, panel_get_scroll_position(panel))
  rl.EndScissorMode()

  // TODO: nie potrzebnie jako osobna funkcja?
  render_scroll_bar :: proc(panel: ^PanelData, scroll_offset: f64) {
    panel_rect := panel.rect
    content_height := panel.content_height

    if panel_rect.panel_height <= 0 ||
       content_height <= f64(panel_rect.panel_height) {
      return // No scrolling needed.
    }

    panel_x := panel_rect.panel_x
    panel_y := panel_rect.panel_y
    panel_height := panel_rect.panel_height
    panel_width := panel_rect.panel_width

    track_height := f64(panel_height)
    scroll_range := content_height - track_height
    thumb_height := get_thumb_height(panel_height, content_height)
    progress := math.max(0.0, math.min(1.0, -scroll_offset / scroll_range))

    bar_width: i32 = SCROLL_BAR_WIDTH
    bar_x := panel_x + panel_width - bar_width
    bar_y := panel_y + i32(progress * f64(panel_height - thumb_height))

    track_rect := get_scroll_bar_track_rect(panel)

    thumb_rect := rl.Rectangle {
      auto_cast bar_x,
      auto_cast bar_y,
      auto_cast bar_width,
      auto_cast thumb_height,
    }

    if rl.IsMouseButtonPressed(.LEFT) {
      mouse_position := rl.GetMousePosition()

      if rl.CheckCollisionPointRec(mouse_position, thumb_rect) {
        set_is_dragging_scroll(panel, true)
      } else if rl.CheckCollisionPointRec(mouse_position, track_rect) {
        travel := panel_height - thumb_height
        if travel > 0 {
          thumb_top :=
            f64(mouse_position.y) - f64(panel_y) - f64(thumb_height) / 2.0
          clicked_progress := math.max(
            0.0,
            math.min(1.0, thumb_top / f64(travel)),
          )
          set_scroll_position(panel, -clicked_progress * scroll_range)
        }
      }
    }
    if rl.IsMouseButtonReleased(.LEFT) {
      set_is_dragging_scroll(panel, false)
    }

    // render track
    rl.DrawRectangleRec(
      track_rect,
      rl.ColorAlpha(global_palette.secondary, SCROLL_TRACK_OPACITY),
    )
    // render thumb
    rl.DrawRectangleRec(thumb_rect, global_palette.secondary)
  }
}

is_mouse_over_scroll_bar :: proc(panel: ^PanelData) -> bool {
  mouse_position := rl.GetMousePosition()
  scroll_bar_rect := get_scroll_bar_track_rect(panel)

  return rl.CheckCollisionPointRec(mouse_position, scroll_bar_rect)
}

get_thumb_height :: proc(panel_height: i32, content_height: f64) -> i32 {
  track_height := f64(panel_height)

  return i32(
    math.min(
      track_height,
      math.max(MIN_THUMB_HEIGHT, track_height * track_height / content_height),
    ),
  )
}

get_scroll_bar_track_rect :: proc(panel: ^PanelData) -> rl.Rectangle {
  panel_rect := panel.rect
  scroll_bar_x :=
    panel_rect.panel_x + panel_rect.panel_width - SCROLL_BAR_WIDTH
  return rl.Rectangle {
    auto_cast scroll_bar_x,
    auto_cast panel_rect.panel_y,
    auto_cast SCROLL_BAR_WIDTH,
    auto_cast panel_rect.panel_height,
  }
}
