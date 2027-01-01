# Monsoon 0.2.5 with four-channel NES audio

**TL;DR** This experimental build adds Monsoon’s own audio code to 0.2.5 so all seven benchmark scenes can produce RGB video and 48kHz mono sound.

[Stock 0.2.5](https://github.com/EmIsGreat/Monsoon-Emulator/blob/c90100b8b3040e22a599b7e83238f9eea0b9511a/core/src/emulation/board.rs#L381-L395)
ignores audio writes. The [build script](build.py) checks the
[stock crate hash](../../extra/Cargo.lock) and two pinned files from
[Monsoon’s development branch](https://github.com/EmIsGreat/Monsoon-Emulator/tree/59a9ac99225ba6d82f4cb3ad4b2efe271fc7e8db).
It builds a separate worker named `Monsoon 0.2.5 audio patched`.

- The CPU, video processor and controller reads come from 0.2.5.
  The development [register handlers](https://github.com/EmIsGreat/Monsoon-Emulator/blob/59a9ac99225ba6d82f4cb3ad4b2efe271fc7e8db/core/src/emulation/board.rs#L526-L713)
  drive its [pulse, triangle and noise generators](https://github.com/EmIsGreat/Monsoon-Emulator/blob/59a9ac99225ba6d82f4cb3ad4b2efe271fc7e8db/core/src/emulation/apu.rs).
- The [adapter](apu.rs.in) clocks the sequencer every CPU cycle. It averages
  the mixer output over each 48kHz interval, applies Monsoon’s filter and
  carries filter history and fractional phase across frames. The timed worker
  counts the samples and checks their peak.
- The worker rejects DMC register writes and DMC playback. The seven scenes
  leave this channel off. These checks cover the benchmark workloads only.
  They do not establish hardware-accurate audio or sweep behavior.

## Reproduce the controls

Run from the repository root. Set `SCENES` to the directory containing the
seven original [benchmark cartridges](../../../../Lemurs/NES/BenchScene.lean).

```sh
out=$(mktemp -d)
python3 benchmarks/nesemu/patched/monsoon/build.py --out-dir "$out" --verify "$SCENES"
"$out/bench-monsoon-audio-patched" "$SCENES/audio.nes" 240 --av
```

The [parity test](parity.rs) compares all color codes, all 2,048 work RAM
bytes and the master clock against stock for 60 frames per scene. The audio
check requires silence on six scenes and sound on the seventh. It varies
the channel-enable byte on a temporary copy to isolate each source and
checks that a DMC request fails without a timing result.

Monsoon is [Apache-2.0](https://github.com/EmIsGreat/Monsoon-Emulator/blob/59a9ac99225ba6d82f4cb3ad4b2efe271fc7e8db/LICENSE).
The recipe fetches and modifies the sources in a temporary directory.
