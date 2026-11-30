# Prior art

Checked on 2026-11-29, before writing any code. Star counts weren't available for most projects; "commits" and "created" come from the GitHub repository pages.

## Bottom line

The space is crowded. In 2026 roughly a dozen Mac apps put Cloudflare quick tunnels in the menu bar. **Barflare** (paid, closed source) and **Teitunnel** (MIT, cross-platform) are the strongest overall. **Harbor** (Tauri) comes closest to this app's core idea of watching cloudflared processes that are already running.

Nearly every app *starts and manages its own* tunnels. Few *observe* the whole machine: every cloudflared process, however it was started (terminal, script, launchd, another tool), with its real public URLs and health. Nothing native and free combines that with a one-step "share this port" action.

So Tunnelglass doesn't fill an empty niche. It's a focused, polished, open-source take on an existing idea, and it should be pitched that way.

## What exists

| Project | Type | License / price | Maturity | Sees tunnels it didn't start? | Notes |
|---|---|---|---|---|---|
| [Barflare](https://barflare.app) | Native menu bar | Closed, £15 | Polished, Product Hunt launch | Yes: ports, local and account tunnels, remote hosts | The strongest product. Broad scope: port scanner, Conductor, agent API, its own `barflare.dev` domain. |
| [Teitunnel](https://teitunnel.teispace.com) ([GitHub](https://github.com/teispace/teitunnel)) | Native app (macOS, Windows, Linux) + CLI | MIT, free | Large feature set, Homebrew cask | Imports config.yml; account routes | A full "Cloudflare Tunnel IDE": domains, request inspector, review-before-apply. Much heavier than a menu bar glance. |
| Harbor ([getharbor.dev](https://getharbor.dev), `f312213213/harbor`) | Tauri + React menu bar | MIT | Website live; the GitHub repo returned 404 when checked | Yes: "live sync with cloudflared", health, quick tunnel support | Closest in concept, but it's a port monitor first and not native Swift. Couldn't inspect its code. |
| Harbor ([ftchvs](https://ftchvs.github.io/harbor)) | Native port monitor | Free, notarized | v1.0 | Shows the public endpoint for cloudflared, ngrok, and ssh -R tunnels | A different app with the same name. Tunnels are a small part of it. |
| [TunnelBar](https://github.com/usmslm102/tunnelbar) (usmslm102) | Native SwiftUI/AppKit | MIT | 16 commits, Oct 2026 | **No.** The README says quick tunnels made outside the app can't be discovered | Focus: email-protected quick shares. Lists account named tunnels through the CLI. |
| [TunnelBar](https://tunnelbar.dev) (tunnelbar.dev) | Native | Free | v1 | No | Paste a localhost URL, get a quick tunnel. Same name as the one above. |
| [DevBar](https://github.com/kv5t/devbar) | Native SwiftUI | MIT | 3 commits | No | Port scanner with "Flare" (quick tunnel) and Docker. Reads the URL from cloudflared's stderr. |
| [CloudflareTunnelManager](https://github.com/lisenhuang/CloudflareTunnelManager) | Native window + menu bar | No license file seen | 10 commits | Its own tunnels | ngrok-style manager: create quick or named tunnels, DNS, logs, Keychain. |
| [TunnelFlares](https://tunnelflares.simonefolador.com) | Native menu bar | Free, notarized | v1.0.1 | No | Runs token (dashboard-managed) tunnels and stores the tokens in Keychain. |
| [Manfath](https://manfath.dev) | Native port monitor | MIT | v1.0, Homebrew cask | No | Ports, kill, and tunnels through Cloudflare or ngrok. |
| [OpenTraffic](https://github.com/Medda-systems/OpenTraffic) | Native menu bar | Open source | Active | No | Sharing with live cursors and comments. Several providers. |
| [trydash](https://github.com/mikzero/trydash) | Local web dashboard (Node) | GPL-3.0 | 43 commits | Its own | Quick tunnel dashboard with QR, webhook replay, logs. |
| [cloudflare-tunnel-buddy](https://github.com/itsmereal/cloudflare-tunnel-buddy) | Node app in Terminal | No license seen | 2 commits | Imports external tunnels | Interactive TUI, not a menu bar app. |
| Barflare-like Cloudflare menu bars: FlareBar, MenuFlare, CloudflareStatusBar | Native | Mixed | Mixed | n/a | Workers, Pages, and usage dashboards. Not tunnels. |

The technique this app relies on is confirmed in [cloudflare/cloudflared#1256](https://github.com/cloudflare/cloudflared/issues/1256): `GET http://127.0.0.1:<metrics>/quicktunnel` returns `{"hostname": "…trycloudflare.com"}`, and `/ready` returns `readyConnections`. When `--metrics` isn't given, cloudflared binds the first free port in 20241–20245.

## How Tunnelglass differs

1. **It observes first.** It lists *every* cloudflared tunnel on the Mac: one started with `cloudflared tunnel --url` in a terminal, a `brew services` or `cloudflared service install` launchd job, a named tunnel from `config.yml`, or one started by another tool. URLs come from cloudflared itself (`/quicktunnel`, config ingress), not from scraping logs.
2. **It does one thing in a single panel.** You see what's exposed, copy or open the URL, and stop it, plus one action: share something already running (picked from a list of detected local web servers), and the link is copied once the edge connection is up.
3. **It's small and trustworthy.** Native SwiftUI, a 1.9 MB universal app, no bundled binaries, no account, no telemetry, no network calls except to loopback metrics servers. It doesn't modify your cloudflared config: quick tunnels it starts use an empty config, so a named tunnel in `~/.cloudflared/config.yml` can't take over.
4. **It's honest about health.** A green dot means `/ready` reports edge connections. Orange means the process is running but not connected. Gray means no metrics server was found.

What it deliberately doesn't do: a full port monitor (it only lists web servers, to pick what to share), creating named tunnels or DNS, request inspection, or account management. Barflare and Teitunnel already cover those well.

## Name

**Tunnelglass**: a looking glass for your tunnels. As of 2026-11-29 there's no Homebrew cask named `tunnelglass` and no GitHub repository matching it.

Names rejected because they're taken: TunnelBar (two apps), FlareBar (two), Flarewatch (a crypto analytics site), Portlight (a localhost toolkit and an iOS SSH app), Tunnelwise (a paid tunneling app), Peephole (an IP camera menu bar app), Harbor (two port monitors). A trademark search hasn't been done.
