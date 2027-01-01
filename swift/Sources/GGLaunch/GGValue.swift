import Foundation

/// Any JSON value: what messages, shared state, saves and shared data carry.
/// Literals work (`["x": 1, "name": "Ann"]`), and so does your own Codable type: `GGValue(encoding:)` and `decode(_:)`.
public enum GGValue: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([GGValue])
    case object([String: GGValue])

    public init<T: Encodable>(encoding value: T) throws {
        self = try JSONDecoder().decode(GGValue.self, from: JSONEncoder().encode(value))
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    /// The value as compact JSON text.
    public var json: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    }

    /// Parses JSON text; nil when it is not JSON.
    public static func parse(_ text: String) -> GGValue? {
        try? JSONDecoder().decode(GGValue.self, from: Data(text.utf8))
    }

    /// A member of an object, or `.null`.
    public subscript(key: String) -> GGValue {
        if case .object(let members) = self { return members[key] ?? .null }
        return .null
    }

    public var isNull: Bool { self == .null }
    public var boolValue: Bool? { if case .bool(let v) = self { return v }; return nil }
    public var doubleValue: Double? { if case .number(let v) = self { return v }; return nil }
    public var intValue: Int? { doubleValue.flatMap { Int(exactly: $0.rounded(.towardZero)) } }
    public var stringValue: String? { if case .string(let v) = self { return v }; return nil }
    public var arrayValue: [GGValue]? { if case .array(let v) = self { return v }; return nil }
    public var objectValue: [String: GGValue]? { if case .object(let v) = self { return v }; return nil }

    public init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() {
            self = .null
        } else if let v = try? box.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? box.decode(Double.self) {
            self = .number(v)
        } else if let v = try? box.decode(String.self) {
            self = .string(v)
        } else if let v = try? box.decode([GGValue].self) {
            self = .array(v)
        } else {
            self = .object(try box.decode([String: GGValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .null: try box.encodeNil()
        case .bool(let v): try box.encode(v)
        case .number(let v):
            // As JSON.stringify does: whole numbers without ".0", and no NaN or infinity.
            if !v.isFinite { try box.encodeNil() } else if v == v.rounded(), abs(v) <= 9_007_199_254_740_991 { try box.encode(Int64(v)) } else { try box.encode(v) }
        case .string(let v): try box.encode(v)
        case .array(let v): try box.encode(v)
        case .object(let v): try box.encode(v)
        }
    }
}

// Not ExpressibleByNilLiteral: `load(slot) == nil` must mean "no value". Write a JSON null as `.null`.
extension GGValue: ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(stringLiteral value: String) { self = .string(value) }
    public init(arrayLiteral elements: GGValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, GGValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}
