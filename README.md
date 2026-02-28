# Telegram Saved Messages Backup (Flutter)

Flutter mobile app (Android + iOS) that backs up device photos/videos into the user's Telegram Saved Messages.

## Current Implementation Status

- App architecture is implemented end-to-end:
  - auth flow states
  - media scan (photos/videos)
  - dedupe + persistent upload queue
  - retry/backoff + failure states
  - settings and consent gate
  - foreground processing + background task scheduling hooks
- Telegram integration now uses **real TDLib JSON API** through `libtdjson`:
  - phone login (`setAuthenticationPhoneNumber`)
  - code/password verification
  - Saved Messages chat resolution via `getMe` + `createPrivateChat`
  - media upload via `sendMessage`

## Run

```bash
# Fill .env first (see .env.example)
set -a
source .env
set +a
flutter pub get
flutter run
```

For local development without Telegram auth, run demo mode:

```bash
flutter run --dart-define=USE_DEMO_TELEGRAM=true
```

## Android TDLib Build Requirement

`libtdjson` fetches Android TDLib artifacts from GitHub Packages. Before Android build/run, set:

```bash
export GITHUB_ACTOR=<github-username>
export GITHUB_TOKEN=<github-personal-access-token>
```

Or load from `.env`:

```bash
set -a
source .env
set +a
```

## Implemented Public Contracts

- `TelegramAuthGateway`
  - `Future<AuthState> startLogin(String phoneNumber)`
  - `Future<void> submitCode(String code)`
  - `Future<void> submitPassword(String password)`
  - `Future<void> logout()`
- `BackupScanner`
  - `Stream<BackupCandidate> scanSince(DateTime since, BackupSettings settings)`
- `UploadQueue`
  - `Future<int> enqueue(List<BackupCandidate> items)`
  - `Stream<UploadJobState> watchJobs()`

Core models:

- `BackupCandidate { localId, uri, mediaType, sizeBytes, createdAt, sha256 }`
- `UploadJob { id, localId, status, retries, remoteChatId, remoteMessageId, errorCode }`
- `JobStatus = queued | uploading | succeeded | failed | paused`

## Platform Notes

- Android manifest includes network/media/background permissions.
- iOS `Info.plist` includes photo usage strings, background modes, and a BG task identifier.
- Background reliability still depends on platform scheduler behavior and app execution windows.

## Restore Metadata (v2)

- New uploads include machine-readable caption metadata:
  - `backup_v=2;meta=<base64url(json)>`
  - JSON carries `localId`, `sha256`, `sizeBytes`, `createdAtMs`, `mediaType`.
- Reconcile now supports exact restore from Telegram after reinstall:
  - exact mode: match by `sha256 + sizeBytes + mediaType`
  - fallback mode: legacy `fileName + size + mediaType` for pre-v2 uploads
- UI provides:
  - manual `Reconcile` action in Settings
  - first-login/reinstall restore prompt when local queue is empty but remote backups exist

## Quality Checks

```bash
flutter analyze
flutter test
```

## GitHub Push Safety

Before pushing this project to GitHub:

1. Keep real credentials only in local `.env` (never commit it).
2. Commit only `.env.example` with placeholder values.
3. If secrets were ever committed previously, rotate them immediately:
   - `GITHUB_TOKEN`
   - `TELEGRAM_API_ID` / `TELEGRAM_API_HASH`
4. Verify ignored files are not staged:

```bash
git status --short
```

If `.env` is accidentally staged, unstage it:

```bash
git rm --cached .env
```

Then commit a sanitized `.env.example` update.
