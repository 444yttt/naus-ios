import Foundation
import XCTest
@testable import NAUS

final class DisplayRecipeTests: XCTestCase {
    private func expect<T>(_ fault: DisplayRecipe.Fault, _ operation: @autoclosure () throws -> T,
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try operation(), file: file, line: line) {
            XCTAssertEqual($0 as? DisplayRecipe.Fault, fault, file: file, line: line)
        }
    }

    private func payload(_ revision: Int) throws -> Data {
        var recipe = DisplayRecipe.pitch
        recipe.revision = revision
        return try recipe.exported()
    }

    private func withDisk(_ body: (DisplayDisk) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let disk = DisplayDisk(url: folder.appendingPathComponent("display.json"))
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(disk)
    }

    func testPresetRoundTripsPreserveNavigationAndPresentation() throws {
        for recipe in [DisplayRecipe.standard, .pitch, .review] {
            let decoded = try DisplayRecipe.decode(recipe.exported())
            XCTAssertEqual(decoded, recipe)
            XCTAssertEqual(Set(decoded.tabs), Set(["Residence", "Selection", "Collection", "Concierge"]))
        }
        XCTAssertEqual(DisplayRecipe.review.startTab, "Selection")
        XCTAssertEqual(DisplayRecipe.review.tabs.first, "Selection")
        XCTAssertEqual(DisplayRecipe.review.blocks, ["proposals", "project", "progress"])
        XCTAssertEqual(DisplayRecipe.pitch.roomOrder, "pendingFirst")
        XCTAssertEqual(DisplayRecipe.pitch.nextLabel, "→")
        XCTAssertEqual(DisplayTransport.maxBytes, DisplayRecipe.maxBytes)
    }

    func testNavigationIsAnExactPermutation() throws {
        var recipe = DisplayRecipe.standard
        recipe.tabs.reverse()
        recipe.blocks.reverse()
        recipe.startTab = "Concierge"
        XCTAssertEqual(try DisplayRecipe.decode(recipe.exported()), recipe)
        recipe.tabs[0] = recipe.tabs[1]
        expect(.navigation, try recipe.exported())
        recipe = .standard
        recipe.blocks.removeLast()
        expect(.navigation, try recipe.validate())
        recipe.blocks = ["project", "project", "progress"]
        expect(.navigation, try recipe.validate())
        recipe = .standard
        recipe.startTab = "Orders"
        expect(.navigation, try recipe.validate())
    }

    func testRejectsDuplicateUnknownCommerceAndNestedKeys() throws {
        let valid = try DisplayRecipe.standard.exported()
        let properties = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        for key in ["fee", "role", "script", "payment", "unknown", "url"] {
            var changed = properties
            changed[key] = 0
            expect(.invalid, try DisplayRecipe.decode(JSONSerialization.data(withJSONObject: changed)))
            changed["name"] = nil
            expect(.invalid, try DisplayRecipe.decode(JSONSerialization.data(withJSONObject: changed)))
        }
        var nested = properties
        nested["hero"] = ["url": "https://example.invalid/image"]
        expect(.invalid, try DisplayRecipe.decode(JSONSerialization.data(withJSONObject: nested)))
        var duplicate = Data("{\"schema\":1,".utf8)
        duplicate.append(valid.dropFirst())
        expect(.invalid, try DisplayRecipe.decode(duplicate))
        expect(.invalid, try DisplayRecipe.decode(Data([0xff, 0x01])))
        expect(.large, try DisplayRecipe.decode(Data(repeating: 0, count: 32769)))
    }

    func testRejectsUnsupportedSchemasInvalidOptionsAndUnsafeLabels() throws {
        var recipe = DisplayRecipe.standard
        recipe.schema = 2
        expect(.unsupported, try DisplayRecipe.decode(JSONEncoder().encode(recipe)))
        let invalid: [(inout DisplayRecipe) -> Void] = [
            { $0.revision = 0 }, { $0.revision = 1_000_000 }, { $0.spacing = 25 }, { $0.columns = 4 },
            { $0.hero = "video" }, { $0.roomOrder = "random" }, { $0.selection = "browse" },
            { $0.header = "hidden" }, { $0.indicator = "off" }, { $0.accent = "#FF0000" }
        ]
        for edit in invalid {
            recipe = .standard
            edit(&recipe)
            expect(.invalid, try DisplayRecipe.decode(JSONEncoder().encode(recipe)))
        }
        for bad in ["", " A", "名\n前", "\u{202e}Name", "https://example.com", "file:///a", "javascript:alert(1)",
                    String(repeating: "名", count: 25)] {
            recipe = .standard
            recipe.name = bad
            expect(.invalidText, try DisplayRecipe.decode(JSONEncoder().encode(recipe)))
        }
        recipe = .standard
        recipe.nextLabel = "123456789"
        expect(.invalidText, try recipe.exported())
        recipe = .standard
        recipe.proposalsTitle = String(repeating: "室", count: 19)
        expect(.invalidText, try recipe.exported())
    }

    func testStagingOnlyPreviewsThenStaffActivatesOnce() throws {
        let initial = DisplayState()
        let bytes = try payload(7)
        let staged = try initial.staging(bytes, origin: .website, role: .staff)
        XCTAssertEqual(staged.origin, .website)
        XCTAssertEqual(staged.recipe.revision, 7)
        XCTAssertEqual(initial, DisplayState())
        expect(.invalid, try initial.staging(bytes, origin: .studio, role: .staff))
        expect(.invalid, try initial.staging(bytes, origin: .bundled, role: .staff))
        expect(.missing, try initial.changing(.revert, role: .staff, expected: 0))
        let active = try initial.changing(.activate(staged), role: .staff, expected: 0)
        XCTAssertEqual(active.current, staged)
        XCTAssertEqual(active.previous, initial.current)
        XCTAssertEqual(active.generation, 1)
        XCTAssertEqual(active.lastRemote, 7)
        XCTAssertEqual(active.nextRevision, 8)
        expect(.stale, try active.changing(.activate(staged), role: .staff, expected: 1))
    }

    func testCustomersCannotStageApplyRevertPinOrUnlock() throws {
        let state = DisplayState()
        let bytes = try payload(2)
        let candidate = try state.staging(bytes, origin: .file, role: .staff)
        for source in [DisplayOrigin.file, .website] {
            expect(.denied, try state.staging(bytes, origin: source, role: .client))
        }
        let active = try state.changing(.activate(candidate), role: .staff, expected: 0)
        for action in [DisplayState.Change.activate(state.current), .revert, .pin(true)] {
            expect(.denied, try active.changing(action, role: .client, expected: 1))
        }
        let pinned = try active.changing(.pin(true), role: .staff, expected: 1)
        expect(.denied, try pinned.changing(.pin(false), role: .client, expected: 2))
    }

    func testPinBlocksAllSourcesAndPreventsPreviouslyStagedChanges() throws {
        let initial = DisplayState()
        let active = try initial.changing(.activate(DisplaySnapshot(recipe: .pitch, origin: .bundled)),
                                          role: .staff, expected: 0)
        let bytes = try payload(5)
        let staged = try active.staging(bytes, origin: .website, role: .staff)
        let pinned = try active.changing(.pin(true), role: .staff, expected: 1)
        for source in [DisplayOrigin.website, .file] {
            expect(.locked, try pinned.staging(bytes, origin: source, role: .staff))
        }
        for source in [DisplayOrigin.website, .file, .studio, .bundled] {
            let proposed = DisplaySnapshot(recipe: .review, origin: source)
            expect(.locked, try pinned.changing(.activate(proposed), role: .staff, expected: 2))
        }
        expect(.locked, try pinned.changing(.revert, role: .staff, expected: 2))
        XCTAssertEqual(try pinned.changing(.pin(true), role: .staff, expected: 2), pinned)
        let unlocked = try pinned.changing(.pin(false), role: .staff, expected: 2)
        expect(.conflict, try unlocked.changing(.activate(staged), role: .staff, expected: active.generation))
    }

    func testLateResponseCannotReplaceNewerSetting() throws {
        let original = DisplayState()
        let older = try original.staging(payload(10), origin: .website, role: .staff)
        let newer = try original.staging(payload(11), origin: .website, role: .staff)
        let state = try original.changing(.activate(newer), role: .staff, expected: 0)
        expect(.conflict, try state.changing(.activate(older), role: .staff, expected: 0))
        expect(.stale, try state.changing(.activate(older), role: .staff, expected: 1))
        expect(.stale, try state.staging(payload(11), origin: .website, role: .staff))
        XCTAssertEqual(state.current, newer)
    }

    func testDiskReloadKeepsPinAndRollbackKeepsRemoteFloor() throws {
        try withDisk { disk in
            let initial = try disk.load()
            XCTAssertEqual(initial, DisplayState())
            let remote = try initial.staging(payload(102), origin: .website, role: .staff)
            let active = try initial.changing(.activate(remote), role: .staff, expected: 0)
            let pinned = try active.changing(.pin(true), role: .staff, expected: 1)
            try disk.save(pinned)
            let loaded = try disk.load()
            XCTAssertEqual(loaded, pinned)
            XCTAssertTrue(loaded.pinned)
            XCTAssertEqual(loaded.previous, initial.current)
            let unlocked = try loaded.changing(.pin(false), role: .staff, expected: loaded.generation)
            let reverted = try unlocked.changing(.revert, role: .staff, expected: unlocked.generation)
            try disk.save(reverted)
            let restored = try disk.load()
            XCTAssertEqual(restored.current, initial.current)
            XCTAssertEqual(restored.previous, remote)
            XCTAssertEqual(restored.lastRemote, 102)
            expect(.stale, try restored.staging(payload(102), origin: .website, role: .staff))
            let candidate = try restored.staging(payload(103), origin: .website, role: .staff)
            XCTAssertEqual(candidate.recipe.revision, 103)
        }
    }

    func testFileRoundTripPreservesLocalSettingsWithoutAdvancingRemoteVersion() throws {
        try withDisk { disk in
            let start = DisplayState()
            let remote = try start.staging(payload(8), origin: .website, role: .staff)
            let active = try start.changing(.activate(remote), role: .staff, expected: 0)
            try disk.save(active)
            let file = disk.url.deletingLastPathComponent().appendingPathComponent("export.json")
            try DisplayRecipe.review.exported().write(to: file)
            let staged = try active.staging(DisplayTransport.readFile(file), origin: .file, role: .staff)
            XCTAssertEqual(staged.recipe, .review)
            XCTAssertEqual(staged.origin, .file)
            let changed = try active.changing(.activate(staged), role: .staff, expected: 1)
            XCTAssertEqual(changed.lastRemote, 8)
            XCTAssertEqual(changed.nextRevision, 9)
            XCTAssertEqual(try changed.changing(.activate(staged), role: .staff, expected: 2), changed)
            try disk.save(changed)
            XCTAssertEqual(try disk.load(), changed)
        }
    }

    func testCorruptedOversizedOrInconsistentStateIsNotSilentlyReplaced() throws {
        try withDisk { disk in
            let start = DisplayState()
            let remote = try start.staging(payload(10), origin: .website, role: .staff)
            let active = try start.changing(.activate(remote), role: .staff, expected: 0)
            try disk.save(active)
            let original = try Data(contentsOf: disk.url)
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
            object["lastRemote"] = 9
            let staleFloor = try JSONSerialization.data(withJSONObject: object)
            for bad in [Data("broken".utf8), Data(repeating: 32, count: 96 * 1024 + 1), staleFloor] {
                try bad.write(to: disk.url)
                XCTAssertThrowsError(try disk.load())
                XCTAssertEqual(try Data(contentsOf: disk.url), bad)
            }
            try original.write(to: disk.url)
            let invalidState = try JSONDecoder().decode(DisplayState.self, from: staleFloor)
            expect(.damaged, try disk.save(invalidState))
            XCTAssertEqual(try disk.load(), active)
        }
    }

    func testDirectSnapshotActivationAndPreviousRecipeAreRevalidated() throws {
        let initial = DisplayState()
        var changed = DisplayRecipe.standard
        changed.columns = 0
        let invalid = DisplaySnapshot(recipe: changed, origin: .studio)
        expect(.invalid, try initial.changing(.activate(invalid), role: .staff, expected: 0))
        let initialData = try JSONEncoder().encode(initial)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: initialData) as? [String: Any])
        object["previous"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(invalid))
        let tampered = try JSONDecoder().decode(DisplayState.self, from: JSONSerialization.data(withJSONObject: object))
        expect(.invalid, try tampered.validate())
        expect(.invalid, try tampered.changing(.revert, role: .staff, expected: 0))
    }
}
