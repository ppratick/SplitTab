import Foundation

enum DiscountScope: String, Codable, CaseIterable {
    case items, wholeBill, needsReview
}

enum LineItemCategory: String, Codable, CaseIterable, Identifiable {
    case item     = "Item"
    case tax      = "Tax"
    case tip      = "Tip"
    case fee      = "Fee"
    case discount = "Discount"
    case unknown  = "Other"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .item:     return "receipt"
        case .tax:      return "building.columns"
        case .tip:      return "heart.fill"
        case .fee:      return "plus.circle.fill"
        case .discount: return "tag.fill"
        case .unknown:  return "questionmark.circle"
        }
    }

    var isSurcharge: Bool {
        self == .tax || self == .tip || self == .fee
    }

    /// Default name pre-filled in the Add Item sheet when this category is selected.
    var defaultName: String {
        switch self {
        case .item:     return ""
        case .tax:      return "Tax"
        case .tip:      return "Tip"
        case .fee:      return "Fee"
        case .discount: return "Discount"
        case .unknown:  return "Other"
        }
    }
}

struct LineItem: Identifiable, Equatable, Hashable, Codable {
    var id = UUID()
    var name: String
    var amount: Decimal
    var category: LineItemCategory
    var isLowConfidence: Bool = false
    /// Set when the amount was entered as a percentage of the food subtotal.
    var sourcePercent: Decimal? = nil
    /// Nil preserves the distribution setting for receipts saved before scopes existed.
    var discountScope: DiscountScope? = nil
    var discountItemIDs: [UUID]? = nil

    var isDiscount: Bool { amount < 0 }
}
