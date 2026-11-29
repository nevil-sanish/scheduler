import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../logic/triggers.dart';
import '../models.dart';

/// Schedules reminders as alarm-style notifications and, where allowed,
/// native alarms that bring the takeover screen to the front.
class Alarms {
  Alarms._();
  static final instance = Alarms._();

  final _plugin = FlutterLocalNotificationsPlugin();
  static const _native = MethodChannel('scheduler/takeover');

  /// Payloads (and action ids) of opened reminders: `<actionId>|<payload>`.
  final _opened = StreamController<String>.broadcast();
  Stream<String> get opened => _opened.stream;

  // FLAG_INSISTENT (4): the alarm sound loops until the notification is handled.
  static final _takeoverChannel = AndroidNotificationDetails(
    'takeover',
    'Schedule takeover',
    channelDescription: 'Opens the full-screen schedule when something starts',
    importance: Importance.max,
    priority: Priority.max,
    fullScreenIntent: true,
    category: AndroidNotificationCategory.alarm,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    visibility: NotificationVisibility.public,
    autoCancel: false,
    ongoing: true,
    timeoutAfter: 10 * 60 * 1000,
    additionalFlags: Int32List.fromList([4]),
    actions: const [
      AndroidNotificationAction('done', 'Done', showsUserInterface: true),
      AndroidNotificationAction('snooze', 'Snooze 10 min', showsUserInterface: true),
      AndroidNotificationAction('open', 'Open', showsUserInterface: true),
    ],
  );

  // A plain notification with a short buzz: the default for every reminder.
  // (New channel id: Android keeps a channel's settings once created.)
  static final _reminderChannel = AndroidNotificationDetails(
    'reminders_quiet',
    'Reminders',
    channelDescription: 'Reminders for events, tasks and habits',
    importance: Importance.high,
    priority: Priority.high,
    vibrationPattern: Int64List.fromList([0, 120]),
    category: AndroidNotificationCategory.reminder,
    actions: const [
      AndroidNotificationAction('done', 'Done', showsUserInterface: true),
      AndroidNotificationAction('snooze', 'Snooze 10 min', showsUserInterface: true),
    ],
  );

  // Clock alarms: the receiver plays the chosen ringtone, so this notification is silent.
  static const _alarmChannel = AndroidNotificationDetails(
    'clock_alarm',
    'Alarms',
    channelDescription: 'Clock alarms you set in the app',
    importance: Importance.max,
    priority: Priority.max,
    fullScreenIntent: true,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.public,
    playSound: false,
    enableVibration: false,
    autoCancel: false,
    ongoing: true,
    actions: [
      AndroidNotificationAction('open', 'Turn off', showsUserInterface: true),
      AndroidNotificationAction('snooze', 'Snooze', showsUserInterface: true),
    ],
  );

  Future<void> playSound(Alarm a) => _native.invokeMethod('playAlarm', {
        'sound': a.ringtone,
        'volume': a.volume,
        'vibrate': a.vibrate,
      });
  Future<void> stopSound() => _native.invokeMethod('stopAlarm');

  /// Opens Android's alarm sound picker. Returns (uri, title), or null if cancelled.
  Future<(String?, String)?> pickRingtone(String? current) async {
    final r = await _native.invokeMapMethod<String, Object?>('pickRingtone', {'current': current});
    if (r == null) return null;
    return (r['uri'] as String?, (r['title'] as String?) ?? 'Ringtone');
  }

  Future<bool> ignoresBattery() async =>
      Platform.isAndroid ? (await _native.invokeMethod<bool>('ignoresBattery')) ?? true : true;
  Future<void> requestIgnoreBattery() => _native.invokeMethod('requestIgnoreBattery');

  Future<String?> init() async {
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Fall back to UTC offsets via DateTime.toLocal(); scheduling still uses absolute instants.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: (r) => _opened.add('${r.actionId ?? 'open'}|${r.payload ?? ''}'),
    );
    if (Platform.isAndroid) {
      _native.setMethodCallHandler((call) async {
        if (call.method == 'open') _opened.add('open|${call.arguments}');
      });
    }
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      final r = launch!.notificationResponse;
      return '${r?.actionId ?? 'open'}|${r?.payload ?? ''}';
    }
    if (Platform.isAndroid) {
      final p = await _native.invokeMethod<String>('launchPayload');
      if (p != null) return 'open|$p';
    }
    return null;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  Future<void> requestBasicPermissions() async {
    await _android?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, sound: true, badge: true);
  }

  Future<void> requestFullScreen() async => _android?.requestFullScreenIntentPermission();
  Future<void> requestExact() async => _android?.requestExactAlarmsPermission();
  Future<bool> canExact() async => (await _android?.canScheduleExactNotifications()) ?? true;
  Future<bool> canOverlay() async =>
      Platform.isAndroid ? (await _native.invokeMethod<bool>('canOverlay')) ?? false : false;
  Future<void> openOverlaySettings() => _native.invokeMethod('openOverlaySettings');
  Future<void> openBatterySettings() => _native.invokeMethod('openBatterySettings');

  /// Replaces every scheduled reminder with [triggers].
  Future<void> scheduleAll(List<Trigger> triggers) async {
    await _plugin.cancelAllPendingNotifications();
    final exact = await canExact();
    for (final t in triggers) {
      await _plugin.zonedSchedule(
        id: t.id,
        scheduledDate: tz.TZDateTime.from(t.at, tz.local),
        title: t.title,
        body: t.body,
        payload: t.payload,
        notificationDetails: NotificationDetails(
          android: t.alarm != null
              ? _alarmChannel
              : t.takeover
                  ? _takeoverChannel
                  : _reminderChannel,
          iOS: const DarwinNotificationDetails(interruptionLevel: InterruptionLevel.timeSensitive),
        ),
        androidScheduleMode:
            exact ? AndroidScheduleMode.alarmClock : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    if (Platform.isAndroid) {
      await _native.invokeMethod('schedule', {
        'items': [
          for (final t in triggers)
            if (t.takeover)
              {
                'at': t.at.millisecondsSinceEpoch,
                'payload': t.payload,
                if (t.alarm != null) ...{
                  'sound': t.alarm!.ringtone ?? '',
                  'volume': t.alarm!.volume,
                  'vibrate': t.alarm!.vibrate,
                },
              }
        ],
      });
    }
  }

  /// Clears notifications on screen; scheduled ones are left alone.
  Future<void> cancelShown() async {
    for (final n in await _plugin.getActiveNotifications()) {
      if (n.id != null) await _plugin.cancel(id: n.id!, tag: n.tag);
    }
  }
}
