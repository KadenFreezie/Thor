#!/bin/bash
# Compiles ThorEngine and puts it into build/engine, with everything it needs at run time. Has to come before `xcodegen generate`.
# For the simulator: tools/engine.sh 'generic/platform=tvOS Simulator' ARCHS=arm64
set -euo pipefail
cd "$(dirname "$0")/.."
destination=${1:-generic/platform=tvOS}
[ $# -eq 0 ] || shift
work=build/engine-work
rm -rf build/engine "$work"
mkdir -p build/engine

xcodegen generate --spec Engine/project.yml
if ! xcodebuild build -project Engine/ThorEngine.xcodeproj -scheme ThorEngine -configuration Release \
    -destination "$destination" -derivedDataPath "$work" CODE_SIGNING_ALLOWED=NO "$@" > build/engine.log 2>&1; then
  grep -E 'error:' build/engine.log | sort -u | head -60 || true
  tail -40 build/engine.log
  exit 1
fi

products=$(echo "$work"/Build/Products/Release-appletv*)
ls "$products"
cp -R "$products"/*.framework "$products"/AetherEngine_AetherEngine.bundle build/engine/
# Thor reads the framework's public face, which mentions none of the libraries behind it. The compiled form would ask for them.
find build/engine/ThorEngine.framework -name '*.swiftmodule' -type f -delete

# Without any one of these the app closes at the start, so say it here and not on the Apple TV.
for name in ThorEngine AetherLib{avcodec,avfilter,avformat,avutil,dav1d,swresample,swscale,zimg,zvbi}; do
  [ -f "build/engine/$name.framework/$name" ] || { echo "error: $name is missing"; exit 1; }
done
[ -n "$(find build/engine/ThorEngine.framework -name '*.swiftinterface')" ] || { echo "error: ThorEngine has no public interface"; exit 1; }
rm -rf "$work"
du -sh build/engine
