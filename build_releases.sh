#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export THEOS="${THEOS:-$HOME/theos}"
mkdir -p packages

make clean
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_ARCH=iphoneos-arm64

make clean
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME= THEOS_PACKAGE_ARCH=iphoneos-arm

ls -lh packages/*.deb
