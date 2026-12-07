import Foundation

/// Dates telles que Postgres et Realtime les écrivent : `2026-12-06T21:00:00.123456+00:00`,
/// `2026-12-06 21:00:00+00`, `…Z`, de 0 à 9 chiffres de fraction. `ISO8601DateFormatter`
/// refuse plus de 3 chiffres, d'où ce lecteur. La fraction est tronquée à la milliseconde.
enum SupabaseDate {
    /// - Parameter requireTimeZone: vrai pour une saisie (message), faux pour une ligne lue en base
    ///   (une date sans fuseau y est en UTC).
    static func parse(_ text: String, requireTimeZone: Bool = false) -> Date? {
        var reader = Reader(Array(text.trimmingCharacters(in: .whitespaces).utf8))
        guard let year = reader.digits(4), reader.consume(UInt8(ascii: "-")),
              let month = reader.digits(2), reader.consume(UInt8(ascii: "-")),
              let day = reader.digits(2),
              reader.consume(UInt8(ascii: "T")) || reader.consume(UInt8(ascii: "t")) || reader.consume(UInt8(ascii: " ")),
              let hour = reader.digits(2), reader.consume(UInt8(ascii: ":")),
              let minute = reader.digits(2)
        else { return nil }

        var second = 0
        var milliseconds = 0
        if reader.consume(UInt8(ascii: ":")) {
            guard let value = reader.digits(2) else { return nil }
            second = value
            if reader.consume(UInt8(ascii: ".")) {
                let fraction = reader.digitRun()
                guard (1...9).contains(fraction.count) else { return nil }
                let padded = (fraction + [0, 0, 0]).prefix(3)
                milliseconds = padded.reduce(0) { $0 * 10 + $1 }
            }
        }

        var offset = 0
        if reader.isAtEnd {
            if requireTimeZone { return nil }
        } else if reader.consume(UInt8(ascii: "Z")) || reader.consume(UInt8(ascii: "z")) {
            offset = 0
        } else {
            let sign: Int
            if reader.consume(UInt8(ascii: "+")) { sign = 1 } else if reader.consume(UInt8(ascii: "-")) { sign = -1 } else { return nil }
            guard let offsetHours = reader.digits(2), offsetHours <= 23 else { return nil }
            var offsetMinutes = 0
            if !reader.isAtEnd {
                _ = reader.consume(UInt8(ascii: ":"))
                guard let value = reader.digits(2), value <= 59 else { return nil }
                offsetMinutes = value
            }
            offset = sign * (offsetHours * 3600 + offsetMinutes * 60)
        }
        guard reader.isAtEnd else { return nil }
        guard (1...12).contains(month), (1...31).contains(day), hour <= 23, minute <= 59, second <= 59 else { return nil }

        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let base = utc.date(from: components), utc.component(.day, from: base) == day else { return nil }
        // Millisecondes entières depuis 1970, comme ISO8601DateFormatter : deux lectures du même
        // texte donnent exactement le même `Date`.
        let epochMilliseconds = (Int64(base.timeIntervalSince1970) - Int64(offset)) * 1000 + Int64(milliseconds)
        return Date(timeIntervalSince1970: Double(epochMilliseconds) / 1000)
    }

    /// `2026-12-06T21:00:00.123Z`, que Postgres et `parse` relisent sans perte à la milliseconde.
    static func format(_ date: Date) -> String {
        let epochMilliseconds = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let seconds = epochMilliseconds.quotientAndRemainder(dividingBy: 1000)
        let (wholeSeconds, milliseconds) = seconds.remainder < 0
            ? (seconds.quotient - 1, seconds.remainder + 1000) : (seconds.quotient, seconds.remainder)
        let parts = utc.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                       from: Date(timeIntervalSince1970: Double(wholeSeconds)))
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0, Int(milliseconds))
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private struct Reader {
        let bytes: [UInt8]
        var index = 0

        init(_ bytes: [UInt8]) {
            self.bytes = bytes
        }

        var isAtEnd: Bool { index >= bytes.count }

        mutating func consume(_ byte: UInt8) -> Bool {
            guard index < bytes.count, bytes[index] == byte else { return false }
            index += 1
            return true
        }

        mutating func digits(_ count: Int) -> Int? {
            guard index + count <= bytes.count else { return nil }
            var value = 0
            for offset in 0..<count {
                let byte = bytes[index + offset]
                guard (48...57).contains(byte) else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            index += count
            return value
        }

        mutating func digitRun() -> [Int] {
            var run: [Int] = []
            while index < bytes.count, (48...57).contains(bytes[index]) {
                run.append(Int(bytes[index] - 48))
                index += 1
            }
            return run
        }
    }
}

extension JSONDecoder {
    /// Décodeur des lignes Supabase : dates tolérantes (voir `SupabaseDate`).
    static var supabaseRows: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = SupabaseDate.parse(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Date illisible : \(text)")
            }
            return date
        }
        return decoder
    }
}

extension JSONEncoder {
    static var supabaseRows: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(SupabaseDate.format(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

/// Nombre qui peut arriver en JSON numérique ou en chaîne (`numeric` Postgres : `"12.50"`).
struct FlexibleDouble: Codable, Hashable, Sendable {
    var value: Double

    init(_ value: Double) {
        self.value = value
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
        } else if let text = try? container.decode(String.self),
                  let number = Double(text.trimmingCharacters(in: .whitespaces)), number.isFinite {
            value = number
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Nombre illisible")
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}
