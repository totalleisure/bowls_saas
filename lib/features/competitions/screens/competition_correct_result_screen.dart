import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../competition_repository.dart';
import '../../../Core/utils/date_format.dart';

class CompetitionCorrectResultScreen extends StatefulWidget {
  final CompetitionData data;
  final CompetitionRow match;
  final CompetitionRepository repository;
  const CompetitionCorrectResultScreen({
    super.key,
    required this.data,
    required this.match,
    required this.repository,
  });
  @override
  State<CompetitionCorrectResultScreen> createState() =>
      _CompetitionCorrectResultScreenState();
}

class _CompetitionCorrectResultScreenState
    extends State<CompetitionCorrectResultScreen> {
  late final a = TextEditingController(
    text: '${widget.match['score_a'] ?? ''}',
  );
  late final b = TextEditingController(
    text: '${widget.match['score_b'] ?? ''}',
  );
  final reason = TextEditingController();
  CompetitionRow? review;
  String? error;
  bool busy = false;

  @override
  void dispose() {
    a.dispose();
    b.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> preview() async {
    FocusScope.of(context).unfocus();
    final sa = int.tryParse(a.text), sb = int.tryParse(b.text);
    if (sa == null ||
        sb == null ||
        sa < 0 ||
        sb < 0 ||
        sa == sb ||
        reason.text.trim().isEmpty) {
      setState(
        () => error =
            'Enter both final scores, resolve any tie and give a reason for the correction.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
      review = null;
    });
    try {
      final result = await widget.repository.previewResultCorrection(
        widget.match['id'].toString(),
        sa,
        sb,
      );
      if (mounted) setState(() => review = result);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is PostgrestException
              ? e.message
              : 'Unable to review this correction. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final current = review;
    if (busy || current == null || current['canSave'] != true) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repository.correctResult(
        widget.match['id'].toString(),
        int.parse(a.text),
        int.parse(b.text),
        reason.text.trim(),
        current['token'].toString(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          review =
              null; // A changed draw always requires a fresh server preview.
          error = e is PostgrestException
              ? e.message
              : 'The correction could not be saved. Review it again before retrying.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void edited(String _) => setState(() {
    review = null;
    error = null;
  });

  @override
  Widget build(BuildContext context) {
    final before = (review?['before'] as Map?) ?? widget.match;
    return Scaffold(
      appBar: AppBar(title: const Text('Correct result')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${widget.data.competition['name']} · ${widget.data.reference(widget.match)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          const Text(
            'Recorded result',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          Text(
            '${widget.data.side(widget.match, 'a')}: ${before['score_a']}\n'
            '${widget.data.side(widget.match, 'b')}: ${before['score_b']}',
          ),
          Text(
            '${before['status'] == 'completed' ? 'Winner' : 'Proposed winner'}: '
            '${widget.data.entrant((before['winner_entry_id'] ?? before['proposed_winner_entry_id'])?.toString())}',
          ),
          const SizedBox(height: 12),
          const Text(
            'Enter the corrected final scores, including handicaps. The winner is calculated automatically. A reason and a review of the next round are required before saving.',
          ),
          TextField(
            key: const ValueKey('correction-score-a'),
            controller: a,
            autofocus: true,
            enabled: !busy,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText:
                  'Correct score — ${widget.data.side(widget.match, 'a')}',
            ),
            onChanged: edited,
          ),
          TextField(
            key: const ValueKey('correction-score-b'),
            controller: b,
            enabled: !busy,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText:
                  'Correct score — ${widget.data.side(widget.match, 'b')}',
            ),
            onChanged: edited,
          ),
          TextField(
            key: const ValueKey('correction-reason'),
            controller: reason,
            enabled: !busy,
            maxLength: 1000,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason for correction (required)',
            ),
            onChanged: edited,
          ),
          const Text(
            'The original result and this correction will be kept in the audit history. Original shared scorecards and signatures are retained as evidence.',
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: busy ? null : preview,
            child: const Text('Review correction and next round'),
          ),
          if (review case final CompetitionRow current) ...[
            const SizedBox(height: 16),
            Text(
              'Corrected result: ${current['scoreA']}–${current['scoreB']}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              'Winner: ${widget.data.entrant(current['winnerId']?.toString())}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('${current['summary']}'),
            for (final impact in (current['impacts'] as List? ?? []))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  impact['notice']?.toString() ??
                      '${impact['label']}: '
                          '${impact['direct'] == true ? 'next draw' : 'later draw'}; '
                          '${impact['hasBooking'] == true ? 'booking exists' : impact['status']}',
                ),
              ),
            for (final blocker in (current['blockers'] as List? ?? []))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '$blocker',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'Correction emails',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              current['mailSummary']?.toString() ??
                  'Saving queues correction emails. Queued does not mean delivered.',
            ),
            for (final person in (current['recipients'] as List? ?? []))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${person['name']} · ${person['email'] ?? 'No email address'}\n'
                  '${(person['roles'] as List? ?? []).join(', ')} · '
                  '${person['delivery_policy'] == 'Ready' ? 'Will be queued' : 'Not queued: ${person['delivery_policy']}'}',
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy || current['canSave'] != true ? null : save,
              child: const Text('Save correction and queue emails'),
            ),
          ],
          if (busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            ),
        ],
      ),
    );
  }
}

String correctionEmailStatus(Map email) {
  if (email['policy'] != 'Ready') return 'Not queued: ${email['policy']}';
  if (email['status'] == 'sent') return 'Sent';
  if (email['status'] == 'pending') return 'Queued';
  if (email['status'] == 'processing') return 'Sending';
  if (email['status'] == 'cancelled') return 'Superseded by a later correction';
  if (email['retryState'] == 'scheduled') return 'Retry scheduled';
  if (['uncertain', 'manual_review'].contains(email['retryState'])) {
    return 'Delivery uncertain — held for review';
  }
  return 'Failed — ${email['error'] ?? 'check delivery status'}';
}

Future<void> showCompetitionCorrectionHistory(
  BuildContext context,
  CompetitionData data,
  String matchId,
  CompetitionRepository repository,
) async {
  var history = await repository.resultCorrections(matchId);
  if (!context.mounted) return;
  var retrying = false;
  String? message;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, update) => AlertDialog(
        title: const Text('Result correction history'),
        content: SizedBox(
          width: 550,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(message!),
                  ),
                if (history.isEmpty)
                  const Text('No corrections have been recorded.'),
                for (final row in history)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${formatAuditTimestamp(row['recordedAt'].toString())} · ${row['actor']}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Before: ${row['before']['score_a']}–${row['before']['score_b']} · '
                          '${data.entrant((row['before']['winner_entry_id'] ?? row['before']['proposed_winner_entry_id'])?.toString())}',
                        ),
                        Text(
                          'After: ${row['after']['score_a']}–${row['after']['score_b']} · '
                          '${data.entrant((row['after']['winner_entry_id'] ?? row['after']['proposed_winner_entry_id'])?.toString())}',
                        ),
                        Text('Reason: ${row['reason']}'),
                        for (final email in (row['emails'] as List? ?? []))
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${email['name']} · ${email['email'] ?? 'No email address'}: ${correctionEmailStatus(email as Map)}',
                            ),
                          ),
                        if ((row['emails'] as List? ?? []).any(
                          (email) =>
                              email['status'] == 'failed' &&
                              [
                                'scheduled',
                                'permanent',
                              ].contains(email['retryState']),
                        ))
                          TextButton(
                            onPressed: retrying
                                ? null
                                : () async {
                                    update(() {
                                      retrying = true;
                                      message = null;
                                    });
                                    try {
                                      final count = await repository
                                          .retryCorrectionEmails(
                                            row['id'].toString(),
                                          );
                                      final fresh = await repository
                                          .resultCorrections(matchId);
                                      if (dialogContext.mounted) {
                                        update(() {
                                          history = fresh;
                                          message = count > 0
                                              ? '$count email(s) scheduled for retry. The result has not been saved again.'
                                              : 'No safely retryable emails. Uncertain deliveries remain held for review.';
                                        });
                                      }
                                    } catch (_) {
                                      if (dialogContext.mounted) {
                                        update(
                                          () => message =
                                              'Unable to schedule retries. Please try again.',
                                        );
                                      }
                                    } finally {
                                      if (dialogContext.mounted) {
                                        update(() => retrying = false);
                                      }
                                    }
                                  },
                            child: const Text('Retry failed emails'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );
}
