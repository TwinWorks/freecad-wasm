#!/bin/bash
# engine-wasm/build.sh <out>: FreeCAD's engine for the browser, built from source on Ubuntu 24.04 (the Dockerfile's image, or a machine
# started from that same image). FreeCAD App + Base + Materials + Part + Sketcher + PartDesign + Assembly (every design's root) and the
# Spreadsheet it needs, with CPython, OCCT and Qt's non-GUI modules,
# linked into one single-threaded wasm32 program with native wasm exceptions: no Qt GUI, no Coin3D, no threads, so a plain Web Worker
# runs it with no special headers. Writes <out>/FreeCADHeadless.{js,wasm,data} and build.json (sizes and sha256); published, the same
# and compute/design/py's Python under <out>/by-sha256 by digest and manifest.json naming them (publish.py: what the browser reads).
# Every source is pinned by checksum or commit, Qt's prebuilt host tools and wasm headers by version (aqtinstall checks Qt's own
# hashes). FreeCAD's version must be compute's (compute/engines.Dockerfile): the same ops
# on both sides must give the same shapes. The work goes in $WORK/<a hash of this folder's files>: a stopped build goes on where it
# stopped, and a changed pin, patch or flag builds from scratch. JOBS: parallel compiles in each stage (default: all cores; up to seven
# dependency stages run at once; about 1 GB each). Wall time on 32 vCPU: about 20 minutes.
set -euo pipefail
set -a # (every variable below reaches the steps, which run in shells of their own)
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(mkdir -p "${1:?usage: build.sh <out>}" && cd "$1" && pwd)
ROOT=$(mkdir -p "${WORK:-/w}" && cd "${WORK:-/w}" && pwd) # (its own assignment: a WORK that cannot be made stops the build here)
W=$ROOT/$(cd "$HERE" && cat build.sh force-static.cmake ./*.cpp patches/* | sha256sum | cut -c1-12)
case $W in *[[:space:]]*) echo "build.sh: WORK must not hold a space ($W)" >&2; exit 1;; esac
J=${JOBS:-$(nproc)} L=$W/logs P=$W/prefix S=$W/stage

FREECAD=1.1.4 FREECAD_COMMIT=4fd3bf320d9566a27e60069fc8387448aaa3a094
OCCT=V7_8_1 OCCT_COMMIT=bd2a789f15235755ce4d1a3b07379a2e062fdc2e
YAMLCPP=0.8.0 YAMLCPP_COMMIT=f7320141120f720aecc4c32be25586e7da9eb978
EMSCRIPTEN=4.0.7 EMSCRIPTEN_COMMIT=c69d433d8509c5c64564c2f0d054bf102a5cf67e # (not EMSDK_*: emsdk_env clears every such variable)
QT=6.11.3 AQT="aqtinstall==3.3.0 backports.zstd==1.8.1 beautifulsoup4==4.15.0 brotli==1.2.1 bs4==0.0.2 certifi==2026.11.20 charset-normalizer==3.5.3 defusedxml==0.7.1
  humanize==4.17.0 idna==3.20 inflate64==1.0.4 multivolumefile==0.2.3 patch-ng==1.19.1 psutil==7.2.2 py7zr==1.1.4 pybcj==1.0.8 pycryptodomex==3.24.2
  pyppmd==1.3.1 requests==2.34.2 semantic-version==2.10.0 soupsieve==4.1.3 texttable==1.7.3 typing_extensions==4.16.0 urllib3==2.8.0"
SOURCES="
https://www.python.org/ftp/python/3.13.9/Python-3.13.9.tar.xz ed5ef34cda36cfa2f3a340f07cac7e7814f91c7f3c411f6d3562323a866c5c66
https://archives.boost.io/release/1.86.0/source/boost_1_86_0.tar.bz2 1bed88e40401b2cb7a1f76d4bab499e352fa4d0c5f31c0dbae64e24d34d7513b
https://archive.apache.org/dist/xerces/c/3/sources/xerces-c-3.2.5.tar.xz 6239e6035645b21bc9bf7f02004db334dce3fe6d85428ee4fe7e180c2d948230
https://gitlab.com/libeigen/eigen/-/archive/3.4.0/eigen-3.4.0.tar.bz2 b4c198460eba6f28d34894e3a5710998818515104d6e74e5cc331ce31e46e626
https://download.qt.io/official_releases/qt/6.11/6.11.3/submodules/qtbase-everywhere-src-6.11.3.tar.xz 46de0710b594945a5d446ae44354daa386141c6903c53781b2ca547bc62f8f8f
"

# (compute's FreeCAD, when this folder is in the TwinWorks repository; built on its own, no pin to compare: pin.sh)
"$HERE/pin.sh" "$HERE" "$FREECAD"

mkdir -p $L $W/stamps $W/src $W/b $P/lib $P/include
exec 9> $W/lock # one build in a work folder at a time: a second would clean what the first is using
flock -n 9 || { echo "build.sh: another build is using $W" >&2; exit 1; }
step() { # step <name> <function>: once (a stamp), its output in $L/<name>.log, its time in $L/TIMES. In a shell of its own, where its
  # first failing command fails it (inside an `if`, bash would not stop at one)
  local n=$1 s; s=$(date +%s)
  [ -f $W/stamps/$n ] && return 0
  if bash -euo pipefail -c "$(declare -f clone "$2"); $2" > $L/$n.log 2>&1; then touch $W/stamps/$n; echo "$n $(( $(date +%s) - s ))s" >> $L/TIMES
  else echo "$n FAILED after $(( $(date +%s) - s ))s, last lines of $L/$n.log:" >&2; tail -30 $L/$n.log >&2; return 1; fi
}
clone() { # clone <url> <tag> <commit> <dir> [git options]
  git clone -q --depth 1 --branch "$2" "${@:5}" "$1" "$4"
  [ "$(git -C "$4" rev-parse HEAD)" = "$3" ] || { echo "$1 $2 is not $3" >&2; return 1; }
}

base() { # host tools only (nothing from apt is linked into the engine): Ubuntu's own packages of the pinned image's release
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q && apt-get install -y -q --no-install-recommends ca-certificates build-essential cmake ninja-build git python3 python3-venv curl \
    xz-utils bzip2 pkg-config libssl-dev zlib1g-dev libffi-dev libbz2-dev liblzma-dev libsqlite3-dev brotli file rsync libglib2.0-0t64 swig
}
emsdk() { rm -rf $W/emsdk && clone https://github.com/emscripten-core/emsdk.git $EMSCRIPTEN $EMSCRIPTEN_COMMIT $W/emsdk && cd $W/emsdk && ./emsdk install $EMSCRIPTEN && ./emsdk activate $EMSCRIPTEN; }
qt() { # Qt's host tools (moc, rcc) and the stock wasm build's headers and CMake files; its libraries are compiled below with wasm exceptions
  python3 -m venv $W/venv && $W/venv/bin/pip -q install --no-deps $AQT
  $W/venv/bin/aqt install-qt linux desktop $QT linux_gcc_64 -O $W/qt && $W/venv/bin/aqt install-qt all_os wasm $QT wasm_singlethread -O $W/qt
}
src() {
  cd $W/src # (its own line: a cd on the left of && would not stop the step)
  rm -rf ./* # (a step stopped before its stamp starts again from nothing)
  local url sha job jobs=()
  clone https://github.com/Open-Cascade-SAS/OCCT.git $OCCT $OCCT_COMMIT occt & jobs+=($!)
  clone https://github.com/FreeCAD/FreeCAD.git $FREECAD $FREECAD_COMMIT freecad --recurse-submodules --shallow-submodules & jobs+=($!)
  clone https://github.com/jbeder/yaml-cpp.git $YAMLCPP $YAMLCPP_COMMIT yaml-cpp & jobs+=($!)
  while read -r url sha; do [ -z "$url" ] || { curl -fsSL -o "${url##*/}" "$url" & jobs+=($!); }; done <<< "$SOURCES"
  for job in "${jobs[@]}"; do wait "$job"; done # (each job's own status: a plain wait answers 0)
  while read -r url sha; do [ -z "$url" ] || echo "$sha  ${url##*/}"; done <<< "$SOURCES" | sha256sum -c -
  tar xJf Python-3.13.9.tar.xz && mv Python-3.13.9 cpython
  tar xjf boost_1_86_0.tar.bz2 && mv boost_1_86_0 boost
  tar xJf xerces-c-3.2.5.tar.xz && mv xerces-c-3.2.5 xercesc
  tar xjf eigen-3.4.0.tar.bz2 && mv eigen-3.4.0 eigen
  tar xJf qtbase-everywhere-src-6.11.3.tar.xz
}
step base base
step emsdk emsdk & step qt qt & step src src & wait
for n in emsdk qt src; do [ -f $W/stamps/$n ] || exit 1; done

set +u; source $W/emsdk/emsdk_env.sh > /dev/null 2>&1; set -u
export EMCC_CFLAGS=-fwasm-exceptions
SYS=$(em-config CACHE)/sysroot; EL=$SYS/lib/wasm32-emscripten; Q=$W/qt/$QT/wasm_singlethread; QW=$W/qtweh; PY=$W/src/cpython/bw

ports() { echo 'int main(){return 0;}' > /tmp/p.c && emcc --use-port=freetype --use-port=icu -sUSE_ZLIB=1 -sUSE_SQLITE3=1 -sUSE_BZIP2=1 /tmp/p.c -o /tmp/p.js; }
cpython() {
  cd $W/src/cpython
  mkdir -p bh && (cd bh && ../configure -q && make -j$J -s)
  mkdir -p bw && cd bw && CONFIG_SITE=../Tools/wasm/config.site-wasm32-emscripten emconfigure ../configure -C --host=wasm32-unknown-emscripten \
    --build=$(../config.guess) --with-emscripten-target=node --with-build-python=$W/src/cpython/bh/python --disable-test-modules && emmake make -j$J
}
occt() { # setjmp signal handling does not mix with wasm exceptions; freetype 2.13 types its outline tags unsigned
  cd $W/src/occt
  sed -i 's/add_definitions(-DOCC_CONVERT_SIGNALS)/# wasm: off/' adm/cmake/occt_defs_flags.cmake
  sed -i '460s/= &anOutline->tags\[aStartIndex\];/= reinterpret_cast<const char*>(\&anOutline->tags[aStartIndex]);/' src/StdPrs/StdPrs_BRepFont.cxx
  local FT=$SYS/include/freetype2
  emcmake cmake -S . -B $W/b/occt -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_LIBRARY_TYPE=Static -D3RDPARTY_FREETYPE_INCLUDE_DIR_ft2build=$FT \
    -D3RDPARTY_FREETYPE_INCLUDE_DIR_freetype2=$FT -D3RDPARTY_FREETYPE_LIBRARY_DIR=$EL -D3RDPARTY_FREETYPE_LIBRARY=$EL/libfreetype.a \
    -DBUILD_MODULE_Draw=OFF -DBUILD_MODULE_DETools=OFF -DBUILD_MODULE_Visualization=OFF -DUSE_FREETYPE=ON -DUSE_TK=OFF -DUSE_TCL=OFF \
    -DUSE_FREEIMAGE=OFF -DUSE_TBB=OFF -DUSE_VTK=OFF -DUSE_RAPIDJSON=OFF -DUSE_DRACO=OFF -DUSE_OPENGL=OFF -DUSE_GLES2=OFF \
    -DCMAKE_INSTALL_PREFIX=$P -DINSTALL_DIR=$P -DCMAKE_CXX_FLAGS="-O2 --use-port=freetype" -DCMAKE_C_FLAGS="-O2 --use-port=freetype"
  ninja -C $W/b/occt -j$J && ninja -C $W/b/occt install > /dev/null
}
boost() { # b2 records a 64-bit address model for em++; FreeCAD's find_package would refuse the 32-bit build for it
  cd $W/src/boost
  ./bootstrap.sh > /dev/null
  printf 'using clang : emscripten : em++ : <archiver>emar <ranlib>emranlib <cxxflags>"-fwasm-exceptions -O2" ;\n' > user-config.jam
  ./b2 -j$J --user-config=user-config.jam toolset=clang-emscripten link=static runtime-link=static threading=multi target-os=linux \
    --with-program_options --with-regex --with-thread --with-date_time --with-filesystem --with-system --prefix=$P --build-dir=$W/b/boost install > /dev/null
  sed -i 's/^if(CMAKE_SIZEOF_VOID_P EQUAL 4)$/if(FALSE)/' $P/lib/cmake/boost_*/libboost_*-variant-static.cmake
}
xerces() { emcmake cmake -S $W/src/xercesc -B $W/b/xerces -G Ninja -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -Dnetwork=OFF -Dtranscoder=iconv -Dthreads=OFF -DCMAKE_INSTALL_PREFIX=$P && ninja -C $W/b/xerces -j$J install > /dev/null; }
yaml() { emcmake cmake -S $W/src/yaml-cpp -B $W/b/yaml -G Ninja -DCMAKE_BUILD_TYPE=Release -DYAML_CPP_BUILD_TESTS=OFF -DYAML_CPP_BUILD_TOOLS=OFF -DYAML_BUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX=$P -DCMAKE_POLICY_VERSION_MINIMUM=3.5 && ninja -C $W/b/yaml -j$J install > /dev/null; }
eigen() { cp -r $W/src/eigen/Eigen $W/src/eigen/unsupported $P/include/; }
qtbase() { # the stock Qt for wasm is compiled with JavaScript exceptions and cannot link into a wasm-exceptions program
  mkdir -p $W/b/qtbase
  cd $W/b/qtbase
  $W/src/qtbase-everywhere-src-$QT/configure -platform wasm-emscripten -qt-host-path $W/qt/$QT/gcc_64 -prefix $QW -static -release -no-gui \
    -no-widgets -feature-wasm-exceptions -nomake examples -nomake tests -no-feature-sql -no-feature-testlib
  cmake --build . --parallel $J && cmake --install . > /dev/null
}
step ports ports
step occt occt & step cpython cpython & step boost boost & step xerces xerces & step yaml yaml & step eigen eigen & step qtbase qtbase & wait
for n in occt cpython boost xerces yaml eigen qtbase; do [ -f $W/stamps/$n ] || exit 1; done

fcsrc() { # FreeCAD's sources for wasm (patches/freecad-wasm.patch: see LICENSES.md) and every module built static
  cd $W/src/freecad
  sed -i 's/\r$//' src/App/Application.cpp src/FCConfig.h src/Mod/Sketcher/App/GeoEnum.h # (CRLF in 1.1.4: the patch is LF)
  patch -p1 --no-backup-if-mismatch < "$HERE/patches/freecad-wasm.patch"
  sed -i '1i #define BOOST_HAS_PTHREADS 1' src/Mod/Part/App/Geometry.cpp src/Mod/Sketcher/App/Constraint.cpp # (emscripten's pthread stubs)
  # Assembly (every design's root) needs Spreadsheet, whose App part needs nothing of Draft (and Draft would need TechDraw, Import...)
  sed -i '/REQUIRES_MODS(BUILD_SPREADSHEET *BUILD_DRAFT)/d' cMake/FreeCAD_Helpers/CheckInterModuleDependencies.cmake
  mkdir -p $P/py/include/python3.13 && cp -r $W/src/cpython/Include/* $P/py/include/python3.13/ && cp $PY/pyconfig.h $P/py/include/python3.13/
}
fcconf() {
  local OFF="" m
  for m in ADDONMGR BIM CAM DRAFT DRAWING FEM FEM_NETGEN FLAT_MESH HELP IDF IMPORT INSPECTION JTREADER MATERIAL_EXTERNAL MEASURE MESH \
    MESH_PART OPENSCAD PLOT POINTS REVERSEENGINEERING ROBOT SHOW START SURFACE TECHDRAW TEST TUX WEB VR CLOUD SANDBOX TEMPLATE; do OFF="$OFF -DBUILD_$m=OFF"; done
  emcmake cmake -S $W/src/freecad -B $W/b/fc -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PROJECT_INCLUDE_BEFORE="$HERE/force-static.cmake" \
    -DCMAKE_FIND_ROOT_PATH="$Q;$P" -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
    -DCMAKE_PREFIX_PATH="$Q;$P" -DQt6_DIR=$Q/lib/cmake/Qt6 -DQT_HOST_PATH=$W/qt/$QT/gcc_64 -DFREECAD_QT_VERSION=6 -DBUILD_GUI=OFF $OFF \
    -DBUILD_PART=ON -DBUILD_PART_DESIGN=ON -DBUILD_SKETCHER=ON -DBUILD_MATERIAL=ON -DBUILD_ASSEMBLY=ON -DBUILD_SPREADSHEET=ON \
    -DPython3_EXECUTABLE=$W/src/cpython/bh/python -DPython3_INCLUDE_DIR=$P/py/include/python3.13 -DPython3_LIBRARY=$PY/libpython3.13.a \
    -DBoost_USE_STATIC_RUNTIME=ON -DBoost_USE_STATIC_LIBS=ON -DBoost_DIR=$(dirname $(find $P -name BoostConfig.cmake | head -1)) \
    -DOpenCASCADE_DIR=$(dirname $(find $P -name OpenCASCADEConfig.cmake | head -1)) -DXercesC_INCLUDE_DIR=$P/include -DXercesC_LIBRARY=$P/lib/libxerces-c.a \
    -Dyaml-cpp_DIR=$(dirname $(find $P -name yaml-cpp-config.cmake | head -1)) -DEIGEN3_INCLUDE_DIR=$P/include -DICU_INCLUDE_DIR=$SYS/include \
    -DICU_UC_LIBRARY_RELEASE=$EL/libicu_common.a -DICU_I18N_LIBRARY_RELEASE=$EL/libicu_i18n.a -DICU_DATA_LIBRARY_RELEASE=$EL/libicu_stubdata.a \
    -DZLIB_INCLUDE_DIR=$SYS/include -DZLIB_LIBRARY=$EL/libz.a -DBUILD_DYNAMIC_LINK_PYTHON=OFF -DFREECAD_USE_PCH=OFF -DENABLE_DEVELOPER_TESTS=OFF \
    -DFREECAD_CHECK_PIVY=OFF -DFREECAD_USE_FREETYPE=OFF -DINSTALL_TO_SITEPACKAGES=OFF -DFREECAD_USE_PYBIND11=OFF -DCMAKE_INSTALL_PREFIX=$W/fcinst \
    -DCMAKE_CXX_FLAGS="-fwasm-exceptions -DEIGEN_DONT_VECTORIZE -DBOOST_STACKTRACE_USE_NOOP" -DCMAKE_STRIP=/bin/true
}
fcbuild() { # the libraries; FreeCAD's own executable links below, as one program with everything it loads
  ninja -C $W/b/fc -k 0 -j$J || true
  test -f $W/b/fc/src/Mod/PartDesign/App/_PartDesign.a
  mkdir -p $W/b/fc/bin && touch $W/b/fc/bin/FreeCADCmd.js && cmake --install $W/b/fc > /dev/null
}
stage() { # the in-memory file system: Python's stdlib (compiled, without tests and Tk) at its compiled-in prefix, FreeCAD's home at /freecad
  rm -rf $S && mkdir -p $S/usr/local/lib $S/freecad/bin $S/freecad/share
  rsync -a --exclude __pycache__ --exclude test --exclude idlelib --exclude tkinter --exclude turtledemo --exclude ensurepip $W/src/cpython/Lib/ $S/usr/local/lib/python3.13/
  cp $PY/build/lib.emscripten-wasm32-3.13/_sysconfigdata*.py $S/usr/local/lib/python3.13/
  # (each file's path as the engine sees it, not the stage's: the same .data from any WORK)
  $W/src/cpython/bh/python -m compileall -q -j $J --invalidation-mode unchecked-hash -s $S -p / $S/usr/local/lib/python3.13 > /dev/null || true
  cp -r $W/fcinst/Mod $W/fcinst/Ext $S/freecad/ && cp -r $W/fcinst/share/Mod $S/freecad/share/ && echo placeholder > $S/freecad/bin/FreeCADCmd
}
step fcsrc fcsrc && step fcconf fcconf && step fcbuild fcbuild && step stage stage || exit 1

link() { # FreeCADCmd's main, the long-lived entry (fcw_entry.cpp), the four C++ modules registered as Python built-ins, every library,
  # the file system preloaded. Loads in a page, a Worker and Node (the engine's test).
  rm -rf $W/link && mkdir -p $W/link/libs
  cd $W/link
  em++ -O2 -fwasm-exceptions -I$P/py/include/python3.13 -c "$HERE/fcw_inittab.cpp" -o inittab.o
  local main; main=$(cd $W/b/fc && find . -name MainCmd.cpp.o | head -1) # the entry compiles with the flags of FreeCAD's own main
  (cd $W/b/fc && ninja -t commands ${main#./} | tail -1 | sed -E "s# -MD##; s# -M[TF] [^ ]+##g; s# -o [^ ]+# -o $W/link/entry.o#; s# -c [^ ]+# -c \"$HERE/fcw_entry.cpp\"#" | bash -e)
  local i=0 a
  for a in $(find $W/b/fc -path '*CMakeFiles*' -prune -o \( -name '*.a' -o -name '*.so' \) -print); do i=$((i+1)); cp $a libs/fc$i-$(basename $a .so | sed 's/\.a$//').a; done
  em++ -O2 -fwasm-exceptions -o FreeCADHeadless.js $W/b/fc/$main entry.o inittab.o \
    -Wl,--start-group libs/*.a $P/lib/libTK*.a $P/lib/libboost_*.a $P/lib/libxerces-c.a $P/lib/libyaml-cpp.a $QW/lib/libQt6Core.a $QW/lib/libQt6Xml.a \
    $QW/lib/libQt6Network.a $QW/lib/libQt6Concurrent.a $QW/lib/libQt6BundledPcre2.a $PY/libpython3.13.a $(find $PY/Modules -name '*.a' | tr '\n' ' ') \
    $EL/libicu_common.a $EL/libicu_i18n.a $EL/libicu_stubdata.a $EL/libfreetype*.a -Wl,--end-group \
    -sUSE_ZLIB=1 -sUSE_BZIP2=1 -sUSE_SQLITE3=1 -lembind -sALLOW_MEMORY_GROWTH=1 -sINITIAL_MEMORY=128MB -sMAXIMUM_MEMORY=2GB -sSTACK_SIZE=16MB \
    -sENVIRONMENT=web,worker,node -sMODULARIZE=1 -sEXPORT_ES6=1 -sEXPORT_NAME=FreeCADHeadless -sEXPORTED_FUNCTIONS=_main,_fcw_start,_fcw_run \
    -sEXPORTED_RUNTIME_METHODS=FS,callMain,ENV,ccall \
    -sINVOKE_RUN=0 -sEXIT_RUNTIME=0 -sFORCE_FILESYSTEM=1 --preload-file $S/usr@/usr --preload-file $S/freecad@/freecad
}
manifest() { # the build's facts (build.json) made beside the link, the files and it put in <out> one by one, then published there
  # (publish.py): each file at a path of its own digest, never written again, and manifest.json naming them renamed into place last, so
  # a server reading <out> meanwhile serves one whole build; two generations kept (LICENSES.md, "Release": the served folder is
  # published from a staging one)
  cd $W/link
  python3 - "$FREECAD" "$FREECAD_COMMIT" "$OCCT" "$EMSCRIPTEN" "$QT" <<'EOF'
import hashlib, json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
names = ['FreeCADHeadless.js', 'FreeCADHeadless.wasm', 'FreeCADHeadless.data']
def facts(n):
    raw = open(n, 'rb').read()
    br = subprocess.run(['brotli', '-q', '11', '-c', n], capture_output=True, check=True).stdout
    return n, {'bytes': len(raw), 'sha256': hashlib.sha256(raw).hexdigest(), 'brotli_bytes': len(br)}
with ThreadPoolExecutor(3) as pool:
    files = dict(pool.map(facts, names))
v = sys.argv[1:]
json.dump({'freecad': v[0], 'freecad_commit': v[1], 'occt': v[2], 'emsdk': v[3], 'qt': v[4], 'files': files,
           'brotli_total': sum(f['brotli_bytes'] for f in files.values())}, open('build.json', 'w'), indent=1)
EOF
  local f
  # every file copied first, then each renamed into place: a copy that fails (a full disk) leaves the build before
  for f in FreeCADHeadless.js FreeCADHeadless.wasm FreeCADHeadless.data build.json; do cp "$f" "$OUT/.$f.part"; done
  for f in FreeCADHeadless.js FreeCADHeadless.wasm FreeCADHeadless.data build.json; do mv "$OUT/.$f.part" "$OUT/$f"; done
  # (with compute/design/py's Python, which the worker runs; the Dockerfile publishes in a stage of its own, and publish.py runs again
  # with a newer tree when that Python changes)
  if [ -f "$HERE/publish.py" ] && [ -d "$HERE/../compute/design/py" ]; then python3 "$HERE/publish.py" "$OUT" "$OUT/build.json" "$HERE/../compute/design/py"; fi
}
step_always() { rm -f $W/stamps/$1; step "$@"; }
step_always link link && step_always manifest manifest
