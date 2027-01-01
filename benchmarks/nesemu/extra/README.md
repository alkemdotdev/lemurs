# Run four more NES emulators

**TL;DR** Build these optional workers to compare four independent Rust emulators on the same NTSC cartridges and controller inputs as Lemurs.

From the repository root, run

```sh
out=$(mktemp -d)
cargo build --locked --release --manifest-path benchmarks/nesemu/extra/Cargo.toml --target-dir "$out"
cargo lemurs bench-nesemu --case audio --worker-bin \
  "$out/release/bench-xnes" "$out/release/bench-monsoon" \
  "$out/release/bench-yane" "$out/release/bench-nes-sim"
```

Remove `--case audio` to run every scene. The [benchmark guide](../README.md)
describes the timing interval, frame checks and baseline.

| Upstream | Output modes | License |
| --- | --- | --- |
| [x-nes 0.1.2](https://crates.io/crates/x-nes/0.1.2) | Color codes, RGB, RGB + audio | MIT or Apache-2.0 |
| [Monsoon 0.2.5](https://crates.io/crates/monsoon-core/0.2.5) | Color codes, RGB | Apache-2.0 |
| [YANE 1.1.11](https://crates.io/crates/yane/1.1.11) | RGB + audio | MIT |
| [nes-sim 0.4.0](https://crates.io/crates/nes-sim/0.4.0) | RGB + audio | MIT |

The [lockfile](Cargo.lock) pins the upstream sources separately from the
Lemurs workspace. All four cores render each frame. None exposes a
state-only mode here. The worker converts color indices to XRGB8888 with
Monsoon’s 2C02G palette inside the RGB timer.

- **x-nes** outputs 48kHz audio on request. A zero sample rate disables
  sample generation. The worker rejects unexpected samples.
- **Monsoon** uses version 0.2.5 for stable Rust. This build ignores
  [audio register writes][monsoon]. Its [no-op renderer][renderer] skips RGB
  conversion, but the picture processor still writes a full color buffer.
- **YANE** [mixes once per CPU cycle][yane]. The worker averages samples
  into 48kHz intervals and carries partial intervals across frames. Leaving
  the queue full would force its overflow path.
- **nes-sim** uses the `debug` feature in a release build to read RAM.
  For cartridge diagnostics, the worker reads a disposable copy of the
  machine because a debugger read changes the live CPU data bus. This core
  [ignores a 0Hz sample rate][sim-rate]. Its [mute mask][sim-mute] still
  produces audio samples.

Use `--describe` on a worker to inspect its identity and modes. The optional
`unavailable` object maps each missing mode to its reason. A request for
an unavailable mode exits without reporting a time.

The diagnostic runners use `--diagnostic` for cartridge RAM,
`--sprites` for the status byte and pixel crop, and `--coin` for
AccuracyCoin menu observations. The parent runners grade those observations.

[monsoon]: https://github.com/EmIsGreat/Monsoon-Emulator/blob/c90100b8b3040e22a599b7e83238f9eea0b9511a/core/src/emulation/board.rs#L381-L395
[renderer]: https://github.com/EmIsGreat/Monsoon-Emulator/blob/c90100b8b3040e22a599b7e83238f9eea0b9511a/core/src/emulation/screen_renderer.rs#L167-L196
[yane]: https://github.com/josefwaller/yane/blob/b474dd7ff077aa8f63998204fda1174456ead4be/src/core/apu/mod.rs#L223-L231
[sim-rate]: https://github.com/taiyuuki/nes-sim/blob/235b65a7e431d98e25e6ea56cf88c4a7c19d23b2/nes-sim/src/apu.rs#L389-L401
[sim-mute]: https://github.com/taiyuuki/nes-sim/blob/235b65a7e431d98e25e6ea56cf88c4a7c19d23b2/nes-sim/src/apu.rs#L216-L308
