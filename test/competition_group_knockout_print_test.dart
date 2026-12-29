import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/competition_draw_pdf.dart';
import 'competition_group_stage_test.dart' show GroupRepository;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Knockout print excludes group windows and retains qualifier labels and final plan',
    () {
      final d = GroupRepository().data;
      final knockout = competitionKnockoutPrintData(d);
      expect(knockout.rounds.length, 1);
      expect(knockout.matches.length, 1);
      expect(knockout.competition['structure'], 'knockout');
      expect(
        competitionPrintedSide(
          knockout,
          knockout.matches.single,
          'a',
          blankWinnerLabels: true,
        ),
        'Group A · Qualifier 1',
      );
      expect(
        competitionRoundDeadline(knockout.rounds.single),
        'Finals Weekend — to be confirmed',
      );
      expect(d.rounds.length, 2);
    },
  );
  test(
    'Novice Singles later rounds use standard draw sheets in every print format',
    () async {
      final file = File('tmp/novice-singles-two-qualifiers-snapshot.json');
      if (!file.existsSync()) return;
      final snapshot = jsonDecode(await file.readAsString()) as Map;
      List<CompetitionRow> rows(String name) => (snapshot[name] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final data = CompetitionData(
        Map<String, dynamic>.from(snapshot['competition']),
        rows('entries'),
        rows('rounds'),
        rows('matches'),
      );
      final knockout = competitionKnockoutPrintData(data);
      expect(knockout.rounds.length, 4);
      expect(knockout.matches.where((m) => m['status'] == 'bye').length, 4);
      expect(knockout.matches.where((m) => m['status'] != 'bye').length, 11);
      expect(data.entries.where((e) => e['group_number'] == null).length, 6);
      final groupSlots = knockout.matches.where(
        (m) => m['side_a_group'] != null || m['side_b_group'] != null,
      );
      expect(groupSlots.isNotEmpty, isTrue);
      await Directory('output/pdf').create(recursive: true);
      await Directory('tmp/pdfs/mixed-knockout').create(recursive: true);
      for (final layout in CompetitionPrintLayout.values) {
        for (final orientation in CompetitionPrintOrientation.values) {
          final pdf = await buildCompetitionDrawPdf(
            data,
            layout: layout,
            orientation: orientation,
            blankWinnerLabels: true,
          );
          expect(pdf.length, greaterThan(4000));
          await File(
            'tmp/pdfs/mixed-knockout/${layout.name}-${orientation.name}.pdf',
          ).writeAsBytes(pdf);
        }
      }
      await File(
        'output/pdf/Novice-Singles-groups-and-draw-two-qualifiers.pdf',
      ).writeAsBytes(
        await buildCompetitionDrawPdf(
          data,
          layout: CompetitionPrintLayout.readableA4,
          blankWinnerLabels: true,
        ),
      );
      await File(
        'output/pdf/Novice-Singles-later-draw-two-qualifiers.pdf',
      ).writeAsBytes(
        await buildCompetitionDrawPdf(
          knockout,
          layout: CompetitionPrintLayout.readableA4,
          blankWinnerLabels: true,
        ),
      );
    },
  );
}
