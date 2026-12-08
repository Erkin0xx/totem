import Foundation

/// Réponse RDAP d'un domaine (RFC 9083) : seule la date d'expiration nous intéresse.
enum RDAPDecoding {
    static let endpoint = URL(string: "https://rdap.org/domain/")!

    /// `https://rdap.org/domain/client.fr`. rdap.org renvoie (302) vers le registre qui fait autorité.
    static func url(for domain: String) -> URL {
        endpoint.appending(path: domain)
    }

    private struct Response: Decodable {
        var events: [Event]?
    }

    private struct Event: Decodable {
        var eventAction: String?
        var eventDate: String?
    }

    /// Date de l'événement `expiration`, nil si le registre ne la publie pas.
    static func expiration(from data: Data) throws -> Date? {
        let response = try JSONDecoder().decode(Response.self, from: data)
        let event = response.events?.first { $0.eventAction?.lowercased() == "expiration" }
        return event?.eventDate.flatMap(parseDate)
    }

    /// RFC 3339 avec ou sans fraction de seconde, quelle que soit sa longueur (l'AFNIC en donne neuf chiffres).
    static func parseDate(_ text: String) -> Date? {
        var value = text.trimmingCharacters(in: .whitespaces)
        if let dot = value.firstIndex(of: "."),
           let zone = value[dot...].firstIndex(where: { $0 == "Z" || $0 == "z" || $0 == "+" || $0 == "-" }) {
            value.removeSubrange(dot..<zone)
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

/// Lecture minimale d'un certificat X.509 en DER : la période de validité, sans dépendance.
///
/// iOS n'offre pas d'API publique pour lire la date de fin d'un `SecCertificate` (`SecCertificateCopyValues`
/// n'existe que sur macOS) : on parcourt `Certificate > tbsCertificate > validity` (RFC 5280, 4.1).
enum CertificateDER {
    static func validity(_ der: Data) -> (notBefore: Date, notAfter: Date)? {
        var outer = DERReader(Array(der))
        guard let certificate = outer.read(tag: 0x30) else { return nil }
        var certificateReader = DERReader(certificate)
        guard let tbs = certificateReader.read(tag: 0x30) else { return nil }
        var reader = DERReader(tbs)
        if reader.peekTag == 0xA0 { _ = reader.readAny() }
        guard reader.read(tag: 0x02) != nil,
              reader.read(tag: 0x30) != nil,
              reader.read(tag: 0x30) != nil,
              let validity = reader.read(tag: 0x30) else { return nil }
        var times = DERReader(validity)
        guard let notBefore = times.readTime(), let notAfter = times.readTime() else { return nil }
        return (notBefore, notAfter)
    }

    static func notValidAfter(_ der: Data) -> Date? {
        validity(der)?.notAfter
    }
}

private struct DERReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var peekTag: UInt8? { offset < bytes.count ? bytes[offset] : nil }

    mutating func read(tag: UInt8) -> [UInt8]? {
        guard peekTag == tag else { return nil }
        return readAny()?.content
    }

    mutating func readAny() -> (tag: UInt8, content: [UInt8])? {
        guard offset + 2 <= bytes.count else { return nil }
        let tag = bytes[offset]
        var cursor = offset + 1
        var length = Int(bytes[cursor])
        cursor += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, cursor + count <= bytes.count else { return nil }
            length = 0
            for byte in bytes[cursor..<(cursor + count)] {
                length = length << 8 | Int(byte)
            }
            cursor += count
        }
        guard length >= 0, cursor + length <= bytes.count else { return nil }
        offset = cursor + length
        return (tag, Array(bytes[cursor..<(cursor + length)]))
    }

    /// UTCTime (`YYMMDDHHMMSSZ`, années 1950 à 2049) ou GeneralizedTime (`YYYYMMDDHHMMSSZ`).
    mutating func readTime() -> Date? {
        guard let (tag, content) = readAny(), tag == 0x17 || tag == 0x18,
              let text = String(bytes: content, encoding: .ascii), text.hasSuffix("Z") else { return nil }
        let digits = Array(text.dropLast())
        let yearLength = tag == 0x17 ? 2 : 4
        guard digits.count >= yearLength + 10, digits.allSatisfy(\.isNumber) else { return nil }
        func number(_ start: Int, _ length: Int) -> Int? { Int(String(digits[start..<(start + length)])) }
        guard var year = number(0, yearLength), let month = number(yearLength, 2), let day = number(yearLength + 2, 2),
              let hour = number(yearLength + 4, 2), let minute = number(yearLength + 6, 2),
              let second = number(yearLength + 8, 2) else { return nil }
        if tag == 0x17 { year += year >= 50 ? 1900 : 2000 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute,
                                                  second: second))
    }
}
