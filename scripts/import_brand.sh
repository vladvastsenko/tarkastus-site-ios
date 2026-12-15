#!/bin/bash
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
base='https://raw.githubusercontent.com/vladvastsenko/tarkastussite/26a8b112d5a3799a9b61a1571f835ba30e4e77d9/app/src/main/res/drawable-nodpi'
curl -fsSL "$base/site_launcher_art.webp" -o "$tmp/icon.webp"
curl -fsSL "$base/sitewelcome.png" -o "$tmp/welcome.png"
test "$(git hash-object "$tmp/icon.webp")" = '0c6397b8aee652d7b12a57a2c48aeb9daa6a80de'
test "$(git hash-object "$tmp/welcome.png")" = '43d404711d7f14e74ca7aa221dabe1719685352a'
sips -s format png "$tmp/icon.webp" --out "$tmp/icon.png" >/dev/null
assets="TarkastusSite/Assets.xcassets"
mkdir -p "$assets/AppIcon.appiconset" "$assets/SiteHeaderIcon.imageset" "$assets/SiteWelcome.imageset"
swift scripts/opaque_icon.swift "$tmp/icon.png" "$assets/AppIcon.appiconset/AppIcon.png"
cp "$tmp/icon.png" "$assets/SiteHeaderIcon.imageset/icon.png"
cp "$tmp/welcome.png" "$assets/SiteWelcome.imageset/welcome.png"
printf '%s\n' '{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$assets/AppIcon.appiconset/Contents.json"
printf '%s\n' '{"images":[{"filename":"icon.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}' > "$assets/SiteHeaderIcon.imageset/Contents.json"
printf '%s\n' '{"images":[{"filename":"welcome.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}' > "$assets/SiteWelcome.imageset/Contents.json"
printf '%s\n' '{"info":{"author":"xcode","version":1}}' > "$assets/Contents.json"
