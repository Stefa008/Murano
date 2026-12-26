#!/bin/sh
# Tests, then builds build/Murano.app for Intel and Apple Silicon. Needs only the Xcode Command Line Tools.
# Liquid Glass requires building with the macOS 26 SDK or later.
set -eu
cd "$(dirname "$0")"
rm -rf build
mkdir -p build/Murano.app/Contents/MacOS build/Murano.app/Contents/Resources

swiftc -swift-version 5 Sources/Address.swift Sources/Library.swift Sources/Release.swift Sources/Bookmarks.swift Tests/main.swift -o build/tests
build/tests

compile() { swiftc -O -swift-version 5 -target "$1-apple-macosx11.3" Sources/*.swift -o "build/Murano-$1"; }
compile arm64 & arm=$!
compile x86_64
wait $arm
lipo -create build/Murano-arm64 build/Murano-x86_64 -output build/Murano.app/Contents/MacOS/Murano
strip -x build/Murano.app/Contents/MacOS/Murano
cp Info.plist build/Murano.app/Contents/
cp Icons/*.icns build/Murano.app/Contents/Resources/
cp -R Languages/*.lproj build/Murano.app/Contents/Resources/
codesign --force --sign - build/Murano.app
rm build/tests build/Murano-*
du -sh build/Murano.app

# Disk image to hand out, with the usual "drag to Applications" shortcut.
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
mkdir build/dmg
cp -R build/Murano.app build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname Murano -srcfolder build/dmg -format UDZO "build/Murano-$version.dmg"
rm -r build/dmg
ls -lh build/*.dmg
