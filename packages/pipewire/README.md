# pipewire

A single-threaded Blood client for the PipeWire registry on 64-bit Linux. It links to `libpipewire-0.3` and uses the listener layouts from PipeWire 1.4+. Tested with the 1.4.5 and 1.6.12 client libraries.

Add the package to a Blood workspace with `Dep { name: "pipewire", allow_ffi: true }`. The entry package declares `ffi: Ffi {}` and provides `pipewire.Pw` and `std.Unsafe` for writing the listener tables into PipeWire-owned memory.

1. Create a `pipewire.Server.new()` and call `start()` once. Keep the client on the same thread.
2. Call `update(now_ns)` regularly with a monotonic timestamp in nanoseconds. It runs a bounded amount of nonblocking work and returns true when the visible state changes. Check `online`, `objects`, and `warning`.
3. Use `link(output_handle, input_handle)` and `unlink(link_handle)`. Use handles from the current registry. Numeric PipeWire IDs can be recycled. Edits are asynchronous and one request can be pending at a time.
4. Call `close()` when finished. Links created by this client persist until explicitly removed or the server or an endpoint goes away.

[Rubrum’s event loop](../../app/main.blood) shows the lifecycle. The package has no UI, GLib, or PipeWire header dependency.
