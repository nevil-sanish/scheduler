# Agentic Scheduler

Calendar + Tasks + Habits + Alarms. An Android app (Flutter) with two-way Google Calendar and Google Tasks sync and an assistant that can do anything you can do by hand.

## Features

- **Introduction** on first launch: what the app does, Google sign-in, permissions (notifications, display over other apps, battery, exact alarms) and an optional Gemini key.
- **Calendar** in a Google Calendar style: day, week and month views; every all-day event shown above the hours without scrolling; drawer with each calendar plus single **Tasks**, **Birthdays** and **Holidays** switches and Refresh.
- **Tasks** in a Google Tasks style: one tab per list (reorderable), tasks with or without a date, collapsible Completed.
- **Today**: big counts of events left, open tasks and habits left, the next event and its time, and the next alarm.
- **Habits**: chosen days, times per day, reminders, streaks and a GitHub-style heatmap. Synced to Google as repeating events in a calendar named **Habits**.
- **Alarms**: any number, ringtone, volume, repeat days, vibration, snooze 5 or 10 minutes, and an optional sum to solve to turn off.
- **Reminders**: quiet notifications by default. A full-screen reminder (Done/Dismiss, Reschedule, Snooze 5/10) only for items you turn it on for.
- **Assistant**: type or speak. It can read the schedule and create, change, complete or delete events, tasks, habits and alarms, log habits, show or hide calendars and sync. It uses Gemini with your own API key, stored encrypted on the phone.
- **Several Google accounts**: each has its own data; swipe the account picture at the top to switch.
- **About**: developer, Buy Me a Coffee and UPI, GitHub, Privacy Policy, Terms, Refund policy (7 days) and licenses. The same texts are in `assets/legal/` and on the website in `docs/`.

Publishing steps and every Play Console answer are in [PLAY_STORE.md](PLAY_STORE.md).

## Google setup

Google Cloud project **scheduler** (`scheduler-516206`), published In production, with the Calendar and Tasks APIs, the calendar and tasks scopes, a Web client, and an Android client for package `com.nevil.scheduler` with the debug SHA-1, and one with the release SHA-1. Homepage and privacy policy are in `docs/` (GitHub Pages). Google has not verified the app yet.

Put the Web client ID in `env.json` (git-ignored; see `env.example.json`).

## Build and run

```bash
export PATH=~/development/flutter/bin:~/development/jdk/bin:$PATH JAVA_HOME=~/development/jdk ANDROID_HOME=~/development/android-sdk
flutter analyze && flutter test
flutter build apk --debug --dart-define-from-file=env.json
flutter run --dart-define-from-file=env.json
# release (needs android/key.properties and the keystore in ~/.scheduler)
flutter build apk --release --dart-define-from-file=env.json
# Play Store upload
flutter build appbundle --release --dart-define-from-file=env.json
```

## Permissions for the takeover

Open **Settings → Alarms and screen takeover** in the app:

- **Notifications**: needed for anything to ring.
- **Full screen notifications** (Android 14+): opens the takeover over the lock screen.
- **Display over other apps**: Android only lets a background app bring its screen to the front while the phone is unlocked if this is allowed. Without it you get a heads-up alarm notification instead.
- **Battery optimisation**: exclude the app, or some phone makers kill its alarms.

## How sync works

- **Calendars**: on first sign-in, "My schedule" links to your primary Google calendar and "My tasks" links to your first Google task list. Your other writable calendars and task lists are imported. Calendars you create in the app are created in Google.
- **Changes**: local edits are pushed first. Then changes are pulled, incrementally (Calendar `syncToken`, Tasks `updatedMin`).
- **Deleting**: deleting an event or task in the app deletes it in Google. Deleting or renaming a *calendar* only changes the phone, so a Google calendar is never deleted from here.

## Known limits

- **Android only.** iOS does not let an app take over the screen. Notifications still work there, but no iOS build has been tested.
- **Google Tasks** stores only the due date and has no repeat rule, so a task's time of day and its repeat rule stay on the phone.
- **Assistant and repeating items**: it can change a series' time of day, but it can't move a single occurrence to another day. Deleting a repeating item deletes the whole series.
- **Alarm window**: reminders are scheduled for the next 21 days (up to 150 alarms) and refreshed every time the app opens or syncs.
