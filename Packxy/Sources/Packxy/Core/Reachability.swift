// Verdicts of the post-connect reachability check: where the kernel
// actually sends a VPN_TEST_HOSTS address, measured against the CIDRs
// Packxy installed or tried to install.

import Foundation

enum Reachability {
    enum Verdict: Equatable, Sendable {
        case covered(cidr: String)
        case tunnelled
        case defaultRouteOnTunnel
        case shadowed(cidr: String, egress: String)
        case noRoute(cidr: String)
        case localClash(egress: String)
        case uncovered(suggestion: String)
        case publicAddress

        var isPass: Bool {
            switch self {
            case .covered, .tunnelled: return true
            default: return false
            }
        }
    }

    // `installed`: CIDRs that reached ppp0. `attempted`: those plus the
    // ones another interface already held.
    static func verdict(ip: String, route: RouteEntry?, installed: [String], attempted: [String]) -> Verdict {
        if let route, route.interface == "ppp0" {
            if let cidr = NetworkConfig.coveringCIDR(ip, cidrs: installed) { return .covered(cidr: cidr) }
            // Only the default route reaches ppp0: it was hijacked, and
            // the host breaks the moment it is restored.
            return route.isDefault ? .defaultRouteOnTunnel : .tunnelled
        }
        if let cidr = NetworkConfig.coveringCIDR(ip, cidrs: attempted) {
            guard let route else { return .noRoute(cidr: cidr) }
            return .shadowed(cidr: cidr, egress: route.interface)
        }
        // A public answer means the VPN DNS never saw the lookup; routing
        // that /24 into the tunnel would hijack unrelated traffic.
        guard let suggestion = NetworkConfig.suggestedCIDR(for: ip) else { return .publicAddress }
        // A LAN route already claims the address, so adding its /24
        // would only be shadowed in turn.
        if let route, !route.isDefault { return .localClash(egress: route.interface) }
        return .uncovered(suggestion: suggestion)
    }

    static func message(host: String, ip: String, verdict: Verdict, configured: [String]) -> String {
        let subject = "\(host) → \(ip)"
        let listed = configured.isEmpty ? "none" : configured.joined(separator: ", ")
        let settings = "in Settings → Split tunneling."
        switch verdict {
        case .covered(let cidr):
            return "Reachability: \(subject) covered by \(cidr)."
        case .tunnelled:
            return "Reachability: \(subject) routed via ppp0."
        case .defaultRouteOnTunnel:
            let fix = NetworkConfig.suggestedCIDR(for: ip).map { " Add \($0) \(settings)" } ?? ""
            return "\(subject) reaches ppp0 only through the default route, which points at the tunnel: "
                + "no VPN_ROUTES entry (\(listed)) covers it." + fix
        case .shadowed(let cidr, let egress):
            let fix = cidr.hasSuffix("/32") ? "" : " Add \(ip)/32 \(settings)"
            return "\(subject) is inside \(cidr) but leaves via \(egress), not ppp0 — "
                + "a local network probably uses the same range." + fix
        case .noRoute(let cidr):
            return "\(subject) is inside \(cidr) but the kernel has no route to it — "
                + "the tunnel or the network probably went down. Reconnect."
        case .localClash(let egress):
            return "\(subject) is not covered by VPN_ROUTES (\(listed)), and \(egress) already routes it locally. "
                + "Add \(ip)/32 rather than its /24 \(settings)"
        case .uncovered(let suggestion):
            return "\(subject) is not covered by VPN_ROUTES (\(listed)). Add \(suggestion) \(settings)"
        case .publicAddress:
            return "\(subject) is a public address, so this lookup was not answered by the VPN DNS. "
                + "Check /etc/resolver/<domain> and VPN_DOMAINS rather than adding a route."
        }
    }
}
