# Eventza — Every invite, remembered.

Flutter app (Android + iOS) from the *Wedding Invite Reminder App* design doc.
Scan an invitation → Gemini parses it into events → review/edit → stored in local
SQLite → daily digest notification → one tap opens WhatsApp with the message ready.
No backend, no accounts.

## Run
```bash
flutter pub get
flutter run
```
For real use, deploy the proxy in `worker/` (holds the Gemini key; see its README)
and run with `--dart-define=EVENTZA_API_URL=... --dart-define=EVENTZA_APP_TOKEN=...`.
Without those, Settings shows a developer-only Gemini key field.

## Layout
- `lib/models` — `InviteEvent`, `ReminderLead`
- `lib/data` — SQLite (`events` table matching the doc's data model)
- `lib/services` — Gemini parser, notification scheduling, digest/calendar-link builder, WhatsApp share, settings
- `lib/screens` — home (grouped events, today banner), review/edit, settings (cadence, times, message template)

## Notes
- Calendar links are shortened with is.gd when a message is built (event name, date and
  venue are inside the URL, so they are sent to is.gd). If shortening fails, the full URL is used.
- Android reminders are scheduled inexact (may fire a few minutes late) to avoid the
  exact-alarm permission. iOS caps pending notifications at 64; we schedule the next 40.

## Keeping your data across app updates (Android)
Android only lets a new APK install over an old one if both are signed with the **same key**.
GitHub builds are debug-signed with a throwaway key unless you add a release key, so:

1. Create the key once (keep the file and passwords safe; losing them means you must uninstall to update):
   ```bash
   keytool -genkey -v -keystore eventza-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias eventza
   base64 -i eventza-release.jks | pbcopy   # macOS: copies the base64 text
   ```
2. Add repository secrets (Settings → Secrets and variables → Actions):
   `ANDROID_KEYSTORE_BASE64` (the copied text), `ANDROID_KEYSTORE_PASSWORD`,
   `ANDROID_KEY_ALIAS` (`eventza`), `ANDROID_KEY_PASSWORD`.
3. Every build after that installs over the previous one and keeps your events.

**Switching from a debug-signed build to the first release-signed build needs an uninstall once.**
Use Settings → Backup → *Export all events (CSV)* first, then *Import* after reinstalling.
