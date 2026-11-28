# Licences of the browser engine

`build.sh` links these into one program, `FreeCADHeadless.wasm`, with its file system `FreeCADHeadless.data`:

| Part | Version | Licence |
|---|---|---|
| FreeCAD (App, Base, Materials, Part, Sketcher, PartDesign) | 1.1.4 | LGPL-2.1-or-later |
| `patches/freecad-wasm.patch`: 10 files of Virtastic freecad-web's `patches/freecad.patch` (commit b819914), the GUI parts left out | | LGPL-2.1-or-later, as FreeCAD |
| Open CASCADE Technology | 7.8.1 | LGPL-2.1 with the Open CASCADE exception |
| Qt Core, Concurrent, Network, Xml (non-GUI modules only) | 6.11.3 | LGPL-3.0 |
| CPython and its standard library | 3.13.9 | PSF-2.0 |
| Boost | 1.86.0 | BSL-1.0 |
| Xerces-C | 3.2.5 | Apache-2.0 |
| yaml-cpp | 0.8.0 | MIT |
| Eigen (headers) | 3.4.0 | MPL-2.0 |
| fmt (FreeCAD's FetchContent) | 11.1.4 | MIT |
| FreeType, ICU, zlib, bzip2, SQLite (Emscripten's ports) | as Emscripten 4.0.7 pins them | FTL, Unicode-3.0, Zlib, bzip2-1.0.6, public domain |

The LGPL parts are linked statically. So whoever receives the engine must also be able to receive its complete source (this folder, the
pinned sources it names, and our own code it links: `fcw_inittab.cpp`, `force-static.cmake`) and to rebuild and replace it with their own
changes, which `build.sh` does. The engine ships only once that source is public (a TwinWorks/freecad-wasm repository, the owner's
decision) and counsel has read this note. Nothing in this folder publishes anything.

## What the browser receives

Beside the three engine files, `publish.py` publishes only these six files of `compute/design/py`, the Python the CAD worker runs
(`python-files.txt` is the list it reads; a file it names that is missing stops the publish, and nothing else of the folder goes;
"Release" below says what a publish keeps):

| File | What it is | Licence |
|---|---|---|
| `main.py`, `main_module.py` | the design worker's calls (open, apply, undo, the fingerprint, the view's mesh) and its loader | TwinWorks |
| `ops_part.py`, `ops_sketch.py`, `ops_params.py`, `ops_surface.py` | the ops modules of the CAD ops the browser applies itself: Part, PartDesign, Sketcher, parameters, product surfaces and curves | TwinWorks |

The list comes from an import trace of a worker session on compute's plate revision and SO-101 (open, apply with the view's mesh
and the changed parts' prints, a provisional batch and its undo, the fingerprint): with these files alone the worker imports
`main`, `main_module`, `ops_params`, `ops_part`, `ops_sketch` and `ops_surface`, and every answer equals that of a session with the
whole folder. None of compute's studies, flow, structural, meshing, milling, making, drawings, boards, bought parts or twin import is
shipped, nor the `network` package (a curve network's Gordon surface, which needs NumPy): a batch with one of their ops, or a design
holding what they handle, a surface the network package builds among them, goes whole to the server (`engine.ts` `_fcw_local`).

## Release

1. **Build** from the repository's root into a staging folder, never the served one:
   `docker build -f engine-wasm/Dockerfile -o <staging> .` (`build.sh` inside, about 20 minutes on 32 vCPU). The staging folder holds
   the three engine files and `build.json`, their sizes and sha256.
2. **Publish** into the folder the app serves (`VITE_CAD_ENGINE_URL`):
   `python3 engine-wasm/publish.py <served> <staging>/build.json compute/design/py`. It checks the three files against `build.json`
   (files of two builds publish nothing), stages each file and the six files of Python at `by-sha256/<sha256>.<ext>`, renames the new
   `manifest.json` into place, keeps the one it replaces as `manifest.prev.json`, then removes every file of `by-sha256/` neither of
   them names: the served folder holds two generations, the current build and the one before it, for a browser that read the old
   manifest just before (it also reads the manifest once more when a file it names is gone). A folder published before the
   allow-list counts as no generation: its full Python bundle goes with the first publish. One publish at a time holds the folder
   (`.publish.lock` in it); a second one waits for the first.
3. **When compute's Python changes** and the engine does not, step 2 alone again, with the newer `compute/design/py`.


## Building it on its own

This folder builds the engine with nothing else of the TwinWorks repository (it is the whole of the TwinWorks/freecad-wasm
repository): from the folder,

    docker build -f Dockerfile.standalone -o dist .

writes `dist/FreeCADHeadless.{js,wasm,data}` and `build.json` (their sizes and sha256), the same engine `Dockerfile` builds, from the
same pinned sources, patch and flags. With no `compute/engines.Dockerfile` beside it, `build.sh` says "standalone build: FreeCAD
1.1.4, no compute pin to compare" and goes on (`pin.sh`); in the TwinWorks repository it still stops on a FreeCAD that is not
compute's. Nothing is published: the TwinWorks app publishes the engine with its own CAD Python, the six files listed above, through
`publish.py` ("Release"). Whoever receives the engine can so rebuild it from this source, change it, and replace the three files
with their own ("Using your own build").

## Using your own build

The app reads the folder's `manifest.json`, and checks every file against the sha256 it names: replacing the bytes of a file in
`by-sha256/` fails that check, so a rebuilt engine goes in through a new manifest, with the Python the app already serves.

1. **Build** your changed folder: `docker build -f Dockerfile.standalone -o dist .` (`dist/build.json` names the three new files).
2. **Publish** them into a folder on disk, `<served folder>`, with the CAD Python the app serves today. Take it from the served
   bundle: download `<current engine URL>/<python.path>` (the engine folder the app loads now; `python.path` is in its
   `manifest.json`, a JSON of file name to source) as `python.json`, and write out the six files `python-files.txt` names (only
   those: a name the bundle carries is never a path written), from this folder, into a fresh `py` (remove a previous run's first),
   and publish only if that worked:

       mkdir py && python3 -c "import json, sys; files = json.load(open(sys.argv[1], encoding='utf-8'))
       for name in [l.strip() for l in open('python-files.txt') if l.strip() and not l.startswith('#')]: open('py/' + name, 'w', encoding='utf-8').write(files[name])" python.json &&
       python3 publish.py <served folder> dist/build.json py

   A TwinWorks checkout's `compute/design/py` will do only if it matches the deployed sources exactly: any other Python gives another
   digest, and is not the Python the app runs today. `publish.py` reads the six names of `python-files.txt` beside it, and writes your
   three files and the Python at their digests' paths, and a manifest naming them.
3. **Serve `<served folder>`** at a URL, `<engine URL>` (for example `/cad-engine` on the app's origin, or another origin with CORS,
   as `cachedEngine` fetches it).
4. **Point the app at it.** The app takes the engine's URL from `VITE_CAD_ENGINE_URL` when it is built (`vite.config.ts`
   `__CAD_ENGINE__`, `engine/engineShadow.ts`); there is no setting a person can change in a built app today. So build the app
   (TwinWorks/twinworks-frontend) with `VITE_CAD_ENGINE_URL=<engine URL>` (for example `bun run build`, or `bun run dev` for a local
   one), and it starts your engine.
