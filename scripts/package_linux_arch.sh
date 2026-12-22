#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ $# -ne 0 && $# -ne 3 && $# -ne 4 ]]; then
  printf 'Usage: %s [BUNDLE_DIR OUTPUT_DIR GLIBC_MIN [CLEAN_ARCH_ROOTFS]]\n' "$0" >&2
  exit 2
fi
bundle="${1:-$root/build/linux/x64/release/bundle}"
output="${2:-$root/tool/.tmp/linux-arch-dist}"
if [[ $# -eq 4 ]]; then
  arch_root="$(realpath -e -- "$4")"
  [[ $arch_root != / && -x $arch_root/usr/bin/makepkg ]] || {
    echo 'Expected a clean Arch root filesystem with makepkg.' >&2
    exit 2
  }
fi

[[ $(uname -m) == x86_64 ]] || { echo '目前仅支持 x86_64。' >&2; exit 1; }
for command in python makepkg zstd desktop-file-validate readelf; do
  command -v "$command" >/dev/null || { echo "缺少打包工具：$command" >&2; exit 1; }
done
[[ -x $bundle/nai_launcher && -x $bundle/nai_launcher_mcp &&
   -f $bundle/lib/libapp.so && -f $bundle/data/icudtl.dat ]] || {
  echo '未找到完整的主程序和 MCP 可执行文件。' >&2
  exit 1
}

# Check the bundle, including the Dart CLI, independently of the packaging host.
required="$(LC_ALL=C readelf -VW "$bundle"/nai_launcher{,_mcp} "$bundle"/lib/*.so* |
  sed -nE 's/.*Name: GLIBC_([0-9.]+) .*/\1/p' | sort -Vu | tail -n1)"
glibc_version="${3:-$required}"
if [[ ! $required =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ||
      ! $glibc_version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] ||
   ! printf '%s\n' "$required" "$glibc_version" | sort -VC; then
  printf 'Invalid glibc minimum %s (bundle requires %s)\n' "$glibc_version" "$required" >&2
  exit 2
fi

mkdir -p -- "$output" "$root/tool/.tmp"
output="$(realpath -- "$output")"
recipe="$(mktemp -d "$root/tool/.tmp/arch-package.XXXXXX")"
trap 'rm -rf -- "$recipe"' EXIT
cp -- "$root/packaging/arch/"* "$recipe/"
cp -- "$root/LICENSE" "$root/THIRD_PARTY_NOTICES.md" "$recipe/"
mkdir "$recipe/icons"
cp -- "$root"/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{16,32,64,128,256,512}.png "$recipe/icons/"
version="$(python -c 'import pathlib,re,sys; print(re.search(r"^version:\s*(\d+\.\d+\.\d+)", pathlib.Path(sys.argv[1]).read_text(), re.M).group(1))' "$root/pubspec.yaml")"
payload="nai-launcher-$version-linux-x86_64.tar.zst"
tar --zstd --owner=0 --group=0 -cf "$recipe/$payload" \
  -C "$bundle" data lib nai_launcher nai_launcher_mcp -C "$root" licenses/fonts -C "$recipe" icons

cd -- "$recipe"
python - "$version" "$glibc_version" <<'PY'
from pathlib import Path
import hashlib
import sys

version, glibc_version = sys.argv[1:]
sources = [
    f'nai-launcher-{version}-linux-x86_64.tar.zst', 'LICENSE',
    'THIRD_PARTY_NOTICES.md', 'nai-launcher.desktop',
    'nai-launcher', 'nai-launcher-mcp',
]
hashes = '\n  '.join("'" + hashlib.sha256(Path(name).read_bytes()).hexdigest() + "'" for name in sources)
template = Path('PKGBUILD.in').read_text()
Path('PKGBUILD').write_text(template.replace('@VERSION@', version)
    .replace('@GLIBC@', glibc_version).replace('@SHA256SUMS@', hashes))
PY
bash -n PKGBUILD
desktop-file-validate nai-launcher.desktop
export PKGDEST="$recipe" PKGEXT=.pkg.tar.zst
makepkg --verifysource
if [[ -n ${arch_root:-} ]]; then
  # makepkg records the build paths and installed packages in .BUILDINFO.
  # Check runtime dependencies on the host, then pack offline in a clean root.
  makepkg --printsrcinfo > .SRCINFO
  mapfile -t dependencies < <(sed -n 's/^[[:space:]]*depends = //p' .SRCINFO)
  pacman -T -- "${dependencies[@]}"
  bwrap --unshare-all --die-with-parent --clearenv --ro-bind "$arch_root" / \
    --proc /proc --dev /dev --tmpfs /tmp --dir /tmp/home \
    --bind "$recipe" /tmp/pkg --chdir /tmp/pkg --setenv PATH /usr/bin \
    --setenv HOME /tmp/home --setenv LANG C.UTF-8 --setenv PKGDEST /tmp/pkg \
    --setenv PKGEXT "$PKGEXT" makepkg --nosign --nodeps
else
  makepkg --nosign
fi
package_file="$(makepkg --packagelist)"
name="${package_file##*/}"
pacman -Qp -- "$package_file"
sha256sum -- "$name" > SHA256SUMS
mv -- "$package_file" SHA256SUMS "$output/"
printf 'Arch package: %s/%s\n' "$output" "$name"
