import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/clubs/club_registration_screen.dart';

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Future<void> tap(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.pumpAndSettle();
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t, String label, String value) async {
  await t.ensureVisible(field(label));
  await t.pumpAndSettle();
  await t.enterText(field(label), value);
  await t.pumpAndSettle();
}

Future<void> choose(WidgetTester t, int index) async {
  final item=find.byType(ListTile).at(index);
  await t.ensureVisible(item); await t.pumpAndSettle(); await t.tap(item); await t.pumpAndSettle();
}

void main() {
  testWidgets('same-name Google club stays separate; only the selected address is applied', (t) async {
    await t.pumpWidget(MaterialApp(home:ClubRegistrationScreen(request:(data) async {
      final entered=Map<String,dynamic>.from(data['place'] as Map);
      return {'request_id':'request','match_source':'google','needs_selection':true,
        'places':[{...entered,'source':'manual','placeId':'manual_original','formattedAddress':'Croydon Road, Hayes, BR2 7AL','duplicates':[]},
        {'name':'Hayes Bowls Club','placeId':'GoogleHayes','addressLine1':'18A Botwell Lane','addressLine2':'','townCity':'Hayes','postcode':'UB3 2AA','formattedAddress':'18A Botwell Lane, Hayes, UB3 2AA','duplicates':['Hayes Bowls Club']}],
      };
    })));
    await tap(t,'Enter my club details manually');
    await enter(t,'Club name','Hayes Bowls Club');
    await enter(t,'Playing address line 1','Croydon Road');
    await enter(t,'Town or city','Hayes');
    await enter(t,'Postcode','BR2 7AL');
    await tap(t,'Check my club details');
    expect(find.byType(ListTile),findsNWidgets(2));
    expect(t.widget<TextField>(field('Playing address line 1')).controller!.text,'Croydon Road');
    expect(t.widget<TextField>(field('Postcode')).controller!.text,'BR2 7AL');
    expect(find.byIcon(Icons.check_circle),findsNothing);
    expect(find.text('Send my verification code'),findsNothing);
    await choose(t,1);
    expect(t.widget<TextField>(field('Playing address line 1')).controller!.text,'18A Botwell Lane');
    expect(t.widget<TextField>(field('Postcode')).controller!.text,'UB3 2AA');
    expect(find.text('This club is already using the Bowls App'),findsOneWidget);
    await choose(t,0);
    expect(t.widget<TextField>(field('Playing address line 1')).controller!.text,'Croydon Road');
    expect(t.widget<TextField>(field('Postcode')).controller!.text,'BR2 7AL');
    expect(find.byType(ClubRegistrationContact),findsNothing);
    expect(find.text('Send my verification code'),findsOneWidget);
  });

  testWidgets('missing postcode stays on manual form, highlights it and permits correction', (t) async {
    var requests=0;
    await t.pumpWidget(MaterialApp(home:ClubRegistrationScreen(request:(data) async {
      requests++; final p=Map<String,dynamic>.from(data['place'] as Map);
      if ('${p['postcode'] ?? ''}'.isEmpty) return {'error':'Please enter the postcode.','field':'postcode'};
      return {'request_id':'request','places':[{...p,'source':'manual','placeId':'manual_test','formattedAddress':'28 Wynell Road, Forest Hill, SE23 2LW'}]};
    })));
    await tap(t,'Enter my club details manually');
    await enter(t,'Club name','Forest Hill Bowling Club');
    await enter(t,'Playing address line 1','28 Wynell Road');
    await enter(t,'Town or city','Forest Hill');
    await tap(t,'Check my club details');
    expect(requests,0);
    expect(find.text('Please enter the postcode.'),findsOneWidget);
    expect(find.byType(ClubRegistrationContact),findsNothing);
    expect(t.widget<TextField>(field('Postcode')).focusNode!.hasFocus,isTrue);
    await enter(t,'Postcode','SE23 2LW');
    await tap(t,'Check my club details');
    expect(requests,1); expect(find.text('Send my verification code'),findsNothing);
    await choose(t,0); expect(find.text('Send my verification code'),findsOneWidget);
    expect(find.text('Please enter the postcode.'),findsNothing);
  });

  testWidgets(
    'manual entry is available immediately and still requires email verification',
    (t) async {
      final actions = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: ClubRegistrationScreen(
            request: (data) async {
              actions.add(data['action'] as String);
              expect(data['action'], 'manual');
              final place = Map<String, dynamic>.from(data['place'] as Map);
              return {
                'request_id': 'request',
                'places': [
                  {
                    ...place,
                    'source': 'manual',
                    'placeId': 'manual_test',
                    'formattedAddress': '1 Green Road, Test Town, TE1 1ST',
                  },
                ],
              };
            },
          ),
        ),
      );
      await tap(t, 'Enter my club details manually');
      await enter(t, 'Club name', 'Test Manual Bowls Club');
      await enter(t, 'Playing address line 1', '1 Green Road');
      await enter(t, 'Town or city', 'Test Town');
      await enter(t, 'Postcode', 'TE1 1ST');
      await tap(t, 'Check my club details');
      expect(actions, ['manual']);
      expect(find.text('Your entered club and address'), findsOneWidget);
      expect(find.text('Send my verification code'), findsNothing);
      await choose(t,0);
      expect(find.text('Send my verification code'), findsOneWidget);
      expect(find.text('Verify email and continue'), findsNothing);
      await enter(t, 'Playing address line 1', '2 Green Road');
      expect(find.text('Send my verification code'), findsNothing);
    },
  );

  testWidgets(
    'saved venue identifies its source and still requires email verification',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: ClubRegistrationScreen(
            request: (data) async => {
              'request_id': 'request',
              'places': [
                {
                  'source': 'saved_venue',
                  'placeId': 'saved_test',
                  'name': 'Met Police Hayes Bowls Club',
                  'formattedAddress': 'Croydon Road, BR2 7AL',
                },
              ],
            },
          ),
        ),
      );
      await enter(t, 'Club name and town or postcode', 'Met Police Hayes');
      await tap(t, 'Find my club');
      expect(
        find.text('Address already held in the Bowls App'),
        findsOneWidget,
      );
      await t.ensureVisible(find.byType(ListTile));
      await t.pumpAndSettle();
      await t.tap(find.byType(ListTile));
      await t.pumpAndSettle();
      expect(find.text('Send my verification code'), findsOneWidget);
      expect(find.text('Verify email and continue'), findsNothing);
    },
  );

  testWidgets('Secretary can verify own website after a missing Maps match', (
    t,
  ) async {
    final calls = <Map<String, dynamic>>[];
    await t.pumpWidget(
      MaterialApp(
        home: ClubRegistrationScreen(
          request: (data) async {
            calls.add(data);
            if (data['action'] == 'website')
              return {
                'request_id': 'request',
                'places': [
                  {
                    'source': 'website',
                    'placeId': 'web_test',
                    'name': 'Coney Hall Bowling Club',
                    'formattedAddress':
                        'Coney Hall Recreation Ground, West Wickham, BR4 9JJ',
                    'websiteUrl': 'https://coneyhall.bowlsclub.net/',
                    'evidenceUrl': 'https://coneyhall.bowlsclub.net/contact',
                  },
                ],
              };
            return {'request_id': 'request', 'places': []};
          },
        ),
      ),
    );
    await enter(t, 'Club name and town or postcode', 'Coney Hall');
    await tap(t, 'Find my club');
    await enter(t, 'Club website address', 'coneyhall.bowlsclub.net');
    await tap(t, 'Check club website');
    expect(find.text('Coney Hall Bowling Club'), findsOneWidget);
    expect(find.text('Confirmed from the club’s website'), findsOneWidget);
    expect(calls.last['website_url'], 'coneyhall.bowlsclub.net');
    await t.ensureVisible(find.byType(ListTile));
    await t.pumpAndSettle();
    await t.tap(find.byType(ListTile));
    await t.pumpAndSettle();
    expect(find.text('Send my verification code'), findsOneWidget);
    expect(find.text('Verify email and continue'), findsNothing);
  });

  testWidgets('Both modest entry links open the same staging journey', (
    t,
  ) async {
    for (final welcome in [true, false]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ClubSetupEntry(welcome: welcome)),
        ),
      );
      await tap(t, 'Set up your club');
      expect(find.text('Let’s bring your club online'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets('Registered Google club offers contact before email', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: ClubRegistrationScreen(
          request: (data) async => {
            'request_id': 'request',
            'places': [
              {
                'placeId': 'place',
                'name': 'South Hill Wood Bowling Club',
                'formattedAddress': 'Club Road',
                'duplicates': ['South Hill Woods Bowling Club'],
              },
            ],
          },
        ),
      ),
    );
    await enter(t, 'Club name and town or postcode', 'South Hill Woods');
    await tap(t, 'Find my club');
    await t.ensureVisible(find.byType(ListTile));
    await t.pumpAndSettle();
    await t.tap(find.byType(ListTile));
    await t.pumpAndSettle();
    expect(find.text('Let’s help you get your club online'), findsOneWidget);
    expect(find.text('Send my verification code'), findsNothing);
  });
  testWidgets('No Google match offers contact and retains the search', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: ClubRegistrationScreen(
          request: (data) async => {'request_id': 'request', 'places': []},
        ),
      ),
    );
    await enter(t, 'Club name and town or postcode', 'Fictional Bowls Club');
    await tap(t, 'Find my club');
    expect(find.text('Let’s help you get your club online'), findsOneWidget);
    expect(find.text('Call Wayne'), findsOneWidget);
    expect(find.text('Email Wayne'), findsOneWidget);
    expect(
      t
          .widget<TextField>(field('Club name and town or postcode'))
          .controller!
          .text,
      'Fictional Bowls Club',
    );
    expect(find.text('Verify email and continue'), findsNothing);
  });
  testWidgets(
    'Code must be accepted before entering setup; failures retain details',
    (t) async {
      var accepted = false, signins = 0;
      await t.pumpWidget(
        MaterialApp(
          home: ClubRegistrationScreen(
            request: (d) async => switch (d['action']) {
              'search' => {
                'request_id': 'request',
                'places': [
                  {
                    'placeId': 'place',
                    'name': 'Real Bowls Club',
                    'formattedAddress': 'Club Road',
                  },
                ],
              },
              'send' => {
                'sent': true,
                'place': {'placeId': 'place', 'name': 'Real Bowls Club'},
              },
              _ =>
                accepted
                    ? {'verified': true, 'token_hash': 'private-sign-in-hash'}
                    : {'error': 'That code was not recognised.'},
            },
            verifySignIn: (_) async {
              signins++;
            },
            setupBuilder: (_) => const Scaffold(body: Text('Verified setup')),
          ),
        ),
      );
      await enter(t, 'Club name and town or postcode', 'Real Bowls Club');
      await tap(t, 'Find my club');
      await t.ensureVisible(find.byType(ListTile));
      await t.pumpAndSettle();
      await t.tap(find.byType(ListTile));
      await t.pumpAndSettle();
      await enter(t, 'First name', 'Test');
      await enter(t, 'Surname', 'Secretary');
      await enter(t, 'Email address', 'wayne.s.sayers+member001@gmail.com');
      await enter(t, 'Telephone number', '07700123456');
      await tap(t, 'I am authorised to set up this club');
      await tap(t, 'Send my verification code');
      await enter(t, 'Verification code', '111111');
      await tap(t, 'Verify email and continue');
      expect(signins, 0);
      expect(find.text('That code was not recognised.'), findsOneWidget);
      accepted = true;
      await tap(t, 'Verify email and continue');
      expect(signins, 1);
      expect(find.text('Verified setup'), findsOneWidget);
    },
  );
}
