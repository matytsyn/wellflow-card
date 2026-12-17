#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
architectures=("$(uname -m)")
if [[ "${1:-}" == --universal ]]; then
    architectures=(arm64 x86_64)
    shift
fi
if (( $# > 1 )) || [[ "${1:-}" == -* ]]; then
    printf 'Использование: %s [--universal] [каталог сборки]\n' "$0" >&2
    exit 2
fi
destination="${1:-$PWD/dist}"
mkdir -p "$destination"
destination="$(cd "$destination" && pwd)"
staging="$(mktemp -d "$destination/.wellflow-build.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

compile() {
    local executable="$1"
    shift
    local architecture slice
    local slices=()
    for architecture in "${architectures[@]}"; do
        slice="$executable.$architecture"
        /usr/bin/xcrun --sdk macosx swiftc -swift-version 5 -O \
            -target "$architecture-apple-macosx14.0" -o "$slice" "$@"
        slices+=("$slice")
    done
    if (( ${#slices[@]} == 1 )); then
        mv "${slices[0]}" "$executable"
    else
        /usr/bin/xcrun lipo -create "${slices[@]}" -output "$executable"
        rm "${slices[@]}"
    fi
}

app="$staging/Wellflow.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
compile "$contents/MacOS/WellflowWidget" Shared/*.swift App/*.swift
cp App/Info.plist "$contents/Info.plist"
cp Resources/Inter-*.ttf Resources/Inter-OFL.txt Resources/WellflowLogo.png Resources/WellflowMark.png Resources/AppIcon.icns "$contents/Resources/"
extension="$contents/PlugIns/WellflowBalance.appex"
mkdir -p "$extension/Contents/MacOS" "$extension/Contents/Resources"
compile "$extension/Contents/MacOS/WellflowBalance" -application-extension \
    Shared/Brand.swift Shared/WidgetSnapshot.swift Widget/WellflowWidget.swift
cp Widget/Info.plist "$extension/Contents/Info.plist"
cp Resources/Inter-*.ttf Resources/Inter-OFL.txt Resources/WellflowMark.png "$extension/Contents/Resources/"
/usr/bin/codesign --force --sign - --entitlements Widget/Widget.entitlements "$extension"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
final="$destination/Wellflow.app"
if [[ -e "$final" ]]; then
    mv "$final" "$staging/Previous.app"
fi
if ! mv "$app" "$final"; then
    if [[ -e "$staging/Previous.app" ]]; then mv "$staging/Previous.app" "$final"; fi
    exit 1
fi
printf '%s\n' "$final"
