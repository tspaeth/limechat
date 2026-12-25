# LimeChat

LimeChat is an IRC client for Mac OS X.

* One window for multiple servers.
* Rich keyboard shortcuts for your comfortable operations.
* Fast and stable.

## About This Fork

This is an unofficial modernization fork of
[psychs/limechat](https://github.com/psychs/limechat). It is maintained
independently and is not an official LimeChat release.

The current work keeps the original interface and behavior while updating the
application for current 64-bit macOS systems. Major changes include:

* Universal Apple silicon and Intel builds targeting macOS 11 or newer.
* A WKWebView-based chat log and modern macOS notifications.
* Network.framework transports for direct IRC, TLS, DCC listeners, and SOCKS5.
* IRCv3 capability negotiation with server-time support.
* Optional per-channel scrollback restored across launches.
* Optional image uploads to ImgBB from the clipboard or drag and drop.
* Sparkle 2.9.3 integration, ready for future signed update infrastructure.

## Building

LimeChat requires Xcode 16 or newer and targets macOS 11 or newer. The release
build is a Universal Binary for Apple silicon and Intel Macs by default. The
current local verification uses Xcode 26.6; the GitHub Actions workflow uses a
macOS 15 runner.

The build needs the full Xcode app, not only the Command Line Tools. If
`xcodebuild` reports that it "requires Xcode, but active developer directory
'/Library/Developer/CommandLineTools' is a command line tools instance", install
Xcode and point the tools at it once:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept   # first use only
```

```sh
rake verify
rake test
```

### Apple silicon only builds

If you do not need the Intel slice, set `ARCHS` to build and verify only the
architectures you want. This is faster and the result runs on Apple silicon
Macs only:

```sh
ARCHS=arm64 rake verify
ARCHS=arm64 rake sign_ad_hoc
```

### Newer Xcode releases and the deployment target

The project targets macOS 11.0. Recent Xcode releases no longer support that
deployment target and fail with "The macOS deployment target
'MACOSX_DEPLOYMENT_TARGET' is set to 11.0, but the range of supported deployment
target versions is 12.0 to ...". Override it for a build without editing the
project:

```sh
MACOSX_DEPLOYMENT_TARGET=12.0 ARCHS=arm64 rake verify
```

The resulting app then runs on macOS 12 or newer only. CI and release builds
do not set it and keep the project's macOS 11.0 target.

`ARCHS` applies to `build`, `verify`, `legacy_profile`, and
`package_prerelease` (an arm64-only package is named `...-macOS-arm64-ad-hoc`
instead of `...-macOS-universal-ad-hoc`). The GitHub Actions workflows do not
set it and keep producing Universal builds.

### Tests

`rake test` runs the isolated regression tests in `Tests/`; each one compiles
only the sources it needs and does not require building the whole app. A single
suite can be run on its own, for example `rake test_dcc_filename` for the DCC
received-file-name tests.

The tests that need no AppKit are `rake test_dcc_filename` (received DCC file
names) and `rake test_network_safety` (refused DCC peer addresses and the link
scheme allowlist). CI runs `rake test` on every push and pull request.

Two scripts in `Tests/manual/` exercise the real app against hostile peers; each
describes its options at the top: `fake_dcc_peer.py` (hostile file names,
refused addresses, oversized or over-sent files) and `fake_hostile_irc.py`
(a server that never ends a line, to check the receive limit).

For local launch testing, `rake sign_ad_hoc` applies an ad-hoc signature with
Hardened Runtime. This build is deliberately unsandboxed: an ad-hoc identity
has no Apple Team ID or application identifier from which macOS can derive a
sandbox Keychain access group. Its test-only entitlement disables Library
Validation because an ad-hoc identity cannot share a Developer Team ID with
Sparkle. Developer ID builds restore the sandbox and keep Library Validation
enabled.
Developer ID signing and notarization require credentials from an Apple
Developer account and are not performed by this task.

### GitHub Beta Releases Without Developer ID

Ad-hoc signed, non-notarized beta packages can be created for community
testing:

```sh
VERSION=v3.0.0-beta.1 rake package_prerelease
```

Beta tags matching `v*-beta.*` trigger a GitHub Actions workflow that creates a
draft pre-release for manual review. These builds show a clear Gatekeeper
warning and must not be presented as notarized production releases. See
[RELEASING.md](RELEASING.md) and
[DISTRIBUTION-NOTICE.md](DISTRIBUTION-NOTICE.md).

On first launch, an unsandboxed beta imports the regular
`net.limechat.LimeChat` preferences, themes, and history from the previous
sandbox container only when no unsandboxed server profile exists. Existing
files are never overwritten. Passwords remain separate Keychain items and may
need to be entered once after changing from a sandboxed build.

### Testing With a Legacy App Store Profile

The normal development build uses the direct-distribution bundle identifier
`net.limechat.LimeChat`. Older LimeChat installations may instead keep their
configuration under `net.limechat.LimeChat-AppStore`.

For local compatibility testing, build a separate app that deliberately uses
the legacy identifier and its existing preferences:

```sh
rake legacy_profile
```

The resulting app is written to `build/LegacyProfile/LimeChat.app`. This
special build is ad-hoc signed and unsandboxed so it can read the legacy
preferences and `Application Support/net.limechat.LimeChat-AppStore` directory.
It is intended only for local testing and must not be distributed.

Quit LimeChat and back up
`~/Library/Preferences/net.limechat.LimeChat-AppStore.plist` before the first
launch. The old and new clients write the same profile. macOS may ask for
permission when the ad-hoc signed app first accesses passwords belonging to
the differently signed original application.

The direct-distribution build embeds the Universal Sparkle 2.9.3 framework.
The updater remains dormant until release infrastructure provides both an
HTTPS `SUFeedURL` and its matching `SUPublicEDKey`. Generating the EdDSA key,
publishing the appcast, and release signing are intentionally deferred to
phase three.

## Privacy and Known Limitations

* Restored channel history is optional and stored locally below
  `~/Library/Application Support/LimeChat/History`. It can be disabled or
  cleared in Preferences. A restored channel remains read-only until the
  client has successfully joined it again.
* Image uploads send the selected image to the configured third-party ImgBB
  service after confirmation. The API key is stored in the macOS Keychain.
  LimeChat inserts the returned URL into the input field but does not send it.
* SOCKS4 is no longer supported. SOCKS5 proxy connections require macOS 14 or
  newer; direct IRC and TLS connections retain the macOS 11 deployment target.
* File names offered by DCC peers are untrusted. Received files are always
  saved as a single, sanitized file name directly inside the download folder
  (`~/Downloads`, or `~/Desktop` if that does not exist); path components,
  hidden-file prefixes, and control or bidirectional-override characters are
  removed, and an existing file or symbolic link is never overwritten.
  The prompt and log show the name that will actually be used.
* A DCC peer also chooses the address LimeChat connects to and the size it
  announces. Offers naming a loopback, link-local, multicast, reserved or
  unspecified address (including `localhost` and the legacy shorthand spellings
  of such addresses) are refused, as are ports outside 1-65535 and announced
  sizes above 4 GiB, and a transfer never writes more than the announced size.
  Private LAN addresses stay allowed. Host names are not resolved for this check,
  so a name that resolves to a restricted address is not caught. Two hidden
  preferences adjust the limits, for example for testing on one machine:
  `defaults write net.limechat.LimeChat DCCAllowLocalPeers -bool YES` and
  `defaults write net.limechat.LimeChat DCCMaxReceiveSize -int <bytes>`.
* Traditional DCC transfers expose or connect to peer network addresses and
  may require firewall or router configuration. They are not relayed through
  LimeChat infrastructure.
* TLS certificate verification is on for new server profiles and for profiles
  that never stored the setting. A profile that explicitly has it turned off
  keeps that choice, and LimeChat prints a warning line each time it connects
  to such a server.
* A server, or a DCC-style peer, that sends more than 64 KiB without ending a
  line is disconnected instead of being buffered without limit.
* Only links with the schemes `http`, `https`, `ftp`, `itms`, `afp`, `irc`,
  `ircs` and `mailto` are passed to the system; other schemes are ignored.
* Inline image previews are off by default because loading an image reveals
  your IP address to whoever hosts it. They can be turned on in Preferences;
  a setting you already saved is kept.
* Channel history is stored in a directory only you can access (mode `0700`) in
  files only you can read (mode `0600`).
* Server and proxy passwords are stored in the Keychain. Only Debug builds
  (`DEBUG_BUILD`) write them to the preferences file, and an empty password is
  stored as an empty value.
* Themes are parsed with the bundled Syck YAML parser, which is old C code. It
  only reads theme files from disk, so install themes only from sources you
  trust.

Please report security issues as described in [SECURITY.md](SECURITY.md).

## Changes

See [CHANGELOG.md](CHANGELOG.md) for notable changes, including security fixes.

## Authors and Maintenance

* Satoshi Nakagawa http://github.com/psychs
* ##limechat on chat.freenode.net
* Modernization fork: Thorsten Spaeth <github@conserata.com>

## Thanks To

* Allan Odgaard  (WebViewAutoScroll and TextMate logo)
* Atsuhisa Shimazawa  (Badge images)
* Dustin Voss  (AsyncSocket)
* Eloy Duran  (RubyCocoa, crash reporter, Growl notifier, preferences patches)
* Evan Phoenix  (Inline images support)
* Fujimoto Hisa  (RubyCocoa)
* Josh Goebel  (CocoaSheet, many improvements on code and UIs)
* Jun Morimoto  (Bug fixes)
* Keiji Yoshimi  (Growl notifier patches, hot key patches)
* Kevin Ballard  (Theme support patches)
* Laurent Sansonetti  (RubyCocoa, many requests and suggestions)
* Peter Haza  (Channel name context menu patch)
* Python Software Foundation  (Python logo)
* Rails team  (Ruby on Rails logo)
* Shingo Morita  (Badge images)
* Stanley Rost  (Limelight theme)
* Stefan Rusterholz  (Many suggestions and patches)
* Takashi Tsugo  (Deep Ocean theme)
* The Growl Project  (Growl framework and logo)
* why the lucky stiff  (Syck)
* William Thimbleby  (Syck Cocoa)
* Yohei Endo  (Application icons)
* Yukihiro Matsumoto  (Ruby logo)

## License

LimeChat is copyrighted free software by Satoshi Nakagawa (psychs AT limechat DOT net).
You can redistribute it and/or modify it under the terms of
[the GNU General Public License version 2](GPL.txt).

Third-party components retain their own notices. The Sparkle notices are
available in [Frameworks/Sparkle-LICENSE.txt](Frameworks/Sparkle-LICENSE.txt);
the remaining notices are kept with their respective source or resource files.
