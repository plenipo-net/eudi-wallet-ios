# EUDI reference wallet, Plenipo test build

This fork of [eudi-app-ios-wallet-ui](https://github.com/eu-digital-identity-wallet/eudi-app-ios-wallet-ui)
adds what is needed to approve a [Plenipo](https://plenipo.net) mandate: a mandate for an AI agent,
carried as OpenID4VP transaction data of type `plenipo_mandate`, which the person reads and approves
in the wallet and which a bank then verifies. It is a test build for the Plenipo sandbox, not a product,
and it is not endorsed by the European Commission. Licence: EUPL-1.2, as upstream.

## What changes

- `plenipo_mandate` is declared as a supported transaction data type next to the QES types
  (`WalletKitConfig.supportedTransactionDataTypes`); the wallet kit hands it over as raw JSON, mapped in
  `PlenipoMandateDomain`.
- The consent screen shows every field of the mandate that limits the agent: purpose, actions,
  counterparties (or "any"), payee accounts with IBAN and holder, limits per operation, in total and per
  calendar day, week and month, the number of payments allowed, the amount above which each payment needs a confirmation in the wallet,
  validity, delegation, the legal person when there is one, and the mandate id. Since library 0.11 this
  also covers the one-time mandate that confirms a single payment above that amount (spec section 6.2).
  A payee name with control or format characters, such as a right-to-left override, or an IBAN that is
  not in electronic form with a valid check is declined, so the person reads what the bank compares. The bank checks the hash of exactly these bytes. A mandate with
  a member this build does not know is not shown in part: the request is declined, as upstream does for
  transaction data it cannot display.
- The wallet kit authenticates relying parties only against the EU list of access certificate providers,
  which the Plenipo sandbox is not on, so `readerTrustPolicy` is `.warning`: an unlisted relying party is
  shown as not verified instead of being refused. Do not use this build with real credentials.
- The labels of the mandate rows are in English only.
- Still upstream in the repository: the bundle identifier and app name. The TestFlight workflow changes them
  in its own checkout (see "TestFlight").

## Build

GitHub Actions (`.github/workflows/plenipo-build.yml`, macOS 26 with Xcode 26) runs the mapping tests and
builds the dev scheme for the simulator, signed to run locally (`CODE_SIGN_IDENTITY=-`, no team or
profile) so that the app keeps its keychain access group; the step fails if the entitlements are missing.
The zipped `.app` is a run artifact, and a `plenipo-v*` tag attaches it to the release. Locally: open `EudiReferenceWallet.xcodeproj` in Xcode 26
and run the "EUDI Wallet Dev" scheme.

## Try it

This path worked on 15 November 2026 with `plenipo-v0.1.2` on an iPhone 17 Pro simulator, iOS 27 beta, in
Xcode on a Mac (Apple Silicon), as it did with the Android fork (plenipo-net/plenipo#44).

1. Download `plenipo-eudi-wallet-simulator.zip` from the latest `plenipo-v*` release (`plenipo-v0.1.2` or
   later: earlier builds are unsigned and stop at "The wallet could not read its protected data"), unzip
   it, open the Simulator (Xcode › Open Developer Tool › Simulator) with an iPhone on iOS 26 or later and
   drag `EudiWallet.app` onto it, or run `xcrun simctl install booted <path to EudiWallet.app>`. The Mac
   shows the app with a "not allowed" sign: it runs only in the simulator. Remove an earlier build first.
2. Set the PIN, then Add document › under **issuer.eudiw.dev** › "PID Combined" › the country form ›
   Maria Rossi, 1984-03-12, IT (the sandbox accounts are Maria Rossi and Luca Bianchi, 1979-11-02). The
   PID comes from `https://ec.dev.issuer.eudiw.dev`, with its status list on `https://dev.revocation.eudiw.dev`.
3. Ask for a mandate: in Claude or another MCP client with the Plenipo sandbox MCP server, or from
   https://sandbox.plenipo.net. Open the request page in Safari on the simulator, for example with
   `xcrun simctl openurl booted "https://platform.sandbox.plenipo.net/requests/<id>"`, and tap
   "Open in a wallet on this device".
4. Choose **"PID (SD-JWT VC)"**, read the mandate, turn on "I understand the risks" and Share, **within
   10 minutes** of the request. The relying party is shown as not verified (see above): that is expected
   with this build.
5. The agent's payments are then allowed or refused by the bank within the mandate. In the run: 84.30 to
   lumen-energia.example **ALLOW**, 180.00 to acquaviva.example **DENY `LIMIT_PER_OPERATION`**, 29.90 to
   telenord.example **DENY `COUNTERPARTY_NOT_PERMITTED`**.

If the relying party rejects the response ("Dispatch rejected"), the reason is in the platform's event
feed, https://platform.sandbox.plenipo.net/events. Tapping "Try again" afterwards gives
"PresentationSessionError error 3": the session is already closed, ask for a new mandate.

Open points are tracked in https://github.com/plenipo-net/plenipo/issues/35.

## TestFlight

`.github/workflows/plenipo-testflight.yml`, run by hand from the Actions page, archives the dev scheme for
devices and uploads it to App Store Connect. Before the archive, `plenipo/prepare-testflight.sh` changes the
checkout, not the repository: bundle identifier `net.plenipo.eudiwallet`, name "EUDI Wallet (Plenipo test)",
the team, automatic signing, and `plenipo/EudiWallet.plenipo.entitlements`, which leaves out Identity
Document Services. That capability is managed by Apple and needs a request; without it the ID provider
extension is not built and websites cannot ask the wallet for a document through the browser. OpenID4VP
links and QR codes, which Plenipo uses, work as before. On a pull request the workflow only checks that the
prepared project builds for the simulator.

Once, in the Apple Developer account of the team that publishes the build:

1. Certificates, Identifiers & Profiles › Identifiers: App ID `net.plenipo.eudiwallet` with App Groups
   (`group.net.plenipo.eudiwallet`); keychain sharing needs no capability.
2. App Store Connect › Apps › new app: iOS, name "EUDI Wallet (Plenipo test)", bundle ID above, SKU
   `plenipo-eudi-wallet`.
3. Users and Access › Integrations › App Store Connect API: a team key with the Admin role (automatic
   signing creates the distribution certificate and the profile). Download the `.p8` once.
4. In this repository, Settings › Secrets and variables › Actions:

```sh
gh secret set APP_STORE_CONNECT_KEY_ID -R plenipo-net/eudi-wallet-ios --body <key id>
gh secret set APP_STORE_CONNECT_ISSUER_ID -R plenipo-net/eudi-wallet-ios --body <issuer id>
base64 -i AuthKey_<key id>.p8 | gh secret set APP_STORE_CONNECT_KEY_P8 -R plenipo-net/eudi-wallet-ios
gh variable set APPLE_TEAM_ID -R plenipo-net/eudi-wallet-ios --body <team id>
```

5. Certificates › Devices: at least one registered device. Automatic signing archives with an Apple
   Development profile, and Apple creates one only for a team with a device.

Then run "Plenipo TestFlight" with a version such as `0.2.0`. When GitHub has no `macos-26` runner free (the
run is then cancelled with "The job was not acquired by Runner"), choose `macos-15-intel` in the `runner`
input. Each run makes an Apple Development certificate "Created via API" for its runner, whose private key is
lost with the runner: `plenipo/revoke-ci-certificates.py` revokes those, before the archive and at the end,
and no other certificate. The prepared checkout also skips the SwiftLint phase, since runner images carry
other SwiftLint versions than the one upstream pins. In App Store Connect › TestFlight: export
compliance (the app declares no non-exempt encryption), test information ("Test build for the Plenipo sandbox,
fictional data only; it does not work with real credentials"), internal testers first, then an external group
and its public link after Beta App Review.
