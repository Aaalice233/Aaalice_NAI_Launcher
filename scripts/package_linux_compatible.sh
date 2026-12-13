#!/usr/bin/env bash
set -euo pipefail

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ $# -ne 3 || ! $1 =~ ^(deb|appimage|rpm)$ ]]; then
    printf 'Usage: %s {deb|appimage|rpm} BUNDLE_DIR OUTPUT_DIR\n' "$0" >&2
    exit 2
fi
format="$1"
bundle="$(realpath -- "$2")"
mkdir -p -- "$3" "$root/tool/.tmp"
output="$(realpath -- "$3")"
version="$(sed -nE 's/^version: ([0-9]+\.[0-9]+\.[0-9]+)([+-].*)?$/\1/p' "$root/pubspec.yaml")"
[[ $(uname -m) == x86_64 && -n $version && -x $bundle/nai_launcher &&
    -x $bundle/nai_launcher_mcp && -d $bundle/data && -d $bundle/lib ]] || {
    printf 'Expected an x86_64 release bundle with the MCP CLI and a valid pubspec version.\n' >&2
    exit 1
}

workspace="$(mktemp -d "$root/tool/.tmp/linux-package.XXXXXX")"
trap 'rm -rf -- "$workspace"' EXIT
stage="$workspace/stage"
desktop="$root/packaging/arch/nai-launcher.desktop"
icons="$root/macos/Runner/Assets.xcassets/AppIcon.appiconset"

stage_icons() {
    local size
    for size in 16 32 64 128 256 512; do
        install -Dm644 -- "$icons/app_icon_$size.png" \
            "$stage/usr/share/icons/hicolor/${size}x${size}/apps/nai-launcher.png"
    done
}

stage_bundle() {
    install -d -- "$1"
    cp -a -- "$bundle/." "$1/"
}

stage_licenses() {
    install -Dm644 -- "$root/LICENSE" "$1/LICENSE"
    install -Dm644 -- "$root/THIRD_PARTY_NOTICES.md" "$1/THIRD_PARTY_NOTICES.md"
    cp -a -- "$root/licenses/fonts" "$1/"
}

stage_native() {
    desktop-file-validate "$desktop"
    stage_bundle "$stage/opt/nai-launcher"
    install -Dm755 -- "$root/packaging/arch/nai-launcher" "$stage/usr/bin/nai-launcher"
    install -Dm755 -- "$root/packaging/arch/nai-launcher-mcp" "$stage/usr/bin/nai-launcher-mcp"
    install -Dm644 -- "$desktop" "$stage/usr/share/applications/com.aaalice.nai_launcher.desktop"
    stage_icons
}

case "$format" in
    deb)
        stage_native
        stage_licenses "$stage/usr/share/doc/nai-launcher"
        mv -- "$stage/usr/share/doc/nai-launcher/LICENSE" "$stage/usr/share/doc/nai-launcher/copyright"
        mkdir -- "$stage/DEBIAN"
        installed_size="$(du -sk -- "$stage" | cut -f1)"
        sed -e "s/@VERSION@/$version/g" -e "s/@INSTALLED_SIZE@/$installed_size/g" \
            "$root/packaging/debian/control.in" > "$stage/DEBIAN/control"
        artifact="nai-launcher_${version}-5_amd64.deb"
        dpkg-deb --root-owner-group --build "$stage" "$workspace/$artifact"
        ;;
    appimage)
        : "${APPIMAGETOOL:=appimagetool}"
        : "${APPIMAGE_RUNTIME:?Set APPIMAGE_RUNTIME to a verified x86_64 type-2 runtime file}"
        stage_bundle "$stage/usr/lib/nai-launcher"
        stage_licenses "$stage/usr/share/licenses/nai-launcher"
        install -Dm755 -- "$root/packaging/appimage/AppRun" "$stage/AppRun"
        sed 's@^Exec=/usr/bin/nai-launcher$@Exec=nai-launcher@' "$desktop" > "$stage/nai-launcher.desktop"
        stage_icons
        install -Dm644 -- "$icons/app_icon_512.png" "$stage/nai-launcher.png"
        ln -s nai-launcher.png "$stage/.DirIcon"
        install -d "$stage/usr/bin"
        ln -s ../../AppRun "$stage/usr/bin/nai-launcher"
        desktop-file-validate "$stage/nai-launcher.desktop"
        artifact="NAI_Launcher-${version}-5-x86_64.AppImage"
        ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$APPIMAGETOOL" \
            --no-appstream --runtime-file "$APPIMAGE_RUNTIME" "$stage" "$workspace/$artifact"
        chmod +x -- "$workspace/$artifact"
        ;;
    rpm)
        stage_native
        stage_licenses "$stage/usr/share/licenses/nai-launcher"
        mkdir -p -- "$workspace/rpmbuild/SOURCES"
        tar --owner=0 --group=0 -cf "$workspace/rpmbuild/SOURCES/nai-launcher-payload.tar" -C "$stage" .
        rpmbuild -bb --define "_topdir $workspace/rpmbuild" --define "launcher_version $version" \
            "$root/packaging/rpm/nai-launcher.spec"
        packages=("$workspace"/rpmbuild/RPMS/x86_64/nai-launcher-*.x86_64.rpm)
        [[ ${#packages[@]} == 1 && -f ${packages[0]} ]]
        artifact="${packages[0]##*/}"
        mv -- "${packages[0]}" "$workspace/$artifact"
        ;;
esac

(cd -- "$workspace" && sha256sum -- "$artifact" > "$artifact.sha256")
mv -- "$workspace/$artifact" "$workspace/$artifact.sha256" "$output/"
printf 'Linux package: %s\n' "$output/$artifact"
