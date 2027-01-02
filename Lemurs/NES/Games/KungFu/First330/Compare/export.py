"""Compare two local NTSC gameplay captures on each floor's READY clock."""

import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
# Each interval starts at the first picture without READY on the floor.
OFFSETS = (
    (1261, 1458, 1509),
    (1214, 1268, 1437),
    (1279, 1459, 1469),
    (1287, 1479, 1482),
    (793, 1303, 1465),
)
RGB = (
    "67859aa07d395177cbbf9ae1a037130341962e9ba5851bbd2f23628865444f6b",
    "b2808c221fb70dd287684e350414f69ea02b099f38529a94ff57f8c6fbd3fc55",
)
assert len(sys.argv) == 4, "expected SPLITS.json OLD_CAPTURE NEW_CAPTURE"
runs = json.loads(Path(sys.argv[1]).read_text())
pair = [runs[key] for key in ["M6908", "ReverseJump"]]
folders = [Path(arg) for arg in sys.argv[2:]]
pictures = []
data = []
for idx, folder in enumerate(folders):
    trace = json.loads((folder / "trace.json").read_bytes())
    assert [
        trace["first"],
        trace["width"],
        trace["height"],
        trace["startup"],
        trace["rate"],
    ] == [1, 256, 240, 2, [3579546, 59561]]
    assert (
        trace["gameSha256"]
        == "ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1"
    )
    assert trace["padsThroughLastSha256"] == pair[idx]["padsSha256"]
    assert trace["rgbaSha256"] == RGB[idx]
    rows = trace["rows"]
    assert (
        hashlib.sha256(bytes(r[0] for r in rows)).hexdigest() == pair[idx]["padsSha256"]
    )
    data.append(rows)
    handle = (folder / "frames.rgba").open("rb")
    assert hashlib.file_digest(handle, "sha256").hexdigest() == RGB[idx]
    assert handle.seek(0, 2) == len(rows) * 245760
    pictures.append(handle)


def frame(lane, row):
    handle = pictures[lane]
    handle.seek((row - 1) * 245760)
    return handle.read(245760)


def ink(image):
    bg = image[(256 * 115 + 38) * 4 : (256 * 115 + 39) * 4]
    return sum(
        image[i : i + 4] != bg
        for y in range(120, 136)
        for x in range(56, 200)
        for i in [4 * (256 * y + x)]
    )


pixels = bytearray()
study = []
for floor, offsets in enumerate(OFFSETS):
    ready = [s["ready"][floor] for s in pair]
    for lane, r in enumerate(ready):
        assert ink(frame(lane, r - 1)) == 1600 and ink(frame(lane, r)) == 0
        at = pair[lane]["stairs"][floor]
        assert data[lane][at - 1][1:3] == [floor, 3]
        assert data[lane][at - 1][4] == pair[lane]["health"][floor]
    moments = []
    for n in offsets:
        shots = []
        both = []
        for lane, r in enumerate(ready):
            row = r + n
            shots.append(frame(lane, row))
            _, stage, mode, lives, hp, boss, x, frac = data[lane][row - 1]
            assert stage == floor and mode in [2, 3]
            both.append({"frame": row, "hp": hp, "lives": lives, "x": x})
        for y in range(240):
            for im in shots:
                pixels.extend(im[1024 * y : 1024 * (y + 1)])
        moments.append({"elapsed": n, "pair": both})
    study.append(moments)
for f in pictures:
    f.close()
assert len(pixels) == 512 * 3600 * 4
header = (
    b"P7\nWIDTH 512\nHEIGHT 3600\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n"
)
sheet = HERE / "pair.webp"
if not sheet.exists():
    with tempfile.NamedTemporaryFile(suffix=".pam", dir=folders[0]) as temp:
        temp.write(header + pixels)
        temp.flush()
        subprocess.run(
            [
                "cwebp",
                "-quiet",
                "-lossless",
                "-exact",
                "-metadata",
                "none",
                "-o",
                sheet,
                temp.name,
            ],
            check=True,
        )
assert (
    subprocess.check_output(["dwebp", "-quiet", "-pam", "-o", "-", sheet])
    == header + pixels
)
timeline = HERE / "moments.json"
if not timeline.exists():
    timeline.write_text(json.dumps(study, indent=2) + "\n")
assert json.loads(timeline.read_text()) == study
print(hashlib.sha256(pixels).hexdigest())
