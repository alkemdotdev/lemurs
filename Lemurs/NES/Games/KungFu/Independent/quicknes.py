"""Check a known one-player Kung Fu replay with a trusted local QuickNES core."""

import argparse
import ctypes as c
import json
import subprocess
import sys
from array import array
from hashlib import sha256
from pathlib import Path

# These are expectations, never inputs to the emulated machine.
GAME = "ba57badd19db565481c5d9d7f86bfa0a919725a9661144d69925f501c9a0f4a1"
FIRST = "8d593545e2ec664c051170d60d6f8c5c34b4fe185b42b446136ef2be51312238"
CARD = "e59477214c7090b3978a5262b4b7f28c03d3416589f9565edf664c52c488c954"
ROUTES = {
    "8c98a5d0eaa142aea7554b6916017aeec56d1ad5457dde88f96f80f52b8abaf1": {
        "ready": [487, 3033, 6046, 8548, 13376],
        "knockouts": [1769, 4298, 7323, 14677],
        "stairs": [1996, 4470, 7515, 11868, 14839],
        "health": [255, 0, 255, 1, 36],
        "loads": [2874, 5887, 8389, 13217],
        "finish": 14841,
        "rescue": 15581,
        "ram": "c5fc47bd52286023ae2ba6f0a4c2a95b4b26c879fb764e856f93dcd507d9ea92",
        "wizard_minimum": 48,
    },
    "fd67273d6e4c30224527412b7a06487211676f46bf4e3bca7142bc157cdd1012": {
        "ready": [487, 3033, 6046, 8548, 13376],
        "knockouts": [1769, 4298, 7323, 14677],
        "stairs": [1996, 4470, 7515, 11862, 14839],
        "health": [255, 0, 255, 1, 36],
        "loads": [2874, 5887, 8389, 13217],
        "finish": 14841,
        "rescue": 15581,
        "ram": "b43d89e0a6036f1c27dc7a16b385d436cbd53cc5b786b67e2f8bfc7c2676b95b",
        "wizard_minimum": 48,
    },
    "57a818c5cc6c26d2c88f80cc86469865da21692c48b6e6b4e5b536f57d949026": {
        "ready": [487, 3033, 6046, 8570, 13398],
        "knockouts": [1769, 4298, 7329, 14699],
        "stairs": [1996, 4470, 7540, 11890, 14861],
        "health": [255, 0, 255, 1, 36],
        "loads": [2874, 5887, 8411, 13239],
        "finish": 14863,
        "rescue": 15603,
        "ram": "b89e5b3f069598dc35a90fbc841bdd8ac0ad63d0f8d87eaa4770007ea24a90cb",
        "wizard_minimum": 48,
    },
    "a46261b7774dda3fa91cb9772a5ab7609824c3368af3c4b2e6aa80123d7f9b88": {
        "ready": [487, 3033, 6046, 8570, 13398],
        "knockouts": [1769, 4298, 7329, 14699],
        "stairs": [1996, 4470, 7540, 11884, 14861],
        "health": [255, 0, 255, 1, 36],
        "loads": [2874, 5887, 8411, 13239],
        "finish": 14863,
        "rescue": 15603,
        "ram": "358a1192c4f32f3da8e2bdc8d278afe57d0e7d569d466280862078d169730e70",
        "wizard_minimum": 48,
    },
    "6318c3e21609f145b9b1e5b689cc4d2a552d573f11a6817f076ed4cac1b54d05": {
        "ready": [487, 3044, 6057, 8603, 13904],
        "knockouts": [1769, 4309, 7340, 15205],
        "stairs": [1969, 4481, 7529, 12337, 15367],
        "health": [1, 0, 1, 37, 36],
        "loads": [2885, 5898, 8444, 13745],
        "finish": 15369,
        "wizard_minimum": 48,
        "rescue": 16109,
        "ram": "4db4f6c2d6abbdac4956af8324615299587a6d6513e9f78fd420c4d09a0ab2ae",
    },
    "13f867dc0d36d704b922aebb0ade8380d63c25ccdbafeec3e117b690367d3310": {
        "ready": [487, 3044, 6057, 8581, 11638],
        "knockouts": [1769, 4309, 7340, 9866, 12939],
        "stairs": [1969, 4481, 7551, 10063, 13101],
        "health": [1, 0, 255, 1, 36],
        "loads": [2885, 5898, 8422, 11479],
        "finish": 13103,
        "rescue": 13843,
        "ram": "e2cd6072ca8b7b84563e5005569cd172d74cace4703a86342b0238e1d8c76815",
    },
    "97dce51ecbafd4dc807ff930daf20d704e9387c184af5834993299a56f59918f": {
        "ready": [487, 3033, 6046, 8570, 11627],
        "knockouts": [1769, 4298, 7329, 9855, 12928],
        "stairs": [1996, 4470, 7540, 10052, 13090],
        "health": [255, 0, 255, 1, 36],
        "loads": [2874, 5887, 8411, 11468],
        "finish": 13092,
        "rescue": 13832,
        "ram": "96789c6118e3cd72fb4d828ea37c81d9020474d5fbf95efd2ebc230a6fb1f17a",
    },
    "e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49": {
        "ready": [487, 3033, 6046, 8548, 11605],
        "knockouts": [1769, 4298, 7323, 9833, 12906],
        "stairs": [1996, 4470, 7515, 10030, 13068],
        "health": [255, 0, 255, 1, 36],
        "loads": [2874, 5887, 8389, 11446],
        "finish": 13070,
        "rescue": 13810,
        "ram": "aaa509cffde9f689a8c6546d0fd7973dd766105ba177fe1df6f8684942b614a7",
    },
}


def check(label, observed, expected):
    if observed != expected:
        raise ValueError(f"{label}: expected {expected}, saw {observed}")


class Game(c.Structure):
    _fields_ = [
        ("path", c.c_char_p),
        ("data", c.c_void_p),
        ("size", c.c_size_t),
        ("meta", c.c_char_p),
    ]


class SystemInfo(c.Structure):
    _fields_ = [
        ("name", c.c_char_p),
        ("version", c.c_char_p),
        ("extensions", c.c_char_p),
        ("need_fullpath", c.c_bool),
        ("block_extract", c.c_bool),
    ]


def play(core, image, pads):
    lib = c.CDLL(str(core.resolve(strict=True)))

    def bind(name, result, *args):
        f = getattr(lib, "retro_" + name)
        f.restype = result
        f.argtypes = args
        return f

    u, v, z, short = c.c_uint, c.c_void_p, c.c_size_t, c.c_int16
    check("libretro API", bind("api_version", u)(), 1)
    identity = SystemInfo()
    bind("get_system_info", None, c.POINTER(SystemInfo))(c.byref(identity))
    check("libretro core", identity.name, b"QuickNES")
    init = bind("init", None)
    load = bind("load_game", c.c_bool, c.POINTER(Game))
    run = bind("run", None)
    ram = bind("get_memory_data", v, u)
    region = bind("get_region", u)
    size = bind("get_memory_size", z, u)
    unload = bind("unload_game", None)
    deinit = bind("deinit", None)
    callbacks = []

    def attach(name, fn, result, *args):
        kind = c.CFUNCTYPE(result, *args)
        callbacks.append(kind(fn))
        bind("set_" + name, None, kind)(callbacks[-1])

    # Core runs synchronously. Copy native pixels inside the callback.
    pad = 0
    frames = []
    rgb565 = False

    def environment(cmd, data):
        nonlocal rgb565
        if cmd != 10 or not data:
            return False
        rgb565 = u.from_address(data).value == 2
        return rgb565

    def video(data, width, height, pitch):
        if (
            not rgb565
            or not data
            or data == v(-1).value
            or width not in (240, 256)
            or height != 224
            or not 2 * width <= pitch <= 8192
        ):
            frames.append(None)
            return
        offset = width - 240
        pixels = c.string_at(data + offset, (height - 1) * pitch + 480)
        if pitch != 480:
            pixels = b"".join(
                pixels[y * pitch : y * pitch + 480] for y in range(height)
            )
        frames.append(pixels)

    # Libretro button numbers 0 and 8 mean B and A respectively.
    def button(port, device, index, key):
        bits = (2, 0, 4, 8, 16, 32, 64, 128, 1)
        return int(
            (port, device, index) == (0, 1, 0)
            and key < len(bits)
            and bool(pad & bits[key])
        )

    attach("environment", environment, c.c_bool, u, v)
    attach("video_refresh", video, None, v, u, u, z)
    attach("audio_sample", lambda *_: None, None, short, short)
    attach("audio_sample_batch", lambda _, count: count, z, v, z)
    attach("input_poll", lambda: None, None)
    attach("input_state", button, short, u, u, u, u)
    buf = c.create_string_buffer(image)
    info = Game(None, c.addressof(buf), len(image), None)
    init()
    loaded = False
    try:
        loaded = load(c.byref(info))
        check("cartridge accepted", loaded, True)
        check("region (0 is NTSC)", region(), 0)
        check("system RAM length", size(2), 2048)
        for row, pad in enumerate(pads, 1):
            frames.clear()
            run()
            check(f"row {row} video callbacks", len(frames), 1)
            if frames[0] is None:
                raise ValueError(f"row {row}: expected a real RGB565 picture")
            ptr = ram(2)
            if not ptr:
                raise ValueError(f"row {row}: missing RAM")
            yield row, c.string_at(ptr, 2048), array("H", frames[0])
    finally:
        if loaded:
            unload()
        deinit()


def crop(pixels, x, y, w, h):
    # Convert NES coordinates to the 240 by 224 center image.
    values = array("H")
    for line in range(y - 8, y - 8 + h):
        at = line * 240 + x - 8
        values.extend(pixels[at : at + w])
    return values


def ink(pixels, *box):
    bg = pixels[107 * 240 + 30]
    area = crop(pixels, *box)
    return len(area) - area.count(bg)


def card(pixels):
    area = crop(pixels, 38, 76, 180, 28)
    if sys.byteorder == "big":
        area.byteswap()
    return sha256(area.tobytes()).hexdigest() == CARD


def observe(stream):
    result = {"ready": [], "knockouts": [], "stairs": [], "health": [], "loads": []}
    digest = sha256()
    prior = None
    blank = False
    last_stair = None
    first_card = None
    for row, r, pixels in stream:
        digest.update(r)
        if row == 1:
            check("startup RAM", sha256(r).hexdigest(), FIRST)
        if row == 9:
            check("Start", (r[0x51], r[0x5F], r[0x5C]), (1, 0, 3))
        if row > 9 and (first_card is None or row <= first_card + 40):
            if r[0x5C] < prior[0x5C]:
                raise ValueError(f"row {row}: life lost before rescue")
            if r[0x5F] != prior[0x5F]:
                check(f"row {row} floor load", r[0x5F], prior[0x5F] + 1)
                result["loads"].append(row)
            mode = prior[0x51], r[0x51]
            if r[0x5F] == 3 and (r[0x51] == 2 or mode == (2, 3)):
                result["wizard_minimum"] = min(
                    result.get("wizard_minimum", 255), r[0x4A5]
                )
            if mode == (1, 2) or blank:
                if blank:
                    check(f"row {row} play mode", r[0x51], 2)
                check(
                    f"row {row} READY pixels",
                    ink(pixels, 56, 120, 144, 16),
                    0 if blank else 1600,
                )
                if blank:
                    result["ready"].append(row)
                blank = not blank
            if r[0x51] == 2 and prior[0x4A5] <= 48 and r[0x4A5] >= 240:
                result["knockouts"].append(row)
            if mode == (2, 3):
                result["stairs"].append(row)
                result["health"].append(r[0x4A6])
                if r[0x5F] == 3 and len(result["knockouts"]) == 3:
                    check("Wizard at the stairs", r[0x4A5], 48)
                if r[0x5F] == 4:
                    last_stair = row
            if last_stair is not None and row <= last_stair + 4:
                check(
                    f"row {row} exit position",
                    (r[0x51], r[0xD4] + 256 * r[0xE5]),
                    (3, 80),
                )
                check(
                    f"row {row} enemy presence",
                    ink(pixels, 88, 138, 127, 44) > 0,
                    row < last_stair + 2,
                )
                if row == last_stair + 2:
                    result["finish"] = row
            if last_stair is not None and card(pixels):
                if first_card is None:
                    check(f"row {row} rescue mode", r[0x51], 6)
                    first_card = row
                    result["rescue"] = row
            elif first_card is not None:
                raise ValueError(f"row {row}: rescue vanished early")
        prior = r
    if first_card is None or row < first_card + 40:
        raise ValueError("incomplete rescue")
    result["ram"] = digest.hexdigest()
    return result


def verify(core, rom, path):
    image = rom.read_bytes()
    check("US cartridge", sha256(image).hexdigest(), GAME)
    if not core.is_file():
        raise ValueError("expected a trusted local libretro core file")
    pads = path.read_bytes()
    key = sha256(pads).hexdigest()
    if key not in ROUTES:
        raise ValueError(f"unrecognized P1 SHA-256 {key}")
    actual = observe(play(core, image, pads))
    for k, value in ROUTES[key].items():
        check(k, actual.get(k), value)
    return dict(
        core=sha256(core.read_bytes()).hexdigest(),
        cartridge=GAME,
        p1=key,
        rows=len(pads),
        elapsed=actual["finish"] - actual["ready"][0],
        **actual,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("core", type=Path)
    parser.add_argument("rom", type=Path)
    parser.add_argument("pads", type=Path, nargs="+")
    parser.add_argument("--single", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    for path in args.pads:
        if args.single:
            print(json.dumps(verify(args.core, args.rom, path)))
            continue
        cmd = [sys.executable, "-B", __file__, "--single", args.core, args.rom, path]
        a, b = [subprocess.check_output(cmd, text=True) for _ in range(2)]
        check("two fresh runs", a, b)
        print(a.strip(), flush=True)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as e:
        raise SystemExit(
            f"QuickNES replay stopped with status {e.returncode}"
        ) from None
    except (OSError, AttributeError, ValueError) as e:
        raise SystemExit(str(e)) from None
