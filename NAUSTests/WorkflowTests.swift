import Foundation
import XCTest
@testable import NAUS

/// Replays user actions against the same domain types as the SwiftUI views.
/// No device, network connection, contacts, bank account or real vendor is used.
final class WorkflowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func approved() throws -> Project {
        var project = try XCTUnwrap(Samples.projects.first)
        let expected = project.pending
        XCTAssertEqual(expected.count, 3)
        for proposal in expected { XCTAssertTrue(project.decide(proposal, role: .client)) }
        return project
    }

    private func quoted(_ count: Int = 3) throws -> Project {
        var project = try approved()
        try project.issueSale(proposalIDs: Array(project.approved.prefix(count)).map(\.id),
                              role: .staff, now: now)
        return project
    }

    private func confirmation(_ sale: Sale) -> Sale.Action {
        .submit(signer: sale.buyer, confirmed: Set(sale.lines.map(\.id)), terms: true)
    }

    private func ready(_ count: Int = 3, ref: String = "BANK-01") throws -> Project {
        var project = try quoted(count)
        let sale = try XCTUnwrap(project.sale)
        try project.processSale(confirmation(sale), role: .client, now: now)
        try project.processSale(.accept, role: .staff, now: now)
        try project.processSale(.match(amount: sale.total, reference: ref), role: .staff, now: now)
        try project.processSale(.notice, role: .staff, now: now)
        try project.processSale(.generate(checked: Set(sale.suppliers), channel: true, access: true),
                                role: .staff, now: now)
        return project
    }

    /// Illegal transitions must leave both the audit trail and all previously
    /// frozen lines untouched. Compare decoded state instead of JSON byte order.
    private func reject(_ action: Sale.Action, in project: inout Project,
                        role: Role = .staff, at: Date? = nil,
                        file: StaticString = #filePath, line: UInt = #line) {
        let before = project.sale
        let oldAssets = project.care.assets.map(\.id)
        let oldHistory = project.pastSales.map(\.id)
        XCTAssertThrowsError(try project.processSale(action, role: role, now: at ?? now),
                             file: file, line: line) { error in
            XCTAssertTrue(error is Sale.Issue, file: file, line: line)
        }
        XCTAssertEqual(project.sale?.id, before?.id, file: file, line: line)
        XCTAssertEqual(project.sale?.lines, before?.lines, file: file, line: line)
        XCTAssertEqual(project.sale?.events.map(\.id), before?.events.map(\.id), file: file, line: line)
        XCTAssertEqual(project.sale?.orders.map(\.status), before?.orders.map(\.status), file: file, line: line)
        XCTAssertEqual(project.sale?.signature?.name, before?.signature?.name, file: file, line: line)
        XCTAssertEqual(project.sale?.payment?.reference, before?.payment?.reference, file: file, line: line)
        XCTAssertEqual(project.sale?.receiptFor, before?.receiptFor, file: file, line: line)
        XCTAssertEqual(project.sale?.holdReason, before?.holdReason, file: file, line: line)
        XCTAssertEqual(project.care.assets.map(\.id), oldAssets, file: file, line: line)
        XCTAssertEqual(project.pastSales.map(\.id), oldHistory, file: file, line: line)
    }

    private func restored<T: Codable>(_ state: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(state))
    }

    func testCustomerDecisionsRequireCurrentSnapshotAndAreSingleUse() throws {
        var project = try XCTUnwrap(Samples.projects.first)
        let current = try XCTUnwrap(project.pending.first)
        var stale = current
        stale.items[0].finish = "Earlier offer"
        XCTAssertFalse(project.decide(stale, role: .client))
        XCTAssertFalse(project.decide(current, role: .staff))
        XCTAssertFalse(project.decide(current, role: .client, feedback: " \n "))
        let old = try XCTUnwrap(project.proposals.first { $0.status == .archived })
        XCTAssertFalse(project.decide(old, role: .client))
        XCTAssertTrue(project.decide(current, role: .client))
        XCTAssertFalse(project.decide(current, role: .client))
        XCTAssertFalse(project.decide(current, role: .client, feedback: "遅延した変更依頼"))
        XCTAssertEqual(project.approved.map(\.id), [current.id])
        XCTAssertTrue(project.pending.count == 2 && project.sale == nil)
    }

    func testChangesDraftPublicationAndNewApproval() throws {
        var project = try XCTUnwrap(Samples.projects.first)
        let old = try XCTUnwrap(project.pending.first)
        XCTAssertTrue(project.decide(old, role: .client, feedback: "  右カウチに変更  "))
        var edit = try StudioEdit(project: project, id: old.id, role: .staff)
        XCTAssertEqual(edit.base?.feedback, "右カウチに変更")
        edit.draft.items[0].orientation = "正面から見て右カウチ"
        edit.draft.items[0].sku = "SF-301-R"
        try edit.commit(to: &project, publish: false, role: .staff)
        XCTAssertEqual(project.current.first?.status, .changes)
        XCTAssertFalse(project.decide(edit.draft, role: .client))
        project = try restored(project)
        let resume = try StudioEdit(project: project, id: edit.draft.id, role: .staff)
        try resume.commit(to: &project, publish: true, role: .staff)
        XCTAssertTrue(project.drafts.isEmpty)
        let revision = try XCTUnwrap(project.pending.first { $0.room == old.room })
        XCTAssertEqual(revision.revision, old.revision + 1)
        XCTAssertEqual(revision.items[0].sku, "SF-301-R")
        XCTAssertTrue(revision.feedback.isEmpty)
        let archived = try XCTUnwrap(project.proposals.first { $0.id == old.id })
        XCTAssertEqual(archived.status, .archived)
        XCTAssertEqual(archived.items, old.items)
        XCTAssertFalse(project.decide(old, role: .client))
        XCTAssertTrue(project.decide(revision, role: .client))
        let id = revision.id
        try project.issueSale(proposalIDs: [id], role: .staff, now: now)
        XCTAssertEqual(project.sale?.lines.first?.piece.orientation, "正面から見て右カウチ")
    }

    func testStaleEditsCannotReplaceDecisionsOrNewerDrafts() throws {
        var project = try XCTUnwrap(Samples.projects.first)
        let base = try XCTUnwrap(project.pending.first)
        let started = try StudioEdit(project: project, id: base.id, role: .staff)
        XCTAssertTrue(project.decide(base, role: .client))
        XCTAssertThrowsError(try started.commit(to: &project, publish: true, role: .staff))
        let edit = try StudioEdit(project: project, id: base.id, role: .staff)
        try edit.commit(to: &project, publish: false, role: .staff)
        let stale = try StudioEdit(project: project, id: base.id, role: .staff)
        var concurrent = stale
        concurrent.draft.summary = "改訂後"
        try concurrent.commit(to: &project, publish: false, role: .staff)
        XCTAssertThrowsError(try stale.commit(to: &project, publish: true, role: .staff))
        XCTAssertEqual(project.drafts.first?.summary, "改訂後")
        XCTAssertEqual(project.approved.first?.id, base.id)
    }

    func testStudioRefusesUnauthorizedAndInvalidPublications() throws {
        var project = try XCTUnwrap(Samples.projects.first)
        var other = try XCTUnwrap(Samples.projects.last)
        XCTAssertThrowsError(try StudioEdit(project: project, id: "", role: .client))
        var edit = try StudioEdit(project: project, id: "", role: .staff)
        edit.draft.room = " Library "
        XCTAssertThrowsError(try edit.commit(to: &project, publish: true, role: .staff))
        let item = try XCTUnwrap(Samples.pieces.first)
        edit.draft.items = [item, item]
        XCTAssertThrowsError(try edit.commit(to: &project, publish: true, role: .staff))
        edit.draft.items = [item]
        XCTAssertThrowsError(try edit.commit(to: &other, publish: true, role: .staff))
        XCTAssertThrowsError(try edit.commit(to: &project, publish: true, role: .client))
        edit.draft.room = " living ROOM "
        XCTAssertThrowsError(try edit.commit(to: &project, publish: true, role: .staff))
        edit.draft.room = " Library "
        try edit.commit(to: &project, publish: true, role: .staff)
        XCTAssertEqual(project.pending.last?.room, "Library")
        XCTAssertEqual(project.pending.last?.revision, 1)
    }

    func testQuoteRequiresValidCompleteApprovedContents() throws {
        var project = try XCTUnwrap(Samples.projects.first)
        let room = try XCTUnwrap(project.pending.first)
        XCTAssertThrowsError(try project.issueSale(proposalIDs: [room.id], role: .staff))
        XCTAssertTrue(project.decide(room, role: .client))
        XCTAssertThrowsError(try project.issueSale(proposalIDs: [room.id], role: .client))
        for ids in [[], ["unknown"], [room.id, room.id], [room.id, "unknown"]] {
            XCTAssertThrowsError(try project.issueSale(proposalIDs: ids, role: .staff))
        }
        let i = try XCTUnwrap(project.proposals.firstIndex { $0.id == room.id })
        for mutate in [
            { (p: inout Piece) in p.sku = " " },
            { (p: inout Piece) in p.supplier = "" },
            { (p: inout Piece) in p.dimensions = "" },
            { (p: inout Piece) in p.orientation = "" },
            { (p: inout Piece) in p.finish = "" },
            { (p: inout Piece) in p.unitPrice = 0 },
            { (p: inout Piece) in p.quantity = -1 }
        ] {
            var invalid = project
            mutate(&invalid.proposals[i].items[0])
            XCTAssertThrowsError(try invalid.issueSale(proposalIDs: [room.id], role: .staff))
            XCTAssertNil(invalid.sale)
        }
        try project.issueSale(proposalIDs: [room.id], role: .staff, now: now)
        XCTAssertTrue(project.isLocked(room.id))
        XCTAssertThrowsError(try StudioEdit(project: project, id: room.id, role: .staff))
        XCTAssertThrowsError(try project.issueSale(proposalIDs: [room.id], role: .staff))
    }

    func testQuoteAmountsApplyUpliftAndDeliveryExactlyOnce() throws {
        let single = try XCTUnwrap(quoted(1).sale)
        XCTAssertEqual(single.merchandise, 11_660_000)
        XCTAssertEqual(single.delivery, 120_000)
        XCTAssertEqual(single.tax, 1_178_000)
        XCTAssertEqual(single.total, 12_958_000)
        let all = try XCTUnwrap(quoted().sale)
        XCTAssertEqual(all.merchandise, 18_020_000)
        XCTAssertEqual(all.delivery, 120_000)
        XCTAssertEqual(all.tax, 1_814_000)
        XCTAssertEqual(all.total, 19_954_000)
    }

    func testOnlyBuyerCanSignFullyConfirmedUnexpiredQuoteOnce() throws {
        var project = try quoted(1)
        let sale = try XCTUnwrap(project.sale)
        let ids = Set(sale.lines.map(\.id))
        reject(.accept, in: &project)
        reject(confirmation(sale), in: &project, role: .staff)
        for a in [
            Sale.Action.submit(signer: "someone", confirmed: ids, terms: true),
            .submit(signer: sale.buyer, confirmed: ids, terms: false),
            .submit(signer: sale.buyer, confirmed: Set(ids.dropFirst()), terms: true),
            .submit(signer: sale.buyer, confirmed: ids.union(["unknown"]), terms: true)
        ] { reject(a, in: &project, role: .client) }
        let expired = sale.expiresAt.addingTimeInterval(1)
        reject(confirmation(sale), in: &project, role: .client, at: expired)
        try project.processSale(confirmation(sale), role: .client, now: now)
        XCTAssertEqual(project.sale?.signature?.termsVersion, sale.termsVersion)
        XCTAssertEqual(project.sale?.signature?.lineIDs, ids)
        reject(confirmation(sale), in: &project, role: .client)
        reject(.accept, in: &project, role: .client)
        reject(.accept, in: &project, at: expired)
        try project.processSale(.accept, role: .staff, now: now)
        reject(.accept, in: &project)
        reject(.withdraw, in: &project, role: .client)
    }

    func testWithdrawalReleasesQuoteAndInvalidatesPriorConfirmations() throws {
        var project = try quoted(1)
        let old = try XCTUnwrap(project.sale)
        try project.processSale(confirmation(old), role: .client, now: now)
        try project.processSale(.withdraw, role: .client, now: now)
        XCTAssertNil(project.sale)
        XCTAssertNotNil(project.pastSales.first?.withdrawnAt)
        XCTAssertFalse(project.isLocked(old.rooms[0].id))
        reject(.accept, in: &project)
        try project.issueSale(proposalIDs: old.proposalIDs, role: .staff, now: now)
        XCTAssertNotEqual(project.sale?.id, old.id)
        reject(confirmation(old), in: &project, role: .client)
    }
}

extension WorkflowTests {
    func testOrderGenerationRequiresPaymentNotificationAndAllChecks() throws {
        var project = try quoted()
        let sale = try XCTUnwrap(project.sale)
        let valid = Sale.Action.match(amount: sale.total, reference: "  BANK-1 ")
        let all = Set(sale.suppliers)
        let generate = Sale.Action.generate(checked: all, channel: true, access: true)
        try project.processSale(confirmation(sale), role: .client, now: now)
        reject(valid, in: &project)
        try project.processSale(.accept, role: .staff, now: now)
        reject(generate, in: &project)
        reject(.notice, in: &project)
        reject(valid, in: &project, role: .client)
        for amount in [sale.total - 1, sale.total + 1, 0] {
            reject(.match(amount: amount, reference: "BANK-1"), in: &project)
        }
        reject(.match(amount: sale.total, reference: "  "), in: &project)
        try project.processSale(valid, role: .staff, now: now)
        reject(.match(amount: sale.total, reference: "BANK-2"), in: &project)
        reject(generate, in: &project)
        reject(.notice, in: &project, role: .client)
        try project.processSale(.notice, role: .staff, now: now)
        XCTAssertEqual(project.sale?.receiptFor, "BANK-1")
        reject(.notice, in: &project)
        reject(.generate(checked: Set(all.dropFirst()), channel: true, access: true), in: &project)
        reject(.generate(checked: all, channel: true, access: false), in: &project)
        reject(.generate(checked: all, channel: false, access: true), in: &project)
        reject(generate, in: &project, role: .client)
        try project.processSale(.hold("撤回の申出"), role: .client, now: now)
        reject(generate, in: &project)
        reject(.resolve("解除"), in: &project, role: .client)
        reject(.resolve("   "), in: &project)
        try project.processSale(.resolve("継続を確認"), role: .staff, now: now)
        try project.processSale(generate, role: .staff, now: now)
        reject(generate, in: &project)
        XCTAssertEqual(project.sale?.orders.count, 3)
    }

    func testOrdersExactlyPartitionSignedSpecificationBySupplier() throws {
        let project = try ready()
        let sale = try XCTUnwrap(project.sale)
        let lines = sale.orders.flatMap(\.lines)
        XCTAssertEqual(sale.orders.count, 3)
        XCTAssertEqual(sale.lines.count, 9)
        XCTAssertEqual(lines.count, sale.lines.count)
        XCTAssertEqual(Set(lines), Set(sale.lines))
        XCTAssertEqual(Set(lines.map(\.id)), sale.signature?.lineIDs)
        XCTAssertEqual(Set(sale.orders.map(\.number)).count, sale.orders.count)
        XCTAssertEqual(Set(sale.orders.map(\.id)).count, sale.orders.count)
        for order in sale.orders {
            XCTAssertEqual(order.status, .ready)
            XCTAssertFalse(order.lines.isEmpty)
            XCTAssertEqual(order.lines, sale.lines.filter { $0.piece.supplier == order.supplier })
            let csv = order.specificationCSV
            XCTAssertTrue(csv.contains(order.number))
            XCTAssertFalse(csv.contains(sale.buyer))
            XCTAssertFalse(csv.contains(sale.projectName))
            for row in sale.lines {
                let expected = row.piece.supplier == order.supplier
                XCTAssertEqual(csv.contains(row.id), expected)
                XCTAssertEqual(csv.contains(row.piece.sku), expected)
                XCTAssertFalse(csv.contains("\"" + String(row.piece.unitPrice) + "\""))
                if expected {
                    XCTAssertTrue(csv.contains(row.piece.dimensions))
                    XCTAssertTrue(csv.contains(row.piece.finish))
                    XCTAssertTrue(csv.contains(row.piece.orientation))
                }
            }
        }
    }

    func testOrderExportQuotesFieldsAndNeutralizesSpreadsheetFormulas() throws {
        var project = try XCTUnwrap(Samples.projects.first)
        var revision = try StudioEdit(project: project, id: project.pending[0].id, role: .staff)
        revision.draft.items[0].finish = " =SUM(1,2)"
        revision.draft.items[0].name = "Two \"seats\""
        try revision.commit(to: &project, publish: true, role: .staff)
        let proposal = try XCTUnwrap(project.pending.first)
        XCTAssertTrue(project.decide(proposal, role: .client))
        try project.issueSale(proposalIDs: [proposal.id], role: .staff, now: now)
        let sale = try XCTUnwrap(project.sale)
        try project.processSale(confirmation(sale), role: .client, now: now)
        try project.processSale(.accept, role: .staff, now: now)
        try project.processSale(.match(amount: sale.total, reference: "REF"), role: .staff, now: now)
        try project.processSale(.notice, role: .staff, now: now)
        try project.processSale(.generate(checked: Set(sale.suppliers), channel: true, access: true),
                                role: .staff, now: now)
        let order = try XCTUnwrap(project.sale?.orders.first { $0.supplier == "Forma" })
        XCTAssertTrue(order.specificationCSV.contains("\"'=SUM(1,2)\""))
        XCTAssertTrue(order.specificationCSV.contains("\"Two \"\"seats\"\"\""))
    }

    func testOrderReleaseRequiresExactSupplierResponseAndCorrectedReference() throws {
        var project = try ready()
        let orders = try XCTUnwrap(project.sale?.orders)
        guard orders.count == 3 else { return XCTFail("Expected three suppliers") }
        let (a, b, c) = (orders[0], orders[1], orders[2])
        let goodA = Sale.Action.acknowledge(a.id, reference: "A-1", lines: a.lines.reversed())
        reject(goodA, in: &project)
        reject(.send(a.id), in: &project, role: .client)
        try project.processSale(.send(a.id), role: .staff, now: now)
        reject(.send(a.id), in: &project)
        reject(goodA, in: &project, role: .client)
        try project.processSale(goodA, role: .staff, now: now)
        reject(goodA, in: &project)
        try project.processSale(.send(b.id), role: .staff, now: now)
        reject(.release(b.id), in: &project)
        var altered = b.lines[0].piece
        altered.finish += "?"
        let original = b.lines[0]
        var different = b.lines
        different[0] = Sale.Line(id: original.id, room: original.room, proposalID: original.proposalID,
                                 revision: original.revision, piece: altered)
        XCTAssertFalse(b.matches(Array(b.lines.dropLast())))
        XCTAssertFalse(b.matches(b.lines + [original]))
        XCTAssertFalse(b.matches(different))
        try project.processSale(.acknowledge(b.id, reference: "B-1", lines: different),
                                role: .staff, now: now)
        project = try restored(project)
        XCTAssertTrue(project.sale?.hasMismatch == true)
        reject(.send(c.id), in: &project)
        reject(.release(a.id), in: &project)
        reject(.release(b.id), in: &project)
        reject(.acknowledge(b.id, reference: "B-1", lines: b.lines), in: &project)
        try project.processSale(.acknowledge(b.id, reference: "B-2", lines: b.lines),
                                role: .staff, now: now)
        let fixed = try XCTUnwrap(project.sale?.orders.first { $0.id == b.id })
        XCTAssertEqual(fixed.receipts.map(\.reference), ["B-1", "B-2"])
        XCTAssertEqual(fixed.receipts.first?.lines, different)
        XCTAssertEqual(fixed.receipts.last?.lines, b.lines)
        XCTAssertEqual(fixed.status, .verified)
        XCTAssertTrue(project.sale?.hasMismatch == false)
        reject(.release(b.id), in: &project, role: .client)
        try project.processSale(.release(b.id), role: .staff, now: now)
        reject(.release(b.id), in: &project)
        try project.processSale(.send(c.id), role: .staff, now: now)
        try project.processSale(.release(a.id), role: .staff, now: now)
    }

    func testSourceMutationAndLateHoldStopDispatchAndProduction() throws {
        var project = try ready()
        let order = try XCTUnwrap(project.sale?.orders.first)
        var corrupt = try restored(project)
        corrupt.proposals[0].items[0].orientation = "逆向き"
        reject(.send(order.id), in: &corrupt)
        try project.processSale(.hold("配送先を確認"), role: .staff, now: now)
        reject(.send(order.id), in: &project)
        try project.processSale(.resolve("確認済み"), role: .staff, now: now)
        try project.processSale(.send(order.id), role: .staff, now: now)
        try project.processSale(.acknowledge(order.id, reference: "OK", lines: order.lines),
                                role: .staff, now: now)
        corrupt = project
        corrupt.client = "異なる購入者"
        reject(.release(order.id), in: &corrupt)
        try project.processSale(.hold("取消申出"), role: .client, now: now)
        reject(.release(order.id), in: &project)
        try project.processSale(.resolve("継続を確認"), role: .staff, now: now)
        try project.processSale(.release(order.id), role: .staff, now: now)
        try project.processSale(.hold("日程調整"), role: .client, now: now)
        reject(.deliver(order.id), in: &project)
    }

    private func deliverAll(_ project: inout Project) throws {
        let orders = try XCTUnwrap(project.sale?.orders)
        for (index, order) in orders.enumerated() {
            try project.processSale(.send(order.id), role: .staff, now: now)
            try project.processSale(.acknowledge(order.id, reference: "accepted-" + order.number,
                                                 lines: order.lines), role: .staff, now: now)
            reject(.deliver(order.id), in: &project)
            try project.processSale(.release(order.id), role: .staff, now: now)
            reject(.deliver(order.id), in: &project, role: .client)
            try project.processSale(.deliver(order.id), role: .staff, now: now)
            reject(.deliver(order.id), in: &project)
            XCTAssertEqual(project.sale?.isDelivered, index == orders.count - 1)
            let expected = order.lines.map(\.piece.quantity).reduce(0, +)
            let received = project.care.assets.filter { $0.orderNumber == order.number }
            XCTAssertEqual(received.count, expected)
            XCTAssertTrue(received.allSatisfy { $0.received == now && $0.documents == [.receipt, .spec] })
        }
    }

    func testHandoverRegistersOnlyDeliveredUnitsOnceAndPreservesSignedSnapshot() throws {
        var project = try ready()
        let prepared = try XCTUnwrap(project.sale)
        let oldCount = project.care.assets.count
        let oldDocs = project.care.documentCount
        try deliverAll(&project)
        project = try restored(project)
        let delivered = try XCTUnwrap(project.sale)
        XCTAssertEqual(delivered.lines, prepared.lines)
        XCTAssertEqual(delivered.signature?.lineIDs, prepared.signature?.lineIDs)
        XCTAssertEqual(delivered.receiptFor, delivered.payment?.reference)
        XCTAssertEqual(Set(delivered.delivered), Set(prepared.lines))
        XCTAssertEqual(Set(delivered.events.map(\.id)).count, delivered.events.count)
        XCTAssertEqual(project.care.assets.count, oldCount + 13)
        XCTAssertEqual(project.care.documentCount, oldDocs + 26)
        XCTAssertEqual(project.care.assets.filter { $0.sku == "DC-52" }.count, 4)
        XCTAssertEqual(project.care.assets.filter { $0.sku == "AU-50-P" }.count, 1)
        let previous = project.care.assets.map(\.id)
        for order in delivered.orders {
            for row in order.lines {
                project.care.receive(row.piece, room: row.room, orderNumber: order.number, date: now)
            }
        }
        XCTAssertEqual(project.care.assets.map(\.id), previous)
        XCTAssertEqual(Set(previous).count, previous.count)
        XCTAssertTrue(Sale.eligible(in: project).isEmpty)
    }

    func testSecondSaleCannotResellRoomsOrReusePriorBankReference() throws {
        var project = try ready(1)
        let first = try XCTUnwrap(project.sale)
        try deliverAll(&project)
        XCTAssertThrowsError(try project.issueSale(proposalIDs: first.proposalIDs, role: .staff))
        let remaining = Sale.eligible(in: project)
        XCTAssertEqual(remaining.count, 2)
        try project.issueSale(proposalIDs: remaining.map(\.id), role: .staff, now: now)
        let second = try XCTUnwrap(project.sale)
        XCTAssertNotEqual(second.id, first.id)
        XCTAssertTrue(project.isLocked(first.proposalIDs[0]))
        try project.processSale(confirmation(second), role: .client, now: now)
        try project.processSale(.accept, role: .staff, now: now)
        reject(.match(amount: second.total, reference: " BANK-01 "), in: &project)
        try project.processSale(.match(amount: second.total, reference: "BANK-02"), role: .staff, now: now)
        project = try restored(project)
        XCTAssertEqual(project.pastSales.map(\.id), [first.id])
        XCTAssertTrue(project.pastSales.first?.isDelivered == true)
        XCTAssertEqual(project.sale?.payment?.reference, "BANK-02")
    }

    func testCareCaseLifecycleMessagesAndAttachmentsSurviveReload() throws {
        var care = CareData.sample
        let asset = try XCTUnwrap(care.assets.first)
        XCTAssertNil(care.submit(title: "修理", category: "家具", assetID: "other", text: "質問"))
        XCTAssertNil(care.submit(title: " ", category: "家具", assetID: asset.id, text: "質問"))
        let attachment = Data([0x01, 0x02, 0x03])
        let request = try XCTUnwrap(care.submit(title: " 照明 ", category: "家具", assetID: asset.id,
                                                text: " 交換 ", photo: attachment, date: now))
        XCTAssertFalse(care.setStatus(.closed, for: request, by: .client))
        XCTAssertFalse(care.setStatus(.closed, for: CareThread.generalID, by: .staff))
        XCTAssertFalse(care.reply(to: request, author: .staff, text: "  "))
        XCTAssertTrue(care.setStatus(.reviewing, for: request, by: .staff))
        XCTAssertTrue(care.reply(to: request, author: .staff, text: "確認します"))
        XCTAssertEqual(care.threads.last?.status, .answered)
        XCTAssertTrue(care.reply(to: request, author: .client, text: "", photo: attachment))
        XCTAssertEqual(care.threads.last?.status, .reviewing)
        XCTAssertTrue(care.setStatus(.closed, for: request, by: .staff))
        care = try restored(care)
        XCTAssertFalse(care.reply(to: request, author: .client, text: "再送"))
        XCTAssertFalse(care.reply(to: request, author: .staff, text: "再送"))
        let thread = try XCTUnwrap(care.threads.first { $0.id == request })
        XCTAssertEqual(thread.assetID, asset.id)
        XCTAssertEqual(thread.title, "照明")
        XCTAssertEqual(thread.messages.map(\.author), [.client, .staff, .client])
        XCTAssertEqual(thread.messages.first?.photo, attachment)
        XCTAssertEqual(thread.messages.first?.text, "交換")
        XCTAssertEqual(thread.messages.last?.photo, attachment)
        XCTAssertEqual(thread.status, .closed)
        XCTAssertTrue(care.reply(to: CareThread.generalID, author: .client, text: "相談"))
        XCTAssertNotNil(care.submit(title: "追加", category: "家具", assetID: nil, text: "質問"))
        let numbers = care.threads.compactMap(\.number)
        XCTAssertEqual(Set(numbers).count, numbers.count)
    }
}

extension WorkflowTests {
    func testDraftOpenedBeforeQuoteCannotPublishOverSignedSelection() throws {
        var project = try approved()
        let base = try XCTUnwrap(project.approved.first)
        var edit = try StudioEdit(project: project, id: base.id, role: .staff)
        edit.draft.items[0].quantity += 1
        try project.issueSale(proposalIDs: [base.id], role: .staff, now: now)
        let quote = try XCTUnwrap(project.sale)
        try project.processSale(confirmation(quote), role: .client, now: now)
        XCTAssertThrowsError(try edit.commit(to: &project, publish: false, role: .staff))
        XCTAssertThrowsError(try edit.commit(to: &project, publish: true, role: .staff))
        XCTAssertEqual(project.sale?.lines.map(\.piece), base.items)
        let i = try XCTUnwrap(project.proposals.firstIndex { $0.id == base.id })
        project.proposals[i].items[0].quantity += 1
        reject(.accept, in: &project)
    }

    func testReceiptRejectsSingleFieldErrorsAndDuplicateRows() throws {
        let prepared = try ready()
        let order = try XCTUnwrap(prepared.sale?.orders.first { $0.lines.count > 1 })
        let line = order.lines[0]
        var response = order.lines
        response[1] = line
        XCTAssertFalse(order.matches(response))
        let edits: [(inout Piece) -> Void] = [
            { $0.sku += "-R" }, { $0.dimensions += " 1" }, { $0.finish += " light" },
            { $0.orientation = "正面から見て右カウチ" }, { $0.quantity += 1 },
            { $0.supplier += " Tokyo" }, { $0.unit += " / 箱" }
        ]
        for edit in edits {
            var piece = line.piece
            edit(&piece)
            var changed = order.lines
            changed[0] = Sale.Line(id: line.id, room: line.room, proposalID: line.proposalID,
                                   revision: line.revision, piece: piece)
            XCTAssertFalse(order.matches(changed))
        }
        response = order.lines
        response[0] = Sale.Line(id: line.id, room: line.room, proposalID: line.proposalID,
                                revision: line.revision + 1, piece: line.piece)
        XCTAssertFalse(order.matches(response))
    }

    /// Deliberately break one association in a persisted demo snapshot.
    /// This tests domain consistency checks, not file authenticity.
    func testDispatchRevalidatesPaymentReferenceAndFrozenOrderAfterReload() throws {
        let prepared = try ready()
        let order = try XCTUnwrap(prepared.sale?.orders.first)
        typealias Record = [String: Any]
        let data = try JSONEncoder().encode(prepared)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? Record)
        let sale = try XCTUnwrap(root["sale"] as? Record)
        var invalid = sale
        invalid["receiptFor"] = "BANK-02"
        root["sale"] = invalid
        var wrongReceipt = try JSONDecoder().decode(Project.self, from: JSONSerialization.data(withJSONObject: root))
        reject(.send(order.id), in: &wrongReceipt)

        invalid = sale
        var orders = try XCTUnwrap(sale["orders"] as? [Record])
        var rows = try XCTUnwrap(orders[0]["lines"] as? [Record])
        var item = try XCTUnwrap(rows[0]["piece"] as? Record)
        item["sku"] = "CHANGED-SKU"
        rows[0]["piece"] = item
        orders[0]["lines"] = rows
        invalid["orders"] = orders
        root["sale"] = invalid
        var wrongItem = try JSONDecoder().decode(Project.self, from: JSONSerialization.data(withJSONObject: root))
        reject(.send(order.id), in: &wrongItem)
    }

    func testAssetIdentityRetainsDistinctRoomsAndUnitsAcrossReceipts() throws {
        var care = CareData()
        let chairs = try XCTUnwrap(Samples.pieces.first { $0.id == "chair" })
        for room in ["Dining", "Study", "Dining"] {
            care.receive(chairs, room: room, orderNumber: "SAME-ORDER", date: now)
        }
        care.receive(chairs, room: "Dining", orderNumber: "SECOND-ORDER", date: now)
        XCTAssertEqual(care.assets.count, 12)
        XCTAssertEqual(Set(care.assets.map(\.id)).count, 12)
        XCTAssertEqual(Set(care.assets.map(\.number)).count, 12)
        XCTAssertEqual(care.assets.filter { $0.room == "Dining" }.count, 8)
        XCTAssertEqual(care.assets.filter { $0.orderNumber == "SAME-ORDER" }.count, 8)
    }
}

extension WorkflowTests {
    private func withTemporaryDisk(_ body: (WorkspaceDisk) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NAUS-XCTest-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(WorkspaceDisk(url: folder.appendingPathComponent("sample.json")))
    }

    func testDiskPersistsEntireWorkspaceAndLeavesLastGoodSnapshotOnInvalidWrite() throws {
        try withTemporaryDisk { disk in
            var workspace = try disk.read()
            XCTAssertFalse(FileManager.default.fileExists(atPath: disk.url.path))
            workspace.role = .staff
            let prepared = try ready()
            try workspace.changeActive(prepared)
            workspace.profiles[workspace.preferenceKey] = DemoPreferences(displayName: "担当 A", updates: false)
            workspace.catalog.contacts = ["照会先"]
            workspace.notices.append(InboxEntry(projectID: prepared.id, recipient: .staff,
                                               title: "見積", category: .sale))
            try disk.write(workspace)
            var restored = try disk.read()
            XCTAssertEqual(restored.role, .staff)
            XCTAssertEqual(restored.active.sale?.lines, prepared.sale?.lines)
            XCTAssertEqual(restored.active.sale?.receiptFor, "BANK-01")
            XCTAssertEqual(restored.notices.last?.title, "見積")
            XCTAssertEqual(restored.catalog.contacts, ["照会先"])
            XCTAssertEqual(restored.preferences.displayName, "担当 A")
            XCTAssertFalse(restored.preferences.updates)
            restored.role = .client
            XCTAssertTrue(restored.preferences.updates)
            try disk.write(restored)
            let good = try Data(contentsOf: disk.url)
            restored.selected = "unknown"
            XCTAssertThrowsError(try disk.write(restored))
            XCTAssertEqual(try Data(contentsOf: disk.url), good)
            XCTAssertEqual(try disk.read().role, .client)
        }
    }

    func testDiskReadRejectsCorruptOrUnsupportedDataWithoutErasingIt() throws {
        try withTemporaryDisk { disk in
            let workspace = WorkspaceData()
            try disk.write(workspace)
            var badVersion = workspace
            badVersion.format += 1
            var duplicateProjects = workspace
            duplicateProjects.projects.append(workspace.active)
            var duplicateProposals = workspace
            let existing = try XCTUnwrap(workspace.projects[0].proposals.first)
            duplicateProposals.projects[0].proposals.append(existing)
            let encoder = JSONEncoder()
            let corrupt = [Data("{".utf8), try encoder.encode(badVersion),
                           try encoder.encode(duplicateProjects), try encoder.encode(duplicateProposals)]
            for bytes in corrupt {
                try bytes.write(to: disk.url, options: .atomic)
                XCTAssertThrowsError(try disk.read())
                XCTAssertEqual(try Data(contentsOf: disk.url), bytes)
            }
        }
    }

    func testWorkspaceRejectsCrossProjectBankReuseAndKeepsOriginalActiveProject() throws {
        var workspace = WorkspaceData()
        workspace.role = .staff
        let first = try ready(1)
        try workspace.changeActive(first)
        let other = try XCTUnwrap(workspace.projects.first { $0.id != first.id })
        workspace.selected = other.id
        var second = other
        let proposal = try XCTUnwrap(second.pending.first)
        XCTAssertTrue(second.decide(proposal, role: .client))
        try second.issueSale(proposalIDs: [proposal.id], role: .staff, now: now)
        let quote = try XCTUnwrap(second.sale)
        try second.processSale(confirmation(quote), role: .client, now: now)
        try second.processSale(.accept, role: .staff, now: now)
        try workspace.changeActive(second)
        var duplicate = second
        try duplicate.processSale(.match(amount: quote.total, reference: "  BANK-01 "),
                                  role: .staff, now: now)
        XCTAssertThrowsError(try workspace.changeActive(duplicate)) { error in
            XCTAssertEqual(error as? WorkspaceIssue, .reusedCredit)
        }
        XCTAssertNil(workspace.active.sale?.payment)
        XCTAssertEqual(workspace.active.id, second.id)
        try second.processSale(.match(amount: quote.total, reference: "BANK-02"), role: .staff, now: now)
        try workspace.changeActive(second)
        try workspace.validate()
        XCTAssertEqual(workspace.active.sale?.payment?.reference, "BANK-02")
        XCTAssertEqual(workspace.projects.first { $0.id == first.id }?.sale?.payment?.reference, "BANK-01")
    }

    func testWorkspaceBlocksChangingAnotherProjectAndCopyingItsContract() throws {
        var workspace = WorkspaceData()
        workspace.role = .staff
        let prepared = try ready(1)
        try workspace.changeActive(prepared)
        var other = try XCTUnwrap(workspace.projects.first { $0.id != prepared.id })
        XCTAssertThrowsError(try workspace.changeActive(other)) { error in
            XCTAssertEqual(error as? WorkspaceIssue, .wrongProject)
        }
        workspace.selected = other.id
        other.sale = prepared.sale
        XCTAssertThrowsError(try workspace.changeActive(other)) { error in
            XCTAssertEqual(error as? WorkspaceIssue, .wrongProject)
        }
        XCTAssertNil(workspace.active.sale)
    }

    func testWorkspaceClientCanRespondButCannotEditPriceContactOrDrafts() throws {
        var workspace = WorkspaceData()
        workspace.role = .client
        let source = workspace.active
        let offer = try XCTUnwrap(source.pending.first)
        var edited = source
        edited.proposals[0].items[0].unitPrice = 1
        XCTAssertThrowsError(try workspace.changeActive(edited))
        edited = source
        edited.client = "Other"
        XCTAssertThrowsError(try workspace.changeActive(edited))
        edited = source
        edited.drafts.append(offer)
        XCTAssertThrowsError(try workspace.changeActive(edited))
        edited = source
        XCTAssertTrue(edited.decide(offer, role: .client))
        try workspace.changeActive(edited)
        XCTAssertEqual(workspace.active.approved.map(\.id), [offer.id])
        XCTAssertThrowsError(try workspace.changeActive(source))
        XCTAssertEqual(workspace.active.approved.first?.items, offer.items)
    }
}

final class SupplierFileTests: XCTestCase {
    private typealias Object = [String: Any]

    private func waiting() throws -> (Project, Sale.Order) {
        var p = try XCTUnwrap(Samples.projects.first)
        for room in p.pending { XCTAssertTrue(p.decide(room, role: .client)) }
        try p.issueSale(proposalIDs: p.approved.map(\.id), role: .staff)
        let quote = try XCTUnwrap(p.sale)
        try p.processSale(.submit(signer: quote.buyer, confirmed: Set(quote.lines.map(\.id)), terms: true),
                          role: .client)
        try p.processSale(.accept, role: .staff)
        try p.processSale(.match(amount: quote.total, reference: "DEMO-BANK"), role: .staff)
        try p.processSale(.notice, role: .staff)
        try p.processSale(.generate(checked: Set(quote.suppliers), channel: true, access: true), role: .staff)
        let order = try XCTUnwrap(p.sale?.orders.first(where: { $0.lines.count >= 2 }))
        try p.processSale(.send(order.id), role: .staff)
        return (p, try XCTUnwrap(p.sale?.orders.first(where: { $0.id == order.id })))
    }

    private func editing(_ data: Data, _ edit: (inout Object, inout [Object]) -> Void) throws -> Data {
        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? Object)
        var rows = try XCTUnwrap(document["lines"] as? [Object])
        edit(&document, &rows)
        document["lines"] = rows
        return try JSONSerialization.data(withJSONObject: document)
    }

    func testLocalTemplateIsPriceFreeAndRoundTripsByLineID() throws {
        let (prepared, order) = try waiting()
        var project = prepared
        let template = try order.replyTemplate(role: .staff)
        let contents = String(decoding: template, as: UTF8.self)
        for prohibited in [project.name, project.client, project.designer, "signature", "unitPrice",
                           "DEMO-BANK", "merchandise", "amount", "proposalID", "room"] {
            XCTAssertFalse(contents.contains(prohibited))
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        try editing(template) { _, rows in rows.reverse() }.write(to: file)
        let imported = try Sale.Order.readReplyFile(file)
        let action = try order.replyAction(from: imported, role: .staff)
        try project.processSale(action, role: .staff)
        XCTAssertEqual(project.sale?.orders.first(where: { $0.id == order.id })?.status, .verified)
        XCTAssertThrowsError(try project.processSale(action, role: .staff))
        try project.processSale(.release(order.id), role: .staff)
    }

    func testChangedQuantityStopsReleaseUntilNextDocumentVersion() throws {
        let (prepared, order) = try waiting()
        var p = prepared
        let original = try order.replyTemplate(role: .staff)
        let changed = try editing(original) { _, rows in rows[0]["quantity"] = order.lines[0].piece.quantity + 1 }
        let difference = try order.replyAction(from: changed, role: .staff)
        try p.processSale(difference, role: .staff)
        XCTAssertTrue(p.sale?.hasMismatch == true)
        XCTAssertThrowsError(try p.processSale(.release(order.id), role: .staff))
        let pending = try XCTUnwrap(p.sale?.orders.first(where: { $0.id == order.id }))
        XCTAssertEqual(pending.lines, order.lines)
        XCTAssertThrowsError(try pending.replyAction(from: original, role: .staff))
        let corrected = try pending.replyTemplate(role: .staff)
        let record = try XCTUnwrap(JSONSerialization.jsonObject(with: corrected) as? Object)
        XCTAssertEqual(record["replyVersion"] as? Int, 2)
        let staleReference = try editing(corrected) { doc, _ in doc["reference"] = pending.receipts.first?.reference }
        XCTAssertThrowsError(try pending.replyAction(from: staleReference, role: .staff))
        try p.processSale(pending.replyAction(from: corrected, role: .staff), role: .staff)
        XCTAssertTrue(p.sale?.hasMismatch == false)
        try p.processSale(.release(order.id), role: .staff)
    }

    func testRejectForeignOrderUnexpectedAmountsAndInvalidLineIdentity() throws {
        let (prepared, order) = try waiting()
        let template = try order.replyTemplate(role: .staff)
        let (_, other) = try waiting()
        XCTAssertThrowsError(try other.replyAction(from: template, role: .staff))
        let changes: [(inout Object, inout [Object]) -> Void] = [
            { doc, _ in doc["orderID"] = "another-id" },
            { doc, _ in doc["orderNumber"] = "PO-OTHER" },
            { doc, _ in doc["supplier"] = "another supplier" },
            { doc, _ in doc["schemaVersion"] = 2 },
            { doc, _ in doc["replyVersion"] = 7 },
            { doc, _ in doc["amount"] = 1 },
            { _, rows in rows[0]["unitPrice"] = 1 },
            { _, rows in rows[0]["lineID"] = "other" },
            { _, rows in rows[0]["revision"] = 0 },
            { _, rows in rows[0]["quantity"] = -1 },
            { _, rows in rows.removeLast() },
            { _, rows in rows[1] = rows[0] }
        ]
        for change in changes {
            let data = try editing(template, change)
            XCTAssertThrowsError(try order.replyAction(from: data, role: .staff))
        }
        var p = prepared
        XCTAssertThrowsError(try p.processSale(.release(order.id), role: .staff))
        XCTAssertTrue(p.sale?.orders.first(where: { $0.id == order.id })?.receipts.isEmpty == true)
    }

    func testRoleAndOneMegabyteBoundApplyBeforeDecoding() throws {
        let (prepared, order) = try waiting()
        let valid = try order.replyTemplate(role: .staff)
        XCTAssertThrowsError(try order.replyTemplate(role: .client))
        XCTAssertThrowsError(try order.replyAction(from: valid, role: .client))
        let action = try order.replyAction(from: valid, role: .staff)
        var p = prepared
        XCTAssertThrowsError(try p.processSale(action, role: .client))
        XCTAssertThrowsError(try order.replyAction(from: Data("{".utf8), role: .staff))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let exact = valid + Data(repeating: 32, count: Sale.Order.maxReplyBytes - valid.count)
        try exact.write(to: file)
        XCTAssertEqual(try Sale.Order.readReplyFile(file).count, 1_000_000)
        XCTAssertNoThrow(try order.replyAction(from: exact, role: .staff))
        let tooLarge = exact + Data([32])
        try tooLarge.write(to: file)
        XCTAssertThrowsError(try Sale.Order.readReplyFile(file))
        XCTAssertThrowsError(try order.replyAction(from: tooLarge, role: .staff))
    }
}
