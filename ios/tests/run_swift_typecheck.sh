#!/usr/bin/env bash
# Compile-check iOS ObjC protocol/node sources and Swift view-model/root view
# against the iPhone Simulator SDK without building an app bundle.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
TARGET="arm64-apple-ios18.0-simulator"

xcrun --sdk iphonesimulator clang -fsyntax-only -fobjc-arc -fmodules \
  -target "$TARGET" -isysroot "$SDK" \
  "$ROOT/ios/DalaBinaryProtocol.m" \
  "$ROOT/ios/DalaNode.m"

xcrun --sdk iphonesimulator swiftc -typecheck -target "$TARGET" -sdk "$SDK" \
  -import-objc-header "$ROOT/ios/DalaDemo-Bridging-Header.h" \
  "$ROOT/ios/DalaViewModel.swift" \
  "$ROOT/ios/DalaRootView.swift"

echo "iOS ObjC/Swift typecheck passed"
