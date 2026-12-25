import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:roadpulse_app/models/road_incident.dart';
import 'package:roadpulse_app/services/incident_service.dart';
import 'package:roadpulse_app/services/incident_store.dart';
import 'package:roadpulse_app/utils/cloud_config.dart';
import 'package:roadpulse_app/utils/place_name.dart';
import 'package:roadpulse_app/widgets/account_section.dart';
import 'package:roadpulse_app/widgets/incident_details_sheet.dart';
import 'package:roadpulse_app/widgets/your_data_sheet.dart';

/// A pretend database that lives in memory.
class _FakeStore implements IncidentStore {
  final rows = <String, RoadIncident>{};
  List<RoadIncident> nearby = [];
  List<PendingChange> saved = [];
  bool offline = false;
  bool rejectAll = false;

  /// When set, [send] waits for it, like a slow connection.
  Completer<void>? gate;

  void _checkOnline() {
    if (offline) throw TimeoutException('offline');
  }

  @override
  Future<List<RoadIncident>> fetchMine() async {
    _checkOnline();
    return rows.values.toList();
  }

  @override
  Future<List<RoadIncident>> fetchNearby(double lat, double lng) async =>
      nearby;

  @override
  Future<void> send(PendingChange change) async {
    _checkOnline();
    await gate?.future;
    if (rejectAll) throw ChangeRejected();
    if (change.kind == ChangeKind.delete) {
      rows.remove(change.incident.id);
    } else {
      rows[change.incident.id] = change.incident;
    }
  }

  @override
  Future<void> vote(String incidentId, bool stillThere) async => _checkOnline();

  @override
  String? accountEmail;
  bool wrongCode = false;

  /// The records of the account that already has the email address.
  final otherAccount = <String, RoadIncident>{};
  var discarded = false;

  @override
  Future<bool> sendEmailCode(String email) async => otherAccount.isNotEmpty;

  @override
  Future<void> verifyEmailCode(String email, String code,
      {required bool hasAccount}) async {
    _checkOnline();
    if (wrongCode) throw StateError('wrong code');
    accountEmail = email;
    if (hasAccount) {
      rows
        ..clear()
        ..addAll(otherAccount);
    }
  }

  @override
  Future<bool> finishEmailLink(String loginCode) async {
    await verifyEmailCode('a@b.c', loginCode,
        hasAccount: otherAccount.isNotEmpty);
    return otherAccount.isNotEmpty;
  }

  @override
  Future<void> refreshAccount() async {}

  @override
  Future<void> discardPreviousAccount() async => discarded = true;

  @override
  Future<void> signOut() async => accountEmail = null;

  @override
  Future<void> deleteAccount() async {
    _checkOnline();
    rows.clear();
  }

  @override
  Future<List<PendingChange>> loadPending() async => saved;

  @override
  Future<void> savePending(List<PendingChange> changes) async =>
      saved = List.of(changes);
}

RoadIncident _incident(String id,
        {IncidentType type = IncidentType.bump,
        String? name,
        DateTime? time,
        DateTime? expires,
        double? lat,
        bool isMine = true}) =>
    RoadIncident(
      id: id,
      type: type,
      timestamp: time ?? DateTime.now(),
      source: IncidentSource.manual,
      severity: type == IncidentType.traffic ? TrafficSeverity.heavy : null,
      placeName: name,
      isMine: isMine,
      expiresAt: expires,
      latitude: lat,
      longitude: lat == null ? null : 35.5,
    );

String _jwt(Map<String, String> payload) =>
    'x.${base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '')}.y';

void main() {
  late _FakeStore store;
  late IncidentService service;

  setUp(() async {
    store = _FakeStore();
    service = IncidentService.forTest();
    await service.connect(store);
  });

  group('upload queue', () {
    test('add, rename and remove reach the database', () async {
      service.add(_incident('a'));
      await pumpEventQueue();
      expect(store.rows.keys, ['a']);

      service.rename('a', 'Hamra Street');
      await pumpEventQueue();
      expect(store.rows['a']!.placeName, 'Hamra Street');

      service.remove('a');
      await pumpEventQueue();
      expect(store.rows, isEmpty);
      expect(service.pendingCount, 0);
    });

    test('records made offline survive a restart and upload later', () async {
      store.offline = true;
      service.add(_incident('a'));
      await pumpEventQueue();
      expect(service.pendingCount, 1);

      final afterRestart = IncidentService.forTest();
      await afterRestart.connect(store);
      expect(afterRestart.incidents.single.id, 'a');

      store.offline = false;
      await afterRestart.sync();
      expect(store.rows.keys, ['a']);
      expect(store.saved, isEmpty);
    });

    test('an edit made during an upload is not lost', () async {
      store.gate = Completer<void>();
      service.add(_incident('a'));
      await pumpEventQueue();
      service.rename('a', 'Corniche');
      store.gate!.complete();
      await pumpEventQueue();
      expect(store.rows['a']!.placeName, 'Corniche');
      expect(service.pendingCount, 0);
    });

    test('refused data does not block the queue', () async {
      store.rejectAll = true;
      service.add(_incident('a'));
      await pumpEventQueue();
      expect(service.pendingCount, 0);
    });

    test('a record deleted offline does not come back', () async {
      store.rows['a'] = _incident('a');
      await service.sync();
      store.offline = true;
      service.remove('a');
      await pumpEventQueue();

      final afterRestart = IncidentService.forTest();
      await afterRestart.connect(store);
      store.offline = false;
      await afterRestart.sync();
      expect(afterRestart.incidents, isEmpty);
      expect(store.rows, isEmpty);
    });
  });

  group('other drivers\' reports', () {
    test('are visible but read-only and not in your own log', () async {
      store.nearby = [_incident('b', isMine: false)];
      await service.loadNearby(33.9, 35.5);
      service.rename('b', 'Hacked');
      service.remove('b');
      await pumpEventQueue();

      expect(service.incidents, isEmpty);
      expect(service.visible.single.placeName, isNull);
      expect(service.pendingCount, 0);
    });

    test('new traffic is announced once, and old traffic is hidden', () async {
      var announced = 0;
      service.newTraffic.addListener(() => announced++);
      store.nearby = [
        _incident('b', type: IncidentType.traffic, isMine: false),
      ];
      await service.loadNearby(33.9, 35.5);
      await service.loadNearby(33.9, 35.5);
      expect(announced, 1);

      store.nearby = [
        _incident('b',
            type: IncidentType.traffic,
            isMine: false,
            expires: DateTime.now().subtract(const Duration(minutes: 1))),
      ];
      await service.loadNearby(33.9, 35.5);
      expect(service.visible, isEmpty);
    });
  });

  group('votes', () {
    test('are counted once and can be changed', () async {
      store.nearby = [_incident('b', isMine: false)];
      await service.loadNearby(33.9, 35.5);

      await service.vote('b', stillThere: true);
      await service.vote('b', stillThere: false);
      final report = service.byId('b')!;
      expect((report.yesVotes, report.noVotes, report.myVote), (0, 1, false));
    });

    test('that fail to send are not counted', () async {
      store.nearby = [_incident('b', isMine: false)];
      await service.loadNearby(33.9, 35.5);
      store.offline = true;
      await expectLater(
          service.vote('b', stillThere: true), throwsA(isA<TimeoutException>()));
      expect(service.byId('b')!.myVote, isNull);
    });
  });

  test('repeats of one bump are one pin, but all stay in the log', () {
    service
      ..add(_incident('a', lat: 33.9))
      ..add(_incident('b', lat: 33.90009)) // About 10 m away: same bump.
      ..add(_incident('c', lat: 33.9005)) // About 55 m away.
      ..add(_incident('d')); // No position, so it can't be compared.
    expect(service.visible.map((i) => i.id), ['d', 'c', 'b']);
    expect(service.incidents.length, 4);

    service.remove('b');
    expect(service.visible.map((i) => i.id), ['d', 'c', 'a']);
  });

  group('erasing my data', () {
    test('clears the phone, the queue and the database', () async {
      service.add(_incident('a'));
      await pumpEventQueue();
      await service.eraseMyData();
      expect(service.incidents, isEmpty);
      expect(store.rows, isEmpty);
      expect(store.saved, isEmpty);
    });

    test('waits for an upload, so nothing comes back', () async {
      store.gate = Completer<void>();
      service.add(_incident('a'));
      await pumpEventQueue();
      final erased = service.eraseMyData();
      store.gate!.complete();
      await erased;
      await service.sync();
      expect(store.rows, isEmpty);
      expect(service.incidents, isEmpty);
    });

    test('changes nothing without internet', () async {
      store.offline = true;
      service.add(_incident('a'));
      await pumpEventQueue();
      await expectLater(
          service.eraseMyData(), throwsA(isA<TimeoutException>()));
      expect(service.incidents, hasLength(1));
      expect(service.pendingCount, 1);
    });
  });

  group('email account', () {
    test('adding an address keeps the records', () async {
      service.add(_incident('a'));
      await service.verifyEmailCode('a@b.c', '123456', hasAccount: false);
      await pumpEventQueue();
      expect(service.accountEmail, 'a@b.c');
      expect(service.incidents.single.id, 'a');
      expect(store.discarded, isFalse);
    });

    test('signing in joins the records of both accounts', () async {
      store.rows['online'] = _incident('online', name: 'Saved earlier');
      store.otherAccount['other'] = _incident('other', name: 'Old phone');
      service.add(_incident('new', name: 'This phone'));
      await pumpEventQueue();

      await service.verifyEmailCode('a@b.c', '123456', hasAccount: true);
      await pumpEventQueue();
      const names = {'Saved earlier', 'This phone', 'Old phone'};
      expect(service.incidents.map((i) => i.placeName).toSet(), names);
      expect(store.rows.values.map((i) => i.placeName).toSet(), names);
      expect(store.rows, hasLength(3));
      expect(store.rows.keys, isNot(contains('new'))); // It got a new id.
      expect(store.discarded, isTrue);
    });

    test('opening the link in the email does the same', () async {
      store.otherAccount['other'] = _incident('other', name: 'Old phone');
      service.add(_incident('new', name: 'This phone'));
      await pumpEventQueue();
      await service.finishEmailLink('code');
      await pumpEventQueue();
      expect(store.rows.values.map((i) => i.placeName).toSet(),
          {'This phone', 'Old phone'});
      expect(store.discarded, isTrue);
    });

    test('a wrong code changes nothing', () async {
      service.add(_incident('a'));
      await pumpEventQueue();
      store.wrongCode = true;
      await expectLater(
          service.verifyEmailCode('a@b.c', '0', hasAccount: true),
          throwsStateError);
      expect(service.incidents.single.id, 'a');
      expect(store.discarded, isFalse);
    });

    test('signing out is refused until everything is saved', () async {
      store.offline = true;
      service.add(_incident('a'));
      await expectLater(service.signOut(), throwsStateError);
      expect(service.incidents, hasLength(1));

      store.offline = false;
      await service.signOut();
      expect(service.incidents, isEmpty);
      expect(store.rows, hasLength(1)); // Still online.
    });
  });

  group('on screen', () {
    // The widgets use the shared service, so these tests do too.
    final shared = IncidentService.instance;

    // Widget tests run on a fake clock, but the shared service was created
    // outside it. So let the real event loop run too, or saving never ends.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(pumpEventQueue);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    Future<void> openSheet(
        WidgetTester tester, void Function(BuildContext) open) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => open(context), child: const Text('Open')),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('you can vote on another driver\'s report, but not edit it',
        (tester) async {
      await shared.connect(store);
      store.nearby = [_incident('b', isMine: false)];
      await shared.loadNearby(33.9, 35.5);
      await openSheet(tester, (c) => showIncidentDetails(c, 'b'));

      expect(find.text('Delete record'), findsNothing);
      await tester.tap(find.text('Gone'));
      await tester.pumpAndSettle();
      expect(find.text('0 still there · 1 gone'), findsOneWidget);

      store.offline = true;
      await tester.tap(find.text('Still there'));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be sent'), findsOneWidget);
    });

    testWidgets('deleting my data asks first, then erases', (tester) async {
      await shared.connect(store);
      shared.add(_incident('a'));
      await settle(tester);
      expect(store.rows, hasLength(1));
      await openSheet(tester, showYourData);

      await tester.tap(find.text('Delete my data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(shared.incidents, hasLength(1));

      await tester.tap(find.text('Delete my data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete everything'));
      await settle(tester);
      expect(shared.incidents, isEmpty);
      expect(store.rows, isEmpty);
      expect(find.text('All your data was deleted'), findsOneWidget);
    });

    testWidgets('an email address is added with a code', (tester) async {
      await shared.connect(store);
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: AccountSection())));
      await tester.enterText(find.byType(TextField), 'a@example.com');
      await tester.pump();
      await tester.tap(find.text('Send me an email'));
      await settle(tester);

      store.wrongCode = true;
      await tester.enterText(find.byType(TextField), '111111');
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.textContaining('Not confirmed yet'), findsOneWidget);

      store.wrongCode = false;
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(find.text('Signed in as a@example.com'), findsOneWidget);
      expect(find.textContaining('Not confirmed yet'), findsNothing);

      await tester.tap(find.text('Sign out'));
      await settle(tester);
      expect(find.text('Send me an email'), findsOneWidget);
    });
  });

  test('place names are cleaned', () {
    expect(cleanPlaceName('  شارع   الحمرا\n'), 'شارع الحمرا');
    expect(cleanPlaceName('a\u202Eb'), 'ab'); // Text-reversing character.
    expect(cleanPlaceName(' \u200B '), isNull);
    expect(cleanPlaceName('😀' * 100)!.runes.length, maxPlaceNameLength);
  });

  test('only public keys and https are accepted', () {
    expect(CloudConfig.isPublicKey('sb_publishable_abc'), isTrue);
    expect(CloudConfig.isPublicKey(_jwt({'role': 'anon'})), isTrue);
    expect(CloudConfig.isPublicKey('sb_secret_abc'), isFalse);
    expect(CloudConfig.isPublicKey(_jwt({'role': 'service_role'})), isFalse);
    expect(CloudConfig.isPublicKey('a.b.c'), isFalse);
    expect(CloudConfig.isHttps('https://x.supabase.co'), isTrue);
    expect(CloudConfig.isHttps('http://x.supabase.co'), isFalse);
  });
}
