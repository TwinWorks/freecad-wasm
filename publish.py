"""engine-wasm/publish.py <out> <facts> <py>: the engine's folder as the browser reads it (engineFiles.cachedEngine). <facts> is build.sh's
build.json beside the three files it names; <py> is compute/design/py, of which only the files python-files.txt names go (the CAD
worker's, nothing of compute's studies, meshing or making: the browser package is readable by anyone). Each file goes to
<out>/by-sha256/<sha256>.<ext>, never written again once there, then manifest.json names them, renamed into place last: a server reading
the folder meanwhile serves one whole build, the old one or the new. Two generations are kept: the manifest replaced stays as
manifest.prev.json (a browser that read it just before still finds its files), and what neither it nor the new one names is then
removed. One publish at a time holds the folder (.publish.lock in it), from the first file staged to that removal; another waits for it.
Run again with a newer <py> when compute's Python changes (LICENSES.md, "Release")."""
import fcntl
import hashlib
import json
import os
import shutil
import sys
import time

out, facts_path, py = sys.argv[1:4]
facts = json.load(open(facts_path))
here = os.path.dirname(os.path.abspath(facts_path))
store = os.path.join(out, 'by-sha256')
os.makedirs(store, exist_ok=True)
# (the folder held by this publish alone until its removal is done: another staging its files meanwhile would see them removed by this
# one's, or remove this one's, before either manifest names them; the lock goes with the process)
lock = open(os.path.join(out, '.publish.lock'), 'w')
fcntl.flock(lock, fcntl.LOCK_EX)


def put(data, ext):
    """`data` at its digest's path (left as it is when there: the same bytes), and how the manifest names it."""
    digest = hashlib.sha256(data).hexdigest()
    path = os.path.join(store, '%s.%s' % (digest, ext))
    if not os.path.exists(path):
        with open(path + '.part', 'wb') as part:
            part.write(data)
        os.replace(path + '.part', path)
    return {'bytes': len(data), 'sha256': digest, 'path': 'by-sha256/%s.%s' % (digest, ext)}


# every file first read and checked against build.json's sha256: a folder build.sh is still writing (its loader renamed, its wasm not
# yet) holds files of two builds, and then nothing is published, the live manifest left as it is
read = {name: open(os.path.join(here, name), 'rb').read() for name in facts['files']}
mixed = [name for name, data in read.items() if hashlib.sha256(data).hexdigest() != facts['files'][name]['sha256']]
if mixed:
    sys.exit('publish.py: %s not the sha256 build.json names (a build being written?): nothing published' % ', '.join(sorted(mixed)))
files = {}
for name, known in facts['files'].items():
    files[name] = {**known, **put(read[name], name.rsplit('.', 1)[1])}
    # (beside them as before, for the engine's own tests and tools: never what the browser reads)
    if os.path.abspath(here) != os.path.abspath(out):
        shutil.copyfile(os.path.join(here, name), os.path.join(out, name))
# (python-files.txt beside this script: the allow-list; a file it names that is not there stops the publish)
listed = [line.strip() for line in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'python-files.txt')) if line.strip() and not line.startswith('#')]
absent = [name for name in listed if not os.path.isfile(os.path.join(py, name))]
if absent:
    sys.exit('publish.py: %s not in %s: nothing published' % (', '.join(absent), py))
sources = {name: open(os.path.join(py, name), encoding='utf-8').read() for name in listed}
python = put(json.dumps(dict(sorted(sources.items())), separators=(',', ':')).encode(), 'json')
# (PUBLISH_HOLD_S: seconds to wait with every file staged, before the manifest goes in: the overlapping-publish test's)
time.sleep(float(os.environ.get('PUBLISH_HOLD_S', '0')))
manifest = {**facts, 'files': files, 'python': {**python, 'count': len(sources)}, 'allow_list': True}


def named(published):
    """The by-sha256 files a manifest names; none for one published before the allow-list (its Python is the whole folder's)."""
    if not isinstance(published, dict) or published.get('allow_list') is not True:
        return set()
    return {os.path.basename(entry['path']) for entry in [*published.get('files', {}).values(), published.get('python') or {}] if isinstance(entry, dict) and 'path' in entry}


# the manifest it replaces kept beside it as manifest.prev.json: a browser that read it just before has its files still there
live = os.path.join(out, 'manifest.json')
try:
    previous = json.load(open(live))
except (OSError, ValueError):
    previous = None
if named(previous):
    with open(os.path.join(out, '.manifest.prev.json.part'), 'w') as part:
        json.dump(previous, part, indent=1)
    os.replace(os.path.join(out, '.manifest.prev.json.part'), os.path.join(out, 'manifest.prev.json'))
with open(os.path.join(out, '.manifest.json.part'), 'w') as part:
    json.dump(manifest, part, indent=1)
os.replace(os.path.join(out, '.manifest.json.part'), live)
# then every file of by-sha256 neither the new manifest nor the one before it names removed: two generations kept, an older build's
# files and a fuller Python bundle a folder published before the allow-list kept are gone
kept = named(manifest) | named(previous)
for name in os.listdir(store):
    if name not in kept:
        os.remove(os.path.join(store, name))
print(json.dumps(manifest, indent=1))
