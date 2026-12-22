#!/bin/sh
# Validate a local file or the public JSON feed with the exact parser and transport in the app.
set -eu
root=$(CDPATH= cd -P "$(dirname "$0")/.." && pwd)
temp=$(mktemp -d "${TMPDIR:-/tmp}/NAUS-Display.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
trap 'exit 1' HUP INT TERM
cat > "$temp/Check.swift" <<'PROGRAM'
import Foundation
@main
struct Check {
    static func main() async {
        do {
            let argument = CommandLine.arguments[1]
            let bytes: Data
            if argument == "--remote" {
                bytes = try await DisplayTransport.fetch()
            } else {
                bytes = try DisplayTransport.readFile(URL(fileURLWithPath: argument))
            }
            let recipe = try DisplayRecipe.decode(bytes)
            print("OK    \(recipe.name)    v\(recipe.revision)    \(bytes.count) bytes")
            print("Start    \(recipe.startTab)")
            print("Tabs     \(recipe.tabs.joined(separator: " / "))")
            if CommandLine.arguments.count > 2 {
                guard let prior = Int(CommandLine.arguments[2]), prior >= 0, recipe.revision > prior else {
                    throw DisplayRecipe.Fault.stale
                }
            }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
PROGRAM
swiftc "$root"/NAUS/Core/*.swift "$temp/Check.swift" -o "$temp/validate"
if [ "$#" -eq 0 ]; then set -- "$root/Distribution/app-config/v1/demo.json"; fi
"$temp/validate" "$@"
