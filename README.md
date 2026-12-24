<p align="center">
  <img src="assets/icon.png" alt="Packxy icon" width="128" height="128">
</p>

<h1 align="center">Packxy</h1>

<p align="center">
  <em>Keep calm and Pack through the Proxy VPN.</em>
</p>

<p align="center">
  <a href="https://github.com/rcapraro/packxy/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/rcapraro/packxy?sort=semver"></a>
  <a href="https://github.com/rcapraro/packxy/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/rcapraro/packxy/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/rcapraro/packxy/actions/workflows/release.yml"><img alt="Release build" src="https://github.com/rcapraro/packxy/actions/workflows/release.yml/badge.svg"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/arch-arm64-informational">
  <img alt="Swift 5.9+" src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&amp;logoColor=white">
  <a href="https://github.com/rcapraro/packxy/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/rcapraro/packxy/total"></a>
</p>

macOS split tunneling for FortiGate VPN, packaged as a native menu-bar
app. Runs `openfortivpn` natively on the host, creating a `ppp0`
interface, then routes only your internal IP ranges through the VPN —
everything else stays direct.

## Quick start

On macOS 14+ with Apple Silicon:

```sh
brew install openfortivpn
curl -fsSL https://api.github.com/repos/rcapraro/packxy/releases/latest \
  | grep -o '"browser_download_url": *"[^"]*-darwin-arm64.app.tar.gz"' \
  | cut -d '"' -f 4 | xargs curl -fL -O
tar -xzf Packxy-*-darwin-arm64.app.tar.gz
mv Packxy.app /Applications/
open /Applications/Packxy.app
```

Then follow [Install](#install) from step 3. Every
[release](https://github.com/rcapraro/packxy/releases) lists its
changes and a `checksums.txt` to verify the download against.

The app is ad-hoc signed, not notarized. `curl` doesn't mark the file as
downloaded from the internet, so Gatekeeper lets it open. If you
download the archive with a browser instead, macOS blocks the first
launch: allow it under System Settings → Privacy & Security → **Open
Anyway**, or run `xattr -dr com.apple.quarantine /Applications/Packxy.app`.

## Contents

- [How it works](#how-it-works)
- [Install](#install)
- [Use](#use)
- [Config file](#config-file)
- [Build](#build)
- [Releasing](#releasing)
- [Layout](#layout)
- [Uninstall](#uninstall)
- [Troubleshooting](#troubleshooting)

## How it works

```
 macOS host
 ─────────
   apps                                ┌──────────────────┐
    │                                  │  FortiGate VPN   │
    ├─ default route (en0/Wi-Fi)       │   gateway        │
    │  ────→ Internet                  └──────────────────┘
    │                                            ▲
    └─ specific routes (VPN_ROUTES)              │ TLS
       ────→ ppp0 ────→ openfortivpn ────────────┘
                       (subprocess spawned by Packxy.app)
```

Packxy is a Swift / SwiftUI menu-bar app (macOS 14+). It owns the
`openfortivpn` lifecycle, the split-tunnel routes / `/etc/resolver`
files, and the reconnect-on-drop flow. All protocols (SSH, Git, HTTP,
HTTPS, etc.) work transparently because `ppp0` is a real macOS kernel
interface.

The host's default route and `/etc/resolv.conf` are **not** modified:
only the configured CIDRs go through the VPN, only the configured
domains use the VPN DNS server (via `/etc/resolver/`).

Because `set-routes = 0` / `set-dns = 0` make `openfortivpn` discard
what the gateway announces, Packxy recovers it from the log and reports
it in the activity log: the pushed nameservers, and any pushed split
routes — which it also installs, on top of `VPN_ROUTES`. (This needs
`--pppd-ipparam=openfortivpn`, which Packxy passes: openfortivpn only
prints the pushed routes when that option is set.) Routes broader than
a `/8` are refused, since a pushed `0.0.0.0/0` against `ppp0` would be
a full tunnel. FortiGates configured for full tunnel push no split
routes at all; Packxy says so explicitly, because in that case
`VPN_ROUTES` is the *only* thing deciding what reaches the corporate
network.

### Split tunneling — four locks

Out of the box, `openfortivpn` and macOS would both try to put you in
**full-tunnel** mode. Packxy applies four layered controls to keep
traffic split:

**1. openfortivpn adds no routes, touches no DNS.**
The generated `/tmp/packxy/openfortivpn.conf` sets:
```
set-routes = 0          # openfortivpn does not modify the routing table
set-dns = 0             # openfortivpn does not modify /etc/resolv.conf
pppd-use-peerdns = 0    # openfortivpn does not ask pppd to import peer DNS
```

**2. pppd does not replace the default route.**
The pppd peer file at `/etc/ppp/peers/packxy` (written by the app's
Install button) contains:
```
230400                  # explicit baud rate (BSD pppd requirement on a pty)
nodefaultroute          # pppd must not become the default route
lcp-echo-interval 10    # keepalive ping every 10s
lcp-echo-failure 6      # declare link dead after 6 missed echoes (~60s)
```

**3. The default route is restored after pppd hijacks it.**
macOS' SystemConfiguration installs a default route via `ppp0` when
the interface comes up — even with `nodefaultroute`. Packxy captures
the original default route before launching openfortivpn and re-adds
it once `ppp0` is up, undoing the hijack.

**4. Explicit routes for VPN_ROUTES only.**
Packxy adds `route add -net <cidr> -interface ppp0` for each CIDR in
the configured `VPN_ROUTES`. Everything else continues to use the
host's normal default route.

If the exact prefix is already in the table on another interface —
typically a home LAN on `192.168.0.0/24` reusing the corporate range —
the kernel keeps that route, so the log warns that the range will not
go through the VPN. Add the internal hosts you need as `/32` entries:
the longest prefix wins, so `192.168.0.240/32` reaches ppp0 while the
rest of the LAN stays local. (Renumbering the home LAN avoids the
clash entirely.) A `/32` can also be blocked by the ARP cache, when
something kept talking to that address over the LAN while the tunnel
was down: Packxy flushes such a learned entry and retries, and only
warns if that fails.

Teardown only removes what Packxy created. A CIDR that was already in
the routing table is never deleted: BSD
`route delete` matches on the destination and ignores the interface, so
tearing down a merely-present prefix would rip out the host's own LAN
route. The purge runs on reconnect and on an unexpected openfortivpn
exit too, not just on **Disconnect**.

## Install

1. `brew install openfortivpn`, then grab a release (see
   [Quick start](#quick-start)) or build the app (`make build` — see
   [Build](#build)).
2. Open `Packxy.app` (`/Applications/Packxy.app`, or `dist/Packxy.app`
   for a local build) and grant macOS notification permission when
   prompted.
3. Click the Packxy menu-bar icon → **Settings…** → **Installation** →
   **Install…**. macOS asks for your admin password and writes:
   - `/etc/sudoers.d/packxy` — grants the current user passwordless
     sudo for `openfortivpn`, `pkill -x openfortivpn`, `route`,
     `tee/rm/mkdir` on `/etc/resolver/*`, and `pfctl` load/flush on the
     `com.apple/packxy` anchor plus `pfctl -E` (VM NAT).
   - `/etc/ppp/peers/packxy` — pppd peer file with the split-tunnel
     options.
4. Switch to the **Connection** pane and fill in: host, port,
   username, password (stored 0600 in `~/.config/packxy.conf`),
   optional realm / trusted cert.
5. Switch to **Split tunneling** and add at least one CIDR under
   *Routes*; optionally set the internal DNS server and the domains
   it serves, plus one or more hostnames under *Reachability check*.
6. **Save** (⌘S) in the bar at the bottom of the pane.

Optional: **General → Launch Packxy at login** registers the app via
`SMAppService`; macOS will prompt once in System Settings → Login Items
to confirm.

### The Settings window

A sidebar of four panes, with the running version pinned at the bottom
of it so you always know which build you're configuring:

- **General** — *Startup*: the **Launch Packxy at login** toggle. If
  macOS wants confirmation, an *Approval needed* section appears with
  an **Open Login Items** button; the toggle reverts if registration
  fails, so it never claims more than launchd actually has.
- **Installation** — *Status*: installed / missing, plus the resolved
  paths of `/etc/sudoers.d/packxy`, `/etc/ppp/peers/packxy`, the
  `openfortivpn` binary (red if Homebrew hasn't got it) and
  `~/.config/packxy.conf`, each with a reveal-in-Finder button.
  *Actions*: **Install…**, or **Reinstall…** / **Uninstall…** once
  installed.
- **Connection** — *Gateway*: host, port. *Credentials*: username and
  password, the latter with a show/hide eye so you can check what's
  stored, and a **Change…** button for the domain password (see
  below). *Advanced*: trusted cert (sha256 fingerprint), FortiGate
  realm, a **Disable FTM push** toggle, and an OTP-prompt override for
  gateways whose prompt wording openfortivpn doesn't match.
- **Split tunneling** — *Routes*: the `VPN_ROUTES` list, add/remove,
  with a CIDR-shape check on input. *Split DNS*: the internal resolver
  address and the domains it answers for, each written to
  `/etc/resolver/<domain>`. *Reachability check*: the `VPN_TEST_HOSTS`
  hostnames re-resolved after every connect. *Virtual machines*: the
  `VM_NAT_SOURCES` subnets NATed behind the VPN address (see
  Troubleshooting).

Connection and Split tunneling edit the config file, so they share a
save bar: an orange **Unsaved** dot whenever the in-memory config
differs from disk, **Revert** (⌘Z) and **Save** (⌘S). General and
Installation act immediately and carry no bar.

## Use

- Packxy opens the connect window by itself at launch, so the OTP
  prompt is the first thing you see. It stays quiet when a session is
  already up, and when macOS started Packxy as a login item — then you
  get the menu-bar icon only.
- Otherwise: click the menu-bar shield → **Connect…** (⌘K) → enter the
  6-digit 2FA code from your authenticator → **Connect**. The window
  then shows the live activity log, and stays open until you close it.
- The menu bar shows the live state (`🟢 Connected · 10.x.x.x` /
  `🔴 Disconnected · 5m ago` / etc.), a live throughput line while
  connected (`↓ 1,2 MB/s   ↑ 340 KB/s  ·  24 ms`), plus the active
  routes & split DNS domains. When the components aren't installed, or
  host / username / password aren't all set, it says so there and greys
  out **Connect…** rather than letting you walk into a certain failure.
- On drop (auth expired, network blip, wake from sleep), Packxy posts
  a notification and reopens the OTP prompt with a reason-tailored
  title.
- **Open status…** (⌘O) reopens the connect window while connected, so
  the activity log and the throughput graphs stay reachable after you've
  closed it — the menu itself only has room for the one-line summary.
- **Disconnect** (⌘D) from the menu bar tears down `ppp0`, removes the
  configured resolvers, and returns to a clean state.
- While a Packxy window is open the app takes a Dock tile and a ⌘-Tab
  entry so it can come forward and accept keystrokes like any normal
  app; it drops back to menu-bar-only once the last window closes.
  Quitting with a live tunnel — ⌘Q, the Dock menu or **Quit Packxy** —
  asks to confirm, then tears down routes and resolvers before the
  process exits. Logout and restart skip the prompt and tear down
  silently, so Packxy can't stall a shutdown behind a dialog.

### The connect window

One window whose contents follow the connection state, with the OTP
field focused on open and on every re-prompt so the cursor is always
where you're about to type:

- **Disconnected** — the 2FA field (non-digits stripped, capped at six)
  under a hint that counts you in (`4/6 digits…` → `Press Return to
  submit.`), with **Close** and **Connect**.
- **Connecting / reconnecting** — a spinner and the live activity log
  below it.
- **Connected** — a green check, "You can close this window", three
  **Down / Up / Ping** tiles each with a sparkline of the last minute,
  and the log of the attempt. Nothing dismisses it but you; the live
  status lives in the menu bar from here on.
- **After a drop** — the same form, retitled with the reason (auth
  expired, network drop, wake from sleep) so it matches the
  notification you just got. **Cancel** tears the tunnel down rather
  than leaving resolvers pointed at an unreachable DNS server;
  **Reconnect** retries with a fresh code. A failed attempt keeps the
  openfortivpn error in a red row above the log.
- **After four rejected codes** — a dead end explaining that Packxy
  stopped on purpose, to stay clear of the FortiGate's five-attempt
  account lockout.

### Speed and latency

While connected, both the connect window and the menu bar carry a live
readout that refreshes once a second: **Down**, **Up**, and **Ping**.
The window shows them as three tiles — the figure large with its unit
kept quiet beside it — each over a sparkline of the last 60 samples; the
menu bar carries the same three numbers on one line.

- **Down / Up** are *passive* throughput — the rate of change of
  `ppp0`'s own byte counters, read straight from the kernel. That means
  they show what is actually crossing the tunnel right now, and an idle
  tunnel honestly reads `0 bytes/s`. This is deliberately not a speed
  test: an active one would burn the bandwidth it claims to measure,
  and would have to load an internal host once a minute to do it. The
  labels say "Down"/"Up" rather than "Speed" for the same reason —
  that zero is quiet traffic, not a broken link.
- **Ping** is one ICMP echo every five seconds, and the number is only
  worth showing if the echo actually travelled through the tunnel — so
  every candidate target is vetted by asking the kernel
  (`route -n get <ip>`) whether it routes over `ppp0`, and dropped if it
  doesn't. Candidates are `ppp0`'s point-to-point peer followed by the
  nameservers the gateway pushed.

  In practice on a FortiGate the peer is rejected: it's the gateway's
  *public* address, and openfortivpn deliberately deletes the route to
  it via `ppp0` (that's the `Removing wrong route to vpn server` line in
  the log) so the tunnel's own TLS traffic doesn't tunnel itself. Pinging
  it would measure your ISP path to the concentrator — which is close
  enough to the real figure to look convincing and still be the wrong
  number. So the target is normally an internal nameserver.

  Checking the routing table rather than the CIDRs Packxy installed
  matters for the same reason: a prefix that was already in the table
  when Packxy arrived may point at another interface entirely, and for
  an RFC1918 nameserver your own LAN happens to own, that would report a
  ~1 ms LAN round-trip as though it were the tunnel's.

  If nothing answers, Ping reads `—` rather than a misleading zero. And
  if the chosen target later goes quiet, Packxy re-runs the candidates
  instead of reporting `—` for the rest of the session.

  **Down** and **Up** keep working regardless: latency is measured on its
  own clock, in its own task, so an unanswered echo — up to two seconds
  each, and a full sweep of silent candidates rather more — can never
  hold up the once-a-second throughput sample.
- Rates are quoted in SI units (MB of 1000), matching how every other
  tool the number gets compared against quotes them.
- The **Ping** figure is tinted by round-trip time, using the same
  green / yellow / red the menu-bar status dot uses: green under 60 ms,
  yellow under 150 ms, red beyond. Those thresholds are judgement calls
  tuned for an internal gateway — a couple of dozen milliseconds is a
  healthy link, and past a sixth of a second the lag is felt in an
  interactive session. VoiceOver reads the grade out loud, since the
  colour is otherwise the only thing carrying it.
- The **sparklines** trade precision for shape: they say whether a rate
  is climbing, bursting or flat, which no single number can. Down and Up
  deliberately share one vertical scale — the tiles sit side by side and
  will be read against each other, so scaling each to its own maximum
  would draw an idle upstream as busy as a saturated downstream. Each
  scale also has a floor (64 KB/s for rates, 50 ms for latency) so a
  quiet tunnel draws a flat line instead of magnifying byte-level noise
  into a mountain range. The horizontal axis is samples rather than
  seconds, so a tick stretched by a slow echo is still one even step —
  and a stretch with no latency reading leaves a visible gap in the Ping
  trace instead of being bridged, so it stays in step with the two
  traces beside it.
- No extra privileges are involved: the counters come from
  `getifaddrs(3)` inside the app, and macOS lets an unprivileged
  process send an ICMP echo. Nothing here touches the sudoers drop-in,
  so an existing install needs no refresh.

The readout stops and clears the moment the tunnel does — on
disconnect, on a drop, on sleep — so a stale rate can never be left on
screen for a tunnel that's gone. The sparkline history is discarded with
it, so a reconnect starts from an empty graph rather than splicing the
dead tunnel's samples onto the new one's.

### Activity log

The connect window carries a timestamped log of the attempt. Packxy's
own milestones interleave in real time with openfortivpn's output —
driver lines are stamped when they're read from the pipe, so the
chronology holds even when a line reaches the UI late. `WARN:` renders
orange and `ERROR:` red, except for the `Removing wrong route to vpn
server` and `Unknown authentication result: 2` warnings that appear on
every healthy connect, which are deliberately left grey (see
*Troubleshooting*).

```
15:04:01  Connecting to vpn.example.com…
15:04:01  Packxy 3.2.2 · openfortivpn 1.24.1
15:04:01  Spawning openfortivpn…
15:04:01  argv: /usr/bin/sudo -n /opt/homebrew/bin/openfortivpn -c …
15:04:06  ppp0 up at 10.211.0.42.
15:04:06  Gateway pushed DNS 10.0.0.1, 10.0.0.2.
15:04:06  Gateway pushed no split routes (full-tunnel gateway) — using configured VPN_ROUTES only.
15:04:06  Added route 10.0.0.0/8 via ppp0.
15:04:06  Added route 172.16.0.0/12 via ppp0.
15:04:06  Wrote /etc/resolver/internal.example.com → 10.0.0.1.
15:04:06  Connected — 2 route(s), 1 resolver(s).
15:04:07  Reachability check: resolving 1 host(s)…
15:04:08  Reachability: db.internal.example.com → 10.4.0.9 covered by 10.0.0.0/8.
```

The build line is logged on every attempt because replacing
`Packxy.app` does not restart a running instance — it answers "am I
looking at the binary I just built?". The `argv:` line carries no
secrets: the password lives in the 0600
`/tmp/packxy/openfortivpn.conf`, never on the command line. For the
raw, unfiltered stream see `/tmp/packxy/openfortivpn.log`.

### Reachability check

`VPN_TEST_HOSTS` (Settings → Split tunneling → *Reachability check*) is
a list of hostnames Packxy resolves after every connect. It exists for
the one failure a split tunnel cannot report on its own: the name
resolves fine, the address it returns falls outside every installed
route, so the packets leave through the host's default route and die
there with nothing in any log.

The check is **purely diagnostic** — it never adds a route, never
touches DNS, and never fails a connect. An empty list skips it.

It runs after the tunnel is up, on a background thread, so it never
delays the connect: `getaddrinfo(3)` can block for seconds. It waits
~2 s and retries up to three times, because mDNSResponder adopts a
freshly written `/etc/resolver/<domain>` asynchronously — the first
lookup can still be answered from the public resolver's cache, which
under split-horizon DNS hands back the internet-facing address and
would produce a confidently wrong warning. Only a finding that survives
the last attempt is reported, so a verdict can take a few seconds to
land in the log.

Each address is checked against the interface the kernel would
actually send it through (`route -n get`), not just against the CIDRs
Packxy configured — and only IPv4 is resolved. Each host lands on one
of these verdicts:

```
Reachability: db.internal.example.com → 10.4.0.9 covered by 10.0.0.0/8.
Reachability: db.internal.example.com → 172.20.0.5 routed via ppp0.
db.internal.example.com → 172.20.0.5 reaches ppp0 only through the default route, which points at the tunnel: no VPN_ROUTES entry (10.0.0.0/8) covers it. Add 172.20.0.0/24 in Settings → Split tunneling.
db.internal.example.com → 192.168.0.240 is inside 192.168.0.0/24 but leaves via en0, not ppp0 — a local network probably uses the same range. Add 192.168.0.240/32 in Settings → Split tunneling.
db.internal.example.com → 10.4.0.9 is inside 10.0.0.0/8 but the kernel has no route to it — the tunnel or the network probably went down. Reconnect.
db.internal.example.com → 192.168.0.240 is not covered by VPN_ROUTES (10.0.0.0/8), and en0 already routes it locally. Add 192.168.0.240/32 rather than its /24 in Settings → Split tunneling.
db.internal.example.com → 172.20.0.5 is not covered by VPN_ROUTES (10.0.0.0/8). Add 172.20.0.0/24 in Settings → Split tunneling.
db.internal.example.com → 203.0.113.7 is a public address, so this lookup was not answered by the VPN DNS. Check /etc/resolver/<domain> and VPN_DOMAINS rather than adding a route.
db.internal.example.com did not resolve — check VPN_DNS and the /etc/resolver domains.
```

- **Covered** and **routed via ppp0** are the passes: the first names
  the CIDR that covers the host, the second means another ppp0 route
  (not one of yours) carries it.
- **Only through the default route**: the default route still points at
  the tunnel, so the host works now by accident and breaks once the
  default is restored. Add the suggested CIDR.
- **Inside … but leaves via en0**: the range is configured, but another
  interface — usually the home LAN — already owns it. The suggestion is
  a `/32` for that host alone.
- **No route to it**: the range is configured, but the kernel has no
  route at all — the tunnel or the network dropped mid-check.
- **Already routes it locally**: not configured, and a LAN route claims
  the address, so its `/24` would be shadowed too; add the `/32`.
- **Not covered**: a plain routing gap; the suggestion is the `/24`
  around the address, so copy it into *Routes*.
- **Public address**: deliberately **not** a route suggestion — the
  lookup never reached the VPN DNS, and routing a public `/24` into the
  tunnel would turn a DNS misconfiguration into permanent traffic
  hijacking.
- **Did not resolve**: no answer at all, which points at `VPN_DNS` or
  the `VPN_DOMAINS` resolver files rather than at routing.

All but the passes are warnings, and the *VPN_ROUTES (…)* list names
every configured range, including one another interface holds.

### Changing the domain password

**Settings → Connection → Credentials → Change…** changes the Active
Directory password through the Kerberos change-password protocol (RFC
3244). That is the protocol `kpasswd` uses, but Packxy calls it
directly through Apple's GSS framework instead of running a terminal
tool. The account defaults to `<username>@<first VPN_DOMAINS entry, upper-cased>`,
e.g. `jdoe@CORP.LOCAL`. Edit it if your realm differs.

The domain controller is found through the realm's `_kerberos` /
`_kpasswd` DNS SRV records and reached over the tunnel, so the button
only works while connected. On success, the new password is also saved
as the VPN password unless you untick that option. The current session
stays up.

## Config file

`~/.config/packxy.conf` (mode 0600) — godotenv-style KEY=VALUE. The
app reads and writes it; you can also edit it by hand:

```sh
FORTI_HOST=vpn.example.com
FORTI_PORT=443
FORTI_USER=jdoe
FORTI_PASS=…
# Optional: sha256 fingerprint of the gateway certificate.
FORTI_TRUSTED_CERT=
# Optional: FortiGate authentication realm.
FORTI_REALM=
# Optional: "1" to pass --no-ftm-push.
FORTI_NO_FTM_PUSH=
# Optional: substring openfortivpn matches for the OTP prompt.
FORTI_OTP_PROMPT=
VPN_ROUTES=10.0.0.0/8,172.16.0.0/12
VPN_DNS=10.0.0.1
VPN_DOMAINS=internal.example.com,corp.local
# Optional: hostnames checked after each connect — see Reachability check.
VPN_TEST_HOSTS=db.internal.example.com
# Optional: VM subnets NATed behind ppp0 (UTM Shared mode default shown).
VM_NAT_SOURCES=192.168.64.0/24
```

Inline `#` comments are **not** stripped — a `#` must start its own
line, or the rest of it becomes part of the value. The block above is
safe to copy verbatim.

`FORTI_OTP` is **never** persisted — it's a 30-second single-use token
that has no business living in a file.

## Build

Requires macOS 14+, Xcode Command Line Tools (Swift 5.9+ shipped with
CLT 15.3 or later), and `openfortivpn` from Homebrew:

```sh
brew install openfortivpn
make build                          # → dist/Packxy.app (ad-hoc signed)
cp -R dist/Packxy.app /Applications/ # install into /Applications
make run                            # build + open the app
make test                           # run the unit tests (Swift Testing)
make clean                          # remove dist/, build/, Packxy/.build/
```

The Makefile uses `swift build` (SPM) to compile the executable and a
sips/iconutil pipeline to wrap it into a proper `.app` bundle with an
icon and `LSUIElement=YES` (menu-bar agent, no Dock tile). No full
Xcode required.

On a Command Line Tools–only machine, the build uses the macOS 26.5 SDK
when it is installed, because the CLT don't ship the SwiftUI macro
plugin the macOS 27 SDK needs. Set `SDKROOT` to use a different SDK.
A plain `swift build` doesn't go through the Makefile, so prefix it the
same way:
`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift build`.
A plain `swift test` on such a machine additionally needs the Swift
Testing macro plugin path, which `make test` passes for you.

## Releasing

Push a `v*` tag on `main` (`git tag v3.5.0 && git push origin v3.5.0`).
The [Release workflow](.github/workflows/release.yml) builds the
arm64 `.app` with that version, then publishes the archive and
`checksums.txt` with a changelog generated by `scripts/changelog.sh`.
The changelog groups the
[conventional-commit](https://www.conventionalcommits.org/) subjects
since the previous tag into breaking changes, features, bug fixes and
other changes. Mark a breaking change with `!` (`feat!: …`) or a
`BREAKING CHANGE:` footer.

To regenerate the changelog of existing releases, for instance after
changing the script, run `scripts/backfill-release-notes.sh --dry-run`
to preview, then without `--dry-run` to apply. It replaces only the
changelog block and leaves the rest of each release's text alone.

## Layout

```
Packxy/
  Package.swift               SPM manifest
  Info.plist                  bundle metadata template
  Sources/Packxy/
    PackxyApp.swift           @main App + scenes
    Core/                     ConfigStore, ConnectionManager,
                              OpenfortivpnDriver, NetworkConfig,
                              WindowActivation, AppDelegate,
                              PowerObserver, LinkMetrics,
                              Notifications, PasswordChange, …
    UI/                       SettingsView, ConnectionWindow,
                              ChangePasswordSheet, MenuBarContent,
                              EditableList, IndicatorColor
assets/icon.svg               vector source of icon.png
                              (rsvg-convert -w 1024 -h 1024)
assets/icon.png               source for AppIcon.icns
scripts/
  changelog.sh                release notes for one tag
  backfill-release-notes.sh   rewrite notes of existing releases
.github/workflows/            CI build, tag-triggered release
Makefile
README.md
```

## Uninstall

Settings → Installation → **Uninstall…** removes the sudoers drop-in
and the pppd peer file. Then drag `Packxy.app` to the Trash. The
config file at `~/.config/packxy.conf` is left in place — delete it by
hand if you want a clean slate.

## Troubleshooting

- **`WARN: Removing wrong route to vpn server…` on every connect** —
  expected, and load-bearing. It is openfortivpn deleting the `/32`
  route to the VPN gateway that pppd pointed at `ppp0`; left in place
  it would route the tunnel's own TLS traffic into the tunnel. Packxy
  keeps this one grey rather than orange for that reason. Likewise
  `publish_entry SCDSet() failed: Success!` is harmless pppd noise.
- **`WARN: Unknown authentication result: 2` on every connect** —
  expected with an OTP gateway. The FortiGate answers the first
  `/remote/logincheck` with `ret=2` and a `tokeninfo=` field to ask for
  the second factor; openfortivpn only names `ret` 0, 1 and 6, warns on
  anything else, then sends the OTP and authenticates. Packxy keeps it
  grey; any other `ret` value stays orange.
- **The log doesn't reflect a change you just built** — replacing
  `Packxy.app` does **not** restart a running instance. Quit Packxy
  from the menu bar and reopen it. Every connect logs a
  `Packxy <version> · openfortivpn <version>` line followed by the full
  `argv:`, so you can confirm which binary and which flags are live.
- **"VPN failed to start"** — check
  `cat /tmp/packxy/openfortivpn.log` for the openfortivpn output.
  If sudo refuses, reinstall the sudoers drop-in
  (Settings → Installation → Reinstall…). The drop-in template
  changed when split-DNS support was added; older installs need a
  refresh.
- **A hostname resolves but the host is unreachable** — the address it
  answers with isn't inside any installed route, so the packets leave
  via the host's default route and are dropped. Add the host to
  *Split tunneling → Reachability check* and reconnect: the log will
  name the CIDR to add (see *Reachability check* above). Corporate
  networks frequently span more than one RFC1918 block — e.g.
  `10.0.0.0/8` *and* `192.168.0.0/24`.
- **A VM reaches the internet but not the VPN, while the Mac does** —
  in UTM *Shared* mode (or Docker Desktop, Parallels shared…) the
  guest's packets reach the Mac, follow `VPN_ROUTES` into `ppp0`, and
  leave with the guest's own source (`192.168.64.x`): vmnet only NATs
  on the primary interface, so the FortiGate drops them.
  `sudo tcpdump -ni ppp0 icmp` while the guest pings shows it. Add the
  guest subnet (`ipconfig` / `ip addr` in the VM; UTM defaults to
  `192.168.64.0/24`) under *Split tunneling → Virtual machines* and
  reconnect; `sudo pfctl -a com.apple/packxy -s nat` shows the rule.
  Installs made before this feature need **Reinstall…** once to grant
  `pfctl`. A VM in *Bridged* mode on the same LAN as the target never
  goes through the Mac; switch it to Shared.
- **Packxy has a Dock icon all of a sudden** — expected. The app is an
  `LSUIElement` agent, the weakest claimant under macOS' cooperative
  activation model, and a window opened from that state lands behind
  whatever had focus and never gets keystrokes. Packxy therefore
  becomes a regular app for as long as a window is on screen, and
  reverts to menu-bar-only when the last one closes.
- **OTP rejected repeatedly** — Packxy stops after 4 failed attempts
  to avoid the FortiGate 5-attempt account lockout. Disconnect and
  reconnect manually when ready.
- **Menu-bar item gone after rebuild** — `pkill -f "Packxy.app"` and
  `open dist/Packxy.app` to relaunch.

## License

(unspecified)
