# Rubrum

Rubrum is a native Linux patchbay for PipeWire, written in [Blood](https://github.com/anomalyco/blood). Drag a cable between ports to route audio, MIDI, or video. Pair stereo channels, adjust device and app volume, and follow live signal levels through the graph.

![Rubrum showing a simulated M2 with playback, capture, internal streams and MIDI inside one device frame](preview.png)

## Build and run

Use a 64-bit Linux desktop with Wayland or X11, a Vulkan driver, and a running PipeWire server. Rubrum follows `PIPEWIRE_REMOTE` and reconnects if the server restarts.

### Nix and NixOS

Run Rubrum directly from GitHub with flakes enabled on x86-64 or ARM64 Linux.

```sh
nix run github:contagnas/rubrum
```

To install it with NixOS or Home Manager, add this input to your flake.

```nix
inputs.rubrum = {
  url = "github:contagnas/rubrum";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

In a module that receives `inputs` and `pkgs`, add the default package to `home.packages` or `environment.systemPackages`.

```nix
home.packages = [
  inputs.rubrum.packages.${pkgs.stdenv.hostPlatform.system}.default
];
```

The package installs the `rubrum` command and a desktop launcher. Run `nix flake update rubrum` in your configuration directory to update its pinned revision.

### Building from a checkout

```sh
git clone https://github.com/contagnas/rubrum.git
cd rubrum
```

With Nix, use `nix build` to produce `./result/bin/rubrum` or `nix develop` to enter the development shell. Both use the pinned Blood toolchain and UI sources. The existing `nix-shell` workflow also works with `nixpkgs` on the Nix search path.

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
| Pair stereo channels | Toggle **L 🔗 R** in the top toolbar. Connect or disconnect L → L or R → R to edit both sides. |
| Set volume | Click or drag the **VOL** slider on an audio node. This affects all routes on that node. |
| Adjust the default output | Drag **Master** at the bottom. The device name identifies the output it controls. |
| Check a level | Hover a metered port to see its peak in dBFS. |
| Cancel | Press Esc. |
| Group by device | Toggle **Group** beside **L 🔗 R** to switch between device frames and independently movable nodes. |
| Inspect a node or device | Click its header. Scroll through the properties in the expanded footer. Click the same header again to close it, or use **×**, Esc, or a click on empty canvas. |
| Trace cables | Hover a port or cable. Both cables in a locked pair highlight together. |
| Move a node or pan | Drag a device or card header to move its entire group. Drag the canvas to pan. |
| Zoom | Use + or − in the footer or on the keyboard, or scroll at the pointer. Press 1 or click the percentage to reset to 100%. |
| Fit or arrange | Press F or 0 to fit. Press A to arrange and fit. |
| Filter ports | Choose All, Audio, MIDI, or Video. Changing filters resets the layout. |
| Quit | Press Ctrl+Q. |

**Routing changes take effect immediately.** Watch for feedback when connecting monitor outputs to live inputs. New links survive closing Rubrum. A device disconnect, server restart, or session manager can remove them. Node positions last for the current session.

### Devices and ports

Grouping starts on. Rubrum puts all the nodes it can associate with a physical device inside one draggable frame. For example, the **M2** frame can contain playback, capture, internal split streams and MIDI. Each card keeps its own ports, meters and volume control when available. Switching views arranges and fits the cards again. All connections stay intact.

The frame title comes from PipeWire’s `device.nick`, falling back to `device.description`. The number is the current PipeWire device ID, which can change after a reconnect. Rubrum matches nodes by `device.id`, so two devices with the same name stay separate.

Internal split streams can inherit a device through an unambiguous `node.link-group`. A single MIDI bridge can serve several devices, so Rubrum matches its physical ports individually by `api.alsa.card`. Unmatched ports stay on the standalone bridge.

### Inspector

Click a card header to see its name, PipeWire ID, state and available controls. The **Node** tab lists its PipeWire properties. **Device** shows the associated hardware properties when Rubrum can identify it. **Ports** lists the ports on the card and their published properties. Scroll over the inspector to browse long lists. Opening and closing the inspector leaves the canvas in place. Press **F** to fit the graph above the open panel.

Click the frame header to open **Device** directly. The controls on the left apply to the named card, initially the playback node when available. Click another card to inspect or adjust it. Dragging still moves the group. Cables remain visible and selectable across the entire frame, including its title.

### Audio controls

Stereo lock starts on. It pairs L/R or FL/FR within the same port group when both endpoints have a unique pair. Crossed channels, mono ports, and ambiguous pairs stay independent. Adding one missing channel leaves its connected partner alone.

A chain drawn across two cables shows that Rubrum will disconnect them together, including pairs created by other applications. Click the chain to select both. Turn off stereo lock to edit either cable independently.

**Master** controls the same volume as the current default output’s card. It follows changes to the system default and leaves other outputs alone. The slider appears beside the zoom controls when the default output has a writable volume control.

The volume slider follows the node’s PipeWire volume and preserves channel balance. It goes from silence to 100% with a cubic taper. Rubrum shows **Volume unavailable** when the node exposes no usable volume control. The inspector offers **Mute** when PipeWire exposes a writable mute control. Muting preserves the volume setting.

**Balance** appears for a writable two-channel output or input that reports a front-left, front-right channel map. Drag toward the side you want to hear more of. Rubrum attenuates the opposite side and keeps the peak gain unchanged. Click the center to reset. At zero volume Rubrum remembers the balance until you raise the volume.

The thin bars under port names show peaks from −60 to 0 dBFS. An empty track means the signal is below the display threshold. No track means there’s no reading. An input shows the strongest connected output before mixing. For the mixed signal, check the device’s monitor ports when available.

Rubrum uses temporary passive links to sample standard 32-bit float audio outputs, including monitors. Other PipeWire tools may show these as `rubrum.levels`. The meters keep peak values only, leave idle devices asleep, and disappear when Rubrum closes.

## Development

Rubrum is a [Blood workspace](workspace.blood). Its packages have separate manifests.

- [app](app) owns the graph, layout, input handling, and main loop. The loop checks PipeWire at least every 32 ms while idle.
- [pipewire](packages/pipewire) owns the native bindings, registry, hardware metadata, listeners, link requests, node volume, passive meters, and reconnection. It works independently of any window system.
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

After building `./rubrum`, run `./smoke.sh` to test the inspector, mute, balance, device grouping, stereo markers and routing, zoom, volume changes, default output switching, meter response, cleanup, and reconnection on a private X display and PipeWire server. It needs Xvfb, xdotool, timeout, ImageMagick’s `import`, a Vulkan driver that works under Xvfb (such as Lavapipe), and PipeWire’s CLI tools. On NixOS, run `nix-shell --arg withTests true --run ./smoke.sh`.

Stereo routing and volume have also been tested under a nested Wayland compositor. MIDI and video still need end-to-end testing. Ports with unknown formats appear under **All**.
