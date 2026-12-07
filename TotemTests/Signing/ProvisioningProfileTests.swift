import Foundation
import Testing
@testable import Totem

/// Profil synthétique : un plist XML entouré d'octets binaires, comme dans l'enveloppe CMS réelle.
enum ProfileFixture {
    static let expiration = iso("2026-12-09T14:32:00+01:00")
    static let creation = iso("2026-12-02T14:32:00+01:00")

    static func plist(expiration: String? = "2026-12-09T13:32:00Z", devices: Int = 2) -> String {
        let expirationEntry = expiration.map { "<key>ExpirationDate</key><date>\($0)</date>" } ?? ""
        let deviceEntries = (0..<devices).map { "<string>00008000-00000000000000\($0)</string>" }.joined()
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>AppIDName</key><string>XC fr piegelin totem</string>
            <key>CreationDate</key><date>2026-12-02T13:32:00Z</date>
            \(expirationEntry)
            <key>Entitlements</key>
            <dict>
                <key>application-identifier</key><string>TEAMID0000.fr.piegelin.totem</string>
                <key>get-task-allow</key><true/>
            </dict>
            <key>Name</key><string>iOS Team Provisioning Profile: fr.piegelin.totem</string>
            <key>ProvisionedDevices</key><array>\(deviceEntries)</array>
            <key>TeamName</key><string>Équipe Test</string>
            <key>TimeToLive</key><integer>7</integer>
        </dict>
        </plist>
        """
    }

    static func wrapped(_ plist: String) -> Data {
        var data = Data([0x30, 0x80, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x02, 0xA0, 0x80, 0x00, 0xFF])
        data.append(Data(plist.utf8))
        data.append(Data([0x00, 0x00, 0xA0, 0x82, 0x0B, 0x3C, 0x30, 0x82, 0x06, 0xFE, 0xFF, 0x00, 0x3C, 0x2F]))
        return data
    }

    static var valid: Data { wrapped(plist()) }
}

struct ProvisioningProfileTests {
    @Test func readsFieldsFromCMSEnvelope() throws {
        let profile = try #require(ProvisioningProfile.parse(ProfileFixture.valid))
        #expect(profile.expirationDate == ProfileFixture.expiration)
        #expect(profile.creationDate == ProfileFixture.creation)
        #expect(profile.name == "iOS Team Provisioning Profile: fr.piegelin.totem")
        #expect(profile.teamName == "Équipe Test")
        #expect(profile.applicationIdentifier == "TEAMID0000.fr.piegelin.totem")
        #expect(profile.provisionedDeviceCount == 2)
    }

    @Test func plainPlistWithoutEnvelopeIsRead() throws {
        let profile = try #require(ProvisioningProfile.parse(Data(ProfileFixture.plist(devices: 0).utf8)))
        #expect(profile.provisionedDeviceCount == 0)
    }

    @Test func missingExpirationGivesNil() {
        #expect(ProvisioningProfile.parse(ProfileFixture.wrapped(ProfileFixture.plist(expiration: nil))) == nil)
    }

    @Test(arguments: [
        Data(),
        Data([0x30, 0x80, 0x06, 0x09, 0x2A]),
        Data("pas un profil".utf8),
        Data("<?xml version=\"1.0\"?><plist><dict>".utf8),
        Data("</plist> puis <?xml".utf8),
        Data("<?xml version=\"1.0\"?><plist><dict><key>ExpirationDate</key><date>pas une date</date></dict></plist>".utf8),
        Data("<?xml version=\"1.0\"?><plist><array><string>a</string></array></plist>".utf8),
    ])
    func invalidDataGivesNil(_ data: Data) {
        #expect(ProvisioningProfile.parse(data) == nil)
    }

    @Test func truncatedProfileGivesNil() {
        let data = ProfileFixture.valid
        #expect(ProvisioningProfile.parse(data.prefix(data.count / 2)) == nil)
    }

    @Test func extractionKeepsOnlyThePlist() throws {
        let plist = try #require(ProvisioningProfile.extractPlist(from: ProfileFixture.valid))
        let text = try #require(String(data: plist, encoding: .utf8))
        #expect(text.hasPrefix("<?xml"))
        #expect(text.hasSuffix("</plist>"))
    }
}

@MainActor
struct SigningServiceTests {
    @Test func liveServiceReadsInjectedProfile() {
        let service = LiveSigningService(loadProfileData: { ProfileFixture.valid }, isSimulator: false)
        #expect(service.mode == .live)
        #expect(service.health == .ok)
        #expect(service.expirationDate == ProfileFixture.expiration)
        #expect(service.profile?.teamName == "Équipe Test")
    }

    @Test func missingProfileInSimulatorIsNotConfigured() {
        let service = LiveSigningService(loadProfileData: { nil }, isSimulator: true)
        #expect(service.expirationDate == nil)
        #expect(service.health == .notConfigured("Pas de profil dans le simulateur"))
    }

    @Test func missingProfileOnDeviceIsUnavailable() {
        let service = LiveSigningService(loadProfileData: { nil }, isSimulator: false)
        #expect(service.expirationDate == nil)
        if case .unavailable = service.health {} else {
            Issue.record("État attendu : indisponible, obtenu \(service.health)")
        }
    }

    @Test func unreadableProfileIsDegraded() {
        let service = LiveSigningService(loadProfileData: { Data("abîmé".utf8) }, isSimulator: false)
        #expect(service.profile == nil)
        #expect(service.health == .degraded("Profil de signature illisible"))
    }

    @Test func refreshPicksUpAReinstalledProfile() {
        let box = DataBox(ProfileFixture.wrapped(ProfileFixture.plist(expiration: "2026-12-09T13:32:00Z")))
        let service = LiveSigningService(loadProfileData: { box.data }, isSimulator: false)
        #expect(service.expirationDate == iso("2026-12-09T13:32:00Z"))
        box.data = ProfileFixture.wrapped(ProfileFixture.plist(expiration: "2026-12-16T09:00:00Z"))
        service.refresh()
        #expect(service.expirationDate == iso("2026-12-16T09:00:00Z"))
        box.data = nil
        service.refresh()
        #expect(service.expirationDate == nil)
    }

    @Test func liveServiceInSimulatorBundleHasNoProfile() {
        let service = LiveSigningService()
        #expect(service.expirationDate == nil)
        #expect(service.health == .notConfigured("Pas de profil dans le simulateur"))
    }

    @Test func demoExpiresInFiveDays() {
        let clock = TestClock(iso("2026-12-07T10:00:00+01:00"))
        let service = DemoSigningService(clock: clock)
        #expect(service.mode == .demo)
        #expect(service.expirationDate == iso("2026-12-12T10:00:00+01:00"))
        clock.advance(by: 86_400)
        service.refresh()
        #expect(service.expirationDate == iso("2026-12-13T10:00:00+01:00"))
    }

    @Test func factoryFollowsMode() {
        #expect(SigningServiceFactory.isLiveAvailable)
        let environment = ServiceEnvironment.preview()
        let settings = SettingsStore(store: environment.store)
        #expect(SigningServiceFactory.make(mode: .live, environment: environment, settings: settings) is LiveSigningService)
        #expect(SigningServiceFactory.make(mode: .demo, environment: environment, settings: settings) is DemoSigningService)
    }
}

private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Data?

    init(_ data: Data?) {
        stored = data
    }

    var data: Data? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
