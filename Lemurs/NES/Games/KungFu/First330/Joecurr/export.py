"""Read the visible counter in Joecurr's video and pack the observed pictures."""

import csv
import hashlib
import io
import json
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np
from PIL import Image

VIDEO_SHA = "cfd0b6a8ae903f82e8c8e32d15f6f242f2162c51b562a3a1b9d9e89580f8a1b3"
MAP_SHA = "b8fe918c8e0e58719e3b950e537c4f164f7ae321b7a6ca56f055d2851fae6aea"
# First counter without READY, first and last elapsed frames (inclusive).
WINDOWS = (
    (489, 1230, 1550),
    (3090, 1180, 1455),
    (6103, 1240, 1530),
    (8671, 1090, 1502),
    (11739, 1240, 1466),
)
# Extra stills from the bonus sequence and both recordings' next READY offsets.
EXTRAS = (
    (1660, 1700, 2546, 2601),
    (3013,),
    (1650, 1700, 2502, 2568),
    (2133, 2134, 2135, 2136, 2137, 2138, 3057, 3068),
)
CREDIT = """[[source]]
credit = "Joecurr · Kung Fu Game A, 3:31.567 · Nintendo / Irem"
origin = "https://www.youtube.com/watch?v=yenPEP7UOTw · First330/Joecurr/export.py · Silent excerpts sampled from the video at each visible counter"
rights = "Editorial gameplay excerpts for comparison. The recording and game artwork belong to their respective rightsholders."

[source.images]
"""


def decode(video, filters):
    return [
        "ffmpeg",
        "-v",
        "error",
        "-i",
        video,
        "-vf",
        filters,
        "-fps_mode",
        "passthrough",
        "-f",
        "rawvideo",
        "-",
    ]


def counters(video):
    raw = subprocess.check_output(decode(video, "crop=100:22:236:626,format=gray"))
    if (
        hashlib.sha256(raw).hexdigest()
        != "1a83b83bc936449e30ff10a4988aa427fdea8796dfa68053f4731df2eddec2c6"
    ):
        raise ValueError("the full-size counter crop changed")
    crops = np.frombuffer(raw, dtype=np.uint8).reshape(13646, 22, 100)
    cells = crops[:, :, :95].reshape(-1, 22, 5, 19).transpose(0, 2, 1, 3) > 180
    # The units digit in these ten early video pictures reads 0 through 9.
    templates = cells[[3, 14, 5, 6, 7, 8, 0, 20, 1, 2], 2]
    errors = np.stack(
        [np.count_nonzero(cells != t, axis=(2, 3)) for t in templates], axis=2
    )
    digits = errors.argmin(axis=2)
    best, second = np.sort(errors, axis=2)[:, :, :2].transpose(2, 0, 1)
    good = (best <= 70) & (second - best >= 8)
    mapping = io.StringIO()
    writer = csv.writer(mapping)
    writer.writerow(["video_index", "game_frame"])
    readings = defaultdict(list)
    previous = 486
    for i, row in enumerate(digits):
        # Width can change at 1,000 and 10,000. Never infer a missing digit.
        candidates = []
        for width in {len(str(previous)), len(str(previous + 2))}:
            value = int("".join(map(str, row[:width])))
            if good[i, :width].all() and previous <= value <= previous + 2:
                candidates.append(value)
        if len(candidates) != 1:
            raise ValueError(f"video picture {i}: ambiguous counter {candidates}")
        previous = candidates[0]
        writer.writerow([i, previous])
        readings[previous].append(i)
    if hashlib.sha256(mapping.getvalue().encode()).hexdigest() != MAP_SHA:
        raise ValueError("visible counters differ from the reviewed mapping")
    return readings


def timeline(readings):
    floors, indices = [], []
    for floor, (ready, start, end) in enumerate(WINDOWS, 1):
        frames = []
        for elapsed in range(start, end + 1):
            hits = readings.get(ready + elapsed)
            if hits:
                frames.append(
                    {"tile": len(indices), "index": hits[0], "repeat": len(hits) - 1}
                )
                indices.append(hits[0])
            else:
                frames.append(None)
        floors.append(
            {
                "floor": floor,
                "ready": ready,
                "start": start,
                "end": end,
                "frames": frames,
            }
        )
    bonus = []
    for floor, offsets in enumerate(EXTRAS, 1):
        for elapsed in offsets:
            hits = readings[WINDOWS[floor - 1][0] + elapsed]
            bonus.append(
                {
                    "floor": floor,
                    "elapsed": elapsed,
                    "tile": len(indices),
                    "index": hits[0],
                    "repeat": len(hits) - 1,
                }
            )
            indices.append(hits[0])
    names = [f"joe-{i:02}.webp" for i in range((len(indices) + 63) // 64)]
    return {
        "width": 256,
        "height": 224,
        "columns": 8,
        "rows": 8,
        "sheets": names,
        "floors": floors,
        "bonus": bonus,
    }, indices


def export(video, output):
    with video.open("rb") as source:
        if hashlib.file_digest(source, "sha256").hexdigest() != VIDEO_SHA:
            raise ValueError("expected the reviewed silent 1280 × 720 recording")
    readings = counters(video)
    data, indices = timeline(readings)
    output.mkdir(exist_ok=True, parents=True)
    manifest = CREDIT
    # Decode RGB before sampling so the video conversion sees the entire image.
    ranges = []
    ordered = iter(sorted(indices))
    for index in sorted(indices):
        if not ranges or ranges[-1][1] + 1 != index:
            ranges.append([index, index])
        else:
            ranges[-1][1] = index
    selection = "+".join(f"between(n,{a},{b})" for a, b in ranges)
    filters = f"select='{selection}',format=rgb24,crop=824:720:228:0"
    y = ((2 * np.arange(224) + 1) * 720 // 448)[:, None]
    x = (2 * np.arange(256) + 1) * 824 // 512
    pending = {}
    with subprocess.Popen(decode(video, filters), stdout=subprocess.PIPE) as reader:
        for k, name in enumerate(data["sheets"]):
            sheet = np.zeros((8, 224, 8, 256, 3), dtype=np.uint8)
            for slot, index in enumerate(indices[k * 64 : (k + 1) * 64]):
                # Hold the later sheet's extra stills while decoding in source order.
                while index not in pending:
                    current = next(ordered)
                    raw = reader.stdout.read(824 * 720 * 3)
                    if len(raw) != 824 * 720 * 3:
                        raise ValueError(f"short read at video picture {current}")
                    crop = np.frombuffer(raw, dtype=np.uint8).reshape(720, 824, 3)
                    pending[current] = crop[y, x]
                sheet[slot // 8, :, slot % 8] = pending.pop(index)
            image = Image.fromarray(sheet.reshape(1792, 2048, 3))
            rgba = image.convert("RGBA").tobytes()
            image.save(output / name, lossless=True, method=4)
            with Image.open(output / name) as decoded:
                if (
                    decoded.size != image.size
                    or decoded.convert("RGBA").tobytes() != rgba
                ):
                    raise ValueError(f"{name}: decoded pixels changed")
            digest = hashlib.sha256(rgba).hexdigest()
            manifest += f'"{name}" = {{ width = 2048, height = 1792, rgba_sha256 = "{digest}" }}\n'
        if reader.stdout.read(1) or reader.wait() != 0:
            raise ValueError("unexpected video length or decoder failure")
    (output / "media.toml").write_text(manifest)
    (output / "timeline.json").write_text(
        json.dumps(data, separators=(",", ":")) + "\n"
    )
    print(f"Verified {len(indices)} pictures in {len(data['sheets'])} sheets")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: export.py SILENT_VIDEO OUTPUT_DIRECTORY")
    export(Path(sys.argv[1]), Path(sys.argv[2]))
