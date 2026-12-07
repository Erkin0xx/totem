import Foundation

/// Valeur JSON brute. Les ressources CLIP v2 sont gardées telles quelles : le flux d'événements
/// n'envoie que les champs modifiés, qu'on fusionne en profondeur dans la ressource connue.
enum HueJSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([HueJSON])
    case object([String: HueJSON])

    subscript(key: String) -> HueJSON? {
        guard case .object(let object) = self else { return nil }
        return object[key]
    }

    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var double: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    var bool: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var array: [HueJSON]? {
        if case .array(let value) = self { return value }
        return nil
    }

    var object: [String: HueJSON]? {
        if case .object(let value) = self { return value }
        return nil
    }

    /// Fusion profonde : les objets se fusionnent clé par clé, tout le reste (tableaux compris) est remplacé.
    func merging(_ update: HueJSON) -> HueJSON {
        guard case .object(var base) = self, case .object(let changes) = update else { return update }
        for (key, value) in changes {
            base[key] = base[key].map { $0.merging(value) } ?? value
        }
        return .object(base)
    }

    // MARK: Lecture et écriture

    static func parse(_ data: Data) throws -> HueJSON {
        let raw = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        return HueJSON(foundation: raw)
    }

    static func parse(_ text: String) throws -> HueJSON {
        try parse(Data(text.utf8))
    }

    func encoded() -> Data {
        (try? JSONSerialization.data(withJSONObject: foundationValue, options: [.sortedKeys, .fragmentsAllowed])) ?? Data("null".utf8)
    }

    private init(foundation value: Any) {
        switch value {
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
        case let text as String:
            self = .string(text)
        case let list as [Any]:
            self = .array(list.map(HueJSON.init(foundation:)))
        case let dictionary as [String: Any]:
            self = .object(dictionary.mapValues(HueJSON.init(foundation:)))
        default:
            self = .null
        }
    }

    private var foundationValue: Any {
        switch self {
        case .null: NSNull()
        case .bool(let value): value
        case .number(let value):
            if value.rounded() == value, abs(value) < 1e15 { Int(value) } else { value }
        case .string(let value): value
        case .array(let value): value.map(\.foundationValue)
        case .object(let value): value.mapValues(\.foundationValue)
        }
    }
}

extension HueJSON: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(nilLiteral: ()) { self = .null }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }
    init(stringLiteral value: String) { self = .string(value) }
    init(arrayLiteral elements: HueJSON...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, HueJSON)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}
