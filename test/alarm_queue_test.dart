import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/app_settings.dart';
import 'package:morning_glory/services/alarm_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What Android says is ringing, and the ids it was told to stop.
final _ringing = <int>{};
final _stopped = <int>[];

void _mock(String method, Object? Function(List<Object?> args)? answer) {
  const codec = StandardMessageCodec();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler('dev.flutter.pigeon.alarm.AlarmApi.$method',
          (data) async {
    // setAlarm sends types of the plugin's own, which this codec can't read.
    final args = answer == null
        ? const <Object?>[]
        : codec.decodeMessage(data) as List<Object?>;
    return codec.encodeMessage(<Object?>[answer?.call(args)]);
  });
}

/// Alarm [id] due [minutes] from now, every day.
AlarmConfig _alarm(int id, int minutes) {
  final t = DateTime.now().add(Duration(minutes: minutes));
  return AlarmConfig(
      id: id, hour: t.hour, minute: t.minute, weekdays: {1, 2, 3, 4, 5, 6, 7});
}

Future<AlarmSettings> _stored(int id) async =>
    (await Alarm.getAlarms()).firstWhere((a) => a.id == id);

/// Makes the stored copy of [id] due a minute ago, as when it just went off.
Future<void> _goOff(int id) async {
  final p = await SharedPreferences.getInstance();
  final j = (await _stored(id)).toJson();
  j['dateTime'] = DateTime.now()
      .subtract(const Duration(minutes: 1))
      .toIso8601String();
  await p.setString('__alarm_id__$id', jsonEncode(j));
}

void main() {
  final scheduler = AlarmScheduler.instance;
  final settings = AppSettings();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
            const EventChannel('com.ajinasokan.flutter_fgbg/events'),
            MockStreamHandler.inline(onListen: (_, _) {}));
    _mock('setAlarm', null);
    _mock('stopAlarm', (a) {
      _stopped.add(a.single! as int);
      return null;
    });
    _mock('isRinging', (a) => _ringing.contains(a.single));
    _mock('getPendingAlarmEvents', (_) => <Object?>[]);
    await scheduler.init();
  });

  setUp(() async {
    _ringing.clear();
    await scheduler.sync([], settings);
    _stopped.clear();
  });

  test('an alarm that goes off during another one waits for its turn', () async {
    final alarms = [_alarm(1, 30), _alarm(2, 35)];
    await scheduler.sync(alarms, settings);
    expect((await _stored(2)).allowSameSecondScheduling, isTrue,
        reason: 'else the plugin drops it');

    await _goOff(1);
    await _goOff(2);
    _ringing.add(1);
    _stopped.clear();
    await scheduler.sync(alarms, settings);
    expect(_stopped, isEmpty, reason: 'stopping it would take it out of the queue');
    expect((await _stored(2)).dateTime.isBefore(DateTime.now()), isTrue);

    // The first one is done, and Android rings the second.
    await scheduler.stop(1);
    _ringing
      ..clear()
      ..add(2);
    _stopped.clear();
    await scheduler.sync(alarms, settings);
    expect(_stopped, isEmpty);
    expect((await _stored(1)).dateTime.isAfter(DateTime.now()), isTrue);

    // Nothing rings any more: an overdue one is set again.
    _ringing.clear();
    await scheduler.sync(alarms, settings);
    expect((await _stored(2)).dateTime.isAfter(DateTime.now()), isTrue);
  });

  test('a waiting alarm that is turned off never rings', () async {
    final alarms = [_alarm(1, 30), _alarm(2, 35)];
    await scheduler.sync(alarms, settings);
    await _goOff(1);
    await _goOff(2);
    _ringing.add(1);
    _stopped.clear();
    await scheduler
        .sync([alarms[0], alarms[1].copyWith(enabled: false)], settings);
    expect(_stopped, [2]);
  });

  test('two alarms at the same time both stay', () async {
    await scheduler.sync([_alarm(1, 30), _alarm(2, 30)], settings);
    expect({for (final a in await Alarm.getAlarms()) a.id}, {1, 2});
  });

  test('an alarm set by an older version is set again so it can wait', () async {
    final alarms = [_alarm(1, 30)];
    await scheduler.sync(alarms, settings);
    final p = await SharedPreferences.getInstance();
    await p.setString(
        '__alarm_id__1',
        jsonEncode((await _stored(1)).toJson()
          ..['allowSameSecondScheduling'] = false));
    await scheduler.sync(alarms, settings);
    expect((await _stored(1)).allowSameSecondScheduling, isTrue);
  });
}
