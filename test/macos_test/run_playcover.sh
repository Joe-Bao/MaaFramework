#!/bin/bash
# Run from the source checkout or the standalone source archive.
set -euo pipefail
cd "$(dirname "$0")/../.."
arch=$(uname -m)
triplet=$arch
if [[ "$arch" == x86_64 ]]; then triplet=x64; fi
mkdir -p results
exec > >(tee "results/${2:-sck}-$(date +%Y%m%d-%H%M%S).log") 2>&1
sw_vers
if [[ ! -f source/MaaUtils/MaaUtils.cmake ]]; then
    git submodule update --init source/MaaUtils
fi
python3 tools/maadeps-download.py "$triplet-osx"
cmake --preset NinjaMulti -DMAADEPS_TRIPLET="maa-$triplet-osx" \
    -DCMAKE_OSX_SYSROOT=macosx -DCMAKE_OSX_ARCHITECTURES="$arch" \
    -DMAA_HASH_VERSION="playcover-sck-${GITHUB_SHA:-local}" -DWITH_PLAYCOVER_CONTROLLER=ON \
    -DWITH_BROWSER_CONTROLLER=OFF -DWITH_IOS_CONTROLLER=OFF -DWITH_ADB_CONTROLLER=OFF \
    -DWITH_MAA_AGENT=OFF -DWITH_IPC_CONTROLLER=OFF -DWITH_MACOS_CONTROLLER=OFF
cmake --build build --config Release -j 4
cmake --install build --config Release --prefix "$PWD/install"
xcrun clang++ -std=c++20 -Iinstall/include test/macos_test/PlayCoverTest.cpp \
    -Linstall/bin -lMaaFramework -Wl,-rpath,@executable_path -o install/bin/playcover_test
if [[ ${1:-} == --build-only ]]; then exit 0; fi
cd results
../install/bin/playcover_test "${1:-127.0.0.1:1717}" "${2:-sck}"
