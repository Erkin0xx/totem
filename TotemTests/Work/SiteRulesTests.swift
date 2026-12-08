import Foundation
import Testing
@testable import Totem

let testSite = MonitoredSite(id: UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!,
                             url: URL(string: "https://www.client.fr/")!)

@MainActor
struct SiteRulesTests {
    let time = TimeContext.paris
    let format = FrenchFormat.paris
    let now = iso("2026-12-08T09:40:00+01:00")

    private func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    // MARK: Adresses

    @Test func normalizesAddresses() {
        #expect(SiteRules.normalize("client.fr")?.absoluteString == "https://client.fr/")
        #expect(SiteRules.normalize(" http://Client.fr/boutique ")?.absoluteString == "https://client.fr/boutique")
        #expect(SiteRules.normalize("https://www.client.fr")?.absoluteString == "https://www.client.fr/")
        #expect(SiteRules.normalize("ftp://client.fr") == nil)
        #expect(SiteRules.normalize("localhost") == nil)
        #expect(SiteRules.normalize("client fr") == nil)
        #expect(SiteRules.normalize("   ") == nil)
    }

    @Test func registrableDomainForRDAP() {
        #expect(SiteRules.registrableDomain(of: "www.client.fr") == "client.fr")
        #expect(SiteRules.registrableDomain(of: "client.fr") == "client.fr")
        #expect(SiteRules.registrableDomain(of: "shop.client.co.uk") == "client.co.uk")
        #expect(SiteRules.registrableDomain(of: "co.uk") == nil)
        #expect(SiteRules.registrableDomain(of: "192.168.1.10") == nil)
        #expect(SiteRules.registrableDomain(of: "fr") == nil)
        #expect(SiteRules.domain(of: testSite) == "client.fr")
        #expect(testSite.label == "client.fr")
        #expect(RDAPDecoding.url(for: "client.fr").absoluteString == "https://rdap.org/domain/client.fr")
    }

    // MARK: Cadence

    @Test func checksEveryFifteenMinutesByDefault() {
        var record = SiteRecord()
        #expect(SitePolicy.isDue(nil, now: now, checkMinutes: 15))
        record.lastCheck = now
        #expect(!SitePolicy.isDue(record, now: at(14.9), checkMinutes: 15))
        #expect(SitePolicy.isDue(record, now: at(15), checkMinutes: 15))
        #expect(SitePolicy.clampedMinutes(1) == 5)
        #expect(SitePolicy.clampedMinutes(90) == 60)
    }

    @Test func firstFailureIsConfirmedQuickly() {
        var record = SiteRecord()
        record.lastCheck = now
        record.consecutiveFailures = 1
        #expect(!SitePolicy.isDue(record, now: at(1.9), checkMinutes: 15))
        #expect(SitePolicy.isDue(record, now: at(2), checkMinutes: 15))
        // Une fois tombé, retour à la cadence normale : pas d'appel toutes les 2 min pendant une panne.
        record.consecutiveFailures = 3
        record.isDown = true
        #expect(!SitePolicy.isDue(record, now: at(10), checkMinutes: 15))
    }

    @Test func neverDuringGoodNight() {
        #expect(SitePolicy.isAllowed(SiteCheckContext(isGoodNight: false)))
        #expect(!SitePolicy.isAllowed(SiteCheckContext(isGoodNight: true)))
    }

    @Test func domainsAtMostOnceADay() {
        #expect(SitePolicy.isDomainDue(nil, now: now))
        var record = DomainRecord()
        record.checkedAt = now
        #expect(!SitePolicy.isDomainDue(record, now: at(23 * 60)))
        #expect(SitePolicy.isDomainDue(record, now: at(24 * 60)))
    }

    // MARK: Transitions

    @Test func downAfterTwoFailuresThenRecovered() {
        var record = SiteRecord()
        let ok = SiteProbeResult(statusCode: 200, responseTime: 0.2)
        let error = SiteProbeResult(statusCode: 503, responseTime: 0.9, failure: .http(503))
        #expect(SiteRules.apply(ok, to: &record, site: testSite, now: now) == nil)
        #expect(SiteRules.apply(error, to: &record, site: testSite, now: at(15)) == nil)
        #expect(record.failingSince == at(15))
        #expect(SiteRules.status(for: testSite, memory: memory(record)).light == .suspect)
        let down = SiteRules.apply(error, to: &record, site: testSite, now: at(17))
        #expect(down == .wentDown(site: testSite, failure: .http(503), since: at(15)))
        #expect(SiteRules.status(for: testSite, memory: memory(record)).light == .down)
        #expect(SiteRules.apply(error, to: &record, site: testSite, now: at(32)) == nil)
        let back = SiteRules.apply(ok, to: &record, site: testSite, now: at(47))
        #expect(back == .recovered(site: testSite, downSince: at(15)))
        #expect(record.consecutiveFailures == 0)
        #expect(!record.isDown)
        #expect(SiteRules.status(for: testSite, memory: memory(record)).light == .up)
    }

    @Test func singleFailureThenSuccessSendsNothing() {
        var record = SiteRecord()
        #expect(SiteRules.apply(SiteProbeResult(failure: .timeout), to: &record, site: testSite, now: now) == nil)
        #expect(SiteRules.apply(SiteProbeResult(statusCode: 200), to: &record, site: testSite, now: at(2)) == nil)
        #expect(record.failingSince == nil)
    }

    @Test func iPadOfflineDoesNotCount() {
        var record = SiteRecord()
        _ = SiteRules.apply(SiteProbeResult(failure: .timeout), to: &record, site: testSite, now: now)
        #expect(SiteRules.apply(SiteProbeResult(failure: .deviceOffline), to: &record, site: testSite, now: at(2)) == nil)
        #expect(record.consecutiveFailures == 1)
        #expect(!record.isDown)
    }

    @Test func localOutageNeedsAllSitesFailingOnTheNetwork() {
        let timeout = SiteProbeResult(failure: .timeout)
        let unreachable = SiteProbeResult(failure: .unreachable)
        #expect(SiteRules.isLikelyLocalOutage([timeout, unreachable]))
        #expect(!SiteRules.isLikelyLocalOutage([timeout]))
        #expect(!SiteRules.isLikelyLocalOutage([timeout, SiteProbeResult(statusCode: 500, failure: .http(500))]))
        #expect(!SiteRules.isLikelyLocalOutage([timeout, SiteProbeResult(statusCode: 200)]))
    }

    @Test func certificateExpiryIsKeptFromEachCheck() {
        var record = SiteRecord()
        let expiry = at(60 * 24 * 40)
        _ = SiteRules.apply(SiteProbeResult(statusCode: 200, certificateExpiry: expiry), to: &record, site: testSite, now: now)
        _ = SiteRules.apply(SiteProbeResult(failure: .timeout), to: &record, site: testSite, now: at(15))
        #expect(record.certificateExpiry == expiry)
    }

    // MARK: Échéances

    @Test func certificateAlertOncePerDayUnderFourteenDays() {
        var record = SiteRecord()
        record.certificateExpiry = at(60 * 24 * 20)
        #expect(SiteRules.certificateAlert(&record, site: testSite, now: now, time: time) == nil)
        record.certificateExpiry = at(60 * 24 * 10)
        #expect(SiteRules.certificateAlert(&record, site: testSite, now: now, time: time)
                == .certificateExpiring(site: testSite, expiry: at(60 * 24 * 10)))
        #expect(SiteRules.certificateAlert(&record, site: testSite, now: at(600), time: time) == nil)
        #expect(SiteRules.certificateAlert(&record, site: testSite, now: at(60 * 24), time: time) != nil)
    }

    @Test func domainAlertOncePerDay() {
        var record = DomainRecord()
        record.expiry = at(60 * 24 * 5)
        #expect(SiteRules.domainAlert(&record, domain: "client.fr", now: now, time: time)
                == .domainExpiring(domain: "client.fr", expiry: at(60 * 24 * 5)))
        #expect(SiteRules.domainAlert(&record, domain: "client.fr", now: at(60), time: time) == nil)
    }

    // MARK: Lampe

    private var lights: [Light] {
        DemoHueService().lights
    }

    @Test func lampTurnsRedOnlyWhenAllowed() {
        #expect(SiteRules.lampAction(anyDown: true, memory: nil, alertLightId: "demo-buffet", chargerId: "demo-prise-chargeur",
                                     lights: lights, isAbsent: false) == .turnRed("demo-buffet"))
        #expect(SiteRules.lampAction(anyDown: true, memory: nil, alertLightId: "demo-prise-chargeur",
                                     chargerId: "demo-prise-chargeur", lights: lights, isAbsent: false) == .none)
        #expect(SiteRules.lampAction(anyDown: true, memory: nil, alertLightId: "demo-buffet", chargerId: nil,
                                     lights: lights, isAbsent: true) == .none)
        #expect(SiteRules.lampAction(anyDown: true, memory: nil, alertLightId: nil, chargerId: nil,
                                     lights: lights, isAbsent: false) == .none)
        #expect(SiteRules.lampAction(anyDown: true, memory: nil, alertLightId: "inconnue", chargerId: nil,
                                     lights: lights, isAbsent: false) == .none)
        let memory = LightSnapshot(takenAt: now, states: [LightState(lightId: "demo-buffet", isOn: true, brightness: 55)])
        #expect(SiteRules.lampAction(anyDown: true, memory: memory, alertLightId: "demo-buffet", chargerId: nil,
                                     lights: lights, isAbsent: false) == .none)
    }

    @Test func lampRestoredOnlyIfStillOn() {
        let memory = LightSnapshot(takenAt: now, states: [LightState(lightId: "demo-buffet", isOn: true, brightness: 55)])
        var current = lights
        #expect(SiteRules.lampAction(anyDown: false, memory: memory, alertLightId: "demo-buffet", chargerId: nil,
                                     lights: current, isAbsent: false) == .restore(memory))
        if let index = current.firstIndex(where: { $0.id == "demo-buffet" }) { current[index].isOn = false }
        #expect(SiteRules.lampAction(anyDown: false, memory: memory, alertLightId: "demo-buffet", chargerId: nil,
                                     lights: current, isAbsent: false) == .forget)
        #expect(SiteRules.lampAction(anyDown: false, memory: nil, alertLightId: "demo-buffet", chargerId: nil,
                                     lights: current, isAbsent: false) == .none)
    }

    // MARK: Messages

    @Test func downAndRecoveredMessages() {
        let down = SiteRules.message(for: .wentDown(site: testSite, failure: .http(503), since: now), format: format, now: at(2))
        #expect(down.title == "Site tombé : client.fr")
        #expect(down.body == "Erreur 503 depuis 9:40. Deux vérifications de suite ont échoué.")
        #expect(down.priority == .high)
        #expect(down.tag == "site-client.fr")
        #expect(down.click == testSite.url)
        let back = SiteRules.message(for: .recovered(site: testSite, downSince: now), format: format, now: at(25))
        #expect(back.title == "Site rétabli : client.fr")
        #expect(back.body == "De nouveau en ligne après 25 min.")
        #expect(back.tag == down.tag)
    }

    @Test func expiryMessages() {
        let certificate = SiteRules.message(for: .certificateExpiring(site: testSite, expiry: iso("2026-12-18T10:00:00+01:00")),
                                            format: format, now: now)
        #expect(certificate.title == "Certificat à renouveler : client.fr")
        #expect(certificate.body == "Le certificat expire le 18 décembre, dans 10 jours.")
        let domain = SiteRules.message(for: .domainExpiring(domain: "client.fr", expiry: iso("2026-12-02T10:00:00+01:00")),
                                       format: format, now: now)
        #expect(domain.title == "Domaine à renouveler : client.fr")
        #expect(domain.body == "Le domaine a expiré le 2 décembre.")
        #expect(SiteRules.expiryText(iso("2026-12-09T08:00:00+01:00"), now: now, format: format, subject: "Le domaine")
                == "Le domaine expire demain.")
    }

    @Test func durations() {
        #expect(SiteRules.durationText(25 * 60) == "25 min")
        #expect(SiteRules.durationText(125 * 60) == "2 h 05")
        #expect(SiteRules.durationText(3 * 3600) == "3 h")
        #expect(SiteRules.durationText(3 * 86_400) == "3 j")
    }

    @Test func cardTexts() {
        var status = SiteRules.status(for: testSite, memory: SiteMonitorMemory())
        #expect(status.light == .unknown)
        #expect(SiteRules.stateText(status, format: format) == "Pas encore vérifié")
        status.light = .up
        status.statusCode = 200
        status.responseTime = 0.1844
        #expect(SiteRules.stateText(status, format: format) == "200 · 184 ms")
        status.light = .down
        status.failure = .timeout
        status.failingSince = now
        #expect(SiteRules.stateText(status, format: format) == "Délai dépassé depuis 9:40")
        status.certificateExpiry = at(60 * 24 * 63)
        status.domainExpiry = at(60 * 24 * 10)
        let expiry = SiteRules.expiryText(status, now: now, time: time)
        #expect(expiry?.text == "Certificat 2 mois · domaine 10 j")
        #expect(expiry?.isWarning == true)
    }

    @Test func pruneForgetsRemovedSites() {
        var memory = SiteMonitorMemory()
        memory.sites[testSite.id.uuidString] = SiteRecord()
        memory.sites[UUID().uuidString] = SiteRecord()
        memory.domains["client.fr"] = DomainRecord()
        memory.domains["ancien.fr"] = DomainRecord()
        SiteRules.prune(&memory, sites: [testSite])
        #expect(Array(memory.sites.keys) == [testSite.id.uuidString])
        #expect(Array(memory.domains.keys) == ["client.fr"])
    }

    private func memory(_ record: SiteRecord) -> SiteMonitorMemory {
        var memory = SiteMonitorMemory()
        memory.sites[testSite.id.uuidString] = record
        return memory
    }
}

struct RDAPAndCertificateTests {
    @Test func readsExpirationFromVerisign() throws {
        let expiry = try RDAPDecoding.expiration(from: Data(WorkFixtures.rdapCom.utf8))
        #expect(expiry == iso("2028-09-14T04:00:00Z"))
    }

    @Test func readsExpirationFromAFNIC() throws {
        let expiry = try RDAPDecoding.expiration(from: Data(WorkFixtures.rdapFr.utf8))
        #expect(expiry == iso("2027-06-29T08:11:12Z"))
    }

    @Test func missingExpirationIsNil() throws {
        #expect(try RDAPDecoding.expiration(from: Data(WorkFixtures.rdapWithoutExpiration.utf8)) == nil)
        #expect(throws: (any Error).self) { try RDAPDecoding.expiration(from: Data("<html>".utf8)) }
    }

    @Test func datesWithLongFractions() {
        // Horodatage réel de l'AFNIC, neuf chiffres après la virgule.
        #expect(RDAPDecoding.parseDate("2026-12-08T14:23:31.695438463Z") == iso("2026-12-08T14:23:31Z"))
        #expect(RDAPDecoding.parseDate("2026-07-02T22:59:59.586664Z") == iso("2026-07-02T22:59:59Z"))
        #expect(RDAPDecoding.parseDate("2027-06-29T10:11:12.5+02:00") == iso("2027-06-29T08:11:12Z"))
        #expect(RDAPDecoding.parseDate("demain") == nil)
    }

    @Test func certificateValidityFromRealDER() throws {
        let validity = try #require(CertificateDER.validity(WorkFixtures.certificateDER))
        #expect(validity.notBefore == iso("2026-11-29T01:10:35Z"))
        #expect(validity.notAfter == iso("2027-02-27T02:10:22Z"))
        #expect(CertificateDER.notValidAfter(WorkFixtures.certificateDER.prefix(200)) == nil)
        #expect(CertificateDER.notValidAfter(Data()) == nil)
    }

    @Test func generalizedTimeAfter2049() {
        func der(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
            precondition(content.count < 128)
            return [tag, UInt8(content.count)] + content
        }
        let validity = der(0x30, der(0x18, Array("20510101000000Z".utf8)) + der(0x18, Array("20520630120000Z".utf8)))
        let tbs = der(0x30, der(0xA0, der(0x02, [2])) + der(0x02, [1]) + der(0x30, []) + der(0x30, []) + validity)
        let certificate = der(0x30, tbs + der(0x30, []))
        #expect(CertificateDER.notValidAfter(Data(certificate)) == iso("2052-06-30T12:00:00Z"))
    }

    @Test func urlErrorsMapToFailures() {
        #expect(URLSessionSiteProbe.failure(for: .timedOut) == .timeout)
        #expect(URLSessionSiteProbe.failure(for: .notConnectedToInternet) == .deviceOffline)
        #expect(URLSessionSiteProbe.failure(for: .cannotFindHost) == .unreachable)
        #expect(URLSessionSiteProbe.failure(for: .serverCertificateHasBadDate) == .certificate)
    }
}
