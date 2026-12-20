#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p AWDL.app/Contents/MacOS
plutil -lint Info.plist
cp Info.plist AWDL.app/Contents/
clang -Os -Wall -fobjc-arc -framework Cocoa -framework Security -framework SystemConfiguration AWDL.m -o AWDL.app/Contents/MacOS/AWDL
mkdir -p AWDL.app/Contents/Resources
cp AWDL.icns AWDL.app/Contents/Resources/
codesign --force --sign - AWDL.app
codesign --verify --strict AWDL.app
