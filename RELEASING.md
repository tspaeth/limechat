# Creating an Ad-hoc GitHub Beta

This workflow creates a reviewable GitHub draft release without Apple
Developer credentials. It does not create a notarized public distribution.

## What the Workflow Produces

For tags matching `v*-beta.*`, GitHub Actions:

1. runs the regression tests;
2. builds the regular Universal macOS app;
3. applies the documented ad-hoc test signature;
4. packages the app, license texts, README, and distribution notice;
5. writes a SHA-256 checksum; and
6. creates a **draft pre-release** containing both files.

The draft must be reviewed and published manually on GitHub. The
`legacy_profile` build is never packaged.

## Creating a Beta

Start from a clean, tested commit. Use a numeric application version followed
by a beta number:

```sh
git tag -a v3.0.0-beta.1 -m "LimeChat 3.0.0 beta 1"
git push fork v3.0.0-beta.1
```

Review the workflow result and draft release on GitHub before publishing it.
Confirm that:

* the workflow succeeded;
* the ZIP and `.sha256` files are attached;
* the release points to the intended commit;
* the release remains marked as a pre-release; and
* the non-notarized and unsandboxed-build warnings are prominent;
* the app has Hardened Runtime and the Library Validation exception;
* the app does not contain the App Sandbox entitlement; and
* the updater is still dormant: the app has no `SUFeedURL` and `SUPublicEDKey`
  unless this release deliberately enables Sparkle, in which case the feed URL
  must be HTTPS and the EdDSA public key must match the signing key.

Never commit Apple certificates, private keys, API keys, app-specific
passwords, provisioning profiles, or exported signing identities. If
Developer ID distribution is added later, all credentials must be stored as
encrypted GitHub Actions secrets or kept exclusively in the local Keychain.
