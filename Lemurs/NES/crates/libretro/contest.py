"""Time libretro cores on the Bloodnes speed suite, with whatever games are here.

Uses the host program, inputs and cartridge list of a local Bloodnes checkout.
Time covers the whole process, as in the published table."""
import argparse
import csv
import hashlib
import os
import statistics
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

FRAMES = 1500


def cartridges(folders, wanted):
    found = {}
    for path in sorted(p for folder in folders for p in folder.rglob('*') if p.is_file()):
        try:
            if path.suffix.lower() == '.nes':
                images = [path.read_bytes()]
            elif path.suffix.lower() == '.zip':
                with zipfile.ZipFile(path) as z:
                    images = [z.read(n) for n in z.namelist() if n.lower().endswith('.nes')]
            else:
                continue
        except (OSError, zipfile.BadZipFile, RuntimeError) as error:
            print(f'skipped {path}: {error}', file=sys.stderr)
            continue
        for image in images:
            digest = hashlib.sha256(image).hexdigest()
            if digest in wanted:
                found.setdefault(digest, image)
    return found


def play(command, rom, pads, folder, env):
    start = time.perf_counter()
    run = subprocess.run([*command, rom, pads], cwd=folder, env=env,
                         capture_output=True, text=True, timeout=120)
    fps = FRAMES / (time.perf_counter() - start)
    return (fps, run.stdout) if run.returncode == 0 else (None, run.stderr.strip())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bloodnes', type=Path, required=True, help='checkout of AZHenley/bloodnes')
    parser.add_argument('--include', type=Path, required=True, help='folder with libretro.h')
    parser.add_argument('--games', type=Path, action='append', required=True)
    parser.add_argument('--core', type=Path, action='append', required=True)
    parser.add_argument('--trials', type=int, default=4)
    parser.add_argument('--output', type=Path, help='write every trial to this CSV file')
    args = parser.parse_args()
    tests = args.bloodnes.resolve() / 'tests'
    sys.path.insert(0, str(tests))
    from gameplay import SCRIPTS, controls

    suite = list(csv.DictReader((tests / 'speed_games.csv').open(encoding='utf-8')))
    found = cartridges(args.games, {row['sha256'] for row in suite})
    results, missing, rows = {}, [], []
    # A core from a download can name itself without a folder, which macOS then cannot find.
    folders = os.pathsep.join(dict.fromkeys(str(c.resolve().parent) for c in args.core))
    env = {**os.environ, 'DYLD_LIBRARY_PATH': folders, 'LD_LIBRARY_PATH': folders}
    with tempfile.TemporaryDirectory() as scratch:
        scratch = Path(scratch)
        hosts = {}
        for core in args.core:
            core = core.resolve(strict=True)
            host = scratch / f'host-{len(hosts)}'
            subprocess.run(['cc', '-O3', '-I', args.include, tests / 'core_host.c', core,
                            f'-Wl,-rpath,{core.parent}', '-o', host], check=True)
            hosts[core.stem.removeprefix('lib').removesuffix('_libretro')] = [host, '--native-video']
        if len(hosts) != len(args.core):
            parser.error('core file names must differ')
        own = tests.parent / 'bin/bloodnes'
        if own.exists():
            hosts['bloodnes'] = [own, 'bench']
        for i, script in enumerate(SCRIPTS):
            (scratch / f'pads-{i}').write_bytes(controls(script, FRAMES))
        rom = scratch / 'game.nes'
        for row in suite:
            game = row['game']
            if row['sha256'] not in found:
                missing.append(game)
                continue
            rom.write_bytes(found[row['sha256']])
            pads = scratch / f'pads-{row["script"]}'
            # The first run warms the file cache and shows whether the core plays the game.
            first = {name: play(host, rom, pads, scratch, env) for name, host in hosts.items()}
            playing = [name for name in hosts if first[name][0]]
            times = {name: [] for name in playing}
            for trial in range(args.trials):
                shift = trial % len(playing) if playing else 0
                for name in playing[shift:] + playing[:shift]:
                    fps, report = play(hosts[name], rom, pads, scratch, env)
                    if report != first[name][1]:
                        sys.exit(f'{name} did not repeat its output in {game}')
                    times[name].append(fps)
            results[game] = {name: statistics.median(t) for name, t in times.items()}
            rows += [[name, game, trial + 1, f'{fps:.1f}']
                     for name, t in times.items() for trial, fps in enumerate(t)]
            shown = (f'{name} {results[game][name]:,.0f}' if name in times else f'{name} refused'
                     for name in hosts)
            print(f'{game}: ' + ', '.join(shown), flush=True)
            for name in hosts:
                if name not in times:
                    print(f'  {name}: {first[name][1]}')
    shared = [r for r in results.values() if len(r) == len(hosts)]
    print(f'\n{len(results)} of {len(suite)} games found, {len(shared)} played by every core')
    if missing:
        print('Missing: ' + ', '.join(missing))
    for name in hosts if shared else ():
        mean = statistics.geometric_mean(r[name] for r in shared)
        print(f'{name}: {mean:,.0f} frames/s')
    print(f'Load average {os.getloadavg()[0]:.1f} on {os.cpu_count()} threads')
    if args.output:
        with args.output.open('w', encoding='utf-8', newline='') as f:
            csv.writer(f).writerows([['core', 'game', 'trial', 'frames_per_second'], *rows])


if __name__ == '__main__':
    main()
