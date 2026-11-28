# FreeCAD's engine for the browser (engine-wasm/build.sh), from the repository's root:
#   docker build -f engine-wasm/Dockerfile -o engine-wasm/dist .            (--build-arg JOBS=<n>: parallel compiles in each stage)
# writes engine-wasm/dist/FreeCADHeadless.{js,wasm,data}, build.json, by-sha256/ and manifest.json (publish.py). Ubuntu under it is pinned by its digest (its apt packages
# are host tools only), every source the engine is compiled from by its checksum or commit, and Qt's prebuilt host tools and wasm
# headers by version (aqtinstall checks Qt's own hashes). Only this folder and compute/engines.Dockerfile (FreeCAD's
# version, checked against build.sh's) go into the build.
ARG UBUNTU=ubuntu:24.04@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b
FROM ${UBUNTU} AS build
ARG JOBS=
# (the inputs by name: a dist/ written into this folder never invalidates the build)
COPY engine-wasm/build.sh engine-wasm/pin.sh engine-wasm/force-static.cmake engine-wasm/fcw_inittab.cpp engine-wasm/fcw_entry.cpp /src/engine-wasm/
COPY engine-wasm/patches /src/engine-wasm/patches
COPY compute/engines.Dockerfile /src/compute/engines.Dockerfile
RUN JOBS=${JOBS} /src/engine-wasm/build.sh /out
# published with compute/design/py's Python (publish.py) after the build: a change of that Python builds nothing again
COPY engine-wasm/publish.py engine-wasm/python-files.txt /src/engine-wasm/
COPY compute/design/py /src/compute/design/py
RUN python3 /src/engine-wasm/publish.py /out /out/build.json /src/compute/design/py

FROM scratch
COPY --from=build /out /
