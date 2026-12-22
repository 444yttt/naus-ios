import Foundation
import XCTest
@testable import NAUS

final class RehearsalTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func currentOrder(_ scene: Rehearsal) throws -> Sale.Order {
        let id = try XCTUnwrap(scene.orderID)
        return try XCTUnwrap(scene.data.active.sale?.orders.first { $0.id == id })
    }

    func testAllCheckpointsAreReproducibleIsolatedAndRestorable() throws {
        let original = try XCTUnwrap(Samples.projects.first)
        let originalItems = original.proposals
        XCTAssertEqual(RehearsalStage.allCases.count, 8)
        XCTAssertEqual(Set(RehearsalStage.allCases.map(\.id)).count, RehearsalStage.allCases.count)
        for stage in RehearsalStage.allCases {
            XCTAssertFalse(stage.title.isEmpty || stage.detail.isEmpty)
            for count in [4, 6] {
                let scene = try Rehearsal.build(stage, chairs: count, now: now)
                let saved = try JSONEncoder().encode(scene.data)
                var resumed = try JSONDecoder().decode(WorkspaceData.self, from: saved)
                try resumed.validate()
                let p = resumed.active
                XCTAssertTrue(resumed.signedIn)
                XCTAssertEqual(p.id, "ichigaya")
                XCTAssertEqual(resumed.role, [.paid, .orders, .awaiting, .mismatch].contains(stage) ? .staff : .client)
                XCTAssertEqual(scene.orderID != nil, [.orders, .awaiting, .mismatch].contains(stage))
                XCTAssertEqual(scene.threadID != nil, stage == .support)
                XCTAssertEqual(p.sale == nil, [.proposal, .approval].contains(stage))
                let times = p.sale?.events.map(\.at) ?? []
                XCTAssertEqual(times, times.sorted())
                XCTAssertTrue(times.allSatisfy { $0 <= now })
                resumed.projects.removeAll()
                let restarted = try Rehearsal.build(stage, chairs: count, now: now)
                XCTAssertEqual(restarted.data.active.current, p.current)
                XCTAssertEqual(restarted.data.active.stage, p.stage)
                XCTAssertEqual(restarted.data.active.care.assets.count, p.care.assets.count)
                XCTAssertEqual(restarted.data.active.sale?.events.map(\.at), times.isEmpty ? nil : times)
                if let id = p.sale?.id { XCTAssertNotEqual(restarted.data.active.sale?.id, id) }
            }
        }
        XCTAssertEqual(Samples.projects.first?.proposals, originalItems)
        XCTAssertNil(Samples.projects.first?.sale)
    }

    func testOnlyTwoSupportedCountsAndApprovalStartsWithChosenConfiguration() throws {
        for chairs in [0, 1, 5, 8, Int.max] {
            XCTAssertThrowsError(try Rehearsal.build(.approval, chairs: chairs, now: now))
        }
        for count in [4, 6] {
            var workspace = try Rehearsal.build(.approval, chairs: count, now: now).data
            var p = workspace.active
            let current = try XCTUnwrap(p.pending.first)
            XCTAssertEqual(current.id, "dining-02")
            let chair = try XCTUnwrap(current.items.first { $0.id == "chair" })
            XCTAssertEqual(chair.quantity, count)
            XCTAssertEqual(chair.orientation, count == 4 ? "長辺に各2脚" : "長辺に各2脚、短辺に各1脚")
            XCTAssertTrue(current.summary.contains("\(count)脚"))
            let old = try XCTUnwrap(p.proposals.first { $0.id == "dining-01" })
            XCTAssertEqual(old.status, .archived)
            XCTAssertEqual(old.items.first { $0.id == "chair" }?.quantity, 10 - count)
            XCTAssertEqual(abs(current.total - old.total), 530_000)
            XCTAssertFalse(p.decide(old, role: .client))
            XCTAssertTrue(p.decide(current, role: .client))
            try workspace.changeActive(p)
            XCTAssertEqual(workspace.active.approved.first?.items, current.items)
        }
    }

    func testPaidStageFreezesApprovedLinesAndRequiresSupplierChecks() throws {
        for count in [4, 6] {
            var p = try Rehearsal.build(.paid, chairs: count, now: now).data.active
            let sale = try XCTUnwrap(p.sale)
            XCTAssertEqual(sale.proposalIDs, ["dining-02"])
            XCTAssertEqual(sale.merchandise, count == 4 ? 3_604_000 : 4_134_000)
            XCTAssertEqual(sale.total, count == 4 ? 4_096_400 : 4_679_400)
            XCTAssertEqual(sale.payment?.amount, sale.total)
            XCTAssertNotNil(sale.acceptedAt)
            XCTAssertEqual(sale.receiptFor, sale.payment?.reference)
            XCTAssertNotNil(sale.receiptAt)
            XCTAssertEqual(sale.signature?.lineIDs, Set(sale.lines.map(\.id)))
            XCTAssertEqual(sale.lines.map(\.piece), p.approved.first?.items)
            XCTAssertTrue(sale.orders.isEmpty)
            XCTAssertThrowsError(try p.processSale(.generate(checked: [], channel: true, access: true),
                                                   role: .staff, now: now))
            try p.processSale(.generate(checked: Set(sale.suppliers), channel: true, access: true),
                              role: .staff, now: now)
            XCTAssertEqual(p.sale?.orders.count, 2)
        }
    }

    func testOrderAndAwaitingStagesAreSeparatedAndOldFilesCannotBeReused() throws {
        let ready = try Rehearsal.build(.orders, now: now)
        let readyOrder = try currentOrder(ready)
        XCTAssertTrue(ready.data.active.sale?.orders.allSatisfy { $0.status == .ready } == true)
        XCTAssertThrowsError(try readyOrder.replyTemplate(role: .staff))
        let waiting = try Rehearsal.build(.awaiting, now: now)
        let sent = try currentOrder(waiting)
        XCTAssertEqual(sent.status, .sent)
        XCTAssertTrue(sent.receipts.isEmpty)
        let template = try sent.replyTemplate(role: .staff)
        let restarted = try currentOrder(Rehearsal.build(.awaiting, now: now))
        XCTAssertThrowsError(try restarted.replyAction(from: template, role: .staff))
        XCTAssertEqual(sent.lines.first { $0.piece.id == "chair" }?.piece.quantity, 4)
        XCTAssertNotNil(Rehearsal.mismatchedLines(for: sent))
        let other = try XCTUnwrap(waiting.data.active.sale?.orders.first { $0.id != sent.id })
        XCTAssertNil(Rehearsal.mismatchedLines(for: other))
    }

    func testMismatchRejectsReleaseAndNewDispatchUntilSecondReceiptMatches() throws {
        for count in [4, 6] {
            let scene = try Rehearsal.build(.mismatch, chairs: count, now: now)
            var p = scene.data.active
            let order = try currentOrder(scene)
            let first = try XCTUnwrap(order.receipts.first)
            XCTAssertEqual(order.status, .mismatch)
            XCTAssertTrue(p.sale?.hasMismatch == true)
            XCTAssertEqual(first.lines, Rehearsal.mismatchedLines(for: order))
            let changed = try XCTUnwrap(first.lines.first { $0.piece.id == "chair" })
            let signed = try XCTUnwrap(p.sale?.lines.first { $0.id == changed.id })
            XCTAssertEqual(changed.piece.quantity, 10 - count)
            XCTAssertEqual(signed.piece.quantity, count)
            XCTAssertEqual(order.lines.filter { !first.lines.contains($0) }, [signed])
            let other = try XCTUnwrap(p.sale?.orders.first { $0.id != order.id })
            XCTAssertThrowsError(try p.processSale(.release(order.id), role: .staff, now: now))
            XCTAssertThrowsError(try p.processSale(.send(other.id), role: .staff, now: now))
            XCTAssertThrowsError(try p.processSale(.acknowledge(order.id, reference: first.reference, lines: order.lines),
                                                   role: .staff, now: now))
            let bytes = try order.replyTemplate(role: .staff)
            let next = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            XCTAssertEqual(next["replyVersion"] as? Int, 2)
            try p.processSale(order.replyAction(from: bytes, role: .staff), role: .staff, now: now)
            XCTAssertFalse(p.sale?.hasMismatch == true)
            let fixed = try XCTUnwrap(p.sale?.orders.first { $0.id == order.id })
            XCTAssertEqual(fixed.status, .verified)
            XCTAssertEqual(fixed.receipts.map(\.lines), [first.lines, order.lines])
            XCTAssertThrowsError(try p.processSale(.release(order.id), role: .client, now: now))
            try p.processSale(.release(order.id), role: .staff, now: now)
            try p.processSale(.send(other.id), role: .staff, now: now)
            XCTAssertEqual(p.sale?.orders.first { $0.id == order.id }?.status, .released)
            XCTAssertEqual(scene.data.active.sale?.orders.first { $0.id == order.id }?.status, .mismatch)
        }
    }

    func testHandoverContainsExactlyTheOrderedUnitsAndSupportTargetsOneChair() throws {
        for count in [4, 6] {
            for stage in [RehearsalStage.delivered, .support] {
                let scene = try Rehearsal.build(stage, chairs: count, now: now)
                var p = scene.data.active
                let sale = try XCTUnwrap(p.sale)
                XCTAssertTrue(sale.isDelivered)
                XCTAssertTrue(sale.orders.allSatisfy { $0.status == .delivered })
                let seats = p.care.assets.filter { $0.sku == "DC-52" }
                XCTAssertEqual(seats.count, count)
                XCTAssertEqual(p.care.assets.count, count + 2)
                XCTAssertEqual(Set(seats.map(\.id)).count, count)
                XCTAssertTrue(seats.allSatisfy { $0.documents.contains(.receipt) && $0.documents.contains(.spec) })
                let record = try XCTUnwrap(sale.orders.first { $0.lines.contains { $0.piece.id == "chair" } })
                XCTAssertEqual(record.receipts.count, 2)
                XCTAssertFalse(record.matches(record.receipts[0].lines))
                XCTAssertTrue(record.matches(record.receipts[1].lines))
                if stage == .support {
                    let id = try XCTUnwrap(scene.threadID)
                    let thread = try XCTUnwrap(p.care.threads.first { $0.id == id })
                    XCTAssertEqual(thread.status, .received)
                    XCTAssertTrue(seats.contains { $0.id == thread.assetID })
                    XCTAssertEqual(thread.messages.first?.author, .client)
                    XCTAssertTrue(p.care.reply(to: id, author: .staff, text: "確認いたします。"))
                    XCTAssertEqual(p.care.threads.first { $0.id == id }?.status, .answered)
                } else {
                    XCTAssertTrue(p.care.threads.allSatisfy(\.isGeneral))
                }
            }
        }
    }
}
