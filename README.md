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
