# Rubrum

Rubrum is a native Linux patchbay for PipeWire, written in [Blood](https://github.com/anomalyco/blood). Drag a cable between ports to route audio, MIDI, or video. The graph updates as devices and applications come and go.

![Seven virtual PipeWire devices connected through a stereo bus in Rubrum](preview.png)

## Build and run

Use a graphical Linux session with a running PipeWire server. Rubrum follows `PIPEWIRE_REMOTE` and reconnects if the server restarts.

```sh
git clone https://github.com/contagnas/rubrum.git
cd rubrum
```

### NixOS

With `nix-ld` enabled and `nixpkgs` on the Nix search path, the development shell supplies the pinned Blood release, native dependencies, and test tools.

```sh
nix-shell --run make
./rubrum
```

### Other Linux distributions

Install [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19), Clang 16 or newer, Make, pkg-config, and development headers for GTK 4, PipeWire, SPA, GLib 2.68 or newer, Cairo, and Pango. On Debian and Ubuntu, the main development packages are `libgtk-4-dev`, `libpipewire-0.3-dev`, and `libspa-0.2-dev`.

With `blood` on your PATH, build and start Rubrum.

```sh
make
./rubrum
```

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

Blood handles the graph, layout, controls, and drawing. [native.c](native.c) connects GTK 4, Cairo, Pango, and libpipewire to the event loop. Rubrum edits links through the PipeWire registry without opening an audio stream.

Run these targets inside the development shell or with the dependencies installed.

- `make check` typechecks and lints the Blood sources.
- `make test` runs the unit tests without a display or audio server.
- `make smoke` starts a private X display and PipeWire server, patches virtual stereo devices through the GUI, verifies links with `pw-link`, and tests reconnection. It requires Xvfb, xdotool, timeout, and PipeWire's CLI tools.
- `make clean` removes the executable. Run it after changing compilers or native dependencies.

The smoke test covers audio routing on X11. MIDI, video, and native Wayland operation still need end-to-end testing. Ports with unknown formats appear under **All**.
