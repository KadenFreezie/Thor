#!/bin/bash
# Collects the source of the LGPL libraries inside Thor, at the exact versions Thor uses, into build/sources.
# The LGPL asks for it to be offered next to the app. .github/workflows/sources.yml publishes it.
set -euo pipefail
cd "$(dirname "$0")/.."
vlckit=$(sed -n "s/.*'TVVLCKit', '\([0-9.]*\)'.*/\1/p" Podfile)
ffmpeg=$(sed -n 's/.*FFmpegBuild-SPM", exact: "\([0-9.]*\)".*/\1/p' Packages/AetherEngine/Package.swift)
[ -n "$vlckit" ] && [ -n "$ffmpeg" ] || { echo "error: the versions of VLCKit and FFmpegBuild couldn't be read"; exit 1; }
tag="sources-vlckit-$vlckit-ffmpegbuild-$ffmpeg"
[ "${1:-}" != --tag ] || { echo "$tag"; exit 0; }

root=$PWD out=$PWD/build/sources work=$PWD/build/sources-work
rm -rf "$out" "$work"
mkdir -p "$out" "$work"
cd "$work"

# VLCKit, the VLC it is made from with VLCKit's own changes, and the libraries VLC downloads while it is built.
git clone -q --depth 1 -b "$vlckit" https://github.com/videolan/vlckit
hash=$(sed -n 's/^TESTEDHASH="\([0-9a-f]*\)".*/\1/p' vlckit/buildMobileVLCKit.sh)
git clone -q --filter=blob:none -b 3.0.x --single-branch https://github.com/videolan/vlc
git -C vlc checkout -q "$hash"
for patch in vlckit/libvlc/patches/*.patch; do git -C vlc apply --index --whitespace=nowarn "$PWD/$patch"; done
git -C vlckit archive --format=tar --prefix="VLCKit-$vlckit/" HEAD | xz -T0 -6 > "$out/VLCKit-$vlckit.tar.xz"
git -C vlc archive --format=tar --prefix="vlc-for-VLCKit-$vlckit/" "$(git -C vlc write-tree)" | xz -T0 -6 > "$out/vlc-for-VLCKit-$vlckit.tar.xz"
# VLC's script asks a Mac tool for the version of the SDK. Here it only has to choose the same libraries.
mkdir -p tools vlc/contrib/tvos
printf '#!/bin/sh\ncase "$*" in *version*) echo 26.2 ;; *path*) echo / ;; *) echo cc ;; esac\n' > tools/xcrun
chmod +x tools/xcrun
export PATH="$work/tools:$PATH" SDKROOT=/
# The same choice of libraries as in buildMobileVLCKit.sh.
options=$(sed -n '/\.\.\/bootstrap --build/,/--enable-taglib/p' vlckit/buildMobileVLCKit.sh | grep -oE -- '--(en|dis)able-[A-Za-z0-9_-]+' | sort -u)
(
  cd vlc/contrib/tvos
  # shellcheck disable=SC2086
  USE_FFMPEG=1 ../bootstrap --build=x86_64-apple-darwin --host=aarch64-apple-darwin $options
  # Servers have bad moments. What is already there isn't fetched again.
  for try in 1 2 3; do
    make -k fetch -j4 > "$work/fetch.log" 2>&1 && break
    [ $try != 3 ] || { grep -iE 'error|\*\*\*' "$work/fetch.log" | head -40; tail -30 "$work/fetch.log"; exit 1; }
  done
)
ls -la vlc/contrib/tarballs
tar -C vlc/contrib -cf "$out/libraries-for-VLCKit-$vlckit.tar" --exclude='*.git' tarballs

# FFmpeg and libzvbi as AetherEngine uses them: the originals, and the script and patches that change them.
git clone -q --depth 1 --filter=blob:none --no-checkout -b "$ffmpeg" https://github.com/superuser404notfound/FFmpegBuild
git -C FFmpegBuild checkout -q HEAD -- build.sh patches LICENSE LICENSES README.md Package.swift BUILD-INFO.txt Scripts
tar -cJf "$out/FFmpegBuild-$ffmpeg.tar.xz" --exclude=.git FFmpegBuild
for pair in "FFmpeg FFmpeg/FFmpeg" "libzvbi zapping-vbi/zvbi"; do
  read -r name repo <<< "$pair"
  version=$(awk -v n="$name" '$1 == n { print $2; exit }' FFmpegBuild/BUILD-INFO.txt)
  [ -n "$version" ] || { echo "error: no version of $name"; exit 1; }
  curl -fsSL --retry 3 -o "$out/$name-$version.tar.gz" "https://github.com/$repo/archive/refs/tags/$version.tar.gz"
done

# The notices of everything inside VLCKit. Licenses/VLCKit-libraries.txt is made from them.
python3 "$root/tools/notices.py" vlc/contrib/tarballs > "$out/VLCKit-notices.txt"
cd "$out"
rm -rf "$work"
sha256sum -- * > SHA256SUMS
ls -la
