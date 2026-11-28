# freecad-wasm

FreeCAD 1.1.4's geometry engine (App, Part, Sketcher and PartDesign, without its GUI), compiled to WebAssembly.

This repository is the complete source of that engine build: the build scripts, the patch applied to FreeCAD, and the small glue
code linked into it. It is published to meet the LGPL licences of FreeCAD, Open CASCADE Technology and Qt. With it, anyone can
rebuild the engine and use a modified version in its place.

## What is here

| File | What it is |
|---|---|
| `build.sh` | builds the engine from pinned sources on Ubuntu 24.04: Emscripten, Qt's non-GUI modules, Open CASCADE, CPython, Boost, and FreeCAD |
| `Dockerfile.standalone` | runs `build.sh` in a pinned Ubuntu image, from this folder alone |
| `patches/freecad-wasm.patch` | the changes to FreeCAD 1.1.4 for WebAssembly, taken from the LGPL patch of the freecad-web project, without the GUI parts |
| `fcw_entry.cpp`, `fcw_inittab.cpp`, `force-static.cmake` | the engine's entry point, the registration of FreeCAD's modules, and the static build setting |
| `pin.sh` | checks that the FreeCAD version matches the TwinWorks servers' when built inside the TwinWorks repository |
| `publish.py`, `python-files.txt` | how TwinWorks publishes the engine for browsers, with the six files of its own CAD code the browser runs |
| `Dockerfile` | the TwinWorks repository's own build and publish (needs files that are not in this repository) |
| `LICENSES.md` | every component, its version and licence; what the browser receives; how to build and use your own build |
| `licenses/` | the full licence texts: LGPL-2.1 (FreeCAD and Open CASCADE), the Open CASCADE exception, LGPL-3.0 and GPL-3.0 (Qt) |

## Build it

```sh
docker build -f Dockerfile.standalone -o dist .
```

`dist/` then holds `FreeCADHeadless.js`, `FreeCADHeadless.wasm`, `FreeCADHeadless.data` and `build.json`, with their sizes and
sha256. The build takes about 20 minutes on 32 cores. "Using your own build" in `LICENSES.md` explains how to load a rebuilt
engine in place of the one TwinWorks serves.

## Licences

FreeCAD is LGPL-2.1-or-later and Open CASCADE Technology is LGPL-2.1 with the Open CASCADE exception. Qt's Core, Concurrent,
Network and Xml modules are LGPL-3.0. The other components and their licences are listed in `LICENSES.md`. The patch is LGPL, as
FreeCAD is.

TwinWorks' own application code is not part of this repository and is not covered by these licences.
