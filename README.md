# Tunnelglass

**See every Cloudflare Tunnel running on your Mac, from the menu bar.**

Tunnelglass is a small native macOS app (SwiftUI, no Electron) that finds every running `cloudflared` process and shows its public URLs and health. That includes tunnels you started in a terminal, launchd services, and named tunnels from `config.yml`. Type a port and it opens a quick tunnel, then copies the `trycloudflare.com` link once it's live.

<p align="center">
  <img src="docs/images/menu-dark.png" width="468" alt="Tunnelglass menu showing four running tunnels: two quick tunnels, a launchd service, and a named tunnel with three hostnames">
</p>

<!-- TODO: replace with a short GIF: type a port, press Return, link copied, paste in browser. -->
> 🎬 *Demo GIF coming soon.*

## Features

- **Every tunnel, however it started**: `cloudflared tunnel --url …` in a terminal, `brew services` or `cloudflared service install` launchd jobs, `cloudflared tunnel run <name>`, or other tools.
- **Real public URLs**: quick tunnel hostnames come from cloudflared's own `/quicktunnel` metrics endpoint. Named tunnel hostnames come from the ingress rules in the config file it runs with (`--config`, or the default search path).
- **Health at a glance**: green means `/ready` reports edge connections, orange means running but not connected, gray means no metrics server was found.
- **Copy, open, stop**: one click per URL. Stopping a launchd service boots out the job, so launchd doesn't restart it.
- **Share what's running, no port number needed**: Tunnelglass lists the web servers already running on your Mac by name and port, such as "node · my-app :3000". Click **Share** and the link is on your clipboard once Cloudflare reports a live connection. Anything not listed can be shared by entering its port. Quick tunnels started here stop when you quit. Tunnels started elsewhere keep running.
- **Leaves your setup alone**: quick tunnels use an empty config, so a named tunnel in `~/.cloudflared/config.yml` can't take over. No account, no telemetry. The only network calls go to cloudflared's loopback metrics servers.
- **Handles a missing cloudflared**: if it isn't installed, the menu shows how to install it.

<p align="center">
  <img src="docs/images/menu-light.png" width="380" alt="Light mode">
  &nbsp;
  <img src="docs/images/not-installed.png" width="380" alt="cloudflared not installed">
</p>

## Requirements

- macOS 14 Sonoma or later (Apple silicon or Intel)
- [`cloudflared`](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/downloads/): `brew install cloudflared`

## Build from source

You need Xcode 16 or later, or the Swift 6 toolchain.

**In Xcode:** open `Tunnelglass.xcodeproj`, choose the `Tunnelglass` scheme and My Mac, then press ⌘R to run or ⌘U to run the tests.

```sh
git clone https://github.com/Awesome-Cause/tunnelglass.git && cd tunnelglass
open Tunnelglass.xcodeproj
```

**From the command line:**

```sh
scripts/build-app.sh            # universal build → build/Tunnelglass.app
open build/Tunnelglass.app
```

- `ARCHS=arm64 scripts/build-app.sh` builds for one architecture only, which is faster.
- `swift test` runs the parser and discovery tests.
- The Xcode project is generated from `project.yml`. After adding source files, run `brew install xcodegen && xcodegen`.

The script ad-hoc signs the app. Set `SIGN_IDENTITY="Developer ID Application: …"` to sign it for distribution.

## How it works

| Question | Source |
|---|---|
| Which tunnels are running? | `ps` and the exact argv from `sysctl(KERN_PROCARGS2)`, keeping `cloudflared` processes that serve a tunnel (not `access`, `tunnel list`, and so on) |
| Where is its metrics server? | `--metrics` or `metrics:` in config, then the ports it listens on (`lsof`), then 20241–20245 for processes owned by other users |
| Quick tunnel URL | `GET /quicktunnel` → `{"hostname": "…trycloudflare.com"}` |
| Named tunnel URLs | `ingress[].hostname` in the config cloudflared would load |
| Health | `GET /ready` → `readyConnections` |
| Shareable servers | Your processes listening on TCP (`lsof`), skipping ephemeral ports, databases and known background apps, kept when `HEAD /` returns a page, redirect or login wall (checked once per process) |
| Is it a service? | `launchctl list` (user agents) and `/Library/LaunchDaemons` (system daemons) |

Discovery and parsing live in the UI-free `TunnelKit` module, which has unit tests. The app polls every 4 seconds and whenever the menu opens.

## Install with Homebrew (planned)

There's no release yet. The plan:

1. Sign with a Developer ID certificate and notarize with `notarytool`, so Gatekeeper opens the app without warnings. This needs an Apple Developer Program membership.
2. Attach `Tunnelglass-<version>.zip` to a GitHub release.
3. Publish a cask in a personal tap (`<owner>/homebrew-tap`):

   ```ruby
   cask "tunnelglass" do
     version "0.1.0"
     sha256 "…"
     url "https://github.com/<owner>/tunnelglass/releases/download/v#{version}/Tunnelglass-#{version}.zip"
     name "Tunnelglass"
     desc "Menu bar app showing running Cloudflare Tunnels and their public URLs"
     homepage "https://github.com/<owner>/tunnelglass"
     depends_on macos: ">= :sonoma"
     depends_on formula: "cloudflared"
     app "Tunnelglass.app"
     zap trash: ["~/Library/Application Support/Tunnelglass", "~/Library/Logs/Tunnelglass",
                 "~/Library/Preferences/com.danielhayessmith.Tunnelglass.plist"]
   end
   ```

   Then: `brew install --cask <owner>/tap/tunnelglass`.
4. Once the project has users and stars, submit the cask to `homebrew/cask`.

## Roadmap

- Hostnames for dashboard-managed (`--token`) tunnels through the Cloudflare API, with an optional read-only API token stored in Keychain
- QR code for a URL, for testing on a phone
- Notifications when a tunnel drops or reconnects
- Sparkle updates

## Related projects

See [docs/prior-art.md](docs/prior-art.md) for an honest comparison with Barflare, Teitunnel, Harbor, TunnelBar, and others.

## License

Made by Daniel Hayes Smith, [Awesome Cause](https://awesomecause.com).

[MIT](LICENSE), © 2026 Awesome Cause LLC. Tunnelglass is an independent project. It isn't affiliated with or endorsed by Cloudflare, Inc. Cloudflare and cloudflared are trademarks of Cloudflare, Inc.
