import Foundation
import XCTest
@testable import NAUS

final class ShowcaseTests: XCTestCase {
    func testPublicPricesAndMemoAreConsistentWithBothRehearsals() throws {
        XCTAssertEqual(DiningPlan.four.total, 3_604_000)
        XCTAssertEqual(DiningPlan.six.total, 4_134_000)
        XCTAssertEqual(DiningPlan.six.delta, 530_000)
        XCTAssertEqual(DiningPlan.four.delta, -530_000)
        for selection in DiningPlan.allCases {
            let scenario = try Rehearsal.build(.paid, chairs: selection.rawValue)
            let sale = try XCTUnwrap(scenario.data.active.sale)
            let proposal = try XCTUnwrap(sale.rooms.first)
            XCTAssertEqual(proposal.subtotal, selection.subtotal)
            XCTAssertEqual(proposal.uplift, selection.service)
            XCTAssertEqual(sale.merchandise, selection.total)
            XCTAssertEqual(sale.total, selection == .four ? 4_096_400 : 4_679_400)
            XCTAssertTrue(selection.memo.contains(selection.label))
            XCTAssertTrue(selection.memo.contains(DiningPlan.yen(selection.total)))
            XCTAssertTrue(selection.memo.contains("税・配送費別"))
            for line in sale.lines { XCTAssertTrue(selection.memo.contains(line.piece.sku)) }
            for confidential in [sale.buyer, sale.reference, "Forma", "Lume", "https://", "BANK-"] {
                XCTAssertFalse(selection.memo.contains(confidential))
            }
        }
    }

    func testInvocationRoutesAndDefault() throws {
        for (address, value) in [
            ("https://naus.studio/clip/dining", DiningPlan.four),
            ("https://naus.studio/clip/dining/?chairs=4", .four),
            ("https://naus.studio/clip/dining?chairs=6", .six),
            ("https://appclip.apple.com/id?p=studio.naus.app.Clip", .four),
            ("https://appclip.apple.com/id?chairs=6&p=studio.naus.app.Clip", .six)
        ] {
            XCTAssertEqual(DiningPlan.resolve(try XCTUnwrap(URL(string: address))), value)
        }
    }

    func testMalformedOrPrivateRoutesCannotLaunch() throws {
        for address in [
            "http://naus.studio/clip/dining", "https://naus.studio.example.com/clip/dining",
            "https://naus.studio:443/clip/dining", "https://person@naus.studio/clip/dining",
            "https://naus.studio/clip/dining#studio", "https://naus.studio/clip/dining?role=staff",
            "https://naus.studio/clip/dining?chairs=4&chairs=6", "https://naus.studio/clip/dining?chairs=04",
            "https://naus.studio/clip/dining?chairs=", "https://naus.studio/clip/dining?chairs=2",
            "https://naus.studio/clip/dining?chairs=6&amount=88", "https://naus.studio/clip/dining/staff",
            "https://naus.studio/clip/%64ining", "https://appclip.apple.com/id?p=wrong",
            "https://appclip.apple.com/id?p=studio.naus.app.Clip&p=studio.naus.app.Clip",
            "file:///clip/dining"
        ] {
            XCTAssertNil(DiningPlan.resolve(try XCTUnwrap(URL(string: address))), address)
        }
    }

    @MainActor
    func testEveryStageOpensTheRightRoleAndDestination() async throws {
        for seats in DiningPlan.allCases {
            for stage in RehearsalStage.allCases {
                let store = AppStore(previewing: .review)
                try store.loadRehearsal(stage, plan: seats)
                XCTAssertTrue(store.isPreview)
                XCTAssertEqual(store.rehearsalStage, stage)
                XCTAssertFalse(store.canConfigure)
                XCTAssertEqual(store.display, .review)
                let staff = [.paid, .orders, .awaiting, .mismatch].contains(stage)
                XCTAssertEqual(store.role, staff ? .staff : .client)
                if staff { XCTAssertEqual(store.studioTab, .orders) }
                switch stage {
                case .proposal:
                    XCTAssertEqual(store.tab, .residence)
                    XCTAssertTrue(store.path.isEmpty)
                case .approval:
                    XCTAssertEqual(store.tab, .selection)
                    XCTAssertEqual(store.path, [.proposal("dining-02")])
                case .paid, .orders:
                    XCTAssertEqual(store.path, [.sale])
                case .awaiting, .mismatch:
                    let order = try XCTUnwrap(store.project.sale?.orders.first { $0.lines.contains { $0.piece.id == "chair" } })
                    XCTAssertEqual(store.path, [.order(order.id)])
                    XCTAssertEqual(order.lines.first { $0.piece.id == "chair" }?.piece.quantity, seats.rawValue)
                case .delivered:
                    XCTAssertEqual(store.tab, .collection)
                    XCTAssertTrue(store.project.sale?.isDelivered == true)
                case .support:
                    XCTAssertEqual(store.tab, .concierge)
                    let thread = try XCTUnwrap(store.project.care.threads.first { !$0.isGeneral })
                    XCTAssertEqual(store.path, [.chat(thread.id)])
                }
            }
        }
    }

    @MainActor
    func testLinkAndReplayNeverTouchTheActiveProjectOrStoredDisplay() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let live = AppStore(directory: folder)
        live.enter(.staff)
        live.selectProject("azabu")
        live.open(.account)
        XCTAssertTrue(live.changeDisplay(.pin(true), expected: 0))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let original = try files.map { try Data(contentsOf: $0) }
        XCTAssertThrowsError(try live.loadRehearsal(.mismatch, plan: .four))
        live.handleInvocation(try XCTUnwrap(URL(string: "https://naus.studio/clip/dining?role=staff")))
        XCTAssertNil(live.showcase)
        live.handleInvocation(try XCTUnwrap(URL(string: "https://naus.studio/clip/dining?chairs=6")))
        XCTAssertTrue(live.showcase?.external == true)
        XCTAssertEqual(live.showcase?.dining, .six)
        XCTAssertEqual(live.path, [.account])
        live.showcase = nil
        let trial = AppStore(previewing: live.display, directory: folder)
        try trial.loadRehearsal(.mismatch, plan: .six)
        let wrong = try XCTUnwrap(trial.project.sale?.orders.first { $0.status == .mismatch })
        trial.update { project in
            do {
                try project.processSale(.acknowledge(wrong.id, reference: "fixed", lines: wrong.lines), role: .staff)
                try project.processSale(.release(wrong.id), role: .staff)
            } catch { XCTFail(error.localizedDescription) }
        }
        XCTAssertEqual(trial.project.sale?.orders.first { $0.id == wrong.id }?.status, .released)
        try trial.loadRehearsal(.mismatch, plan: .six)
        let rerun = try XCTUnwrap(trial.project.sale?.orders.first { $0.status == .mismatch })
        XCTAssertNotEqual(rerun.id, wrong.id)
        XCTAssertEqual(rerun.receipts.count, 1)
        XCTAssertEqual(try files.map { try Data(contentsOf: $0) }, original)
        XCTAssertTrue(live.appearance.pinned)
        XCTAssertEqual(live.project.id, "azabu")
    }
    @MainActor
    func testPresenterButtonsHoldAndCorrectEachQuantity() async throws {
        for plan in DiningPlan.allCases {
            let store = AppStore(previewing: .review)
            try store.loadRehearsal(.awaiting, plan: plan)
            let original = try XCTUnwrap(store.project.sale)
            let order = try XCTUnwrap(original.orders.first { $0.status == .sent })
            XCTAssertEqual(original.nextLabel, "請書照合")
            XCTAssertTrue(store.rehearseChairReceipt(orderID: order.id, expected: original))
            let blocked = try XCTUnwrap(store.project.sale)
            XCTAssertEqual(blocked.nextLabel, "内容の確認")
            let wrong = try XCTUnwrap(blocked.orders.first { $0.id == order.id })
            XCTAssertEqual(wrong.receipts.last?.lines.first { $0.piece.id == "chair" }?.piece.quantity, plan.other.rawValue)
            XCTAssertFalse(store.recordSale(.release(order.id), expected: blocked, notify: "禁止"))
            XCTAssertNotNil(store.errorText)
            XCTAssertTrue(store.data.notices.isEmpty)
            store.errorText = nil
            // A delayed second tap must not accept the wrong reply or auto-correct it.
            XCTAssertFalse(store.rehearseChairReceipt(orderID: order.id, expected: original))
            XCTAssertEqual(store.project.sale?.events.count, blocked.events.count)
            store.errorText = nil
            XCTAssertTrue(store.rehearseChairReceipt(orderID: order.id, expected: blocked))
            let fixed = try XCTUnwrap(store.project.sale)
            XCTAssertEqual(fixed.nextLabel, "製造承認")
            let corrected = try XCTUnwrap(fixed.orders.first { $0.id == order.id })
            XCTAssertEqual(corrected.lines, order.lines)
            XCTAssertEqual(corrected.receipts.count, 2)
            XCTAssertEqual(corrected.receipts.last?.lines, order.lines)
            XCTAssertFalse(store.rehearseChairReceipt(orderID: order.id, expected: fixed))
            XCTAssertTrue(store.recordSale(.release(order.id), expected: fixed))
            let released = try XCTUnwrap(store.project.sale)
            XCTAssertEqual(released.orders.first { $0.id == order.id }?.status, .released)
            XCTAssertEqual(released.nextLabel, "仕入発注") // Second supplier still unsent.
            XCTAssertFalse(store.recordSale(.release(order.id), expected: fixed))
            XCTAssertEqual(store.project.sale?.events.count, released.events.count)
            XCTAssertEqual(store.project.sale?.total, original.total)
            try store.loadRehearsal(.awaiting, plan: plan)
            XCTAssertFalse(store.rehearseChairReceipt(orderID: order.id, expected: original))
            XCTAssertTrue(store.project.sale?.orders.allSatisfy { $0.receipts.isEmpty } == true)
        }
    }

    @MainActor
    func testShortcutCannotRunOutsidePresentedOrderOrAsCustomer() async throws {
        let demo = AppStore(previewing: .review)
        try demo.loadRehearsal(.mismatch, plan: .six)
        let sale = try XCTUnwrap(demo.project.sale)
        let order = try XCTUnwrap(sale.orders.first { $0.status == .mismatch })
        demo.back()
        XCTAssertFalse(demo.rehearseChairReceipt(orderID: order.id, expected: sale))
        demo.enter(.client)
        XCTAssertFalse(demo.rehearseChairReceipt(orderID: order.id, expected: sale))
        XCTAssertFalse(demo.recordSale(.acknowledge(order.id, reference: "x", lines: order.lines), expected: sale))
        XCTAssertTrue(demo.project.sale?.hasMismatch == true)
        XCTAssertEqual(demo.project.sale?.events.count, sale.events.count)
    }

    func testNextStepReflectsTheOutstandingOrder() throws {
        var project = try Rehearsal.build(.orders).data.active
        let sale = try XCTUnwrap(project.sale)
        XCTAssertEqual(sale.nextLabel, "仕入発注")
        let complete = try XCTUnwrap(Rehearsal.build(.delivered).data.active.sale)
        XCTAssertEqual(complete.nextLabel, "Collection")
        for order in sale.orders {
            try project.processSale(.send(order.id), role: .staff)
            try project.processSale(.acknowledge(order.id, reference: "ACK-" + order.number, lines: order.lines), role: .staff)
            try project.processSale(.release(order.id), role: .staff)
        }
        XCTAssertEqual(project.sale?.nextLabel, "納品")
        let archived = try XCTUnwrap(WorkspaceData().active.proposals.first { $0.id == "dining-01" })
        let chair = try XCTUnwrap(archived.items.first { $0.id == "chair" })
        XCTAssertEqual(chair.quantity, 6)
        XCTAssertTrue(chair.orientation.contains("短辺"))
    }
}
