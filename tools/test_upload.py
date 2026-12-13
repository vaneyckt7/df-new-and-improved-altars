"""Runs tools/upload_workshop.py against a fake Steam, on a copy of the repo:  python tools/test_upload.py
It checks which calls the script would make.  It cannot show that Steam behaves like the fake.
"""
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))


def run(root, *args):
    """One run of the script in the copy at root; returns the calls made to the fake Steam, or the exit message."""
    spec = importlib.util.spec_from_file_location('upload_workshop', os.path.join(root, 'tools', 'upload_workshop.py'))
    up = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(up)
    calls = []

    class Function:
        def __init__(self, name):
            self.name = name

        def __call__(self, *a):
            calls.append((self.name.split('_')[-1], a))
            return 0 if self.name == 'SteamAPI_InitFlat' else 1

    class Api:
        def __getattr__(self, name):
            self.__dict__[name] = Function(name)
            return self.__dict__[name]

    class Result:
        result, file_id, needs_agreement = 1, 4242, False

    up.ROOT = root
    up.ctypes.CDLL = lambda library: Api()
    up.wait_for = lambda *a, **k: Result()
    sys.argv = ['upload_workshop.py', 'fake library', *args]
    try:
        up.main()
    except SystemExit as stop:
        return str(stop.code)
    return calls


def visibility(calls):
    return [a[2] for name, a in calls if name == 'SetItemVisibility']


def main():
    with tempfile.TemporaryDirectory() as root:
        for part in ('mod', 'steam', 'test', 'tools'):     # (the build runs the tests)
            shutil.copytree(os.path.join(HERE, '..', part), os.path.join(root, part))
        info = os.path.join(root, 'mod', 'info.txt')
        folder = os.path.join(root, 'dist', 'new_and_improved_altars')
        text = open(info).read()     # the copy starts with no item, also once the repo has one
        open(info, 'w').write(''.join(line for line in text.splitlines(True) if 'STEAM_FILE_ID' not in line))

        # a mode word where the folder belongs: stopped before anything is built or sent
        for word in ('public', 'friends', 'private', 'text', 'images'):
            assert 'give the mod folder' in run(root, word), word
        # the first upload makes the item, private, and writes its number down
        calls = run(root)
        assert [name for name, _ in calls].count('CreateItem') == 1 and visibility(calls) == [2], calls
        assert '[STEAM_FILE_ID:4242]' in open(info).read()
        # a later plain upload updates that item and leaves its visibility alone
        calls = run(root)
        assert [name for name, _ in calls].count('CreateItem') == 0 and visibility(calls) == [], calls
        assert any(name == 'SetItemContent' for name, _ in calls)
        assert visibility(run(root, folder)) == []     # also with the folder named
        # a visibility word is obeyed
        assert visibility(run(root, folder, 'public')) == [0] and visibility(run(root, folder, 'private')) == [2]
        # the build deletes only an earlier copy of this mod, and never writes into mod/
        build = lambda out: subprocess.run([sys.executable, os.path.join(root, 'tools', 'build_mod.py'), out],
                                           capture_output=True, text=True)
        other = os.path.join(root, 'other')
        os.makedirs(os.path.join(other, 'scripts_modinstalled'))
        open(os.path.join(other, 'info.txt'), 'w').write('[ID:some_other_mod]\n')
        assert 'not a copy of this mod' in build(other).stderr and os.path.isdir(os.path.join(other, 'scripts_modinstalled'))
        assert 'lies in the mod/ folder' in build(os.path.join(root, 'mod', 'out')).stderr
        assert not os.path.exists(os.path.join(root, 'mod', 'out'))
        assert build(folder).returncode == 0     # an earlier copy is replaced
    print('upload_workshop: all checks passed')


if __name__ == '__main__':
    main()
