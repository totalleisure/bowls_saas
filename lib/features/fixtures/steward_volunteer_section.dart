import 'package:flutter/material.dart';
import 'fixture_official_labels.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Volunteering only assigns the signed-in member. Existing fixture permissions
/// take over after the parent reloads the saved fixture and access rules.
class StewardVolunteerSection extends StatefulWidget {
  final String fixtureId;
  final Future<void> Function() onAssigned;
  final SupabaseClient? client;
  final FixtureOfficialLabels labels;

  const StewardVolunteerSection({
    super.key,
    required this.fixtureId,
    required this.onAssigned,
    this.client,
    this.labels = const FixtureOfficialLabels(true),
  });

  @override
  State<StewardVolunteerSection> createState() =>
      _StewardVolunteerSectionState();
}

class _StewardVolunteerSectionState extends State<StewardVolunteerSection> {
  bool _captain = false;
  bool _vice = false;
  bool _busy = false;
  String? _captainId;
  String? _viceId;
  String? _captainName;
  String? _viceName;
  String? _error;
  SupabaseClient get _client => widget.client ?? Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant StewardVolunteerSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fixtureId != widget.fixtureId) _load();
  }

  Future<void> _load() async {
    try {
      final result = await _client.rpc(
        'fixture_steward_options',
        params: {'p_fixture_id': widget.fixtureId},
      );
      if (!mounted) return;
      setState(() {
        _captain = result['captain'] == true;
        _vice = result['vice_captain'] == true;
        _captainId = result['captain_id'] as String?;
        _viceId = result['vice_captain_id'] as String?;
        _captainName = result['captain_name'] as String?;
        _viceName = result['vice_captain_name'] as String?;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _captain = false;
          _vice = false;
          _error = 'Fixture positions could not be checked.';
        });
      }
    }
  }

  Future<void> _volunteer(String position) async {
    if (_busy) return;
    final label = position == 'captain' ? widget.labels.captain : widget.labels.vice;
    final expectedId = position == 'captain' ? _captainId : _viceId;
    final existingName = position == 'captain' ? _captainName : _viceName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          expectedId == null ? 'Volunteer as $label?' : 'Replace the $label?',
        ),
        content: Text(
          '${expectedId == null ? '' : 'You will replace ${existingName?.trim().isNotEmpty == true ? existingName : 'the current holder'} as $label.\n\n'}'
          'You will become this fixture’s $label, with the usual '
          'rights to amend the fixture, manage its rinks and players, '
          'send messages and delete it where the normal deletion rules allow.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Volunteer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _client.rpc(
        'volunteer_fixture_captain',
        params: {
          'p_fixture_id': widget.fixtureId,
          'p_position': position,
          'p_expected_member_profile_id': expectedId,
        },
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      await _load();
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
      return;
    } catch (_) {
      // A lost response might follow a successful save. Re-read, never retry
      // automatically or imply that the position is still available.
      if (!mounted) return;
      await _load();
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'The result could not be confirmed. Refresh the fixture before trying again.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _captain = false;
      _vice = false;
      _busy = false;
    });
    try {
      await widget.onAssigned();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Your assignment was saved. Refresh the fixture to load your captain controls.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_captain && !_vice && _error == null) return const SizedBox.shrink();
    return Card(
      color: Colors.lightBlue.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.labels.usesStewards ? 'Steward volunteers' : 'Captain volunteers',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (_error != null) ...[
              Text(_error!),
              TextButton(
                onPressed: _busy ? null : _load,
                child: const Text('Check positions again'),
              ),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_captain)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.person_add_alt_1),
                    onPressed: _busy ? null : () => _volunteer('captain'),
                    label: Text('Volunteer as ${widget.labels.captain}'),
                  ),
                if (_vice)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.person_add_alt_1),
                    onPressed: _busy ? null : () => _volunteer('vice_captain'),
                    label: Text('Volunteer as ${widget.labels.vice}'),
                  ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
