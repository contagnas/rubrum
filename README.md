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

With `nix-ld` enabled and `nixpkgs` on the Nix search path, the shell supplies Blood 0.0.19, Clang, and the shared libraries.

```sh
nix-shell --run 'blood build --release -o rubrum'
./rubrum
```

### Other 64-bit Linux systems

Install [Blood 0.0.19](https://github.com/anomalyco/blood/releases/tag/v0.0.19) and Clang 16+ for Blood’s native build. Rubrum links directly to GTK 4, GLib 2.68+, Cairo, Pango, and PipeWire 1.4+. GTK typically brings in the graphics and text libraries.

```sh
blood build --release -o rubrum
./rubrum
```

Rubrum has no C sources and reads no GTK, PipeWire, or SPA headers. On distributions that split out the unversioned linker names (for example, `libgtk-4.so`), you may still need development packages for those symlinks. An older PipeWire client library can cause undefined references to `pw_loop_iterate` or `pw_registry_add_listener`.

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

The application is entirely written in Blood. [host.blood](host.blood) handles GTK events, [paint.blood](paint.blood) draws with Cairo and Pango, and [pipewire.blood](pipewire.blood) edits links through the PipeWire registry. GTK and PipeWire share one GLib event loop. Rubrum never opens an audio stream.

The bindings describe the 64-bit Linux ABI directly. The PipeWire listener layouts must stay in sync with that ABI. Tested on x86-64 with GTK 4.18.6 and 4.24.1, and PipeWire client libraries 1.4.5 and 1.6.12.

```sh
blood check
blood lint
blood test
```

The unit tests run without a display or audio server. After building `./rubrum`, run `./smoke.sh` to test real GTK input, stereo routing, and reconnection on a private X display and PipeWire server. It needs Xvfb, xdotool, timeout, and PipeWire’s CLI tools. On NixOS, run `nix-shell --arg withTests true --run ./smoke.sh`.

The smoke test covers audio routing on X11. MIDI, video, and native Wayland operation still need end-to-end testing. Ports with unknown formats appear under **All**.
