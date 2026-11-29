# Publishing Agentic Scheduler on Google Play

Everything the Play Console asks for, ready to paste. Steps that need you (payment, identity, uploading) are marked **You**.

## 1. Build the upload file

```bash
flutter build appbundle --release --dart-define-from-file=env.json
```

Upload `build/app/outputs/bundle/release/app-release.aab`. It is signed with the upload key in `android/key.properties` (never commit that file or the `.jks`). Let Google Play App Signing manage the app signing key.

Before every new upload, raise `version:` in `pubspec.yaml` (the number after `+` must go up).

## 2. Google sign-in for the Play build — **You**

Play re-signs the app with its own key, so Google sign-in fails until that key is registered:

1. Play Console → Test and release → App integrity → App signing: copy the **SHA-1** of the app signing key.
2. Google Cloud Console → the project used for this app → APIs & Services → Credentials → Create credentials → OAuth client ID → Android, package `com.nevil.scheduler`, paste that SHA-1.
3. OAuth consent screen: app name "Agentic Scheduler", support email, privacy policy URL below, scopes `calendar` and `tasks`. Publish the app ("In production"). Because Calendar and Tasks are sensitive scopes, Google will ask for **verification**: a demo video of sign-in and how each scope is used, and the domain of the privacy policy. Until verified, users see an "unverified app" warning and you are limited to 100 users.

## 3. Store listing

- **App name:** Agentic Scheduler
- **Short description (80):** Calendar, tasks, habits and alarms with Google sync and an AI assistant.
- **Full description:**

  Agentic Scheduler brings your Google Calendar, Google Tasks, habits and alarms into one fast, clean app.

  • Google Calendar: day, week and month views, two-way sync, all your calendars, birthdays and holidays on or off.
  • Google Tasks: all your task lists as tabs, tasks with or without a date, reorder lists, completed section.
  • Habits: daily or chosen days, streaks and a year-style heatmap. Habits are saved as repeating events in a separate "Habits" calendar in your Google account.
  • Alarms: as many as you like, with your choice of ringtone, volume, repeat days, vibration and snooze, and an optional sum to solve before it turns off.
  • Reminders: quiet notifications by default; turn on a full-screen reminder for the things you must not miss.
  • Assistant: type or speak, and it can add, move, complete or delete events, tasks, habits and alarms for you. Uses your own Gemini API key, stored only on your phone.
  • Several Google accounts: swipe the account picture to switch.

  No ads, no tracking, no server of ours. Your data stays on your phone and in your Google account.

- **Category:** Productivity
- **Contact email:** nevilsanish@gmail.com
- **Website:** https://nevil-sanish.github.io/scheduler/
- **Privacy policy:** https://nevil-sanish.github.io/scheduler/privacy.html
- **Graphics — You:** app icon 512×512 (from `assets/icon/icon.png`), feature graphic 1024×500, and 2 to 8 phone screenshots (Today, Calendar week, Tasks, Habits, Alarms, Assistant).

## 4. App content answers

- **Ads:** No ads.
- **Target audience:** 18 and over (or 13+). Not designed for children.
- **Content rating questionnaire:** Utility/productivity, no violence, no user-generated content shared with others, no gambling. Expected rating: Everyone.
- **News app:** No. **Government app:** No. **Financial features:** None (support links open Buy Me a Coffee or a UPI app; nothing is sold in the app).
- **Health apps:** No.
- **App access:** All features work without a login except sync. Give reviewers instructions: "Tap Skip on the introduction. Calendar, tasks, habits and alarms work offline. Google sync needs any Google account. The assistant needs a Gemini API key; it is optional."

### Data safety

- Does the app collect or share user data? **Yes, collected** (by the app on device and sent to Google services the user signs in to); **not shared** with third parties for other purposes.
- Data types:
  - Personal info → Email address, Name: collected for App functionality (account sign-in), not shared.
  - Calendar → Calendar events: collected for App functionality, sent to the user's own Google account.
  - App activity → Other user-generated content (tasks, habits, alarms): App functionality.
  - Audio → Voice: only when using the assistant, converted to text by the phone's speech service; the text goes to the Gemini API with the user's own key. Mark as optional, App functionality, not stored.
- Encrypted in transit: **Yes** (HTTPS).
- Users can request deletion: **Yes** — uninstall or clear storage deletes everything on the phone; Google data is managed in the user's Google account.

### Sensitive permissions declarations

- **Exact alarms (`USE_EXACT_ALARM`):** declare the app as an **alarm clock / calendar** app: users create alarms that must ring at the set minute, and calendar reminders.
- **Full-screen intent (`USE_FULL_SCREEN_INTENT`):** alarm clock and calendar reminders the user explicitly turns on.
- **Display over other apps (`SYSTEM_ALERT_WINDOW`):** asked for at runtime only; shows the alarm or reminder screen on top.
- **Ignore battery optimisations:** alarm clock app; without it alarms are delayed on many phones.
- **Microphone:** voice input for the assistant.

## 5. Release — **You**

1. Create the app in Play Console (free/paid: **Free**, cannot be changed later).
2. New personal developer accounts must run a **closed test with at least 12 testers for 14 days** before production access. Create a closed testing track, upload the `.aab`, add testers' emails, share the opt-in link.
3. After 14 days apply for production, then roll out the same or a newer `.aab`.
