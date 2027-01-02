package hello

import "base:intrinsics"
import "base:runtime"
import "core:log"
import "core:os"
import AppKit "vendor:darwin/AppKit"

global_scroll_mouse_wheel_accumulator: f64 = 0.0

init_scroll_monitor :: proc() -> AppKit.id {
  handler := intrinsics.objc_block(scroll_handler)
  monitor := AppKit.Event_addLocalMonitorForEventsMatchingMask(
    {.ScrollWheel},
    handler,
  )
  if monitor == nil {
    log.errorf("Failed to install scroll event monitor")
    os.exit(1)
  }

  return monitor
}

destroy_scroll_monitor :: proc(monitor: AppKit.id) {
  defer AppKit.Event_removeMonitor(monitor)
}

scroll_handler :: proc "c" (event: ^AppKit.Event) -> ^AppKit.Event {
  context = runtime.default_context()

  delta := AppKit.Event_scrollingDeltaY(event)
  // note :some inputs may generate coarse events then use `delta * row_height`
  // but for my use case I will skip that
  // precise := AppKit.Event_hasPreciseScrollingDeltas(event)
  // fmt.printf("delta: %v, precise: %v\n", delta, precise)

  // accumulate incoming events, accumulator reset should be done in rendering loop
  global_scroll_mouse_wheel_accumulator =
    global_scroll_mouse_wheel_accumulator + delta

  // let Raylib receive the event too.
  return event
}
