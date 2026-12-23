# Rubrum

Rubrum is a native Linux patchbay for PipeWire, written in [Blood](https://github.com/anomalyco/blood). Drag a cable between ports to route audio, MIDI, or video. The graph updates as devices and applications come and go.

![Seven virtual PipeWire devices connected through a stereo bus in Rubrum](preview.png)

## Build and run

Use a 64-bit Linux desktop with Wayland or X11, a Vulkan driver, and a running PipeWire server. Rubrum follows `PIPEWIRE_REMOTE` and reconnects if the server restarts.

```sh
git clone https://github.com/contagnas/rubrum.git
cd rubrum
```

### NixOS

With `nix-ld` enabled and `nixpkgs` on the Nix search path, the shell supplies the compiler and libraries and prepares the pinned Blood UI sources.

```sh
nix-shell --run 'blood build --release -o rubrum'
./rubrum
```

### Other Linux distributions

Use [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19), Clang 19+, and the PipeWire 1.4+ client library. The linker needs `libpipewire-0.3.so`, which some distributions ship in a development package.

[Blood UI](https://github.com/anomalyco/blood/tree/v0.0.19/pkg/ui) builds its Linux backend from source. Install the development files for Wayland, XCB (including RandR), xkbcommon, FreeType, HarfBuzz, and Fontconfig. Install [wgpu-native v29](https://github.com/gfx-rs/wgpu-native/releases/tag/v29.0.1.1) with its `include/webgpu` headers under `/usr/local/include` and `libwgpu_native.so` under `/usr/local/lib`. Without these headers, Blood UI can compile a headless backend that cannot open a window.

```sh
./prepare-ui
blood build --release -o rubrum
./rubrum
```

The one-time setup uses Bash, curl, tar, and standard GNU utilities. It verifies the source archive by SHA-256 before extracting the UI packages. Rubrum has no direct GTK, GLib, Cairo, or Pango bindings. The system text libraries may still load GLib internally.

## Controls

| Action | Gesture or shortcut |
| --- | --- |
| Connect ports | Drag between an output (right) and an input (left), or click both in either order. |
| Disconnect | Repeat the gesture on a linked pair, right-click a cable, or select it and press Delete or Backspace. |
| Cancel | Press Esc. |
| Trace cables | Hover a port. The status bar shows the full port or device name. |
| Move a node or pan | Drag a node header or the background. |
| Zoom | Scroll at the pointer, press + or −, or click the percentage to reset. |
| Fit or arrange | Press F or 0 to fit. Press A to arrange and fit. |
| Filter ports | Choose All, Audio, MIDI, or Video. Changing filters resets the layout. |
| Quit | Press Ctrl+Q. |

**Routing changes take effect immediately.** Watch for feedback when connecting monitor outputs to live inputs. New links survive closing Rubrum. A device disconnect, server restart, or session manager can remove them. Node positions last for the current session.

## Development

Rubrum is a [Blood workspace](workspace.blood). Its packages have separate manifests.

- [app](app) owns the graph, layout, input handling, and main loop. The loop checks PipeWire at least every 32 ms while idle.
- [pipewire](packages/pipewire) owns the native bindings, registry, listeners, link requests, and reconnection. It works independently of any window system and never opens an audio stream.
- [canvas](packages/canvas) draws rounded rectangles, text, and Bézier cables using Blood UI. It has no PipeWire dependency.

[prepare-ui](prepare-ui) installs Blood UI locally in the ignored `pkg/` directory. Blood 0.0.19 rejects the renderer’s inline assembly when compiling it as an external dependency. Loading it as a workspace member also lets us forward secondary clicks on X11 and Wayland. The pinned upstream backend otherwise ignores those clicks.

```sh
blood check
blood lint app/ packages/
blood test --engine vm
blood test --release
```

Unit tests live in inline `test` blocks beside the functions they exercise. They need no display or audio server. To run tests related to one file, use `blood test --engine vm app/controls.blood`.

Blood 0.0.19’s native debug runner hits a linker error involving `__blood_heap_allocs` in the PipeWire package. The Nix shell defaults to the VM for `blood test`. Use `blood test --release` for native execution.

After building `./rubrum`, run `./smoke.sh` to test stereo routing and reconnection on a private X display and PipeWire server. It needs Xvfb, xdotool, timeout, a Vulkan driver that works under Xvfb (such as Lavapipe), and PipeWire’s CLI tools. On NixOS, run `nix-shell --arg withTests true --run ./smoke.sh`.

Audio routing has also been tested under a nested Wayland compositor. MIDI and video still need end-to-end testing. Ports with unknown formats appear under **All**.
