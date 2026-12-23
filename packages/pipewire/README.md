# pipewire

A single-threaded Blood client for the PipeWire registry on 64-bit Linux. It links to `libpipewire-0.3` and uses the listener layouts from PipeWire 1.4+. Tested with the 1.4.5 and 1.6.12 client libraries.

Add the package to a Blood workspace with `Dep { name: "pipewire", allow_ffi: true }`. The entry package declares `ffi: Ffi {}` and provides `pipewire.Pw` and `std.Unsafe` to install listeners, decode node properties, and read mapped audio buffers.

1. Create a `pipewire.Server.new()` and call `start()` once. Keep the client on the same thread.
2. Call `update(now_ns)` regularly with a monotonic timestamp in nanoseconds. It runs a bounded amount of nonblocking work and returns true for registry, connection, or warning changes. Check `online`, `objects`, and `warning`. The separate `audio_changed` flag lets a UI repaint meters, faders and node state without rebuilding the graph. Inspect `Object.props` for the registry and live property dictionaries and `Object.state` for node state. Check `props_changed` to refresh cached property lists.
3. Use `link(output_handle, input_handle)` and `unlink(link_handle)`. Use handles from the current registry. Numeric PipeWire IDs can be recycled. Use `edit(changes)` to submit several edits before one sync. One batch may be pending at a time. PipeWire processes each change independently.
4. Read `volume(node_handle)` or call `set_volume(node_handle, level)` with a fader position from 0.0 to 1.0. Use `muted` and `set_mute` for mute, or `balance` and `set_balance` for stereo balance from −1 (left) to 1 (right). Each getter returns `None` if the control is unavailable. Changes from other clients arrive through the Props subscription. `master()` returns the handle of the writable default sink identified by `default.audio.sink` metadata, or zero when unavailable.
5. Read `level(output_handle)` for the normalized peak from −60 to 0 dBFS. The client creates passive `rubrum.levels` filters for float DSP outputs. Missing readings return `None`.
6. Call `close()` when finished. Meter links disappear. User-created links persist until explicitly removed or the server or an endpoint goes away.

The registry includes `Kind.Device` entries. A node’s `device` field references a PipeWire device ID. Some internal streams instead expose `link_group`. ALSA devices and physical MIDI ports can report a `card` number through their info listeners. These properties can arrive after the global announcement and trigger another registry update.

[Rubrum’s event loop](../../app/main.blood) shows the lifecycle. The package has no UI, GLib, or PipeWire header dependency.
