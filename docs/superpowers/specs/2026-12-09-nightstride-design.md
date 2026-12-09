# NightStride — Design

Date: 2026-12-09
Repo: `herrkutt-org/NightStride` (public — keeps GitHub Actions macOS minutes free, like Loop/Trio)

## Intent

A personal iPhone app that copies **step count** and **heart rate** from Apple Health
into the owner's self-hosted **Nocturne** server (a Nightscout-compatible diabetes data
platform, https://getnocturne.dev, source https://github.com/nightscout/nocturne).
Nocturne already has storage and reports for steps and heart rate but no Apple Health
source; NightStride fills that gap so activity shows up alongside glucose data.

It runs unattended in the background, uploads on a user-chosen interval (default daily),
and is built and shipped to TestFlight entirely from GitHub Actions — the owner has no
Xcode, but has the Loop/Trio "browser build" GitHub secrets and a paid Apple Developer
account.

## Goals

- Read steps and heart rate from HealthKit, aggregate into 5-minute buckets, upload to
  Nocturne's v4 API.
- First successful sign-in backfills the last 30 days; afterwards upload only what is new.
- Background uploads at a user-selectable interval: 1 h, 4 h, 12 h, Daily (default Daily).
- Sign in to Nocturne without the app ever seeing the user's password.
- Build, sign, and upload to TestFlight from GitHub Actions using the same secrets and
  Match-Secrets repo the owner already uses for Loop/Trio.

## Non-goals

- Any other health types (glucose, sleep, workouts, etc.) — not in v1.
- Reading data back from Nocturne or charting in the app.
- App Store distribution; TestFlight for the owner is the target.
- Apple Watch app, widgets, notifications.
- Multiple Nocturne servers or accounts.

## Anti-goals (failure even if it "works")

- Any personally identifying data leaves the phone: no device name, Apple ID, name,
  date of birth, HealthKit source/device names, location, or HealthKit metadata.
- Duplicate records piling up in Nocturne from retries or overlapping windows.
- Storing the user's Nocturne password, or a token with broader access than steps/HR.
- A build that requires a Mac or Xcode on the owner's side.
- Silent failure: the owner must be able to see when the last upload succeeded and why
  the last one failed.

## Constraints and facts (verified against Nocturne source, Dec 2026)

**Upload endpoints** (`src/API/Nocturne.API/Controllers/V4/Health/`):

- `POST /api/v4/StepCount` — body is a JSON **array** of:
  `timestamp` (DateTimeOffset), `utcOffset` (int?, minutes), `metric` (int, steps in the
  period), `source` (int, opaque device number), `device`, `app`, `dataSource`,
  `syncIdentifier` (all string?). Scope: `stepcount.readwrite`.
- `POST /api/v4/HeartRate` — array of: `timestamp`, `utcOffset`, `bpm` (int),
  `accuracy` (int), `device`, `app`, `dataSource`, `syncIdentifier`.
  Scope: `heartrate.readwrite`.
- Max **1000 items** per request (`V4BulkValidation.MaxItems`).
- **Upsert semantics:** a create whose (`dataSource`, `syncIdentifier`) pair matches an
  existing row updates it in place (`SyncUpsertRepositoryBase`). Re-sending a bucket is
  safe and is how partial/late buckets get corrected.
- JSON casing: ASP.NET default camelCase is assumed; confirm against a live instance's
  `/scalar` page during implementation.

**Authentication** (`/docs/connecting-apps/device-flow`, `OAuthController`,
`OAuthTokenService`):

- OAuth 2.0 Device Authorization Grant (RFC 8628), public client, no secret.
- `POST /api/oauth/register` (JSON: `client_name`, `software_id`, `redirect_uris`,
  `scope`) → `client_id`. Unused clients are deleted after 24 h, so register at sign-in
  time, not at install.
- `POST /api/oauth/device` (form: `client_id`, `scope`) → `device_code`, `user_code`,
  `verification_uri`, `verification_uri_complete`, `expires_in` (30 min), `interval` (5 s).
- Poll `POST /api/oauth/token` (form: `grant_type=urn:ietf:params:oauth:grant-type:device_code`,
  `device_code`, `client_id`); handle `authorization_pending`, `slow_down` (+5 s),
  `expired_token`, `access_denied`.
- Access token ~1 h; refresh token valid **90 days** and **rotates on every use**.
  Replaying an old refresh token (outside a 10 s grace) **revokes the whole grant**.
- `POST /api/oauth/revoke` on sign-out.
- 401 → refresh; 403 → missing scope (surface to user).

**iOS platform limits:**

- HealthKit data is encrypted and unreadable while the device is locked; background reads
  can fail with "protected data unavailable". The app must tolerate this and catch up later.
- iOS decides when background work runs. "Daily" means "about daily"; the app cannot
  guarantee exact timing.
- HealthKit background delivery (`HKObserverQuery` + `enableBackgroundDelivery`) wakes the
  app when new samples arrive and is the most reliable wake source for a health app.

## Approaches considered

**Background wake-up**

1. `BGTaskScheduler` app refresh only — simple, but iOS frequently defers/skips it for
   apps the user rarely opens.
2. **HealthKit background delivery as the primary trigger, `BGAppRefreshTask` as backup
   (chosen).** HealthKit wakes the app on new step/HR data (requested at `.hourly`
   frequency); each wake checks "is an upload due per the user's interval?" and exits
   quickly if not. The BG refresh task covers days with no new Health data.

**Xcode project without Xcode**

1. Commit a hand-written `.xcodeproj` (Loop's approach) — fragile to author by hand.
2. **XcodeGen (chosen):** a readable `project.yml` in the repo; CI runs `xcodegen generate`
   before building. `.xcodeproj` is not committed.

**Dependencies:** none — Apple frameworks only (SwiftUI, HealthKit, BackgroundTasks,
Security, Foundation/URLSession). Chosen to minimize what touches health data.

The owner handed over the "how"; these choices are Claude's, presented and accepted
without changes.

## Design

### Data pipeline

- **Steps:** `HKStatisticsCollectionQuery` on `stepCount`, `.cumulativeSum`, interval
  5 min, anchored on clock 5-minute boundaries (UTC). HealthKit de-duplicates iPhone +
  Watch overlap in statistics queries. Buckets with 0 steps are **not** uploaded.
- **Heart rate:** `HKStatisticsCollectionQuery` on `heartRate`, `.discreteAverage`,
  same 5-min buckets, rounded to integer bpm. Empty buckets skipped. `accuracy` sent as 0
  (unknown) unless Nocturne docs define a better value.
- **Timestamp:** bucket start, sent as UTC ISO-8601; `utcOffset` = the device's current
  offset in minutes at that instant (`TimeZone.current.secondsFromGMT(for:)/60`).
- **Sync identifier:** `nightstride:steps:<bucketStartUnixSeconds>` /
  `nightstride:hr:<bucketStartUnixSeconds>`. `dataSource` = `"nightstride"`.
- **Window per run:** from `lastUploadedBucket − 2 hours` (overlap to pick up late Watch
  syncs and fill partial buckets) to the start of the current, incomplete bucket.
  First run: now − 30 days. Overlap re-sends are harmless thanks to upsert.
- **Batching:** chunks of ≤ 1000 records per POST; steps and HR uploaded independently,
  each with its own high-water mark saved only after the chunk succeeds.

### Privacy (what leaves the phone)

Exactly these fields per record, nothing else: `timestamp`, `utcOffset`, `metric`/`bpm`,
`accuracy` (HR), `source` = fixed constant `0`, `device` = `"iPhone"`,
`app` = `"NightStride"`, `dataSource` = `"nightstride"`, `syncIdentifier`.

- No HealthKit source names, device names, or metadata are read into the payload
  (statistics queries return only numbers).
- `UIDevice.current.name` is never used. OAuth `client_name` = `"NightStride"`,
  `software_id` = `"nightstride"`.
- HealthKit permission is **read-only** for steps and heart rate; the app requests no
  write access and no other types.
- HTTPS only; App Transport Security left at defaults (no exceptions). The server URL
  must be `https://`.
- No analytics, crash reporters, or third-party SDKs.

### Authentication and secrets

- Settings: user enters the Nocturne server URL (their tenant URL).
- "Connect" → register client → start device flow → show `user_code` large on screen and
  open `verification_uri_complete` in Safari (`SFSafariViewController` or
  `openURL`); poll per `interval` until approved, denied, or expired.
- Scope requested: `stepcount.readwrite heartrate.readwrite` only.
- Stored in the **Keychain**, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
  (readable in background after first unlock; not synced to iCloud, not in backups):
  `client_id`, access token, access-token expiry, refresh token. Server URL and
  non-secret state go in `UserDefaults`.
- **Refresh rotation safety:** a single serial actor owns token refresh; the new refresh
  token is written to the Keychain before any further request. Only one refresh is ever
  in flight.
- If refresh fails with `invalid_grant` (expired after 90 idle days, or revoked), the app
  marks itself "Signed out — reconnect" and stops background uploads.
- "Sign out" revokes the refresh token server-side, then wipes the Keychain items.

### Scheduling

- Interval setting: 1 h, 4 h, 12 h, Daily (default). Stored in `UserDefaults`.
- `HKObserverQuery` for steps and HR with `enableBackgroundDelivery(.hourly)`, registered
  at every launch in `application(_:didFinishLaunchingWithOptions:)`.
- `BGAppRefreshTask` (identifier `<bundle-id>.refresh`) rescheduled after each run with
  `earliestBeginDate = lastSuccess + interval`.
- On any wake: if `now − lastSuccessfulUpload ≥ interval` (with a small tolerance) and
  signed in and protected data available → run a sync. Always call the observer
  completion handler / `setTaskCompleted` promptly. Sync is cancellable on BG task expiry.
- Also sync when the app is opened, if due; "Upload now" ignores the interval.

### UI (single screen, SwiftUI)

```
NightStride
─────────────────────────
Nocturne server  https://you.example.com
Status           ● Connected   [Sign out]
Upload every     [ Daily ▾ ]   (1h · 4h · 12h · Daily)
Last upload      Today 06:12 · 288 steps · 271 HR
Last error       (only shown when the last attempt failed)
                 [ Upload now ]
```

Plus the connect sheet showing the user code and a "waiting for approval" state, and a
one-time Health permission prompt. Last-run status (time, counts per type, error text)
kept in `UserDefaults`.

### Visual style — "looks like Nocturne"

Owner requirement: the app must look good and feel like a companion to Nocturne. Source of
truth is Nocturne's own design system, `src/Web/DESIGN.md` and
`src/Web/packages/ui/src/theme.css` ("The Clinical Ledger": quiet, dense, flat cards on a
cool-navy field; colour spent only on meaning).

- **Theme tokens:** a `Theme.swift` holding Nocturne's tokens converted from OKLCH to sRGB,
  as light/dark dynamic colours. Views reference tokens, never literal colours.
  - Dark (default look, matches the portal): background `oklch(0.13 0.028 261.7)`,
    card `oklch(0.21 0.034 264.7)`, muted `oklch(0.278 0.033 256.8)`, foreground
    `oklch(0.985 0.002 247.8)`, muted-foreground `oklch(0.707 0.022 261.3)`,
    border white 10%, primary (button fill) `oklch(0.928 0.006 264.5)` with
    primary-foreground `oklch(0.21 0.034 264.7)`.
  - Light: background/card white, foreground `oklch(0.13 0.028 261.7)`, primary
    `oklch(0.21 0.034 264.7)`, muted `oklch(0.967 0.003 264.5)`, border
    `oklch(0.928 0.006 264.5)`.
  - Outcomes (dark / light): success `0.792 0.209 151.7` / `0.47 0.13 149.2`,
    warning `0.828 0.189 84.4` / `0.49 0.117 58.3`, destructive `0.704 0.191 22.2` /
    `0.577 0.245 27.3`, info `0.707 0.165 254.6` / `0.546 0.245 262.9`.
  - Brand accent (wordmark, connect screen only): `oklch(0.6 0.118 184.7)` (teal).
  - Data colours: heart rate `oklch(0.6 0.2 25)`, steps `oklch(0.6 0.15 300)` — the values
    Nocturne's Classic/AAPS theme packs use for these series. Used only for the HR and
    steps figures/sparklines (Nocturne's "one meaning" rule).
- **Appearance:** follows the system light/dark setting; dark is the reference design.
- **Typography:** Cabin for all UI text, Montserrat 700 uppercase tracked (0.14em) for the
  small eyebrow labels and the "NIGHTSTRIDE" wordmark. Both are SIL OFL fonts, bundled in
  the app. Figures use tabular numerals; units are set in the muted label grade beside
  the value (Nocturne's "unit-beside-value" rule). Dynamic Type supported.
- **Shapes:** cards 14 pt corner radius, 1 pt hairline border, flat (no shadow beyond a
  barely-there one); buttons and inputs 8 pt radius, 44 pt tall (iOS touch target instead
  of the web's 36 px); badges 8 pt radius with 15% tint of their tone.
- **Layout:** one scrolling column of cards with 16 pt gutters, 16–24 pt padding:
  1. Header — wordmark + connection badge (`● Connected` success tint / `Reconnect`
     warning tint), never colour alone (icon + label).
  2. Figure strip — two ruled cells: today's steps and latest/avg heart rate, each with
     a muted label, 20 pt semibold tabular figure, unit, and a small 24-hour sparkline in
     its data colour (drawn with Swift Charts from the already-bucketed local data; no
     extra network calls).
  3. Sync card — last upload time, records sent per type, next expected run, "Upload
     now" primary button; last error shown as a tinted destructive card.
  4. Settings card — server URL, interval picker (segmented 1h · 4h · 12h · Daily),
     sign out (outline-destructive).
- **Connect screen:** the device-flow `user_code` shown in Nocturne's `code` input style —
  centred, uppercase, wide-tracked, large — with "Open Nocturne" primary button and a
  live "Waiting for approval…" pulse.
- **App icon:** dark navy field with a teal stride/pulse mark (placeholder generated in
  repo; owner may swap).
- No Nocturne logos or trademarks are copied; only the open design tokens and fonts.

### Build and distribution (GitHub Actions, Loop/Trio pattern)

Mirror the Loop/Trio browser-build workflows and fastlane lanes:

- Workflows: **Validate Secrets**, **Add Identifiers**, **Create Certificates**,
  **Build NightStride** (builds and uploads to TestFlight). Run on `macos` runners,
  manual `workflow_dispatch`, plus a scheduled monthly Build like Loop's.
- Secrets (same names as Loop/Trio, may come from org-level secrets): `TEAMID`,
  `FASTLANE_ISSUER_ID`, `FASTLANE_KEY_ID`, `FASTLANE_KEY`, `GH_PAT`, `MATCH_PASSWORD`.
  Reuses the owner's existing Match-Secrets repo, `herrkutt-org/Match-Secrets` (private,
  same owner as this repo, so Loop's `GITHUB_REPOSITORY_OWNER`-based match URL works
  unchanged; CI reaches it via `GH_PAT`).
- **Certificate safety (hard rule):** match runs read-only against existing distribution
  certificates. The Create Certificates lane may create a missing provisioning profile for
  NightStride's bundle ID but must never revoke, nuke, or replace a certificate — the same
  certificates sign the owner's working Loop/Trio builds.
- Unit tests run on every push and PR (`xcodebuild test`, simulator) — free on a public repo.
- Bundle ID: `com.$(TEAMID).nightstride` (Loop convention of team-scoped IDs), with
  HealthKit and Background Modes (background fetch / processing) capabilities; the
  Add Identifiers lane registers the ID and enables HealthKit via the App Store Connect API.
- CI step `brew install xcodegen && xcodegen generate` before `fastlane build`.
- Docs (`README.md`) written in LoopDocs style: one-time steps (create the app in App
  Store Connect, run the four workflows in order, install from TestFlight).

### Error handling

- Network/5xx: abandon this run, keep the high-water mark, retry on next wake.
- 401 after a successful refresh, or 403: surface "Permission problem — reconnect".
- 400 from validation: log the server message to Last error; skip nothing silently.
- HealthKit "protected data unavailable": end quietly, try next wake.
- HealthKit authorization denied: show a banner pointing to Settings › Health.

### Testing

- Unit tests (run in CI with `xcodebuild test` on a simulator): bucket→payload mapping,
  sync-identifier format, window calculation (first run, overlap, chunking at 1000),
  due-check logic, device-flow polling state machine and token refresh against a mocked
  `URLProtocol`.
- Manual acceptance on device via TestFlight against the owner's Nocturne instance:
  connect, backfill, confirm steps/HR appear in Nocturne's reports with no duplicates
  after repeated "Upload now".

## Left to the builder

- Exact fastlane `Fastfile`/`Matchfile` content, adapted from Loop's/Trio's.
- File/module layout inside the app target.
- Minimum iOS version (suggest iOS 17, SwiftUI `Observation`); app icon placeholder.
- Exact schedule of the monthly auto-rebuild (decided: include one, as Loop does, since
  TestFlight builds expire after 90 days).
