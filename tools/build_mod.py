"""Assemble the Steam Workshop mod folder.

    python3 tools/build_mod.py [output folder]        (default: dist/new_and_improved_altars)

Checks first: the tests pass, and the sprite sheet for new worlds (mod/graphics/images/improved_altars.png)
is the front view of the Lua art (template.lua) in the game's default colours.  Then copies mod/ and
steam/preview.png into the folder.  Needs lua 5.3 or later and Python with Pillow.  To publish, run
tools/upload_workshop.py, which runs this first.
"""
import os
import shutil
import subprocess
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD = os.path.join(ROOT, 'mod')
SHEET = os.path.join(MOD, 'graphics', 'images', 'improved_altars.png')


def tests(*args):
    run = subprocess.run(['lua', os.path.join(ROOT, 'test', 'run_tests.lua'), *args], capture_output=True, text=True)
    if run.returncode:
        sys.exit('tests failed:\n' + run.stdout + run.stderr)
    return run.stdout


def main():
    out = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'dist', 'new_and_improved_altars'))
    print(tests().strip().splitlines()[-1])
    front = tests('dump', '0').split()[0]     # 1024 pixels as hex 0xAABBGGRR, which is RGBA little-endian
    if b''.join(int(front[i:i + 8], 16).to_bytes(4, 'little') for i in range(0, len(front), 8)) != Image.open(SHEET).convert('RGBA').tobytes():
        sys.exit('%s is not the front view of template.lua: change both together' % SHEET)
    real, mod = os.path.realpath(out), os.path.realpath(MOD)
    if os.path.commonpath([real, mod]) in (real, mod):     # rmtree would delete the source, copytree copy into itself
        sys.exit('%s is, holds or lies in the mod/ folder; not touching it' % out)
    if os.path.exists(out):
        info = os.path.join(out, 'info.txt')     # only ever delete a copy of this mod
        if not (os.path.isfile(info) and '[ID:new_and_improved_altars]' in open(info, errors='replace').read()):
            sys.exit('%s exists and is not a copy of this mod; not touching it' % out)
        shutil.rmtree(out)
    shutil.copytree(MOD, out, ignore=shutil.ignore_patterns('.DS_Store'))
    shutil.copy2(os.path.join(ROOT, 'steam', 'preview.png'), out)
    print('%d files in %s' % (sum(len(files) for _, _, files in os.walk(out)), out))


if __name__ == '__main__':
    main()
