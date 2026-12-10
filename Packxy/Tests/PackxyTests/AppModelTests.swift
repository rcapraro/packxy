import Foundation
import Testing
@testable import Packxy

struct ConnectionStateTests {
    @Test(arguments: [
        (ConnectionState.disconnected, "Disconnected", ConnectionState.Indicator.bad),
        (.connecting, "Connecting…", .warn),
        (.connected(ip: "10.211.0.42", since: Date()), "Connected", .ok),
        (.dropped(reason: .networkDrop, at: Date()), "Disconnected", .bad),
        (.reconnecting, "Reconnecting…", .warn),
        (.authLocked, "Auth locked", .bad),
    ])
    func labelAndIndicator(_ state: ConnectionState, _ label: String, _ indicator: ConnectionState.Indicator) {
        #expect(state.label == label)
        #expect(state.indicator == indicator)
    }
}

struct ReasonTests {
    @Test func rawValuesAreStable() {
        let reasons: [Reason] = [.authExpired, .networkDrop, .startupFailure, .wake, .unknown]
        #expect(reasons.map(\.rawValue) == ["auth-expired", "network-drop", "startup-failure", "wake", "unknown"])
    }

    @Test func startupFailureAsksToRetry() {
        #expect(Reason.startupFailure.dialogDetail == "Enter a fresh 2FA code to retry.")
        #expect(Reason.networkDrop.dialogDetail == "Enter a fresh 2FA code to reconnect.")
    }

    @Test func wakeExplainsTheDropFirst() {
        #expect(Reason.wake.dialogDetail.hasPrefix("The VPN tunnel was dropped."))
        #expect(Reason.wake.dialogDetail.hasSuffix("Enter a fresh 2FA code to reconnect."))
    }

    @Test(arguments: [Reason.authExpired, .networkDrop, .startupFailure, .wake, .unknown])
    func everyReasonHasUserFacingText(_ reason: Reason) {
        #expect(reason.dialogTitle.hasPrefix("Packxy — "))
        #expect(!reason.notificationBody.isEmpty)
    }
}

struct PasswordChangeTests {
    private func config(user: String, domains: [String] = []) -> Config {
        var c = Config()
        c.user = user
        c.vpnDomains = domains
        return c
    }

    @Test func upperCasesAnExplicitRealm() {
        #expect(PasswordChange.defaultPrincipal(for: config(user: "jdoe@corp.local")) == "jdoe@CORP.LOCAL")
    }

    @Test func fallsBackToTheFirstSplitDNSDomain() {
        let c = config(user: "jdoe", domains: ["corp.local", "internal.example.com"])
        #expect(PasswordChange.defaultPrincipal(for: c) == "jdoe@CORP.LOCAL")
    }

    @Test func stripsADownLevelDomainPrefix() {
        #expect(PasswordChange.defaultPrincipal(for: config(user: #"CORP\jdoe"#, domains: ["corp.local"]))
                == "jdoe@CORP.LOCAL")
    }

    @Test func bareUserWithoutDomainStaysBare() {
        #expect(PasswordChange.defaultPrincipal(for: config(user: "jdoe")) == "jdoe")
    }
}

struct InstallerTemplateTests {
    @Test func sudoersGrantsOnlyTheNeededCommands() {
        let body = Installer.sudoersTemplate(username: "jdoe", openfortivpnBin: "/opt/homebrew/bin/openfortivpn")
        let grant = body.split(separator: "\n").last.map(String.init) ?? ""
        #expect(grant.hasPrefix("jdoe ALL=(root) NOPASSWD: /opt/homebrew/bin/openfortivpn, "))
        #expect(grant.contains("/sbin/route"))
        #expect(grant.contains("/usr/bin/tee /etc/resolver/*"))
        #expect(grant.contains("/usr/bin/pkill -TERM -x openfortivpn"))
    }

    @Test func sudoersConfinesPfctlToThePackxyAnchor() {
        let body = Installer.sudoersTemplate(username: "jdoe", openfortivpnBin: "/opt/homebrew/bin/openfortivpn")
        let grant = body.split(separator: "\n").last.map(String.init) ?? ""
        let pfctl = grant.components(separatedBy: ", ").filter { $0.hasPrefix("/sbin/pfctl") }
        #expect(pfctl == [
            "/sbin/pfctl -a com.apple/packxy -f -",
            "/sbin/pfctl -a com.apple/packxy -F all",
            "/sbin/pfctl -E",
        ])
    }

    @Test func pppdPeerNeverTakesTheDefaultRoute() {
        let body = Installer.peerTemplate(interval: 10, failure: 6)
        #expect(body.contains("\nnodefaultroute\n"))
        #expect(body.contains("lcp-echo-interval 10"))
        #expect(body.contains("lcp-echo-failure 6"))
    }
}
