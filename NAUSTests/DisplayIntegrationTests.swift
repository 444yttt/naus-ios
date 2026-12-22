import Foundation
import XCTest
@testable import NAUS

final class DisplayIntegrationTests: XCTestCase {
    @MainActor
    func testPreviewRehearsalNeverWritesIntoTheOriginalWorkspace() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let live = AppStore(directory: folder)
        live.enter(.staff)
        live.selectProject("aoyama")
        XCTAssertTrue(live.changeDisplay(.pin(true), expected: 0))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        let before = try files.map { try Data(contentsOf: $0) }
        let rehearsal = AppStore(previewing: .review, directory: folder)
        XCTAssertEqual(rehearsal.tab, .selection)
        XCTAssertEqual(rehearsal.role, .client)
        XCTAssertEqual(rehearsal.project.id, "ichigaya")
        let item = try XCTUnwrap(rehearsal.project.pending.first)
        rehearsal.update { _ = $0.decide(item, role: .client) }
        XCTAssertEqual(rehearsal.project.pending.count, 2)
        rehearsal.enter(.staff)
        XCTAssertFalse(rehearsal.canConfigure)
        XCTAssertFalse(rehearsal.changeDisplay(.pin(true), expected: rehearsal.appearance.generation))
        rehearsal.reset()
        rehearsal.retryRead()
        XCTAssertEqual(rehearsal.project.id, "ichigaya")
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, before)
        let resumed = AppStore(directory: folder)
        XCTAssertEqual(resumed.project.id, "aoyama")
        XCTAssertTrue(resumed.appearance.pinned)
    }

    @MainActor
    func testPinSurvivesProjectResetAndRestartAndNoRoleBypass() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let live = AppStore(directory: folder)
        let apply = DisplayState.Change.activate(.init(recipe: .review, origin: .website))
        XCTAssertFalse(live.changeDisplay(apply, expected: 0))
        live.open(.appearance)
        XCTAssertTrue(live.path.isEmpty)
        live.enter(.staff)
        XCTAssertTrue(live.changeDisplay(apply, expected: 0))
        XCTAssertTrue(live.changeDisplay(.pin(true), expected: 1))
        live.reset()
        let resumed = AppStore(directory: folder)
        XCTAssertEqual(resumed.orderedTabs.map(\.rawValue), DisplayRecipe.review.tabs)
        XCTAssertEqual(resumed.tab, .selection)
        XCTAssertEqual(resumed.role, .client)
        XCTAssertTrue(resumed.appearance.pinned)
        XCTAssertFalse(resumed.changeDisplay(.pin(false), expected: 2))
        resumed.enter(.staff)
        XCTAssertFalse(resumed.changeDisplay(.revert, expected: 2))
        XCTAssertTrue(resumed.changeDisplay(.pin(false), expected: 2))
        XCTAssertTrue(resumed.changeDisplay(.revert, expected: 3))
        XCTAssertEqual(resumed.display, .standard)
        XCTAssertFalse(resumed.changeDisplay(apply, expected: 4))
        resumed.signOut()
        XCTAssertFalse(resumed.changeDisplay(.pin(true), expected: 4))
    }

    @MainActor
    func testBadDisplayStateDoesNotChangeOrdersOrFailWorkspaceLoading() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = AppStore(directory: folder)
        let proposal = try XCTUnwrap(original.project.pending.first)
        original.update { _ = $0.decide(proposal, role: .client) }
        original.enter(.staff)
        let url = folder.appendingPathComponent("naus-display-v1.json")
        let broken = Data("{".utf8)
        try broken.write(to: url)
        let resumed = AppStore(directory: folder)
        XCTAssertFalse(resumed.couldNotRead)
        XCTAssertTrue(resumed.displayReadFailed)
        XCTAssertEqual(resumed.display, .standard)
        XCTAssertEqual(resumed.project.approved, original.project.approved)
        XCTAssertEqual(try Data(contentsOf: url), broken)
        XCTAssertTrue(resumed.changeDisplay(.activate(.init(recipe: .pitch, origin: .file)), expected: 0))
        XCTAssertFalse(resumed.displayReadFailed)
        XCTAssertEqual(AppStore(directory: folder).project.approved, original.project.approved)
    }

    @MainActor
    func testFailedSaveLeavesActiveSettingsAlone() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let live = AppStore(directory: folder)
        live.enter(.staff)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("naus-display-v1.json"),
                                                withIntermediateDirectories: true)
        XCTAssertFalse(live.changeDisplay(.activate(.init(recipe: .pitch, origin: .file)), expected: 0))
        XCTAssertEqual(live.appearance, DisplayState())
        XCTAssertNotNil(live.errorText)
    }
}
