import Foundation
@testable import Totem

/// Réponses RDAP réelles relevées le 8 décembre 2026 : Verisign pour google.com (redirigé par rdap.org),
/// AFNIC pour service-public.fr (entités et serveurs de noms retirés, le reste tel quel).
enum WorkFixtures {
    static let rdapCom = #"""
{"objectClassName":"domain","handle":"2138514_DOMAIN_COM-VRSN","ldhName":"GOOGLE.COM","links":[{"value":"https:\/\/rdap.verisign.com\/com\/v1\/domain\/google.com","rel":"self","href":"https:\/\/rdap.verisign.com\/com\/v1\/domain\/google.com","type":"application\/rdap+json"},{"value":"https:\/\/rdap.verisign.com\/com\/v1\/domain\/google.com","rel":"related","href":"https:\/\/rdap.markmonitor.com\/rdap\/domain\/GOOGLE.COM","type":"application\/rdap+json"}],"status":["client delete prohibited","client transfer prohibited","client update prohibited","server delete prohibited","server transfer prohibited","server update prohibited"],"entities":[{"objectClassName":"entity","handle":"292","roles":["registrar"],"links":[{"href":"http:\/\/www.markmonitor.com","type":"text\/html","value":"https:\/\/rdap.markmonitor.com\/rdap\/","rel":"about"}],"publicIds":[{"type":"IANA Registrar ID","identifier":"292"}],"vcardArray":["vcard",[["version",{},"text","4.0"],["fn",{},"text","MarkMonitor Inc."]]],"entities":[{"objectClassName":"entity","roles":["abuse"],"vcardArray":["vcard",[["version",{},"text","4.0"],["fn",{},"text",""],["tel",{"type":"voice"},"uri","tel:+1.2086851750"],["email",{},"text","abusecomplaints@markmonitor.com"]]]}]}],"events":[{"eventAction":"registration","eventDate":"1997-09-15T04:00:00Z"},{"eventAction":"expiration","eventDate":"2028-09-14T04:00:00Z"},{"eventAction":"last changed","eventDate":"2019-09-09T15:39:04Z"},{"eventAction":"last update of RDAP database","eventDate":"2026-12-08T14:23:15Z"}],"secureDNS":{"delegationSigned":false},"nameservers":[{"objectClassName":"nameserver","ldhName":"NS1.GOOGLE.COM"},{"objectClassName":"nameserver","ldhName":"NS2.GOOGLE.COM"},{"objectClassName":"nameserver","ldhName":"NS3.GOOGLE.COM"},{"objectClassName":"nameserver","ldhName":"NS4.GOOGLE.COM"}],"rdapConformance":["rdap_level_0","icann_rdap_technical_implementation_guide_1","icann_rdap_response_profile_1"],"notices":[{"title":"Terms of Service","description":["Service subject to Terms of Use."],"links":[{"href":"https:\/\/www.verisign.com\/domain-names\/registration-data-access-protocol\/terms-service\/index.xhtml","type":"text\/html","value":"https:\/\/rdap.verisign.com\/com\/v1\/domain\/google.com","rel":"terms-of-service"}]},{"title":"Status Codes","description":["For more information on domain status codes, please visit https:\/\/icann.org\/epp"],"links":[{"href":"https:\/\/icann.org\/epp","type":"text\/html","value":"https:\/\/rdap.verisign.com\/com\/v1\/domain\/google.com","rel":"glossary"}]},{"title":"RDDS Inaccuracy Complaint Form","description":["URL of the ICANN RDDS Inaccuracy Complaint Form: https:\/\/icann.org\/wicf"],"links":[{"href":"https:\/\/icann.org\/wicf","type":"text\/html","value":"https:\/\/rdap.verisign.com\/com\/v1\/domain\/google.com","rel":"help"}]}]}
"""#

    static let rdapFr = #"""
{"rdapConformance":["rdap_level_0","icann_rdap_technical_implementation_guide_1","icann_rdap_response_profile_1"],"objectClassName":"domain","handle":"DOM000000122683-FRNIC","ldhName":"service-public.fr","status":["client transfer prohibited"],"events":[{"eventAction":"registration","eventDate":"2000-10-05T22:00:00Z"},{"eventAction":"expiration","eventDate":"2027-06-29T08:11:12Z"},{"eventAction":"last changed","eventDate":"2026-07-02T22:59:59.586664Z"},{"eventAction":"last update of RDAP database","eventDate":"2026-12-08T14:23:31.695438463Z"}],"links":[{"href":"https://rdap.nic.fr/domain/service-public.fr","value":"https://rdap.nic.fr/domain/service-public.fr","rel":"self"}]}
"""#

    /// Réponse d'un registre qui ne publie pas de date d'expiration (forme RFC 9083 minimale).
    static let rdapWithoutExpiration = #"""
{"objectClassName":"domain","ldhName":"exemple.test","events":[{"eventAction":"registration","eventDate":"2001-02-03T04:05:06Z"}]}
"""#

    /// Certificat réel de rdap.org (ECDSA, Google Trust Services), en DER encodé base64.
    /// notBefore 29 novembre 2026 01:10:35 UTC, notAfter 27 février 2027 02:10:22 UTC (openssl x509 -dates).
    static let certificateBase64 = [
        "MIIDeDCCAx+gAwIBAgIQZb6JeXZzhMYTuV93niN8lzAKBggqhkjOPQQDAjA7MQswCQYDVQQGEwJVUzEeMBwGA1UEChMVR29vZ2xl",
        "IFRydXN0IFNlcnZpY2VzMQwwCgYDVQQDEwNXRTEwHhcNMjYxMTI5MDExMDM1WhcNMjcwMjI3MDIxMDIyWjATMREwDwYDVQQDEwhy",
        "ZGFwLm9yZzBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABKBO5wlIBz++NqwnINZIFwXBc96tXK4ncrSUqdXVC/gqMO1YEQssCoq2",
        "efKClVUqgf+XtInB3ig9JpxlU2EzUmqjggIrMIICJzAOBgNVHQ8BAf8EBAMCB4AwEwYDVR0lBAwwCgYIKwYBBQUHAwEwDAYDVR0T",
        "AQH/BAIwADAdBgNVHQ4EFgQU6V6LB8UW+P6e1iZRL5L42UAaHKgwHwYDVR0jBBgwFoAUkHeSNWfE/6jMqeZ72YB5e8yT+TgwNQYI",
        "KwYBBQUHAQEEKTAnMCUGCCsGAQUFBzAChhlodHRwOi8vaS5wa2kuZ29vZy93ZTEuY3J0MB8GA1UdEQQYMBaCCHJkYXAub3Jnggoq",
        "LnJkYXAub3JnMBMGA1UdIAQMMAowCAYGZ4EMAQIBMDYGA1UdHwQvMC0wK6ApoCeGJWh0dHA6Ly9jLnBraS5nb29nL3dlMS9iQXNF",
        "VFpOZnVlZy5jcmwwggELBgorBgEEAdZ5AgQCBIH8BIH5APcAdgAAGl0aHC2TdbZIVXj4L3Ghrm7vOX0pfIrjFXvK3uGgHgAAAaIl",
        "EYqzAAAEAwBHMEUCIQDZKJrs1THshrRNduMe0At2ZrIEHv5vu0PuXncO9RqgdgIgA5fj6iaOFlZD5pNC7hS5SOD5NNbzdMGRMW8q",
        "ImNRqVIAfQBZbmwzhpSyWXKiVsig6N2QSnboCD3ahzsBCDgoFDzuWQAAAaIlEY0KAAgAAAUANCqMgwQDAEYwRAIgUMXt8wl7fTKh",
        "rrDgyb71eMELOvoXt2wpIuz8wbd6K+QCIBWOcJjtrDgAzJx+fLk0DEPIhXNpkV3LjVJuaeXcgPtDMAoGCCqGSM49BAMCA0cAMEQC",
        "IDvUwMWlblw5XbZBhQ/8NHfLhz3y1oFhhJ5hiG5XgYvwAiAVjpotFcLiauKg/aKGpXjWouicw4kJ3XKkFSD4T7VtZA==",
    ].joined()

    static var certificateDER: Data { Data(base64Encoded: certificateBase64)! }
}
