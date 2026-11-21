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
Open **Settings** and paste your Gemini API key (kept in the OS secure store,
never in code). The model name is editable (default `gemini-2.5-flash`).

## Layout
- `lib/models` — `InviteEvent`, `ReminderLead`
- `lib/data` — SQLite (`events` table matching the doc's data model)
- `lib/services` — Gemini parser, notification scheduling, digest/calendar-link builder, WhatsApp share, settings
- `lib/screens` — home (grouped events, today banner), review/edit, settings (cadence, times, message template)

## Notes
- Calendar links are full Google Calendar URLs (no shortener, so no event data leaves
  the device). They are long, so messages exceed the doc's ~300-character target.
- Android reminders are scheduled inexact (may fire a few minutes late) to avoid the
  exact-alarm permission. iOS caps pending notifications at 64; we schedule the next 40.
