#!/bin/bash
# engine-wasm/pin.sh <engine-wasm folder> <FreeCAD version>: build.sh's FreeCAD must be compute's (compute/engines.Dockerfile, beside
# this folder in the TwinWorks repository): the same ops on both sides must give the same shapes. Without that file (this folder built
# on its own: the TwinWorks/freecad-wasm repository, Dockerfile.standalone) there is no pin to compare, and it says so.
set -euo pipefail
pin="$1/../compute/engines.Dockerfile"
if [ ! -f "$pin" ]; then
  echo "standalone build: FreeCAD $2, no compute pin to compare"
  exit 0
fi
COMPUTE=$(sed -n 's|.*FreeCAD/releases/download/\([^/]*\)/FreeCAD_.*|\1|p' "$pin" | sort -u)
[ "$COMPUTE" = "$2" ] || { echo "FreeCAD $2 here, '$COMPUTE' in compute/engines.Dockerfile: build both from one version" >&2; exit 1; }
