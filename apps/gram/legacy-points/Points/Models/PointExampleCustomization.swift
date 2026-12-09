import Foundation

struct PointExampleAmount: Codable, Equatable, Hashable, Comparable, Identifiable {
    let points: Double

    init(_ points: Double) {
        self.points = Self.normalized(points)
    }

    var id: Double { points }

    var title: String {
        if points == 1 {
            return "1 Point"
        }
        return "\(points.pointString) Points"
    }

    var shortTitle: String {
        "\(points.pointString) PT"
    }

    var storageKey: String {
        points.formatted(.number.precision(.fractionLength(2)))
    }

    static let supportedValues: [PointExampleAmount] = stride(from: 0.25, through: 2.0, by: 0.25)
        .map(PointExampleAmount.init)

    static let quarter = PointExampleAmount(0.25)
    static let half = PointExampleAmount(0.5)
    static let threeQuarter = PointExampleAmount(0.75)
    static let one = PointExampleAmount(1.0)

    static func < (lhs: PointExampleAmount, rhs: PointExampleAmount) -> Bool {
        lhs.points < rhs.points
    }

    private static func normalized(_ points: Double) -> Double {
        let clamped = min(max(points, 0.25), 2.0)
        return (clamped * 4).rounded() / 4
    }
}

struct PointExampleItem: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var category: PointCategory
    var amount: PointExampleAmount
    var emoji: String
    var title: String
    var detail: String
    var isCustom: Bool

    init(
        id: String = UUID().uuidString,
        category: PointCategory,
        amount: PointExampleAmount,
        emoji: String,
        title: String,
        detail: String,
        isCustom: Bool = false
    ) {
        self.id = id
        self.category = category
        self.amount = amount
        self.emoji = emoji
        self.title = title
        self.detail = detail
        self.isCustom = isCustom
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case category
        case amount
        case emoji
        case title
        case detail
        case isCustom
        case portion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        category = try container.decode(PointCategory.self, forKey: .category)
        emoji = try container.decode(String.self, forKey: .emoji)
        title = try container.decode(String.self, forKey: .title)
        detail = try container.decode(String.self, forKey: .detail)
        isCustom = try container.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false

        if let amount = try container.decodeIfPresent(PointExampleAmount.self, forKey: .amount) {
            self.amount = amount
        } else if let legacyPortion = try container.decodeIfPresent(LegacyPointExamplePortion.self, forKey: .portion) {
            self.amount = legacyPortion.amount
        } else {
            self.amount = .one
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(category, forKey: .category)
        try container.encode(amount, forKey: .amount)
        try container.encode(emoji, forKey: .emoji)
        try container.encode(title, forKey: .title)
        try container.encode(detail, forKey: .detail)
        try container.encode(isCustom, forKey: .isCustom)
    }
}

private enum LegacyPointExamplePortion: String, Codable {
    case onePoint
    case threeQuarterPoint
    case halfPoint

    var amount: PointExampleAmount {
        switch self {
        case .onePoint: .one
        case .threeQuarterPoint: .threeQuarter
        case .halfPoint: .half
        }
    }
}

struct PointExampleSectionCustomization: Codable, Equatable {
    var orderedIDs: [String] = []
    var customExamples: [PointExampleItem] = []

    var isEmpty: Bool {
        orderedIDs.isEmpty && customExamples.isEmpty
    }
}

struct PointExampleCustomizationStore: Codable, Equatable {
    var sections: [String: PointExampleSectionCustomization] = [:]

    func customization(for category: PointCategory, amount: PointExampleAmount) -> PointExampleSectionCustomization {
        let key = sectionKey(category: category, amount: amount)
        if let customization = sections[key] {
            return customization
        }

        // Backward compatibility for older saved data keyed by discrete portion buckets.
        if let legacyKey = legacySectionKey(category: category, amount: amount),
           let customization = sections[legacyKey] {
            return customization
        }

        return PointExampleSectionCustomization()
    }

    mutating func setCustomization(
        _ customization: PointExampleSectionCustomization,
        for category: PointCategory,
        amount: PointExampleAmount
    ) {
        let key = sectionKey(category: category, amount: amount)
        if customization.isEmpty {
            sections.removeValue(forKey: key)
            if let legacyKey = legacySectionKey(category: category, amount: amount) {
                sections.removeValue(forKey: legacyKey)
            }
        } else {
            sections[key] = customization
        }
    }

    private func sectionKey(category: PointCategory, amount: PointExampleAmount) -> String {
        "\(category.rawValue)::\(amount.storageKey)"
    }

    private func legacySectionKey(category: PointCategory, amount: PointExampleAmount) -> String? {
        switch amount {
        case .one:
            "\(category.rawValue)::onePoint"
        case .threeQuarter:
            "\(category.rawValue)::threeQuarterPoint"
        case .half:
            "\(category.rawValue)::halfPoint"
        default:
            nil
        }
    }
}
