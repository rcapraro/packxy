import Foundation
import Testing
@testable import Packxy

struct ConfigStoreTests {
    @Test func parsesAHandEditedFile() {
        let text = """
        # comment
        export FORTI_HOST=vpn.example.com
        FORTI_PORT = 10443
        FORTI_USER="jdoe"
        FORTI_PASS='p@ss word'
        FORTI_REALM=staff
        FORTI_NO_FTM_PUSH=1
        FORTI_OTP_PROMPT=Token:
        VPN_ROUTES=10.0.0.0/8, 192.168.0.240/32,,
        VPN_DNS=10.0.0.1
        VPN_DOMAINS="corp.local,internal.example.com"
        VPN_TEST_HOSTS=db.corp.local
        VM_NAT_SOURCES=192.168.64.0/24, 192.168.65.0/24

        UNKNOWN=ignored
        not a key value line
        FORTI_OTP=123456
        """
        let c = ConfigStore.parse(text)

        #expect(c.host == "vpn.example.com")
        #expect(c.port == "10443")
        #expect(c.user == "jdoe")
        #expect(c.password == "p@ss word")
        #expect(c.realm == "staff")
        #expect(c.noFTMPush)
        #expect(c.otpPrompt == "Token:")
        #expect(c.vpnRoutes == ["10.0.0.0/8", "192.168.0.240/32"])
        #expect(c.vpnDNS == "10.0.0.1")
        #expect(c.vpnDomains == ["corp.local", "internal.example.com"])
        #expect(c.vpnTestHosts == ["db.corp.local"])
        #expect(c.vmNATSources == ["192.168.64.0/24", "192.168.65.0/24"])
    }

    @Test func onlyOneEnablesTheFTMPushFlag() {
        #expect(!ConfigStore.parse("FORTI_NO_FTM_PUSH=true").noFTMPush)
        #expect(!ConfigStore.parse("FORTI_NO_FTM_PUSH=").noFTMPush)
    }

    @Test func unescapesDoubleQuotedValues() {
        let c = ConfigStore.parse(#"FORTI_PASS="a\"b\\c""#)
        #expect(c.password == #"a"b\c"#)
    }

    @Test func serializedConfigParsesBackIdentically() {
        var c = Config()
        c.host = "vpn.example.com"
        c.port = "443"
        c.user = #"CORP\jdoe"#
        c.password = #" p@ss "w#rd"=x,'y' "#
        c.trustedCert = "abc123"
        c.realm = "staff"
        c.noFTMPush = true
        c.otpPrompt = "Enter token:"
        c.vpnRoutes = ["10.0.0.0/8", "192.168.0.240/32"]
        c.vpnDNS = "10.0.0.1"
        c.vpnDomains = ["corp.local", "internal.example.com"]
        c.vpnTestHosts = ["db.corp.local"]
        c.vmNATSources = ["192.168.64.0/24", "192.168.65.0/24"]

        #expect(ConfigStore.parse(ConfigStore.serialize(c)) == c)
    }

    @Test func emptyConfigRoundTrips() {
        #expect(ConfigStore.parse(ConfigStore.serialize(Config())) == Config())
    }

    @Test func savesWithOwnerOnlyPermissionsAndLoadsBack() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("packxy-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("nested/packxy.conf")

        var c = Config()
        c.host = "vpn.example.com"
        c.password = "secret"
        try ConfigStore.save(c, to: url)

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        #expect(ConfigStore.load(from: url) == c)
    }

    @Test func missingFileLoadsAsEmptyConfig() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("packxy-missing-\(UUID().uuidString).conf")
        #expect(ConfigStore.load(from: url) == Config())
    }

    @Test func derivedFlags() {
        var c = Config()
        #expect(!c.hasSplitTunneling)
        #expect(!c.hasSplitDNS)
        #expect(!c.hasMinimumCredentials)

        c.vpnRoutes = ["10.0.0.0/8"]
        c.vpnDNS = "10.0.0.1"
        #expect(c.hasSplitTunneling)
        #expect(!c.hasSplitDNS)
        c.vpnDomains = ["corp.local"]
        #expect(c.hasSplitDNS)

        c.host = "vpn.example.com"
        c.user = "jdoe"
        #expect(!c.hasMinimumCredentials)
        c.password = "secret"
        #expect(c.hasMinimumCredentials)
    }
}
