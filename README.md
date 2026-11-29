# Scheduler

An Android app (Flutter) for events, tasks and habits. When a reminder fires, the app takes over the screen and shows what starts now plus everything still open today.

## Features

- **Events and tasks** with the same fields Google Calendar uses: title, description, location, start and end date/time, all-day, repeat (daily, weekly on chosen days, monthly, yearly, every N, until a date or N times), and several reminders each.
- **Sub-calendars and task lists**, each with its own colour, shown or hidden from the calendar views.
- **Month, week and day views** in a Google Calendar style ([calendar_view](https://pub.dev/packages/calendar_view), MIT). The side drawer switches views and shows every calendar, including read-only ones such as Birthdays and holidays, plus task lists.
- **Today** shows only today's events, tasks and habits.
- **Tasks** in a Google Tasks style: list chips, quick add, and a collapsible Completed section.
- **Assistant** on the Today page: talk or type, and it answers out loud in English. It reads your schedule and can create events, tasks and habits, reschedule, complete and delete (it asks first). It uses Gemini with your own API key, which you add under **Settings → Assistant** and which is stored encrypted on the phone.
- **Screen takeover with an alarm**: Done, Snooze 5/10/30, and Reschedule. A one-off item moves to the new time. For a repeating item, you get reminded again at the new time.
- **Google sign-in, plus sync with Google Calendar and Google Tasks** in both directions.
- **Habits synced to Google** as one repeating event per habit in a Google calendar named **Habits**. That calendar is hidden in the app because habits already show on their own.
- **Habit tracker**: which days a habit is due, times per day, a daily reminder, current and best streak, the 30-day completion rate, and an 18-week history grid you can tap to edit.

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
