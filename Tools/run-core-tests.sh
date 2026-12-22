#!/bin/sh
# Exercise the app's actual Foundation-only workflow code without the iOS SDK.
set -eu
root=$(CDPATH= cd -P "$(dirname "$0")/.." && pwd)
temp=$(mktemp -d "${TMPDIR:-/tmp}/NAUS-Core.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$temp/Sources/NAUS" "$temp/Tests/NAUSTests"
for file in Models Sale StudioCatalog CareData WorkspaceData DisplayRecipe DisplayTransport Rehearsal; do
    cp "$root/NAUS/Core/$file.swift" "$temp/Sources/NAUS/"
done
cp "$root/NAUS/AppStore.swift" "$temp/Sources/NAUS/"
cp "$root/NAUS/ClipShared/DiningPlan.swift" "$temp/Sources/NAUS/"
# Linux has no Combine. Only the stored values are exercised in that environment.
cat > "$temp/Sources/NAUS/ObservationForTests.swift" <<'SHIM'
#if !canImport(Combine)
protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
#endif
SHIM
cp "$root/NAUSTests/"*.swift "$temp/Tests/NAUSTests/"
cat > "$temp/Package.swift" <<'MANIFEST'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NAUSWorkflow",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "NAUS"),
        .testTarget(name: "NAUSTests", dependencies: ["NAUS"])
    ]
)
MANIFEST
swift_driver=${SWIFT:-swift}
# Swift 6 runs both test frameworks by default. This suite uses only XCTest.
if "$swift_driver" test --help | grep -q -- '--disable-swift-testing'; then
    set -- --disable-swift-testing "$@"
fi
"$swift_driver" test --package-path "$temp" -j 2 "$@"
