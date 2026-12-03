import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/utils/date_format.dart';
import 'fixture_details_page.dart';

class DeletedFixtureBookingsScreen extends StatefulWidget {
  const DeletedFixtureBookingsScreen({super.key, required this.clubId});
  final String clubId;
  @override
  State<DeletedFixtureBookingsScreen> createState() =>
      _DeletedFixtureBookingsScreenState();
}

class _DeletedFixtureBookingsScreenState
    extends State<DeletedFixtureBookingsScreen> {
  List<Map<String, dynamic>> _rows = [];
  bool _busy = true;
  String? _error;
  final _client = Supabase.instance.client;
  @override
  void initState() {
    super.initState();
    _load();
  }

  String _date(dynamic value) {
    final d = DateTime.tryParse('$value');
    return d == null
        ? 'Not recorded'
        : DateFormat('EEE d MMM yyyy, HH:mm').format(toClubTime(d));
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _client.rpc(
        'deleted_fixture_bookings',
        params: {'p_club_id': widget.clubId},
      );
      if (mounted) {
        setState(() => _rows = List<Map<String, dynamic>>.from(result as List));
      }
    } catch (e, stack) {
      debugPrint('Deleted booking list could not be loaded: $e\n$stack');
      if (mounted) {
        setState(
          () => _error = 'Could not load deleted bookings. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore this booking?'),
        content: Text(
          '${row['label']}\n${_date(row['start_at'])} to ${_date(row['end_at'])}\n\n'
          'The original time and rinks will be checked again. Existing bookings will not be moved. '
          'If there is a conflict, create a new fixture or event with another time or rinks.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Check and restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _client.rpc(
        'restore_deleted_fixture_booking',
        params: {'p_fixture_id': row['id']},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Booking restored.')));
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => FixtureDetailsPage(fixtureId: row['id'] as String),
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Booking not restored'),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not confirm restoration. Refresh to check before trying again.',
            ),
          ),
        );
      }
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Deleted bookings'),
      actions: [
        IconButton(
          onPressed: _busy ? null : _load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
    ),
    body: _busy
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Card(
                color: Color(0xFFDBEAFE),
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Unused fixtures and open events can be restored for three days after deletion, if their original time and rinks remain available. '
                    'Bookings with players, responses, selections or scorecards cannot be recovered safely. Re-book the fixture or event instead, and invite players again where needed. '
                    'Expired bookings disappear from this list; their audit history remains.',
                  ),
                ),
              ),
              if (_error != null) Text(_error!),
              if (_error == null && _rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No deleted bookings are available to restore.'),
                ),
              for (final row in _rows)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${row['label']}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${_date(row['start_at'])} to ${_date(row['end_at'])}',
                        ),
                        Text(
                          row['is_home'] == true
                              ? ((row['rinks'] as List? ?? []).isEmpty
                                    ? 'No home rinks reserved'
                                    : 'Home rinks: ${(row['rinks'] as List? ?? []).join(', ')}')
                              : 'Away — no home rink reservation',
                        ),
                        Text('Restore before: ${_date(row['expires_at'])}'),
                        if (row['reason'] != null)
                          Text('Deletion reason: ${row['reason']}'),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _restore(row),
                            icon: const Icon(Icons.restore),
                            label: const Text('Check and restore'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
  );
}
