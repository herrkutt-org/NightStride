# NightStride

NightStride is an iPhone app that reads your steps and heart rate from Apple Health and uploads them to your own self-hosted [Nocturne](https://github.com/nightscout/nocturne) server. You build it yourself in GitHub Actions and install it from TestFlight, the same way Loop and Trio browser builds work. No Mac is needed.

NightStride is not a medical device. Do not use it for treatment decisions.

## What it does

- Reads step counts and heart rate from Apple Health, read-only.
- Groups them into 5-minute buckets: step sums and average heart rate.
- Uploads the buckets to your Nocturne server. The first upload backfills the last 30 days.
- Syncs on a schedule you choose (1h, 4h, 12h or Daily), when you open the app, and when Health has new data.

## Privacy

NightStride sends only the fields below, and only to the Nocturne server you sign in to.

Step record:

| Field | Value |
| --- | --- |
| `timestamp` | Start of the 5-minute bucket (UTC, ISO 8601) |
| `utcOffset` | Your time zone offset in minutes at that time |
| `metric` | Steps in the bucket (whole number; empty buckets are not sent) |
| `source` | `0` |
| `device` | `iPhone` (a fixed string) |
| `app` | `NightStride` (a fixed string) |
| `dataSource` | `nightstride` (a fixed string) |
| `syncIdentifier` | `nightstride:steps:<bucket start, Unix seconds>` |

Heart rate record:

| Field | Value |
| --- | --- |
| `timestamp` | Start of the 5-minute bucket (UTC, ISO 8601) |
| `utcOffset` | Your time zone offset in minutes at that time |
| `bpm` | Average heart rate in the bucket (whole number) |
| `accuracy` | `0` |
| `source` | `0` |
| `device` | `iPhone` (a fixed string) |
| `app` | `NightStride` (a fixed string) |
| `dataSource` | `nightstride` (a fixed string) |
| `syncIdentifier` | `nightstride:hr:<bucket start, Unix seconds>` |

Never read or sent: the source or source revision of a sample, Apple Watch or other device names, sample metadata, or the name of your iPhone. The app reads only each bucket's start time and its summed or averaged value.

Other points:

- Health access is read-only, and only for steps and heart rate. The app asks to write nothing to Health.
- You sign in with the OAuth device flow. The requested scopes are `stepcount.readwrite heartrate.readwrite`.
- Tokens are stored in the iOS Keychain, on this device only, and are available after the first unlock.
- Signing out revokes the token on the server and clears the app's sync state. If you reconnect, the last 30 days are sent again. Nocturne de-duplicates records by sync identifier.

## Requirements

- A paid Apple Developer account.
- A Nocturne server you can reach from your phone.
- The six repository secrets below, as already set up for Loop or Trio: `TEAMID`, `GH_PAT`, `FASTLANE_KEY_ID`, `FASTLANE_ISSUER_ID`, `FASTLANE_KEY`, `MATCH_PASSWORD`. Set them as repository secrets in this repository, or as organization secrets. If they are organization secrets shared with your Loop repository, make sure this repository has access to them.
- A private `Match-Secrets` repository under the same GitHub owner as this repository.

Warnings before you start:

- `Match-Secrets` must be under the same GitHub owner as this repository. If it is not, validation creates a new empty one, and a new distribution certificate would be made.
- These workflows never revoke or renew certificates. If your distribution certificate has expired, renew it with the certificate workflow in your Loop repository first. Then run 3. Create Certificates again.

## One-time setup

Fork or copy this repository to the same GitHub owner as your `Match-Secrets` repository. Enable Actions. Then:

1. Run the workflow **1. Validate Secrets**. Fix anything it reports before you continue.
2. Run **2. Add Identifiers**. On the first run it creates the App ID `com.<TEAMID>.nightstride` with the HealthKit capability.
3. In App Store Connect, create a new app named "NightStride" with the bundle ID `com.<TEAMID>.nightstride`. Any SKU works. Add yourself to an internal TestFlight group.
4. Run **3. Create Certificates**.
5. Run **4. Build NightStride**. The build uploads to TestFlight.
6. When the build finishes processing, install NightStride from TestFlight on your iPhone.

A scheduled build runs on the 1st of each month (cron `33 7 1 * *`, UTC) and keeps the TestFlight build from expiring. A `Tests` workflow also runs package tests and an unsigned simulator build.

## Using the app

1. Open NightStride and allow read access to Steps and Heart Rate in the Health prompt.
2. Open the connect screen and enter your Nocturne server address. Approve the sign-in on the page the app shows you.
3. Pick an upload interval in settings: 1h, 4h, 12h or Daily. The default is Daily.

iOS decides when background refresh runs. "Daily" means about once a day, when iOS allows it. It does not mean at a fixed time. The app also syncs when you open it, and when Health has new data (the app asks Health for hourly background delivery).

Health data cannot be read while the phone is locked. If a sync is due while the phone is locked, it catches up after you unlock.

## Troubleshooting

- **No data uploaded.** Open Settings, then Health, then Data Access and Devices, then NightStride. Turn on Steps and Heart Rate. If you declined the prompt the first time, iOS does not ask again.
- **The app shows "Reconnect".** Refresh tokens expire after 90 days without use, and a revoked sign-in also needs this. Reconnect from the app. The last 30 days are sent again and Nocturne de-duplicates them.
- **A workflow fails.** Check the six secrets, as you would for Loop. Confirm that `GH_PAT` has the `repo` and `workflow` scopes and that `Match-Secrets` is under the same owner as this repository.
- **3. Create Certificates fails.** Your distribution certificate may have expired. Renew it with Loop's workflow, then run this one again.

## Credits

- [Nocturne](https://github.com/nightscout/nocturne) and the Nightscout community.
- The browser-build approach comes from LoopWorkspace.
- The app is designed to match Nocturne's look. When the Cabin and Montserrat fonts are bundled (see `NightStride/Theme/Fonts/README.md`), they are used under the SIL Open Font License. Until then the app uses the system font.

NightStride is not affiliated with or endorsed by Nocturne, Nightscout or Loop.
