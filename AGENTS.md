# AGENTS.md

## Project overview

Hello Odin is a macOS file-manager experiment written in Odin. It uses Raylib for
the window and UI, macOS AppKit/CoreText APIs for native scroll and font behavior,
and a local Odin source watcher for development rebuilds.

The repository has two executable entry points:

- `first.odin` is a bootstrap/meta build runner. It rebuilds itself when needed,
  builds `src/`, runs `build/hello`, and can watch source files.
- `src/*.odin` is the application package `hello`.

## Repository layout

- `first.odin`: development launcher and watch-mode implementation.
- `src/1_hello.odin`: application entry point, allocator setup, config initialization,
  Raylib setup, and the main loop.
- `src/2_config.odin`: `App_Config` state, JSON loading/saving, defaults, and config watching.
- `src/3_init_raylib_window.odin`: Raylib and native window initialization.
- `src/4_fonts.odin`: macOS system-font discovery and Raylib font loading.
- `src/5_render.odin`: frame rendering, palette constants, and panel layout.
- `src/6_files.odin`: directory loading, file-entry state, sorting, and navigation.
- `src/7_images.odin`: image proof-of-concept code.
- `src/8_render_files.odin`: file-list rows and mouse interaction.
- `src/9_render_file.odin`: file text, metadata formatting, and row rendering.
- `src/10_render_panel.odin`: panel scrolling and scrollbar behavior.
- `vendor/odin-fsw/`: vendored recursive/file-system watcher used by the launcher
  and application.
- `Odin/`: bundled Odin compiler/toolchain and standard library. It is ignored by Git.
- `build/`: generated executable and debug-symbol output. It is ignored by Git.
- `config.json`: runtime application state and window configuration. It is ignored
  by Git and can contain machine-specific paths.

## Toolchain and platform

- Run Odin commands from the repository root.
- The included compiler is `Odin/odin`; PATH may also resolve to it. A useful
  toolchain check is `odin version`.
- Application development is macOS-specific. `vendor:darwin/AppKit`,
  `core:sys/darwin/CoreFoundation`, and `core:sys/darwin/CoreText` imports will not
  be portable to Linux or Windows without platform changes.
- The application package builds with:

  ```sh
  odin build ./src -debug -out:build/hello
  ```

- Bootstrap/build/run behavior is available through:

  ```sh
  odin build -file -debug --keep-executable ./first.odin
  ./first
  ./first -w
  ```

- `./first` rebuilds and runs `build/hello`. `./first -w` enters source watch mode.
- Direct debug or release-like runs are also possible:

  ```sh
  odin run ./src -debug
  odin run ./src -o:speed
  ```

  The watch script at `temp/start.sh` is an ignored local helper and is not the
  primary build entry point.

## Configuration and runtime behavior

- `config.json` is loaded from the process working directory, not as a resource
  bundled with the executable.
- Missing or uninitialized config values are replaced with defaults in
  `app_config_init`.
- Runtime window and application state are saved back to `config.json` on shutdown.
- The config file is watched by `odin-fsw`; config changes can update window size,
  FPS, state, and related UI values at runtime.
- `App_Config` lives in `src/2_config.odin`; `AppState` and `FileEntry` live in
  `src/6_files.odin`.
- Do not assume `config.json` is committed or portable. It is intentionally ignored.

## Development conventions

- Keep all application `.odin` files in `src/` in package `hello`.
- Use Odin's procedural style and existing `:: proc(...)` definitions.
- Prefer small package procedures and names that describe the rendering or file
  operation they perform.
- Shared runtime state is mostly global. When changing it, check both config
  persistence and cleanup paths.
- Preserve Raylib temp/context usage. Frame-specific temporary allocations are
  released by `free_all(context.temp_allocator)` in the main loop.
- Use `defer` for resource cleanup. Dynamic names, paths, fonts, watchers, files,
  and JSON buffers have explicit ownership and cleanup routines.
- When modifying file entries or directories, update both the dynamic list and
  cleanup behavior in `src/6_files.odin`.
- Raylib UI code is frame-driven: avoid starting blocking work in render procedures.
  Navigation and file opening currently happen in mouse-handling code.
- Keep macOS-only behavior isolated where practical in `AppKit`, `CoreFoundation`,
  `CoreText`, or window/font modules.
- Logging uses Odin's `core:log`; debug output is controlled by optimization/log
  constants in the relevant modules.

## Validation

There is no dedicated test suite or general CI script in the visible project root.
At minimum, validate changes with the smallest relevant command:

```sh
odin build ./src -debug -out:build/hello
```

For behavioral changes, run the application with:

```sh
./first
# or
odin run ./src -debug
```

For watch-mode behavior, use:

```sh
./first -w
```

The repository is currently work-in-progress. Before claiming a change is complete,
compile it and manually verify the affected UI/config/file-navigation behavior.

## Git hygiene

- Generated compiler contents, builds, binaries, debug symbols, and local runtime
  resources are ignored through `.gitignore`.
- `config.json` is ignored because it contains local paths and mutable window state.
- `resources/test_images/`, `temp/`, `examples/`, and `nob.h/` are also ignored or
  local workspace content; do not assume they are portable project dependencies.
- Inspect `git status` before editing and do not overwrite unrelated existing work.
