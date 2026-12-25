# Changelog

All notable changes to this fork are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). This fork has not yet
published a stable release; versions below are tagged beta builds once they
exist. Changes made before this file was introduced are described in the
[About This Fork](README.md#about-this-fork) section and in the Git history.

## [3.0.0]

### Security

* **DCC receive: fixed path traversal via the remote file name.** The file name
  in an incoming `DCC SEND` was taken from the peer and appended to the download
  folder without sanitizing it, and missing intermediate directories were
  created. A peer could offer a name such as `../../../Library/LaunchAgents/x.plist`
  and make the client write outside `~/Downloads`. In the unsandboxed ad-hoc
  beta builds that is a write with the user's full privileges. It required the
  user to accept the transfer unless DCC was set to auto-accept.
  * Received names are reduced to one safe path component (both `/` and `\`
    treated as separators), with control characters, NUL, zero-width and
    bidirectional-override characters removed, `:` replaced, leading dots and
    whitespace stripped, and the length bounded to 200 UTF-8 bytes. An empty
    result falls back to `download`.
  * The download file is created with `O_CREAT | O_EXCL | O_NOFOLLOW`, so an
    existing file or planted symbolic link is never opened or overwritten, and
    its location is verified to be directly inside the download folder before
    creation and before the final rename. If it cannot be created the transfer
    fails with an error.
  * The DCC prompt, log line, and notification show the sanitized name.
* **TLS certificate verification now defaults to on.** New server profiles
  started with verification off (the profile was created with it unset, and the
  Server dialog displayed that), and any profile saved before the setting
  existed was treated the same way. Both now default to on. A profile that
  explicitly stores "off" keeps it, which means servers created by earlier
  versions with the checkbox unticked stay unverified; LimeChat now prints a
  warning each time it connects to a TLS server with verification off.
* **Receive limit for IRC connections.** The receive buffer had no upper bound,
  so a server that never ended a line could exhaust memory. A connection is now
  closed with an error once more than 64 KiB arrive without a line ending.
* **DCC receive limits.** Offers whose address is loopback, link-local,
  multicast, reserved or unspecified (including `localhost`, IPv4-mapped IPv6
  forms, and shorthand spellings such as `127.1`) are refused, as are ports
  outside 1-65535 and announced sizes above 4 GiB. A transfer no longer writes
  more than the announced size. Host names are not resolved for the address
  check. Hidden preferences `DCCAllowLocalPeers` and `DCCMaxReceiveSize` adjust
  the limits.
* **Link scheme allowlist.** Links activated in the log, and links opened from
  the menu, are only passed to the system for the schemes `http`, `https`,
  `ftp`, `itms`, `afp`, `irc`, `ircs` and `mailto`. The log itself only creates
  links for `http`, `https`, `ftp`, `itms` and `afp`, so this is a safeguard
  against any other route to `NSWorkspace`.

### Changed

* Inline image previews are off by default, because loading an image reveals the
  viewer's IP address to its host. A setting saved earlier is kept.
* Channel history is stored in a directory with mode `0700` and files with mode
  `0600`.
* The `Build` workflow now runs `rake test` before building; previously only
  the tag-triggered workflow ran the regression tests.
* `rake verify` checks the architectures selected by `ARCHS` rather than always
  requiring both `arm64` and `x86_64`, and `rake package_prerelease` names the
  package after them (`universal` for the default).

### Added

* `Tests/DCCFileNameTests.m` (`rake test_dcc_filename`) and
  `Tests/NetworkSafetyTests.m` (`rake test_network_safety`), both part of
  `rake test`.
* `Tests/manual/fake_dcc_peer.py` and `Tests/manual/fake_hostile_irc.py` for
  manually testing hostile DCC offers and a server that never ends a line.
* `ARCHS` environment variable for the Rakefile, for example
  `ARCHS=arm64 rake verify` for an Apple silicon only build. Universal remains
  the default.
* `MACOSX_DEPLOYMENT_TARGET` environment variable for the Rakefile, for Xcode
  releases that no longer support the project's macOS 11.0 target, for example
  `MACOSX_DEPLOYMENT_TARGET=12.0 rake verify`. The project setting is unchanged.
* README: instructions for `xcode-select`, Apple silicon only builds, the
  deployment target override, the tests, and the privacy and security behavior
  above. `RELEASING.md`: a check that the Sparkle updater stays dormant unless
  deliberately enabled.

### Reviewed, no change needed

* **Password storage.** Only Debug builds define `DEBUG_BUILD` and write server,
  nick and proxy passwords to the preferences file. Release builds store them
  in the Keychain; the preferences file only receives an empty value when there
  is no password. A cleared password leaves its old Keychain item in place, but
  removing it would also delete the item if a Keychain read had failed
  transiently, so that is left as is.
* **`disable-library-validation` entitlement.** Present only in the ad-hoc
  test entitlements, as documented in the README; Developer ID builds keep
  Library Validation.
* **Syck YAML parser.** It is only fed theme files read from disk, never
  network data.
* **Sparkle.** Dormant until an HTTPS `SUFeedURL` and `SUPublicEDKey` exist.

### Known limitations

* DCC host names are not resolved before connecting, so a name that resolves to
  a restricted address is not refused, and private LAN addresses are allowed.
* A DCC peer can still make the client connect to any non-restricted address
  and port that it names.
