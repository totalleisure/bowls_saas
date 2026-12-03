import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/utils/date_format.dart';

class FixtureDeletionSummary extends StatelessWidget {
  const FixtureDeletionSummary({super.key, required this.preview});
  final Map<String, dynamic> preview;

  @override
  Widget build(BuildContext context) {
    String date(dynamic value) {
      final parsed = DateTime.tryParse('$value');
      return parsed == null
          ? 'Not recorded'
          : DateFormat('EEEE d MMMM yyyy, HH:mm').format(toClubTime(parsed));
    }

    final labels = (preview['rink_labels'] as List? ?? [])
        .whereType<String>()
        .where((s) => s.trim().isNotEmpty)
        .join(', ');
    final home = preview['is_home'] == true;
    final blocker = preview['recovery_blocker'];
    return Card(
      color: const Color(0xFFFFE4E6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${preview['fixture_label'] ?? 'Fixture'}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('Starts: ${date(preview['start_at'])}'),
            Text('Ends: ${date(preview['end_at'])}'),
            Text(
              preview['uses_rinks'] == false
                  ? 'This event does not reserve any rinks.'
                  : home
                  ? 'Releases ${preview['rinks_required'] ?? '?'} home rink(s): ${labels.isEmpty ? 'allocation not recorded' : labels}'
                  : 'Away fixture — no home rinks will be released.',
            ),
            const SizedBox(height: 10),
            Text(
              blocker == null && preview['recovery_hours'] == 72
                  ? 'An administrator can restore this unused booking for three days, only if its original time and rinks are still available.'
                  : '${blocker ?? 'Recovery is unavailable for this deletion.'} '
                        'If deleted by mistake, create a new fixture or event and invite the players again where needed.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
