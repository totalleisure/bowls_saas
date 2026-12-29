import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/fixtures/fixture_display.dart';
import 'package:bowls_saas/features/diary/diary_list_screen.dart';

Map<String, dynamic> fixture({String status = 'published'}) => {
  'id': 'f',
  'start_at': '2027-01-17T14:00:00Z',
  'is_home': true,
  'section': 'open',
  'rinks_required': 2,
  'players_per_rink': 3,
  'opponent_venue': {'name': 'Example Valley Bowls Club'},
  'competition_type': {
    'name': 'Friendly matches',
    'selection_mode': 'rsvp',
    'colour_scheme': {'background_hex': '#FFE88C', 'foreground_hex': '#332600'},
  },
  'response_selections': [
    {
      'status': status,
      'response_members': [
        for (var i = 0; i < 7; i++)
          {
            'member_profile_id': 'player-$i',
            'created_at': '2026-12-26T10:00:0${i}Z',
            'role': i == 6 ? 'reserve' : 'player',
            'is_selected': true,
            'acceptance': i < 4
                ? 'accepted'
                : i == 4
                ? 'declined'
                : null,
          },
        {
          'member_profile_id': 'removed',
          'is_selected': false,
          'acceptance': 'accepted',
        },
        {'member_profile_id': 'marker', 'is_selected': true, 'role': 'marker'},
      ],
    },
  ],
};

void main() {
  test('one-to-one published selection from PostgREST is recognised', () {
    final data = fixture();
    final expected = fixtureTeamResponses(data);
    data['response_selections'] = (data['response_selections'] as List).single;
    expect(fixtureTeamResponses(data), expected);
    expect(expected.length, 7);
  });
  test(
    'published team includes replies and reserves, excludes removed players and markers',
    () {
      expect(fixtureTeamResponses(fixture()), [
        'accepted',
        'accepted',
        'accepted',
        'accepted',
        'declined',
        'pending',
        'pending',
      ]);
      expect(fixtureTeamResponses(fixture(status: 'draft')), isEmpty);
      expect(
        fixtureTeamResponses({...fixture(), 'cancelled_at': 'now'}),
        isEmpty,
      );
      expect(
        fixtureTeamResponses({
          ...fixture(),
          'competition_type': {'selection_mode': 'open'},
        }),
        isEmpty,
      );
      expect(
        fixtureTeamResponses({
          ...fixture(),
          'competition_type': {'uses_rinks': false},
        }),
        isEmpty,
      );
    },
  );

  for (final width in [320.0, 393.0, 900.0]) {
    testWidgets(
      'published strip fits full card at width $width and updates without resizing',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final data = fixture();
        final boundaryKey = GlobalKey();
        Future<void> show() => tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RepaintBoundary(
                key: boundaryKey,
                child: Column(
                  children: [
                    UnifiedFixtureCard(
                      fixture: data,
                      myClubName: 'Club',
                      onTap: () {},
                    ),
                    DiaryEntryCard(entry: data, clubName: 'Club', onTap: () {}),
                  ],
                ),
              ),
            ),
          ),
        );
        await show();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final strips = find.byKey(const ValueKey('team-response-strip'));
        expect(strips, findsNWidgets(2));
        for (final element in strips.evaluate()) {
          final size = (element.renderObject! as RenderBox).size;
          expect(size.height, 6);
          expect(size.width, greaterThan(width - 65));
        }
        await tester.runAsync(() async {
          final image =
              await (boundaryKey.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('tmp/team-response-strip-$width.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
        final selections = data['response_selections'] as List;
        ((selections.single as Map)['response_members']
                as List)[5]['acceptance'] =
            'accepted';
        await show();
        await tester.pump();
        expect(find.byType(TeamResponseStrip), findsNWidgets(2));
        expect(
          tester
              .widget<TeamResponseStrip>(find.byType(TeamResponseStrip).first)
              .responses[5],
          'accepted',
        );
        expect(tester.getSize(strips.first).height, 6);
        data['response_selections'] = [];
        await show();
        await tester.pump();
        expect(strips, findsNothing);
      },
    );
  }
}
