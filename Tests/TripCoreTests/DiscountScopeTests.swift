import XCTest
@testable import TripCore

final class DiscountScopeTests: XCTestCase {
    let a = UUID(), b = UUID()

    func testBOGOBelongsOnlyToStrawberryOwners() throws {
        let berry1 = LineItem(name: "Strawberries", amount: 6, category: .item)
        let berry2 = LineItem(name: "Strawberries", amount: 6, category: .item)
        let other = LineItem(name: "Bread", amount: 8, category: .item)
        let discount = LineItem(name: "BOGO", amount: -6, category: .discount,
            discountScope: .items, discountItemIDs: [berry1.id, berry2.id])
        let receipt = ReceiptData(items: [berry1, berry2, other], surcharges: [], discounts: [discount], parsedTotal: 14)
        let assignments: ItemAssignments = [berry1.id: [a], berry2.id: [a], other.id: [b]]
        let parts = try TripMath.discountShares(receipt, ids: [a, b], assignments: assignments, distribution: .even, currency: "USD")
        XCTAssertEqual(parts[a], -600)
        XCTAssertEqual(parts[b], 0)
        var split = assignments
        split[berry2.id] = [b]
        let shared = try TripMath.discountShares(receipt, ids: [a, b], assignments: split, distribution: .even, currency: "USD")
        XCTAssertEqual(shared[a], -300)
        XCTAssertEqual(shared[b], -300)
    }

    func testWholeBillAfterItemPromotionAndBothCalculatorsAgree() throws {
        let berries = LineItem(name: "Strawberries x2", amount: 12, category: .item)
        let bread = LineItem(name: "Bread", amount: 10, category: .item)
        let bogo = LineItem(name: "BOGO", amount: -6, category: .discount,
            discountScope: .items, discountItemIDs: [berries.id])
        let student = LineItem(name: "Student 10%", amount: Decimal(string: "-1.60")!, category: .discount, discountScope: .wholeBill)
        // Ordering in the scanned receipt must not apply the bill coupon before BOGO.
        let receipt = ReceiptData(items: [berries, bread], surcharges: [], discounts: [student, bogo], parsedTotal: Decimal(string: "14.40"))
        let assignments: ItemAssignments = [berries.id: [a], bread.id: [b]]
        let parts = try TripMath.discountShares(receipt, ids: [a, b], assignments: assignments, distribution: .even, currency: "USD")
        XCTAssertEqual(parts[a], -660)
        XCTAssertEqual(parts[b], -100)
        var expense = TripExpense(title: "Groceries", amount: 1440, payer: a, participants: [a, b], mode: .itemized,
            receipt: receipt, assignments: assignments)
        expense.shares = try TripMath.shares(expense, currency: "USD")
        XCTAssertEqual(expense.shares[a], 540)
        XCTAssertEqual(expense.shares[b], 900)
        let standalone = try SplitCalculator.calculate(receipt: receipt,
            people: [Person(id: a, name: "Me", colorIndex: 0), Person(id: b, name: "Friend", colorIndex: 1)],
            mode: .itemized, assignments: assignments, feeDistribution: .even)
        XCTAssertEqual(standalone.personResults.map(\.discountShare), [Decimal(string: "-6.60")!, -1])
        XCTAssertEqual(standalone.personResults.map(\.total), [Decimal(string: "5.40")!, 9])
        let restored = try JSONDecoder().decode(ReceiptData.self, from: JSONEncoder().encode(receipt))
        XCTAssertEqual(restored, receipt)
        var convertible = restored
        convertible.currencyCode = "USD"
        let converted = try convertible.converted(to: "EUR", rate: 1)
        XCTAssertEqual(converted.discounts.first?.discountScope, .wholeBill)
        XCTAssertEqual(converted.editableReceipt.discounts.last?.discountItemIDs, [berries.id])
    }

    func testExtractionResolvesDuplicateNamesByReferenceAndFlagsBadLinks() throws {
        let data = Data(#"{"items":[{"ref":"i1","name":"Berry","price":6},{"ref":"i2","name":"Berry","price":6}],"discounts":[{"name":"BOGO","price":6,"scope":"items","item_refs":["i1","i2"]},{"name":"Student","price":0.6,"scope":"wholeBill"},{"name":"Unknown","price":1,"scope":"items","item_refs":["missing"]}]}"#.utf8)
        let receipt = try ReceiptData.extracted(from: data)
        XCTAssertEqual(receipt.discounts[0].discountItemIDs, receipt.items.map(\.id))
        XCTAssertEqual(receipt.discounts[1].discountScope, .wholeBill)
        XCTAssertEqual(receipt.discounts[2].discountScope, .needsReview)
        XCTAssertTrue(receipt.hasUnresolvedDiscounts)
        XCTAssertThrowsError(try TripMath.discountShares(receipt, ids: [a, b], assignments: [:], distribution: .even, currency: "USD"))
        let duplicate = try ReceiptData.extracted(from: Data(#"{"items":[{"ref":"i1","name":"A","price":6},{"ref":"i1","name":"B","price":6}],"discounts":[{"name":"BOGO","price":6,"scope":"items","item_refs":["i1"]}]}"#.utf8))
        XCTAssertTrue(duplicate.hasUnresolvedDiscounts)
    }

    func testRoundingAndExcessiveDiscounts() throws {
        let item = LineItem(name: "Shared", amount: Decimal(string: "0.03")!, category: .item)
        let discount = LineItem(name: "Coupon", amount: Decimal(string: "-0.02")!, category: .discount, discountScope: .items, discountItemIDs: [item.id])
        var receipt = ReceiptData(items: [item], surcharges: [], discounts: [discount], parsedTotal: Decimal(string: "0.01"))
        let assignments: ItemAssignments = [item.id: [a, b]]
        let parts = try TripMath.discountShares(receipt, ids: [a, b], assignments: assignments, distribution: .even, currency: "USD")
        XCTAssertEqual(parts.values.reduce(0, +), -2)
        receipt.discounts[0].amount = -1
        XCTAssertThrowsError(try TripMath.discountShares(receipt, ids: [a, b], assignments: assignments, distribution: .even, currency: "USD"))
        receipt.discounts[0].discountItemIDs = [UUID()]
        XCTAssertTrue(receipt.hasUnresolvedDiscounts)
    }

    func testLegacyReceiptDecodesWithoutScopeAndKeepsEvenDistribution() throws {
        let item = LineItem(name: "A", amount: 12, category: .item)
        let other = LineItem(name: "B", amount: 8, category: .item)
        let legacy = LineItem(name: "Old coupon", amount: -6, category: .discount)
        let decoded = try JSONDecoder().decode(LineItem.self, from: JSONEncoder().encode(legacy))
        XCTAssertNil(decoded.discountScope)
        let receipt = ReceiptData(items: [item, other], surcharges: [], discounts: [decoded], parsedTotal: 14)
        let parts = try TripMath.discountShares(receipt, ids: [a, b], assignments: [item.id: [a], other.id: [b]], distribution: .even, currency: "USD")
        XCTAssertEqual(parts[a], -300)
        XCTAssertEqual(parts[b], -300)
    }
}
