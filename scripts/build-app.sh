#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd -- "$project_dir"

build_dir="$project_dir/.build"
app_path="$build_dir/Pixel Me.app"
bundle_id="io.github.ollieroberts.pixel-me"

mkdir -p "$build_dir"
if [[ "${1:-}" != --locked ]]; then
    exec /usr/bin/lockf -k "$build_dir/pixel-me-package.lock" /bin/bash "$project_dir/scripts/build-app.sh" --locked
fi

/usr/bin/xcrun swift build --configuration release --product PixelMe >&2
binary_dir="$(/usr/bin/xcrun swift build --configuration release --show-bin-path)"

staging_dir="$(mktemp -d "$build_dir/.pixel-me.XXXXXX")"
staged_app="$staging_dir/Pixel Me.app"
previous_app="$staging_dir/Previous.app"

cleanup() {
    if [[ -d "$previous_app" && ! -e "$app_path" ]]; then
        if ! mv "$previous_app" "$app_path"; then
            printf 'Previous app bundle is at %s\n' "$previous_app" >&2
            return
        fi
    fi
    rm -rf -- "$staging_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
install -m 755 "$binary_dir/PixelMe" "$staged_app/Contents/MacOS/PixelMe"
install -m 644 Packaging/Info.plist "$staged_app/Contents/Info.plist"

iconset="$staging_dir/AppIcon.iconset"
/usr/bin/xcrun swift Packaging/AppIcon.swift "$iconset" >&2
/usr/bin/iconutil --convert icns --output "$staged_app/Contents/Resources/AppIcon.icns" "$iconset" >&2

/usr/bin/codesign --force --sign - --entitlements Packaging/PixelMe.entitlements "$staged_app" >&2
/usr/bin/codesign --verify --strict "$staged_app" >&2

if [[ -e "$app_path" || -L "$app_path" ]]; then
    if [[ -L "$app_path" ]] || ! /usr/bin/plutil -extract CFBundleIdentifier raw -expect string \
        "$app_path/Contents/Info.plist" 2>/dev/null | /usr/bin/grep -Fxq "$bundle_id"; then
        printf 'Refusing to replace an unrelated bundle at %s\n' "$app_path" >&2
        exit 1
    fi
    mv "$app_path" "$previous_app"
fi
mv "$staged_app" "$app_path"
printf '%s\n' "$app_path"
