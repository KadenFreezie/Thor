#!/bin/bash
# Compiles ThorEngine and puts it into build/engine, with everything it needs at run time. Has to come before `xcodegen generate`.
# For the simulator: tools/engine.sh 'generic/platform=tvOS Simulator' ARCHS=arm64
set -euo pipefail
cd "$(dirname "$0")/.."
destination=${1:-generic/platform=tvOS}
[ $# -eq 0 ] || shift
# For iPhone and iPad: tools/engine.sh 'generic/platform=iOS', into build/engine-phone.
case $destination in
  *iOS*) spec=Phone/engine.yml project=Phone/ThorEnginePhone.xcodeproj out=build/engine-phone sdk=iphone ;;
  *) spec=Engine/project.yml project=Engine/ThorEngine.xcodeproj out=build/engine sdk=appletv ;;
esac
work=$out-work
rm -rf "$out" "$work"
mkdir -p "$out"

xcodegen generate --spec "$spec"
if ! xcodebuild build -project "$project" -scheme ThorEngine -configuration Release \
    -destination "$destination" -derivedDataPath "$work" CODE_SIGNING_ALLOWED=NO "$@" > "$out.log" 2>&1; then
  grep -E 'error:' "$out.log" | sort -u | head -60 || true
  tail -40 "$out.log"
  exit 1
fi

products=$(echo "$work"/Build/Products/Release-$sdk*)
ls "$products"
cp -R "$products"/*.framework "$products"/AetherEngine_AetherEngine.bundle "$out"/
# Thor reads the framework's public face, which mentions none of the libraries behind it. The compiled form would ask for them.
find "$out"/ThorEngine.framework -name '*.swiftmodule' -type f -delete

# Without any one of these the app closes at the start, so say it here and not on the Apple TV.
for name in ThorEngine AetherLib{avcodec,avfilter,avformat,avutil,dav1d,swresample,swscale,zimg,zvbi}; do
  [ -f "$out/$name.framework/$name" ] || { echo "error: $name is missing"; exit 1; }
done
[ -n "$(find "$out"/ThorEngine.framework -name '*.swiftinterface')" ] || { echo "error: ThorEngine has no public interface"; exit 1; }
rm -rf "$work"
du -sh "$out"
