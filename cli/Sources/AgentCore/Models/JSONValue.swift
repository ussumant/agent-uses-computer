import Foundation

public enum JSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .number(value):
            try container.encode(value)
        case let .bool(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    public var stringValue: String? {
        switch self {
        case let .string(value):
            value
        case let .number(value):
            String(value)
        case let .bool(value):
            String(value)
        default:
            nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case let .bool(value):
            value
        case let .string(value):
            Bool(value)
        default:
            nil
        }
    }

    public var intValue: Int? {
        switch self {
        case let .number(value):
            Int(value)
        case let .string(value):
            Int(value)
        default:
            nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case let .number(value):
            value
        case let .string(value):
            Double(value)
        default:
            nil
        }
    }

    public var stringArrayValue: [String]? {
        switch self {
        case let .array(values):
            values.compactMap(\.stringValue)
        case let .string(value):
            [value]
        default:
            nil
        }
    }

    public var isNull: Bool {
        self == .null
    }
}

public extension Dictionary where Key == String, Value == JSONValue {
    func string(_ key: String) -> String? {
        self[key]?.stringValue
    }

    func bool(_ key: String, default defaultValue: Bool) -> Bool {
        self[key]?.boolValue ?? defaultValue
    }

    func int(_ key: String) -> Int? {
        self[key]?.intValue
    }

    func double(_ key: String) -> Double? {
        self[key]?.doubleValue
    }

    func stringArray(_ key: String) -> [String] {
        self[key]?.stringArrayValue ?? []
    }

    var removingNullValues: [String: JSONValue] {
        filter { !$0.value.isNull }
    }
}
