import '../diary/absences/diary_away.dart';
import 'pool_recruitment_confirmation.dart';
import 'acceptance_reminder_eligibility.dart';
import 'publication_instructions_dialog.dart';
import 'dart:convert';
import 'package:uuid/uuid.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/utils/date_format.dart';
import '../../core/widgets/action_pill.dart';
import '../fixtures/fixture_team_structure_service.dart';
import '../fixtures/captain_managed_maybe_style.dart';

import '../../Core/widgets/app_badge.dart';

import 'package:bowls_saas/services/team_sheet_pdf.dart';
import 'package:bowls_saas/services/team_sheet_share.dart';
import 'package:bowls_saas/services/team_sheet_builder_service.dart';
import 'package:bowls_saas/services/fixture_communications_service.dart';
import 'package:bowls_saas/features/team/team_sheet_screen.dart';
import 'package:bowls_saas/features/team/team_composition_staging.dart';
import 'package:bowls_saas/features/team/selected_member_interaction_card.dart';

import 'package:bowls_saas/core/widgets/club_member_picker_page.dart';

class ManageTeamScreen extends StatefulWidget {
  final Map<String, dynamic> fixture;
  final bool readOnly;

  const ManageTeamScreen({
    super.key,
    required this.fixture,
    this.readOnly = false,
  });

  @override
  State<ManageTeamScreen> createState() => _ManageTeamScreenState();
}

class _ManageTeamScreenState extends State<ManageTeamScreen> {
  final _client = Supabase.instance.client;

  Map<String, Map<String, dynamic>> _away = {};
  bool _loading = true;
  String? _error;

  bool _isTeamFixture = false;
  bool _usesRsvpPool = false;
  bool _isPreselectFixture = false;
  bool _isInternalFixture = false;

  String? _selectionId;
  String _status = 'draft';
  int _compositionVersion = 0;
  String _compositionBaseline = '';
  List<Map<String, dynamic>> _originalRinks = [];
  Set<String> _originallyPositionedPlayers = {};
  Map<String, String> _reviewMemberNames = {};
  bool _hasStagedChanges = false;
  bool _confirmingTeamChanges = false;

  List<Map<String, dynamic>> _pool = []; // RSVP yes/maybe
  List<Map<String, dynamic>> _selected = []; // team_selection_members
  Map<String, Map<String, dynamic>> _authoritativeSelectedById = {};

  List<Map<String, dynamic>> _rinks = [];
  Map<String, Map<int, Map<String, dynamic>>> _assignmentsByRink = {};
  bool _savingAssignments = false;
  final Set<String> _savingMemberAcceptance = {};
  bool _changingStructure = false;

  bool _checkingPermissions = true;

  bool _isSuperuser = false;
  bool _isClubAdmin = false;
  bool _isSelector = false;
  bool _isFixtureCaptain = false;
  bool _isFixtureViceCaptain = false;

  bool _canEditSelection = false;
  bool _canAssignRinks = false;
  bool _canEditRinkSetup = false;
  bool _canPublish = false;
  bool _canForceAccept = false;
  bool _canAddPeople = false;

  bool get _fixtureReadOnly =>
      widget.readOnly || widget.fixture['cancelled_at'] != null;

  bool get effectiveReadOnly =>
      _fixtureReadOnly || !_canEditSelection || _confirmingTeamChanges;

  bool get _canModifySelection =>
      !_fixtureReadOnly && _canEditSelection && !_confirmingTeamChanges;
  bool get _canSendReminders =>
      !_fixtureReadOnly &&
      _canEditSelection &&
      _status == 'published' &&
      !_hasStagedChanges &&
      !_confirmingTeamChanges;
  bool _publishing = false;

  bool get _canPublishTeam =>
      !_publishing &&
      !_fixtureReadOnly &&
      _canPublish &&
      !_hasStagedChanges &&
      !_confirmingTeamChanges;
  bool get _canForceAcceptSelection =>
      !_fixtureReadOnly &&
      _canForceAccept &&
      !_hasStagedChanges &&
      !_confirmingTeamChanges;
  bool get _usesPublishedCompositionStaging =>
      _status == 'published' &&
      !_isPreselectFixture &&
      (_isTeamFixture || _usesRsvpPool);

  String _compositionSignature() {
    final members =
        _selected
            .where((row) {
              final role = (row['role'] ?? '').toString().toLowerCase();
              return row['is_selected'] == true &&
                  (role == 'player' || role == 'reserve');
            })
            .map(
              (row) => {
                'member_profile_id': row['member_profile_id']?.toString(),
                'role': (row['role'] ?? '').toString().toLowerCase(),
              },
            )
            .toList()
          ..sort(
            (a, b) => (a['member_profile_id'] ?? '').toString().compareTo(
              (b['member_profile_id'] ?? '').toString(),
            ),
          );

    final assignments = _currentPlayerAssignmentPayload()
      ..sort((a, b) {
        final rink = a['fixture_rink_id'].toString().compareTo(
          b['fixture_rink_id'].toString(),
        );
        if (rink != 0) return rink;
        return (a['position'] as int).compareTo(b['position'] as int);
      });

    return jsonEncode({
      'members': members,
      'assignments': assignments,
      'rinks': buildConfirmedTeamRinks(_rinks),
    });
  }

  void _refreshCompositionDirty() {
    if (!_usesPublishedCompositionStaging) return;
    _hasStagedChanges = _compositionSignature() != _compositionBaseline;
  }

  List<Map<String, dynamic>> _clubMembers = []; // for Add Member dialog

  String? _currentMemberProfileId;
  String _search = '';

  String _selectedFilter = 'all';

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _pageScrollController = ScrollController();
  final GlobalKey _teamPoolHeaderKey = GlobalKey();

  final TextEditingController _clubMemberSearchController =
      TextEditingController();
  String _clubMemberSearch = '';

  List<Map<String, dynamic>> get _filteredClubMembers {
    final q = _clubMemberSearch.trim().toLowerCase();

    final selectedIds = _selected
        .map((e) => e['member_profile_id']?.toString())
        .whereType<String>()
        .toSet();

    return _clubMembers.where((m) {
      final id = m['member_profile_id']?.toString() ?? m['id']?.toString();
      if (id == null || id.isEmpty || selectedIds.contains(id)) return false;

      if (q.isEmpty) return true;

      final displayName = (m['display_name'] ?? '').toString().toLowerCase();
      final firstName = (m['first_name'] ?? '').toString().toLowerCase();
      final lastName = (m['last_name'] ?? '').toString().toLowerCase();
      final email = (m['email_address'] ?? '').toString().toLowerCase();
      final preferred = (m['preferred_position'] ?? '')
          .toString()
          .toLowerCase();

      return displayName.contains(q) ||
          firstName.contains(q) ||
          lastName.contains(q) ||
          email.contains(q) ||
          preferred.contains(q);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _clubMemberSearchController.addListener(() {
      setState(() {
        _clubMemberSearch = _clubMemberSearchController.text
            .trim()
            .toLowerCase();
      });
    });
    _init();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pageScrollController.dispose();
    _clubMemberSearchController.dispose();
    super.dispose();
  }

  void _keepTeamPoolOnScreen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final context = _teamPoolHeaderKey.currentContext;
      if (context == null) return;

      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        alignment: 0,
      );
    });
  }

  Future<void> _init() async {
    await _loadUserPermissions();
    await _load();
  }

  Future<String?> _myMemberProfileId() async {
    try {
      final id = await _client.rpc('my_member_profile_id');
      return id?.toString();
    } catch (_) {
      return null;
    }
  }

  String _preferredPosition(Map<String, dynamic>? memberProfile) {
    return (memberProfile?['preferred_position'] ?? '').toString().trim();
  }

  String _fallbackDisplayName(Map<String, dynamic>? memberProfile) {
    final displayName = (memberProfile?['display_name'] ?? '')
        .toString()
        .trim();
    if (displayName.isNotEmpty) return displayName;

    final firstName = (memberProfile?['first_name'] ?? '').toString().trim();
    final lastName = (memberProfile?['last_name'] ?? '').toString().trim();
    final combined = ('$firstName $lastName').trim();

    return combined.isEmpty ? '(no name)' : combined;
  }

  String _displayNameWithPreferredPosition(
    Map<String, dynamic>? memberProfile,
  ) {
    final name = _fallbackDisplayName(memberProfile);
    final preferred = _preferredPosition(memberProfile);

    if (preferred.isEmpty) return name;

    return '$name ($preferred)';
  }

  int _asInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  String _positionLabel(int position, int playersPerRink) {
    if (playersPerRink == 4) {
      switch (position) {
        case 1:
          return 'Lead';
        case 2:
          return 'Two';
        case 3:
          return 'Three';
        case 4:
          return 'Skip';
      }
    }

    if (playersPerRink == 3) {
      switch (position) {
        case 1:
          return 'Lead';
        case 2:
          return 'Two';
        case 3:
          return 'Skip';
      }
    }

    if (playersPerRink == 2) {
      switch (position) {
        case 1:
          return 'Lead';
        case 2:
          return 'Skip';
      }
    }

    if (playersPerRink == 1) {
      return 'Player';
    }

    return 'Player $position';
  }

  Map<String, dynamic>? _assignmentFor({
    required String fixtureRinkId,
    required int position,
  }) {
    return _assignmentsByRink[fixtureRinkId]?[position];
  }

  String _assignmentLabel(Map<String, dynamic>? assignment) {
    if (assignment == null) return 'Select player';

    final memberProfileId = assignment['member_profile_id']?.toString();
    if (memberProfileId == null || memberProfileId.isEmpty) {
      return 'Select player';
    }

    final selectedRow = _selected.firstWhere(
      (r) => r['member_profile_id']?.toString() == memberProfileId,
      orElse: () => <String, dynamic>{},
    );

    final profile = selectedRow['member_profiles'] as Map<String, dynamic>?;
    if (profile != null) {
      return _displayNameWithPreferredPosition(profile);
    }

    final assignmentProfile =
        assignment['member_profiles'] as Map<String, dynamic>?;
    if (assignmentProfile != null) {
      return _displayNameWithPreferredPosition(assignmentProfile);
    }

    return memberProfileId;
  }

  Map<String, dynamic>? _selectedRowForAssignment(
    Map<String, dynamic>? assignment,
  ) {
    final memberProfileId = assignment?['member_profile_id']?.toString();
    if (memberProfileId == null || memberProfileId.isEmpty) return null;

    for (final row in _selected) {
      if (row['member_profile_id']?.toString() == memberProfileId) {
        return row;
      }
    }

    return null;
  }

  String _assignmentAcceptance(Map<String, dynamic>? assignment) {
    final selectedRow = _selectedRowForAssignment(assignment);
    return (selectedRow?['acceptance'] ?? 'pending')
        .toString()
        .toLowerCase()
        .trim();
  }

  Color? _assignmentBackgroundColor(Map<String, dynamic>? assignment) {
    if (assignment == null ||
        assignment['member_profile_id']?.toString().trim().isNotEmpty != true) {
      return null;
    }

    switch (_assignmentAcceptance(assignment)) {
      case 'accepted':
        return Colors.green.shade100;
      case 'declined':
        return Colors.red.shade100;
      case 'pending':
      default:
        return Colors.orange.shade100;
    }
  }

  Color _assignmentForegroundColor(Map<String, dynamic>? assignment) {
    if (assignment == null ||
        assignment['member_profile_id']?.toString().trim().isNotEmpty != true) {
      return Theme.of(context).colorScheme.onSurface;
    }

    switch (_assignmentAcceptance(assignment)) {
      case 'accepted':
        return Colors.green.shade900;
      case 'declined':
        return Colors.red.shade900;
      case 'pending':
      default:
        return Colors.orange.shade900;
    }
  }

  Color? _assignmentBorderColor(Map<String, dynamic>? assignment) {
    if (assignment == null ||
        assignment['member_profile_id']?.toString().trim().isNotEmpty != true) {
      return null;
    }

    switch (_assignmentAcceptance(assignment)) {
      case 'accepted':
        return Colors.green.shade400;
      case 'declined':
        return Colors.red.shade400;
      case 'pending':
      default:
        return Colors.orange.shade400;
    }
  }

  List<Map<String, dynamic>> _assignableSelectedRows() {
    final rows = _selected
        .where((s) {
          final role = (s['role'] ?? 'player').toString().toLowerCase().trim();
          final isSelected = s['is_selected'] == true;
          return isSelected && (role == 'player' || role == 'reserve');
        })
        .map((s) => Map<String, dynamic>.from(s))
        .toList();

    rows.sort((a, b) {
      bool notYetPositioned(Map<String, dynamic> row) {
        final role = (row['role'] ?? 'player').toString().toLowerCase().trim();
        final memberId = row['member_profile_id']?.toString();
        return role == 'player' &&
            memberId != null &&
            _assignmentLocationLabelForMember(memberId) == null;
      }

      final aUnpositioned = notYetPositioned(a);
      final bUnpositioned = notYetPositioned(b);
      if (aUnpositioned != bUnpositioned) return aUnpositioned ? -1 : 1;
      final amp = a['member_profiles'] as Map<String, dynamic>?;
      final bmp = b['member_profiles'] as Map<String, dynamic>?;
      return _compareMemberProfiles(amp, bmp);
    });

    return rows;
  }

  Map<String, dynamic>? _poolRowForMember(String memberProfileId) {
    for (final row in _pool) {
      if (row['member_profile_id']?.toString() == memberProfileId) {
        return row;
      }
    }
    return null;
  }

  String _rsvpStatusForMember(String memberProfileId) {
    final row = _poolRowForMember(memberProfileId);
    return (row?['rsvp_status'] ?? row?['status'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
  }

  Future<bool> _confirmUnavailablePlayerSelection(
    String memberProfileId,
  ) async {
    final absences = await loadFixtureAway(
      _client,
      widget.fixture['id'].toString(),
    );
    if (absences.any((r) => r['member_id'] == memberProfileId)) {
      if (!mounted) return false;
      final yes = await confirmAwayPlayers(
        context,
        _client,
        widget.fixture['id'].toString(),
        [memberProfileId],
      );
      if (yes) _away[memberProfileId]?['included'] = true;
      return yes;
    }
    final status = _rsvpStatusForMember(memberProfileId);
    if (status != 'no') return true;

    final poolRow = _poolRowForMember(memberProfileId);
    final profile = poolRow?['member_profiles'] as Map<String, dynamic>?;
    final name = _displayNameWithPreferredPosition(profile);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Player marked not available'),
        content: Text(
          name.isNotEmpty
              ? '$name has already indicated that they are not available for this match.\n\nAre you sure you wish to select them?'
              : 'This player has already indicated that they are not available for this match.\n\nAre you sure you wish to select them?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Select anyway'),
          ),
        ],
      ),
    );

    return confirmed == true;
  }

  MapEntry<String, MapEntry<int, Map<String, dynamic>>>?
  _assignmentEntryForMember(String memberProfileId) {
    for (final rinkEntry in _assignmentsByRink.entries) {
      for (final positionEntry in rinkEntry.value.entries) {
        if (positionEntry.value['member_profile_id']?.toString() ==
            memberProfileId) {
          return MapEntry(rinkEntry.key, positionEntry);
        }
      }
    }
    return null;
  }

  String? _assignmentLocationLabelForMember(String memberProfileId) {
    final assignmentEntry = _assignmentEntryForMember(memberProfileId);
    if (assignmentEntry == null) return null;

    final rinkId = assignmentEntry.key;
    final position = assignmentEntry.value.key;

    Map<String, dynamic>? rink;
    for (final r in _rinks) {
      if (r['id']?.toString() == rinkId) {
        rink = r;
        break;
      }
    }

    final teamNo = rink?['fixture_rink_no']?.toString() ?? '';
    final playersPerRink = _asInt(rink?['players_per_rink']);
    final positionLabel = _positionLabel(position, playersPerRink);

    if (teamNo.isEmpty) return positionLabel;
    return 'Team $teamNo • $positionLabel';
  }

  List<Map<String, dynamic>> _currentAssignmentPayload() {
    final rows = <Map<String, dynamic>>[];

    for (final rinkEntry in _assignmentsByRink.entries) {
      final rinkId = rinkEntry.key;
      for (final positionEntry in rinkEntry.value.entries) {
        final memberProfileId = positionEntry.value['member_profile_id']
            ?.toString()
            .trim();

        if (memberProfileId == null || memberProfileId.isEmpty) {
          continue;
        }

        rows.add({
          'fixture_rink_id': rinkId,
          'position': positionEntry.key,
          'member_profile_id': memberProfileId,
        });
      }
    }

    return rows;
  }

  List<Map<String, dynamic>> _currentPlayerAssignmentPayload() {
    final playersPerRink = {
      for (final rink in _rinks)
        if (rink['id'] != null)
          rink['id'].toString(): _asInt(rink['players_per_rink']),
    };

    return _currentAssignmentPayload().where((assignment) {
      final maximum = playersPerRink[assignment['fixture_rink_id']?.toString()];
      final position = _asInt(assignment['position']);
      return maximum != null &&
          maximum > 0 &&
          position >= 1 &&
          position <= maximum;
    }).toList();
  }

  Future<void> _saveCurrentAssignments() async {
    if (_selectionId == null) return;

    if (_usesPublishedCompositionStaging) {
      if (mounted) {
        setState(() {
          _removeDisplacedDecliners();
          _refreshCompositionDirty();
        });
      }
      return;
    }

    await _client.rpc(
      'save_fixture_rink_assignments',
      params: {
        'p_fixture_id': widget.fixture['id']?.toString(),
        'p_team_selection_id': _selectionId!,
        'p_assignments': _currentAssignmentPayload(),
      },
    );
  }

  Future<bool> _showUnpositionedPlayers(
    List<Map<String, dynamic>> players,
  ) async {
    if (players.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The team has changed. Reopen it and review the unassigned players.',
          ),
        ),
      );
      return false;
    }
    final names = players
        .map(
          (m) => _displayNameWithPreferredPosition(
            m['member_profiles'] as Map<String, dynamic>?,
          ),
        )
        .join('\n');
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Players without a team position'),
        content: SingleChildScrollView(
          child: Text(
            'The following player(s) have not been allocated to a position in the selected team:\n\n'
                    '$names\n\n'
                    'Make all these selected players reserves, or remove them from the selected pool?\n\n'
                    'Reserves keeps them in this fixture as reserves. Remove takes them out of the selection; '
                    'available members return to the available pool and can be picked again. '
                    'Players who declined are removed from the selected and available pools.\n\n' +
                (_status == 'published'
                    ? 'Cancel keeps your edits so you can assign positions yourself. Nothing is saved or sent until you confirm the team changes.'
                    : 'Cancel lets you assign positions yourself. Reserves or Remove saves your choices in the draft selection; publication is a separate step.'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(dialogContext, 'remove'),
            child: const Text('Remove'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'reserve'),
            child: const Text('Reserves'),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return false;
    final ids = players.map((m) => m['member_profile_id'].toString()).toSet();
    if (_status != 'published') {
      // Draft selection edits are saved immediately by the existing guarded
      // member operations. Never proceed to publication after a failed edit.
      try {
        for (final player in players) {
          final id = player['member_profile_id'].toString();
          final makeReserve =
              action == 'reserve' && player['acceptance'] != 'declined';
          await _client.rpc(
            makeReserve
                ? 'set_team_selection_member_role'
                : 'set_team_selection_member_active',
            params: {
              'p_team_selection_id': _selectionId,
              'p_member_profile_id': id,
              if (makeReserve) 'p_role': 'reserve' else 'p_is_selected': false,
            },
          );
          if (!mounted) return false;
          setState(() {
            resolveUnpositionedPlayers(
              selected: _selected,
              memberIds: {id},
              makeReserves: makeReserve,
            );
            if (player['acceptance'] == 'declined') {
              _pool.removeWhere((row) => row['member_profile_id'] == id);
            }
          });
        }
        return true;
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'The draft choices could not all be saved. Nothing has been published. Review the players and try again: $error',
              ),
            ),
          );
        }
        return false;
      }
    }
    setState(() {
      resolveUnpositionedPlayers(
        selected: _selected,
        memberIds: ids,
        makeReserves: action == 'reserve',
      );
      _refreshCompositionDirty();
    });
    return true;
  }

  void _removeDisplacedDecliners() {
    final removed = removeUnpositionedDecliners(
      selected: _selected,
      assignments: _currentPlayerAssignmentPayload(),
    );
    _pool.removeWhere((row) => removed.contains(row['member_profile_id']));
  }

  Future<void> _confirmTeamChanges() async {
    if (!_usesPublishedCompositionStaging ||
        !_hasStagedChanges ||
        _selectionId == null ||
        _confirmingTeamChanges) {
      return;
    }

    if (!await confirmAwayPlayers(
      context,
      _client,
      widget.fixture['id'].toString(),
      _selected.map((r) => r['member_profile_id'].toString()),
    ))
      return;
    _removeDisplacedDecliners();
    final unresolved = unpositionedSelectedPlayers(
      selected: _selected,
      assignments: _currentPlayerAssignmentPayload(),
    );
    if (unresolved.isNotEmpty) {
      if (!await _showUnpositionedPlayers(unresolved)) return;
    }

    final members = buildConfirmedTeamMembers(_selected);

    setState(() => _confirmingTeamChanges = true);
    try {
      final review = buildTeamChangeReview(
        before: Map<String, dynamic>.from(jsonDecode(_compositionBaseline)),
        after: Map<String, dynamic>.from(jsonDecode(_compositionSignature())),
        names: {
          ..._reviewMemberNames,
          for (final m in _selected)
            m['member_profile_id'].toString(): _fallbackDisplayName(
              m['member_profiles'] as Map<String, dynamic>?,
            ),
        },
      );
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Review team changes'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final line in review.teams)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        line,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  for (final line in review.players)
                    Card(
                      color: const Color(0xFFE2ECFC),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(line),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    review.recipients == 0
                        ? 'No automatic player messages will be queued.'
                        : '${review.recipients} player(s) will have messages queued. Emails are sent where an email address is available. Teamsheets are included as shown above.',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Confirm saves these changes together. Keep editing returns without saving or sending anything.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF256B38),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirm and save'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final result = await _client.rpc(
        'confirm_team_changes',
        params: {
          'p_team_selection_id': _selectionId,
          'p_expected_version': _compositionVersion,
          'p_members': members,
          'p_assignments': _currentPlayerAssignmentPayload(),
          'p_rinks': buildConfirmedTeamRinks(_rinks),
          'p_original_rinks': _originalRinks,
        },
      );

      Object? attachmentError;
      final resultMap = result is Map
          ? Map<String, dynamic>.from(result)
          : <String, dynamic>{};
      if (resultMap['no_change'] != true) {
        try {
          await FixtureCommunicationsService(
            _client,
          ).rebuildTeamSheetAttachment(
            fixture: widget.fixture,
            teamSelectionId: _selectionId!,
          );
        } catch (error) {
          attachmentError = error;
          debugPrint('CONFIRM TEAM CHANGES attachment warning: $error');
        }
      }

      await _load();
      if (!mounted) return;
      final summary = result is Map
          ? 'Team changes confirmed. ${result['communications_queued'] ?? 0} message(s) queued. '
                '${result['newly_positioned'] ?? 0} new player(s), '
                '${result['position_only_moves'] ?? 0} position move(s).'
          : 'Team changes confirmed.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            attachmentError == null
                ? summary
                : '$summary The revised Team Sheet could not be attached; '
                      'the communication remains blocked for repair.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      if (e is PostgrestException &&
          e.message.startsWith('Resolve unpositioned players:')) {
        await _showUnpositionedPlayers(const []);
      } else if (e is PostgrestException &&
          e.message == 'That physical rink is not available.') {
        await _load();
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => PopScope(
            canPop: false,
            child: AlertDialog(
              title: const Text('This rink is no longer available'),
              content: Text(
                _error == null
                    ? 'Your pending changes have been cleared and the fixture refreshed.'
                    : 'The fixture could not be refreshed. Please reopen it before making further changes.',
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('OK'),
                ),
              ],
            ),
          ),
        );
      } else if (e.toString().contains('TEAM_COMPOSITION_VERSION_CONFLICT')) {
        final reload = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Team changed elsewhere'),
            content: const Text(
              'Another editor confirmed team changes first. Reload the latest team before making further changes.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep reviewing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Reload latest'),
              ),
            ],
          ),
        );
        if (reload == true) await _load();
      } else {
        debugPrint('Confirm team changes failed: $e');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to confirm team changes. Your edits are still available. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _confirmingTeamChanges = false);
    }
  }

  Future<void> _requestLeaveWithStagedChanges() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard unconfirmed team changes?'),
        content: const Text(
          'These team changes have not been confirmed and will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _hasStagedChanges = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }
  }

  Future<void> _clearAssignmentSlot(String rinkId, int position) async {
    if (effectiveReadOnly || !_canAssignRinks || _savingAssignments) return;

    final previous = <String, Map<int, Map<String, dynamic>>>{};
    for (final entry in _assignmentsByRink.entries) {
      previous[entry.key] = Map<int, Map<String, dynamic>>.from(entry.value);
    }

    try {
      setState(() {
        _savingAssignments = true;
        _assignmentsByRink[rinkId]?.remove(position);
        if (_assignmentsByRink[rinkId]?.isEmpty == true) {
          _assignmentsByRink.remove(rinkId);
        }
      });

      await _saveCurrentAssignments();
    } catch (e) {
      if (mounted) {
        setState(() => _assignmentsByRink = previous);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Clear failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _savingAssignments = false);
    }
  }

  Future<bool> _confirmReservePromotion(String memberProfileId) async {
    final selectedRow = _selected.firstWhere(
      (r) => r['member_profile_id']?.toString() == memberProfileId,
      orElse: () => <String, dynamic>{},
    );

    final role = (selectedRow['role'] ?? '').toString().toLowerCase().trim();
    if (role != 'reserve') return true;

    final profile = selectedRow['member_profiles'] as Map<String, dynamic>?;
    final playerName = profile == null
        ? ''
        : _displayNameWithPreferredPosition(profile);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Promote reserve to player?'),
        content: Text(
          playerName.isNotEmpty
              ? '$playerName is currently marked as a reserve. Assigning them to a team will promote them to player. Continue?'
              : 'This member is currently marked as a reserve. Assigning them to a team will promote them to player. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Promote and assign'),
          ),
        ],
      ),
    );

    return confirmed == true;
  }

  Future<void> _assignMemberToSlot({
    required String rinkId,
    required int position,
    required String memberProfileId,
  }) async {
    if (effectiveReadOnly || !_canAssignRinks || _savingAssignments) return;

    final selectedRow = _selected.firstWhere(
      (row) => row['member_profile_id']?.toString() == memberProfileId,
      orElse: () => <String, dynamic>{},
    );
    final wasReserve =
        (selectedRow['role'] ?? '').toString().toLowerCase().trim() ==
        'reserve';

    if (!await confirmAwayPlayers(
      context,
      _client,
      widget.fixture['id'].toString(),
      [memberProfileId],
    ))
      return;
    final confirmed = await _confirmReservePromotion(memberProfileId);
    if (!confirmed) return;

    final previous = <String, Map<int, Map<String, dynamic>>>{};
    for (final entry in _assignmentsByRink.entries) {
      previous[entry.key] = Map<int, Map<String, dynamic>>.from(entry.value);
    }

    try {
      setState(() {
        _savingAssignments = true;

        // Move semantics: one player can occupy only one position.
        for (final byPosition in _assignmentsByRink.values) {
          byPosition.removeWhere(
            (_, row) => row['member_profile_id']?.toString() == memberProfileId,
          );
        }

        _assignmentsByRink.removeWhere((_, byPosition) => byPosition.isEmpty);

        _assignmentsByRink.putIfAbsent(rinkId, () => {});
        _assignmentsByRink[rinkId]![position] = {
          'fixture_rink_id': rinkId,
          'position': position,
          'member_profile_id': memberProfileId,
        };
      });

      await _saveCurrentAssignments();

      if (wasReserve && mounted) {
        setState(() {
          for (final row in _selected) {
            if (row['member_profile_id']?.toString() == memberProfileId) {
              row['role'] = 'player';
              if (!_usesPublishedCompositionStaging) {
                row['acceptance'] = 'pending';
                row['responded_at'] = null;
                row['acceptance_by'] = null;
                row['accepted_by_profile'] = null;
              }
              break;
            }
          }
          _refreshCompositionDirty();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _assignmentsByRink = previous);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Assign failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _savingAssignments = false);
    }
  }

  Future<void> _selectAssignmentSlot({
    required BuildContext context,
    required String rinkId,
    required int position,
    required String title,
  }) async {
    if (effectiveReadOnly || !_canAssignRinks || _savingAssignments) return;

    final rows = _assignableSelectedRows();

    final selectedMemberId = await showModalBottomSheet<String?>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.clear),
                title: const Text('Clear this position'),
                onTap: () => Navigator.of(context).pop('__clear__'),
              ),
              const Divider(),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No selected players or reserves are available.'),
                )
              else
                for (final row in rows)
                  Builder(
                    builder: (context) {
                      final memberId = row['member_profile_id']?.toString();
                      final profile =
                          row['member_profiles'] as Map<String, dynamic>?;
                      final role = (row['role'] ?? 'player')
                          .toString()
                          .toLowerCase();
                      final name = _displayNameWithPreferredPosition(profile);

                      final assignedLabel = memberId == null
                          ? null
                          : _assignmentLocationLabelForMember(memberId);
                      final isAssigned = assignedLabel != null;
                      final isReserve = role == 'reserve';

                      final Color? tileColor = isReserve
                          ? Colors.orange.shade100
                          : isAssigned
                          ? Colors.green.shade100
                          : null;

                      final Color? iconColor = isReserve
                          ? Colors.orange.shade800
                          : isAssigned
                          ? Colors.green.shade800
                          : null;

                      return Card(
                        color: tileColor,
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        child: ListTile(
                          title: Text(name),
                          subtitle: Text(
                            isReserve
                                ? 'Reserve'
                                : isAssigned
                                ? assignedLabel
                                : 'Not yet positioned',
                          ),
                          trailing: isReserve
                              ? Icon(Icons.swap_vert, color: iconColor)
                              : isAssigned
                              ? Icon(Icons.check_circle, color: iconColor)
                              : null,
                          onTap: memberId == null || memberId.isEmpty
                              ? null
                              : () => Navigator.of(context).pop(memberId),
                        ),
                      );
                    },
                  ),
            ],
          ),
        );
      },
    );

    if (!mounted || selectedMemberId == null) return;

    if (selectedMemberId == '__clear__') {
      await _clearAssignmentSlot(rinkId, position);
      return;
    }

    await _assignMemberToSlot(
      rinkId: rinkId,
      position: position,
      memberProfileId: selectedMemberId,
    );
  }

  String _memberSortKey(Map<String, dynamic>? memberProfile) {
    final firstName = (memberProfile?['first_name'] ?? '').toString().trim();
    final lastName = (memberProfile?['last_name'] ?? '').toString().trim();
    final displayName = _fallbackDisplayName(memberProfile);

    if (lastName.isNotEmpty || firstName.isNotEmpty) {
      return '${lastName.toLowerCase()}|${firstName.toLowerCase()}|${displayName.toLowerCase()}';
    }

    final parts = displayName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length >= 2) {
      final inferredLast = parts.last;
      final inferredFirst = parts.take(parts.length - 1).join(' ');
      return '${inferredLast.toLowerCase()}|${inferredFirst.toLowerCase()}|${displayName.toLowerCase()}';
    }

    return 'zzzz|zzzz|${displayName.toLowerCase()}';
  }

  int _compareMemberProfiles(Map<String, dynamic>? a, Map<String, dynamic>? b) {
    return _memberSortKey(a).compareTo(_memberSortKey(b));
  }

  String _buildPublishedTeamMessage() {
    final fixture = widget.fixture;

    final when = parseClubTime(fixture['start_at'].toString());
    final isHome = fixture['is_home'] as bool;

    final venue = (fixture['venue']?['name'] as String?) ?? '';
    final opponent =
        (fixture['opponent_name'] as String?) ??
        ''; // if you have it; else blank
    final homeAway = isHome ? 'Home' : 'Away';

    String fmtName(Map<String, dynamic> r) {
      final mp = r['member_profiles'] as Map<String, dynamic>?;
      return (mp?['display_name'] as String?) ?? '(no name)';
    }

    final players = _selected.where((s) => s['role'] == 'player').toList();
    final reserves = _selected.where((s) => s['role'] == 'reserve').toList();

    String line(Map<String, dynamic> r, int i) {
      final name = fmtName(r);
      final acc = (r['acceptance']?.toString() ?? 'pending').toUpperCase();
      return '${i + 1}. $name ($acc)';
    }

    final sb = StringBuffer();
    sb.writeln('Team published');
    sb.writeln('${when.toString()} • $homeAway');
    if (venue.isNotEmpty) sb.writeln('Venue: $venue');
    if (!isHome && opponent.isNotEmpty) sb.writeln('Opponent: $opponent');
    sb.writeln('');

    sb.writeln('Players:');
    for (var i = 0; i < players.length; i++) {
      sb.writeln(line(players[i], i));
    }

    sb.writeln('');
    sb.writeln('Reserves:');
    if (reserves.isEmpty) {
      sb.writeln('None');
    } else {
      for (var i = 0; i < reserves.length; i++) {
        sb.writeln(
          'R${i + 1}. ${fmtName(reserves[i])} (${(reserves[i]['acceptance']?.toString() ?? 'pending').toUpperCase()})',
        );
      }
    }

    sb.writeln('');
    sb.writeln('Please confirm acceptance in the app.');

    return sb.toString();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final client = Supabase.instance.client;
      final fixtureId = widget.fixture['id'] as String;
      final teamId = widget.fixture['team_id']
          ?.toString(); // null for non-team fixtures

      debugPrint(
        'ManageTeam: fixtureId=${widget.fixture['id']} teamId=$teamId requiresRsvp=${widget.fixture['requires_rsvp']}',
      );

      final requiresRsvp = widget.fixture['requires_rsvp'] == true;
      final clubId = widget.fixture['club_id']?.toString();

      final competitionType =
          widget.fixture['competition_type'] as Map<String, dynamic>?;
      final selectionMode = (competitionType?['selection_mode'] ?? '')
          .toString()
          .toLowerCase()
          .trim();
      final isInternalFixtureType = competitionType?['is_internal'] == true;

      _isTeamFixture = teamId != null && selectionMode != 'preselect';
      _isPreselectFixture = selectionMode == 'preselect';
      _isInternalFixture = isInternalFixtureType;
      _usesRsvpPool = !_isTeamFixture && !_isPreselectFixture && requiresRsvp;

      // get or create selection
      final existing = await client
          .from('team_selections')
          .select('id, status, composition_version')
          .eq('fixture_id', fixtureId)
          .maybeSingle();

      if (existing == null) {
        // Viewing a new fixture must never create its draft selection.
        if (effectiveReadOnly) {
          setState(() {
            _selectionId = null;
            _status = 'draft';
            _pool = [];
            _selected = [];
            _loading = false;
          });
          return;
        }
        final created = await client
            .from('team_selections')
            .insert({'fixture_id': fixtureId})
            .select('id, status, composition_version')
            .single();

        _selectionId = created['id'] as String;
        _status = created['status'].toString();
        _compositionVersion =
            int.tryParse(created['composition_version']?.toString() ?? '') ?? 0;
      } else {
        _selectionId = existing['id'] as String;
        _status = existing['status'].toString();
        _compositionVersion =
            int.tryParse(existing['composition_version']?.toString() ?? '') ??
            0;
      }

      if (fixtureId == null || clubId == null) {
        throw Exception('Fixture missing id/club_id');
      }

      debugPrint(
        'MANAGE_TEAM fixtureId=$fixtureId clubId=$clubId teamId=$teamId requiresRsvp=$requiresRsvp',
      );

      final awayRows = _canEditSelection
          ? await loadFixtureAway(client, fixtureId)
          : <Map<String, dynamic>>[];
      _away = {for (final a in awayRows) a['member_id'].toString(): a};
      // 1) Load candidates (pool)
      List<Map<String, dynamic>> candidates = [];

      if (_isTeamFixture) {
        final rows = await client
            .from('team_members')
            .select(
              'member_profile_id, member_profiles(id, display_name, first_name, last_name, phone, preferred_position, is_captain_managed)',
            )
            .eq('team_id', teamId!)
            .eq('is_active', true);

        candidates = List<Map<String, dynamic>>.from(rows);
        debugPrint('MANAGE_TEAM branch: team_members');
      } else if (_usesRsvpPool) {
        // Include recorded Yes/Maybe responses and captain-managed defaults.
        final rows = await client
            .from('fixture_rsvps')
            .select(
              'member_profile_id, status, member_profiles(id, display_name, first_name, last_name, phone, preferred_position, is_captain_managed)',
            )
            .eq('fixture_id', fixtureId);

        final respondedIds = rows
            .map((row) => row['member_profile_id'])
            .toSet();
        final managedMembers = await client
            .from('club_memberships')
            .select(
              'member_profile_id, member_profiles!inner(id, display_name, first_name, last_name, phone, preferred_position, is_captain_managed)',
            )
            .eq('club_id', clubId)
            .eq('is_active', true)
            .eq('member_profiles.is_captain_managed', true);

        final roleByMemberId = <String, String>{};

        if (_selectionId != null) {
          final roleRows = await client
              .from('team_selection_members')
              .select('member_profile_id, role')
              .eq('team_selection_id', _selectionId!);

          for (final r in (roleRows as List)) {
            final memberId = r['member_profile_id']?.toString() ?? '';
            final role = (r['role'] ?? 'player')
                .toString()
                .toLowerCase()
                .trim();
            if (memberId.isNotEmpty) {
              roleByMemberId[memberId] = role;
            }
          }
        }

        final availableRows = [
          ...rows.where(
            (row) => row['status'] == 'yes' || row['status'] == 'maybe',
          ),
          for (final member in managedMembers)
            if (!respondedIds.contains(member['member_profile_id']))
              {...member, 'status': 'maybe'},
        ];
        candidates = availableRows.map((r) {
          final memberId = r['member_profile_id']?.toString() ?? '';
          return {
            ...r,
            'role': roleByMemberId[memberId] ?? 'player',
            'rsvp_status': r['status'],
          };
        }).toList();

        debugPrint('MANAGE_TEAM branch: fixture_rsvps yes/maybe');
        debugPrint('MANAGE_TEAM roleByMemberId=$roleByMemberId');
      } else if (_isPreselectFixture) {
        // Pre-select fixtures should not show the whole club as the main visible pool.
        // Players are selected explicitly, and any extras should be added via Add Player(s).
        candidates = [];
        debugPrint(
          'MANAGE_TEAM branch: preselect -> no default candidate pool',
        );
      } else {
        // 3) Non-team, no-RSVP fixture -> all active club members
        final rows = await client
            .from('club_memberships')
            .select(
              'member_profile_id, member_profiles(id, display_name, first_name, last_name, phone, preferred_position, is_captain_managed)',
            )
            .eq('club_id', clubId)
            .eq('is_active', true);

        candidates = List<Map<String, dynamic>>.from(rows);
        debugPrint('MANAGE_TEAM branch: club_memberships');
      }

      final eligibleParticipationRows = await client.rpc(
        'get_club_member_picker_list',
        params: {
          'p_club_id': clubId,
          'p_fixture_id': fixtureId,
          'p_use_fixture_section': true,
        },
      );
      final eligibleParticipationIds = (eligibleParticipationRows as List)
          .map((row) => (row as Map<String, dynamic>)['member_profile_id'])
          .whereType<String>()
          .toSet();

      for (final a in awayRows) {
        if (eligibleParticipationIds.contains(a['member_id']) &&
            !candidates.any((r) => r['member_profile_id'] == a['member_id']))
          candidates.add({
            'member_profile_id': a['member_id'],
            'rsvp_status': 'no',
            'member_profiles': {'display_name': a['name']},
          });
      }
      candidates = candidates
          .where(
            (candidate) => eligibleParticipationIds.contains(
              candidate['member_profile_id']?.toString(),
            ),
          )
          .toList();

      // 2) Load RSVP overlay (optional)
      final Map<String, String> rsvpByProfileId = {};

      if (teamId != null && teamId.isNotEmpty) {
        final rsvpRows = await client
            .from('fixture_rsvps')
            .select('member_profile_id, status')
            .eq('fixture_id', fixtureId);

        for (final r in rsvpRows) {
          final id = r['member_profile_id']?.toString();
          final st = r['status']?.toString();
          if (id != null && st != null) {
            rsvpByProfileId[id] = st;
          }
        }
      }

      // 3) Attach RSVP status to candidates for UI badges/filters
      for (final c in candidates) {
        final mpId = c['member_profile_id']?.toString();

        // If the candidate row already came from fixture_rsvps, keep that status.
        // Otherwise fall back to the overlay map.
        c['rsvp_status'] =
            c['status']?.toString() ??
            (mpId == null ? null : rsvpByProfileId[mpId]);
      }

      _pool = candidates;

      // current selected
      final selRows = await client
          .from('team_selection_members')
          .select(
            'member_profile_id, role, acceptance, responded_at, acceptance_by, is_selected, '
            'member_profiles!team_selection_members_member_profile_id_fkey(display_name, first_name, last_name, phone, preferred_position, is_captain_managed), '
            'accepted_by_profile:member_profiles!team_selection_members_acceptance_by_fkey(display_name)',
          )
          .eq('team_selection_id', _selectionId!)
          .order('created_at');

      _selected = List<Map<String, dynamic>>.from(
        selRows,
      ).where((r) => r['is_selected'] == true).toList();
      final declinedIds = selRows
          .where((r) => r['acceptance'] == 'declined')
          .map((r) => r['member_profile_id'])
          .toSet();
      _pool.removeWhere((r) => declinedIds.contains(r['member_profile_id']));
      _authoritativeSelectedById = {
        for (final row in _selected)
          if (row['member_profile_id'] != null)
            row['member_profile_id'].toString(): Map<String, dynamic>.from(row),
      };

      debugPrint('MANAGE_TEAM _selected=$_selected');

      for (final s in _selected) {
        debugPrint(
          'MANAGE_TEAM selected member=${s['member_profile_id']} role=${s['role']} is_selected=${s['is_selected']}',
        );
      }

      final rinkRows = await client
          .from('fixture_rinks')
          .select(
            'id, fixture_rink_no, format, players_per_rink, home_rink_label',
          )
          .eq('fixture_id', fixtureId);

      final rinkList = List<Map<String, dynamic>>.from(rinkRows);

      rinkList.sort((a, b) {
        final ao = _asInt(a['fixture_rink_no']);
        final bo = _asInt(b['fixture_rink_no']);
        return ao.compareTo(bo);
      });

      final assignmentRows = await client
          .from('fixture_rink_assignments')
          .select(
            'fixture_rink_id, position, member_profile_id, member_profiles!fixture_rink_assignments_member_profile_id_fkey(display_name, first_name, last_name, preferred_position)',
          )
          .eq('fixture_id', fixtureId);

      final byRink = <String, Map<int, Map<String, dynamic>>>{};

      for (final a in List<Map<String, dynamic>>.from(assignmentRows)) {
        final rinkId = a['fixture_rink_id']?.toString();
        final position = _asInt(a['position']);

        if (rinkId == null || rinkId.isEmpty || position <= 0) continue;

        byRink.putIfAbsent(rinkId, () => {});
        byRink[rinkId]![position] = a;
      }

      _rinks = rinkList;
      _originalRinks = buildConfirmedTeamRinks(rinkList);
      widget.fixture['rinks_required'] = rinkList.length;
      widget.fixture['players_per_rink'] = rinkList.fold<int>(
        1,
        (maximum, rink) => _asInt(rink['players_per_rink']) > maximum
            ? _asInt(rink['players_per_rink'])
            : maximum,
      );
      _assignmentsByRink = byRink;
      final positionedIds = _currentPlayerAssignmentPayload()
          .map((a) => a['member_profile_id'].toString())
          .toSet();
      _originallyPositionedPlayers = buildConfirmedTeamMembers(_selected)
          .where(
            (m) =>
                m['role'] == 'player' &&
                positionedIds.contains(m['member_profile_id']),
          )
          .map((m) => m['member_profile_id'].toString())
          .toSet();
      _reviewMemberNames = {
        for (final m in _selected)
          m['member_profile_id'].toString(): _fallbackDisplayName(
            m['member_profiles'] as Map<String, dynamic>?,
          ),
      };
      _compositionBaseline = _compositionSignature();
      _hasStagedChanges = false;

      // sort pool by name
      int availabilityRank(Map<String, dynamic> r) {
        final s =
            r['rsvp_status']?.toString().toLowerCase() ??
            r['status']?.toString().toLowerCase() ??
            '';

        switch (s) {
          case 'yes':
            return 0; // Available
          case 'maybe':
            return 1; // Maybe
          case '':
            return 2; // No response yet
          case 'no':
            return 3; // Not available
          default:
            return 2;
        }
      }

      _pool.sort((a, b) {
        final ar = availabilityRank(a);
        final br = availabilityRank(b);

        if (ar != br) {
          return ar.compareTo(br);
        }

        final amp = a['member_profiles'] as Map<String, dynamic>?;
        final bmp = b['member_profiles'] as Map<String, dynamic>?;

        return _compareMemberProfiles(amp, bmp);
      });

      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _acceptOnBehalf(String memberId) async {
    if (!_canForceAcceptSelection) return;
    if (_selectionId == null) return;
    if (!await confirmAwayPlayers(
      context,
      _client,
      widget.fixture['id'].toString(),
      [memberId],
    ))
      return;
    if (!_savingMemberAcceptance.add(memberId)) return;
    setState(() {});

    try {
      final actingMemberId = await _myMemberProfileId();
      if (actingMemberId == null || actingMemberId.isEmpty) {
        throw Exception('Could not determine logged-in member profile.');
      }

      final updated = await _client
          .from('team_selection_members')
          .update({
            'acceptance': 'accepted',
            'responded_at': DateTime.now().toUtc().toIso8601String(),
            'acceptance_by': actingMemberId,
          })
          .eq('team_selection_id', _selectionId!)
          .eq('member_profile_id', memberId)
          .select(
            'member_profile_id, acceptance, responded_at, acceptance_by, '
            'accepted_by_profile:member_profiles!team_selection_members_acceptance_by_fkey(display_name)',
          );

      final savedRows = List<Map<String, dynamic>>.from(updated);
      final saved = savedRows
          .where((row) => row['member_profile_id'] == memberId)
          .firstOrNull;
      if (saved == null) {
        throw Exception('No team selection row was updated.');
      }

      if (!mounted) return;
      // Keep the list, its filters, scroll state and other staged players intact.
      // The update response supplies the authoritative acceptance and captain name.
      setState(() {
        for (final row in [
          ..._selected.where((row) => row['member_profile_id'] == memberId),
          if (_authoritativeSelectedById[memberId] != null)
            _authoritativeSelectedById[memberId]!,
        ]) {
          for (final field in [
            'acceptance',
            'responded_at',
            'acceptance_by',
            'accepted_by_profile',
          ]) {
            row[field] = saved[field];
          }
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selection marked as accepted')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Accept error: $e')));
    } finally {
      if (mounted) {
        setState(() => _savingMemberAcceptance.remove(memberId));
      } else {
        _savingMemberAcceptance.remove(memberId);
      }
    }
  }

  Future<void> _loadUserPermissions() async {
    if (mounted) {
      setState(() => _checkingPermissions = true);
    }

    try {
      final user = _client.auth.currentUser;
      if (user == null) {
        if (!mounted) return;
        setState(() {
          _isSuperuser = false;
          _isClubAdmin = false;
          _isSelector = false;
          _isFixtureCaptain = false;
          _isFixtureViceCaptain = false;
          _canEditSelection = false;
          _canAssignRinks = false;
          _canEditRinkSetup = false;
          _canPublish = false;
          _canForceAccept = false;
          _canAddPeople = false;
        });
        return;
      }

      final clubId =
          (widget.fixture['club_id'] ?? widget.fixture['clubId'] ?? '')
              .toString();

      final fixtureCaptainId =
          (widget.fixture['captain_member_profile_id'] ?? '').toString();
      final fixtureViceCaptainId =
          (widget.fixture['vice_captain_member_profile_id'] ?? '').toString();

      bool isSuperuser = false;
      bool isClubAdmin = false;
      bool isSelector = false;
      bool isFixtureCaptain = false;
      bool isFixtureViceCaptain = false;

      String? myMemberProfileId;

      final su = await _client
          .from('app_superusers')
          .select('user_id')
          .eq('user_id', user.id)
          .maybeSingle();

      isSuperuser = su != null;

      final mp = await _client
          .from('member_profiles')
          .select('id')
          .eq('user_id', user.id)
          .maybeSingle();

      myMemberProfileId = mp?['id']?.toString();
      _currentMemberProfileId = myMemberProfileId;

      if (clubId.isNotEmpty && myMemberProfileId != null) {
        final cm = await _client
            .from('club_memberships')
            .select('role, is_active')
            .eq('club_id', clubId)
            .eq('member_profile_id', myMemberProfileId)
            .maybeSingle();

        final isActive = cm?['is_active'] == true;
        final role = (cm?['role'] ?? '').toString().toLowerCase();

        isClubAdmin = isActive && role == 'admin';
        isSelector = isActive && role == 'selector';
      }

      if (myMemberProfileId != null && myMemberProfileId.isNotEmpty) {
        isFixtureCaptain =
            fixtureCaptainId.isNotEmpty &&
            fixtureCaptainId == myMemberProfileId;
        isFixtureViceCaptain =
            fixtureViceCaptainId.isNotEmpty &&
            fixtureViceCaptainId == myMemberProfileId;
      }

      final canEditSelection =
          isSuperuser ||
          isClubAdmin ||
          isSelector ||
          isFixtureCaptain ||
          isFixtureViceCaptain;

      final canAssignRinks = canEditSelection;

      final canEditRinkSetup = isSuperuser || isClubAdmin || isSelector;

      final canPublish = canEditSelection;
      final canForceAccept = canEditSelection;

      // Anyone who can manage the team selection can use Add Players.
      final canAddPeople = canEditSelection;

      debugPrint('--- MANAGE_TEAM permissions ---');
      debugPrint('_isSuperuser=$isSuperuser');
      debugPrint('_isClubAdmin=$isClubAdmin');
      debugPrint('_isSelector=$isSelector');
      debugPrint('_isFixtureCaptain=$isFixtureCaptain');
      debugPrint('_isFixtureViceCaptain=$isFixtureViceCaptain');
      debugPrint('_canEditSelection=$canEditSelection');
      debugPrint('_canAssignRinks=$canAssignRinks');
      debugPrint('_canEditRinkSetup=$canEditRinkSetup');
      debugPrint('_canPublish=$canPublish');
      debugPrint('_canForceAccept=$canForceAccept');
      debugPrint('_canAddPeople=$canAddPeople');

      if (!mounted) return;
      setState(() {
        _isSuperuser = isSuperuser;
        _isClubAdmin = isClubAdmin;
        _isSelector = isSelector;
        _isFixtureCaptain = isFixtureCaptain;
        _isFixtureViceCaptain = isFixtureViceCaptain;

        _canEditSelection = canEditSelection;
        _canAssignRinks = canAssignRinks;
        _canEditRinkSetup = canEditRinkSetup;
        _canPublish = canPublish;
        _canForceAccept = canForceAccept;
        _canAddPeople = canAddPeople;
      });
    } catch (e) {
      debugPrint('MANAGE_TEAM _loadUserPermissions error: $e');

      if (!mounted) return;
      setState(() {
        _isSuperuser = false;
        _isClubAdmin = false;
        _isSelector = false;
        _isFixtureCaptain = false;
        _isFixtureViceCaptain = false;
        _canEditSelection = false;
        _canAssignRinks = false;
        _canEditRinkSetup = false;
        _canPublish = false;
        _canForceAccept = false;
        _canAddPeople = false;
      });
    } finally {
      if (mounted) {
        setState(() => _checkingPermissions = false);
      }
    }
  }

  Future<void> _loadClubMembers() async {
    final clubId = (widget.fixture['club_id'] ?? widget.fixture['clubId'] ?? '')
        .toString();
    if (clubId.isEmpty) return;

    final rows = await _client
        .from('club_memberships')
        .select(
          'member_profile_id, member_profiles(first_name, last_name, display_name, email_address, preferred_position)',
        )
        .eq('club_id', clubId);

    final members = <Map<String, dynamic>>[];
    for (final r in (rows as List)) {
      final mp = r['member_profiles'] as Map<String, dynamic>?;
      final first = (mp?['first_name'] ?? '').toString().trim();
      final last = (mp?['last_name'] ?? '').toString().trim();
      final name = ('$first $last').trim();

      final display = (mp?['display_name'] ?? '').toString().trim();
      final preferred = (mp?['preferred_position'] ?? '').toString().trim();
      final email = (mp?['email_address'] ?? '').toString().trim();

      members.add({
        'member_profile_id': r['member_profile_id']?.toString(),
        'first_name': first,
        'last_name': last,
        'display_name': display.isNotEmpty
            ? display
            : (name.isEmpty
                  ? (r['member_profile_id']?.toString() ?? '')
                  : name),
        'preferred_position': preferred,
        'email_address': email,
      });
    }

    members.sort((a, b) => _compareMemberProfiles(a, b));

    if (mounted) {
      setState(() => _clubMembers = members);
    }
  }

  Future<void> _openAddPlayersPicker() async {
    if (!_canAddPeople || effectiveReadOnly) return;

    if (_selectionId == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Team selection not loaded yet. Try again in a moment.',
          ),
        ),
      );
      return;
    }

    final excludeIds = _memberIdsAlreadyInAddPeopleList();

    final selectedIds = await Navigator.of(context).push<List<String>?>(
      MaterialPageRoute(
        builder: (_) => ClubMemberPickerPage(
          clubId: widget.fixture['club_id'].toString(),
          title: 'Add Players',
          fixtureId: widget.fixture['id'].toString(),
          useFixtureSection: true,
          allowMultiple: true,
          excludeMemberProfileIds: excludeIds,
        ),
      ),
    );

    if (!mounted || selectedIds == null || selectedIds.isEmpty) return;

    setState(() => _loading = true);

    try {
      await _addMembersFromPicker(selectedIds.toSet());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is PostgrestException
                ? e.message
                : 'Could not add players. Please refresh and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addMembersFromPicker(Set<String> selectedIds) async {
    if (selectedIds.isEmpty) return;
    if (!await confirmAwayPlayers(
      context,
      _client,
      widget.fixture['id'].toString(),
      selectedIds,
    ))
      return;

    final fixtureId = widget.fixture['id']?.toString();
    final teamId = widget.fixture['team_id']?.toString();

    if (fixtureId == null || fixtureId.isEmpty) {
      throw Exception('Fixture not loaded correctly.');
    }

    List<Map<String, dynamic>> inserted = [];

    if (_isTeamFixture) {
      if (teamId == null || teamId.isEmpty) {
        throw Exception('Team fixture has no team assigned.');
      }

      inserted = List<Map<String, dynamic>>.from(
        await _client.rpc(
          'add_team_members_to_pool',
          params: {
            'p_team_id': teamId,
            'p_member_profile_ids': selectedIds.toList(),
          },
        ),
      );
    } else if (_isPreselectFixture) {
      if (_selectionId == null || _selectionId!.isEmpty) {
        throw Exception('Team selection not loaded yet.');
      }

      for (final id in selectedIds) {
        await _client.rpc(
          'set_team_selection_member_active',
          params: {
            'p_team_selection_id': _selectionId,
            'p_member_profile_id': id,
            'p_is_selected': true,
          },
        );
        inserted.add({'member_profile_id': id});
      }
    } else {
      final existing = await _client
          .from('fixture_rsvps')
          .select('member_profile_id, status, member_profiles(display_name)')
          .eq('fixture_id', fixtureId)
          .inFilter('member_profile_id', selectedIds.toList());
      final awayIncluded = (await loadFixtureAway(_client, fixtureId))
          .where((row) => row['included'] == true)
          .map((row) => row['member_id'].toString())
          .toSet();
      final unavailable = existing
          .where(
            (row) =>
                row['status'] == 'no' &&
                !awayIncluded.contains(row['member_profile_id'].toString()),
          )
          .toList();
      final priorSelections = await _client
          .from('team_selection_members')
          .select(
            'member_profile_id, acceptance, member_profiles!team_selection_members_member_profile_id_fkey(display_name)',
          )
          .eq('team_selection_id', _selectionId!)
          .inFilter('member_profile_id', selectedIds.toList());
      final declined = priorSelections
          .where((row) => row['acceptance'] == 'declined')
          .toList();
      var confirmed = false;
      if (unavailable.isNotEmpty || declined.isNotEmpty) {
        if (unavailable.isNotEmpty && !(_isClubAdmin || _isSuperuser)) {
          throw const PostgrestException(
            message:
                'A selected member previously answered Not available. Ask a club admin to confirm an override.',
          );
        }
        if (!mounted) return;
        confirmed =
            await showDialog<bool>(
              context: context,
              builder: (_) => PoolRecruitmentConfirmation(
                declinedNames: declined
                    .map(
                      (row) =>
                          row['member_profiles']?['display_name']?.toString() ??
                          'Selected member',
                    )
                    .toList(),
                unavailableNames: unavailable
                    .map(
                      (row) =>
                          row['member_profiles']?['display_name']?.toString() ??
                          'Selected member',
                    )
                    .toList(),
              ),
            ) ??
            false;
        if (!confirmed || !mounted) return;
      }
      await _client.rpc(
        'add_fixture_members_to_pool_reviewed',
        params: {
          'p_fixture_id': fixtureId,
          'p_member_profile_ids': selectedIds.toList(),
          'p_override_unavailable': unavailable.isNotEmpty && confirmed,
          'p_confirm_declined': declined.isNotEmpty && confirmed,
        },
      );
    }

    await _load();

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Player pool updated.')));
    }
  }

  Future<void> _shareTeamSheet() async {
    try {
      if (_selectionId == null) throw Exception('Team selection not ready');

      final fixtureId = widget.fixture['id'] as String;
      final build = await TeamSheetBuilderService(
        Supabase.instance.client,
      ).buildForFixture(fixtureId);
      final data = build.data;

      final pdfBytes = await buildTeamSheetPdf(data);

      await shareTeamSheetPdf(
        pdfBytes,
        message: '${data.clubName} v ${data.opponentName} — ${data.startAt}',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Share failed: $e')));
    }
  }

  Map<String, dynamic>? _selectedRowFor(String memberId) {
    final rows = _selected
        .where((r) => r['member_profile_id'] == memberId)
        .toList();
    return rows.isEmpty ? null : rows.first;
  }

  List<Map<String, dynamic>> _filterPool(List<Map<String, dynamic>> pool) {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return pool;

    return pool.where((r) {
      final mp = r['member_profiles'] as Map<String, dynamic>?;
      final displayName = _displayNameWithPreferredPosition(mp).toLowerCase();
      final firstName = (mp?['first_name'] ?? '').toString().toLowerCase();
      final lastName = (mp?['last_name'] ?? '').toString().toLowerCase();
      final phone = (mp?['phone'] ?? '').toString().toLowerCase();
      final preferred = (mp?['preferred_position'] ?? '')
          .toString()
          .toLowerCase();
      final status = (r['rsvp_status'] ?? r['status'] ?? '')
          .toString()
          .toLowerCase();

      return displayName.contains(q) ||
          firstName.contains(q) ||
          lastName.contains(q) ||
          phone.contains(q) ||
          preferred.contains(q) ||
          status.contains(q);
    }).toList();
  }

  Future<void> _togglePlayer(String memberId) async {
    if (!_canModifySelection) return;
    if (_selectionId == null) return;

    final client = Supabase.instance.client;

    try {
      final existingAny = await client
          .from('team_selection_members')
          .select('member_profile_id, role, acceptance, is_selected')
          .eq('team_selection_id', _selectionId!)
          .eq('member_profile_id', memberId)
          .maybeSingle();

      final localSelected = _selected.cast<Map<String, dynamic>?>().firstWhere(
        (row) => row?['member_profile_id']?.toString() == memberId,
        orElse: () => null,
      );
      final currentlySelected = _usesPublishedCompositionStaging
          ? localSelected != null
          : existingAny?['is_selected'] == true;

      if (!currentlySelected) {
        final confirmedAvailable = await _confirmUnavailablePlayerSelection(
          memberId,
        );
        if (!confirmedAvailable) return;
      }

      if (!_usesPublishedCompositionStaging) {
        await client.rpc(
          'set_team_selection_member_active',
          params: {
            'p_team_selection_id': _selectionId,
            'p_member_profile_id': memberId,
            'p_is_selected': !currentlySelected,
          },
        );
      }

      if (!mounted) return;

      setState(() {
        if (currentlySelected) {
          // This path is not normally used from the visible Team Pool because
          // selected players are filtered out, but keep the local state correct
          // if this method is reused elsewhere.
          _selected.removeWhere(
            (r) => r['member_profile_id']?.toString() == memberId,
          );

          // If the player has been removed from the selection, also remove any
          // local assignment so the screen does not show an invalid slot.
          for (final byPosition in _assignmentsByRink.values) {
            byPosition.removeWhere(
              (_, row) => row['member_profile_id']?.toString() == memberId,
            );
          }
          _assignmentsByRink.removeWhere((_, byPosition) => byPosition.isEmpty);
        } else {
          final alreadyInSelected = _selected.any(
            (r) => r['member_profile_id']?.toString() == memberId,
          );

          if (!alreadyInSelected) {
            final poolRow = _pool.cast<Map<String, dynamic>?>().firstWhere(
              (r) => r?['member_profile_id']?.toString() == memberId,
              orElse: () => null,
            );

            final authoritative = _authoritativeSelectedById[memberId];
            _selected.add({
              ...?authoritative,
              'member_profile_id': memberId,
              'role': authoritative?['role'] ?? 'player',
              'acceptance': authoritative?['acceptance'] ?? 'pending',
              'responded_at': authoritative?['responded_at'],
              'acceptance_by': authoritative?['acceptance_by'],
              'is_selected': true,
              'member_profiles':
                  authoritative?['member_profiles'] ??
                  poolRow?['member_profiles'],
              'accepted_by_profile': authoritative?['accepted_by_profile'],
            });
          }
        }
        _refreshCompositionDirty();
      });

      _keepTeamPoolOnScreen();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Update team error: $e')));
    }
  }

  Future<void> _setRole(String memberId, String role) async {
    if (!_canModifySelection) return;
    if (_selectionId == null) return;

    try {
      final existing = await Supabase.instance.client
          .from('team_selection_members')
          .select('role')
          .eq('team_selection_id', _selectionId!)
          .eq('member_profile_id', memberId)
          .maybeSingle();

      final localRow = _selected.cast<Map<String, dynamic>?>().firstWhere(
        (row) => row?['member_profile_id']?.toString() == memberId,
        orElse: () => null,
      );
      dynamic oldRoleValue;
      if (_usesPublishedCompositionStaging) {
        oldRoleValue = localRow == null ? null : localRow['role'];
      } else {
        oldRoleValue = existing == null ? null : existing['role'];
      }
      final oldRole = (oldRoleValue ?? '').toString().toLowerCase().trim();
      final newRole = role.toLowerCase().trim();

      final assignmentLocation = _assignmentLocationLabelForMember(memberId);
      final hasTeamPosition = assignmentLocation != null;

      if (newRole == 'reserve' && hasTeamPosition) {
        final selectedRow = _selected.firstWhere(
          (r) => r['member_profile_id']?.toString() == memberId,
          orElse: () => <String, dynamic>{},
        );

        final profile = selectedRow['member_profiles'] as Map<String, dynamic>?;
        final name = _displayNameWithPreferredPosition(profile);

        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Remove player from team?'),
            content: Text(
              name.isNotEmpty
                  ? '$name is currently assigned to $assignmentLocation.\n\nMaking this member a reserve will remove them from that team position. Do you want to continue?'
                  : 'This member is currently assigned to $assignmentLocation.\n\nMaking them a reserve will remove them from that team position. Do you want to continue?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Make reserve'),
              ),
            ],
          ),
        );

        if (confirmed != true) return;
      }

      debugPrint('SETROLE memberId=$memberId');
      debugPrint('SETROLE existing=$existing');
      debugPrint('SETROLE oldRole=$oldRole newRole=$newRole');
      debugPrint('SETROLE selectionId=$_selectionId');

      if (_usesPublishedCompositionStaging) {
        // The complete desired composition is persisted by Confirm Team Changes.
      } else if (newRole == 'player' || newRole == 'reserve') {
        await Supabase.instance.client.rpc(
          'set_team_selection_member_role',
          params: {
            'p_team_selection_id': _selectionId,
            'p_member_profile_id': memberId,
            'p_role': newRole,
          },
        );
      } else {
        await Supabase.instance.client
            .from('team_selection_members')
            .update({'role': role})
            .eq('team_selection_id', _selectionId!)
            .eq('member_profile_id', memberId);
      }

      if (!mounted) return;
      setState(() {
        stageSelectedMemberRoleChange(
          selected: _selected,
          assignmentsByRink: _assignmentsByRink,
          memberProfileId: memberId,
          newRole: newRole,
        );
        if (!_usesPublishedCompositionStaging &&
            oldRole == 'reserve' &&
            newRole == 'player') {
          final row = _selected.firstWhere(
            (candidate) =>
                candidate['member_profile_id']?.toString() == memberId,
          );
          row['acceptance'] = 'pending';
          row['responded_at'] = null;
          row['acceptance_by'] = null;
          row['accepted_by_profile'] = null;
        }
        _refreshCompositionDirty();
      });
    } catch (e, st) {
      debugPrint('SETROLE error: $e');
      debugPrint('SETROLE stack: $st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Set role error: $e')));
    }
  }

  Map<String, dynamic>? _assignmentForSelectedMember(String memberProfileId) {
    for (final rinkEntry in _assignmentsByRink.entries) {
      for (final positionEntry in rinkEntry.value.entries) {
        if (positionEntry.value['member_profile_id']?.toString() ==
            memberProfileId) {
          return {
            'fixture_rink_id': rinkEntry.key,
            'position': positionEntry.key,
            ...positionEntry.value,
          };
        }
      }
    }
    return null;
  }

  Map<String, dynamic>? _rinkForAssignment(Map<String, dynamic>? assignment) {
    final rinkId = assignment?['fixture_rink_id']?.toString();
    if (rinkId == null || rinkId.isEmpty) return null;

    for (final rink in _rinks) {
      if (rink['id']?.toString() == rinkId) {
        return rink;
      }
    }
    return null;
  }

  bool _isSelectedMemberAllocated(Map<String, dynamic> selectedRow) {
    final role = (selectedRow['role'] ?? 'player')
        .toString()
        .toLowerCase()
        .trim();

    if (role == 'reserve') return true;

    final memberId = selectedRow['member_profile_id']?.toString();
    if (memberId == null || memberId.isEmpty) return false;

    return _assignmentForSelectedMember(memberId) != null;
  }

  bool _isOperationalPositionedPlayer(Map<String, dynamic> row) {
    return (row['role'] ?? '').toString().toLowerCase() == 'player' &&
        _assignmentForSelectedMember(
              row['member_profile_id']?.toString() ?? '',
            ) !=
            null;
  }

  String _selectedMemberPlacementLabel(Map<String, dynamic> selectedRow) {
    final role = (selectedRow['role'] ?? 'player')
        .toString()
        .toLowerCase()
        .trim();

    if (role == 'reserve') return 'Reserve';

    final memberId = selectedRow['member_profile_id']?.toString();
    if (memberId == null || memberId.isEmpty) return 'Not allocated';

    final assignment = _assignmentForSelectedMember(memberId);
    if (assignment == null) return 'Not allocated';

    final rink = _rinkForAssignment(assignment);
    final teamNo = rink?['fixture_rink_no']?.toString() ?? '';
    final position = _asInt(assignment['position']);
    final playersPerRink = _asInt(rink?['players_per_rink']);

    String location;
    if (role == 'opponent') {
      final opponentNo = position >= 100 ? position - 100 : position;
      location = 'Opponent $opponentNo';
    } else if (role == 'marker') {
      location = 'Marker';
    } else {
      location = _positionLabel(position, playersPerRink);
    }

    return teamNo.isEmpty ? location : 'Team $teamNo • $location';
  }

  Future<void> _returnUnallocatedMemberToPool(
    Map<String, dynamic> selectedRow,
  ) async {
    final memberId = selectedRow['member_profile_id']?.toString();
    if (memberId == null || memberId.isEmpty) return;

    final profile = selectedRow['member_profiles'] as Map<String, dynamic>?;
    final name = _fallbackDisplayName(profile);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Return member to pool?'),
        content: Text(
          '$name is selected but has not been allocated to a team position.\n\n'
          'Remove them from the selected pool and return them to the available pool to be picked again? Players who declined will not appear in the available pool.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Return to pool'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await _removeSelected(memberId);
  }

  List<int>? _parseIncompleteTeamError(Object error) {
    final match = RegExp(
      r'INCOMPLETE_TEAM:(\d+):(\d+)',
    ).firstMatch(error.toString());
    if (match == null) return null;

    return [int.parse(match.group(1)!), int.parse(match.group(2)!)];
  }

  Future<bool> _confirmPublishIncomplete({
    required int requiredPositions,
    required int assignedPositions,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Publish incomplete team?'),
        content: Text(
          'This team is incomplete. '
          '$requiredPositions player positions are required, but only '
          '$assignedPositions have been assigned.\n\n'
          'Do you want to publish it anyway?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Publish anyway'),
          ),
        ],
      ),
    );

    return result == true;
  }

  Future<void> _publishTeamSelection({
    required bool allowIncomplete,
    required String instructions,
    required String? expectedNotes,
  }) async {
    await Supabase.instance.client.rpc(
      'publish_team_with_instructions',
      params: {
        'p_fixture_id': widget.fixture['id']?.toString(),
        'p_team_selection_id': _selectionId!,
        'p_allow_incomplete': allowIncomplete,
        'p_notes': instructions,
        'p_expected_notes': expectedNotes,
      },
    );
  }

  Future<TeamSheetAttachmentResult>
  _attachPublicationTeamSheetToQueuedCommunications() async {
    if (_selectionId == null) throw Exception('Team selection not ready');

    return FixtureCommunicationsService(_client).rebuildTeamSheetAttachment(
      fixture: widget.fixture,
      teamSelectionId: _selectionId!,
    );
  }

  Future<void> _publish() async {
    if (!_canPublishTeam) return;
    if (_selectionId == null) return;

    if (!await confirmAwayPlayers(
      context,
      _client,
      widget.fixture['id'].toString(),
      _selected.map((r) => r['member_profile_id'].toString()),
    ))
      return;
    setState(() => _publishing = true);
    try {
      if (_status != 'published' && (_isTeamFixture || _usesRsvpPool)) {
        final unresolved = unpositionedSelectedPlayers(
          selected: _selected,
          assignments: _currentPlayerAssignmentPayload(),
        );
        if (unresolved.isNotEmpty &&
            !await _showUnpositionedPlayers(unresolved))
          return;
        if (!mounted) return;
      }
      final latest = await _client
          .from('fixtures')
          .select('notes')
          .eq('id', widget.fixture['id'].toString())
          .single();
      final expectedNotes = latest['notes'] as String?;
      if (!mounted) return;
      final instructions = await showDialog<String>(
        context: context,
        builder: (_) => PublicationInstructionsDialog(
          initialInstructions: expectedNotes ?? '',
        ),
      );
      if (instructions == null || !mounted) return;
      try {
        await _publishTeamSelection(
          allowIncomplete: false,
          instructions: instructions,
          expectedNotes: expectedNotes,
        );
      } catch (e) {
        final incomplete = _parseIncompleteTeamError(e);
        if (incomplete == null) rethrow;

        if (!mounted) return;
        final publishAnyway = await _confirmPublishIncomplete(
          requiredPositions: incomplete[0],
          assignedPositions: incomplete[1],
        );

        if (!publishAnyway) return;

        await _publishTeamSelection(
          allowIncomplete: true,
          instructions: instructions,
          expectedNotes: expectedNotes,
        );
      }

      TeamSheetAttachmentResult? attachmentResult;
      Object? preparationError;

      try {
        // Notification processing is handled centrally by the queue processor.
        // Do not process the global notification queue from this workflow.
        attachmentResult =
            await _attachPublicationTeamSheetToQueuedCommunications();
      } catch (e) {
        preparationError = e;
        debugPrint('Publish preparation warning: $e');
      }

      if (!mounted) return;
      setState(() => _status = 'published');

      final message = preparationError == null
          ? 'Team published. Revision '
                '${attachmentResult!.compositionVersion} attached to '
                '${attachmentResult.notificationRowsUpdated} pending '
                'notification(s) and ${attachmentResult.emailRowsUpdated} '
                'unsent email(s).'
          : 'Team published, but preparing notifications/team sheet needs checking: $preparationError';

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Publish error: $e')));
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _removeSelected(String memberProfileId) async {
    if (!_canModifySelection) return;
    if (_selectionId == null) return;

    final selectedRow = _selected.firstWhere(
      (r) => r['member_profile_id']?.toString() == memberProfileId,
      orElse: () => <String, dynamic>{},
    );

    final acceptance = (selectedRow['acceptance'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    if (acceptance == 'accepted') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remove accepted player?'),
          content: const Text(
            'This player has already accepted selection. Remove them from the selected team?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );

      if (confirm != true) return;
    }

    try {
      final client = Supabase.instance.client;
      if (!_usesPublishedCompositionStaging) {
        await client.rpc(
          'set_team_selection_member_active',
          params: {
            'p_team_selection_id': _selectionId,
            'p_member_profile_id': memberProfileId,
            'p_is_selected': false,
          },
        );
      }

      if (!mounted) return;

      setState(() {
        _selected.removeWhere(
          (r) => r['member_profile_id']?.toString() == memberProfileId,
        );

        // If the player was already assigned to a team/position, remove that
        // local assignment as well. The database delete above has already made
        // the persisted state match this.
        for (final byPosition in _assignmentsByRink.values) {
          byPosition.removeWhere(
            (_, row) => row['member_profile_id']?.toString() == memberProfileId,
          );
        }
        _assignmentsByRink.removeWhere((_, byPosition) => byPosition.isEmpty);
        _refreshCompositionDirty();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    }
  }

  Widget _poolRow(Map<String, dynamic> r) {
    final memberId = r['member_profile_id'] as String;
    final mp = r['member_profiles'] as Map<String, dynamic>?;
    final name = _displayNameWithPreferredPosition(mp);
    final rsvp =
        r['rsvp_status']?.toString().toLowerCase() ??
        r['status']?.toString().toLowerCase() ??
        '';

    final sel = _selectedRowFor(memberId);
    final isSelected = sel != null;

    final captainManagedMaybe =
        rsvp == 'maybe' && mp?['is_captain_managed'] == true;
    final away = _away[memberId];
    final availabilityText = away != null
        ? 'Unavailable — away'
        : captainManagedMaybe
        ? 'Maybe (captain managed)'
        : rsvp == 'yes'
        ? 'Available'
        : rsvp == 'no'
        ? 'Not available'
        : rsvp == 'maybe'
        ? 'Maybe'
        : 'No response yet';

    Color? tileColor;
    if (rsvp == 'yes') {
      tileColor = const Color(0xFFE8F5E9); // soft green
    } else if (rsvp == 'no') {
      tileColor = const Color(0xFFFFEBEE); // soft red
    } else if (rsvp == 'maybe') {
      tileColor = captainManagedMaybe
          ? captainManagedMaybeColor(context)
          : const Color(0xFFFFF8E1);
    }

    return Card(
      color: away != null ? const Color(0xFFFFEBEE) : tileColor,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: isSelected
            ? const Icon(Icons.check, size: 18)
            : const SizedBox(width: 18),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Row(
          children: [
            Text(availabilityText),
            const SizedBox(width: 8),

            if (rsvp == 'yes')
              const Icon(Icons.check_circle, size: 14, color: Colors.green),

            if (rsvp == 'no')
              const Icon(Icons.cancel, size: 14, color: Colors.red),

            if (rsvp == 'maybe' && !captainManagedMaybe)
              const Icon(Icons.help, size: 14, color: Colors.orange),
          ],
        ),
        onTap: _canModifySelection
            ? () async {
                await _togglePlayer(memberId);
                _keepTeamPoolOnScreen();
              }
            : null,
      ),
    );
  }

  bool _isCaptainManagedMaybe(Map<String, dynamic> row) =>
      (row['acceptance'] ?? 'pending') == 'pending' &&
      row['member_profiles']?['is_captain_managed'] == true;

  List<Map<String, dynamic>> get _filteredSelected {
    return _selected.where((s) {
      final role = (s['role'] ?? 'player').toString().toLowerCase();
      final acceptance = (s['acceptance'] ?? 'pending')
          .toString()
          .toLowerCase();

      switch (_selectedFilter) {
        case 'players':
          return role == 'player';
        case 'reserves':
          return role == 'reserve';
        case 'opponents':
          return role == 'opponent';
        case 'markers':
          return role == 'marker';
        case 'maybe':
          return _isCaptainManagedMaybe(s);
        case 'pending':
          return acceptance == 'pending' &&
              !_isCaptainManagedMaybe(s) &&
              (!_usesPublishedCompositionStaging ||
                  _isSelectedMemberAllocated(s));
        case 'accepted':
          return acceptance == 'accepted' &&
              (!_usesPublishedCompositionStaging ||
                  _isSelectedMemberAllocated(s));
        case 'declined':
          return acceptance == 'declined' &&
              (!_usesPublishedCompositionStaging ||
                  _isSelectedMemberAllocated(s));
        case 'not_allocated':
          return !_isSelectedMemberAllocated(s);
        default:
          return true;
      }
    }).toList();
  }

  Future<void> _sendAcceptanceReminders(List<Map<String, dynamic>> rows) async {
    if (_status != 'published') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Publish the team before sending acceptance reminders.',
          ),
        ),
      );
      return;
    }
    if (!_canSendReminders) return;
    if (_selectionId == null) return;

    final fixtureId = widget.fixture['id']?.toString();
    if (fixtureId == null || fixtureId.isEmpty) return;

    final targetIds = rows
        .where(
          (row) => canRemindSelectedMember(
            row,
            isAllocated: _isSelectedMemberAllocated(row),
          ),
        )
        .map((r) => r['member_profile_id']?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    if (targetIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No pending selected members are eligible for email reminders. Contact captain-managed members by telephone.',
          ),
        ),
      );
      return;
    }

    final fixtureLabel =
        (widget.fixture['team_name']?.toString().trim().isNotEmpty ?? false)
        ? widget.fixture['team_name'].toString().trim()
        : 'Fixture';

    final payload = targetIds.map((targetId) {
      return {
        'event_type': 'acceptance_reminder',
        'member_profile_id': _currentMemberProfileId,
        'target_member_profile_id': targetId,
        'fixture_id': fixtureId,
        'team_selection_id': _selectionId,
        'payload': {
          'fixture_label': fixtureLabel,
          'fixture_date': widget.fixture['start_at']?.toString(),
          'home_away': widget.fixture['is_home'] == true ? 'Home' : 'Away',
          'venue_name':
              widget.fixture['venue_name']?.toString() ??
              widget.fixture['opponent_name']?.toString() ??
              '',
        },
        'status': 'pending',
      };
    }).toList();

    await _client.from('notification_queue').insert(payload);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Reminder queued for ${targetIds.length} member(s).'),
      ),
    );
  }

  Set<String> _memberIdsAlreadyInAddPeopleList() {
    final ids = <String>{};

    // 1) Anyone already selected into the actual team
    for (final r in _selected) {
      final id = r['member_profile_id']?.toString();
      if (id != null && id.isNotEmpty) {
        ids.add(id);
      }
    }

    // 2) Anyone already visible in the candidate/pool list
    // This matters because the Add Players picker is adding people
    // to the source list, not directly to the final selected team.
    for (final r in _pool) {
      final id = r['member_profile_id']?.toString();
      if (id != null && id.isNotEmpty) {
        ids.add(id);
      }
    }

    return ids;
  }

  Future<void> _changeTeamStructure([Map<String, dynamic>? rink]) async {
    if (effectiveReadOnly ||
        !_canEditRinkSetup ||
        _changingStructure ||
        _confirmingTeamChanges)
      return;
    final fixtureId = widget.fixture['id'].toString();
    final service = FixtureTeamStructureService(_client);
    final labels = await service.availablePhysicalRinks(fixtureId);
    if (!mounted) return;

    String format = (rink?['format'] ?? 'rinks').toString();
    if (!FixtureTeamStructureService.formats.containsKey(format)) {
      format = _asInt(rink?['players_per_rink']) == 4 ? 'rinks' : format;
    }
    String? physical = rink?['home_rink_label']?.toString();
    final isHome = widget.fixture['is_home'] == true;

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFFF5F8FF),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: Row(
            children: [
              const Icon(Icons.edit_outlined, color: Color(0xFF244B86)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  rink == null
                      ? 'Add Rink/Team'
                      : 'Edit Rink/Team ${rink['fixture_rink_no']}',
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2ECFC),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _usesPublishedCompositionStaging
                          ? 'Make your changes here, then review your players. Nothing is saved or sent until you press Confirm Team Changes on the team screen.'
                          : 'Choose the team format and rink. Save updates the team immediately.',
                    ),
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    initialValue: format,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Team format',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(),
                    ),
                    items: FixtureTeamStructureService.formats.entries
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialogState(() => format = value ?? format),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _usesPublishedCompositionStaging
                        ? 'Sets the number of player positions. If you reduce the team size, review who stays, moves to reserve or is removed before confirming.'
                        : 'Sets the number of player positions. Review your player assignments after saving.',
                  ),
                  if (isHome) ...[
                    const SizedBox(height: 20),
                    DropdownButtonFormField<String?>(
                      initialValue: physical?.isEmpty == true ? null : physical,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Playing rink (optional)',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Not assigned'),
                        ),
                        ...{
                          ...labels,
                          if (physical != null && physical!.isNotEmpty)
                            physical!,
                        }.map(
                          (label) => DropdownMenuItem<String?>(
                            value: label,
                            child: Text(label),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => physical = value),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Choose where this team will play, or leave it unassigned until a rink is decided.',
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF256B38),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                    ),
                    onPressed: () => Navigator.pop(dialogContext, 'save'),
                    icon: const Icon(Icons.check),
                    label: Text(
                      _usesPublishedCompositionStaging ? 'Apply' : 'Save',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _usesPublishedCompositionStaging
                        ? 'Apply returns to the team screen so you can finish arranging players before confirming.'
                        : 'Save these team settings now.',
                  ),
                  if (rink != null) ...[
                    const SizedBox(height: 18),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFA12525),
                      ),
                      onPressed: () => Navigator.pop(dialogContext, 'delete'),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete team'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _usesPublishedCompositionStaging
                          ? 'Remove this team from your pending changes. Its players must be reassigned, made reserves or removed before you confirm.'
                          : 'Remove this team. Club members stay selected without positions; external names are removed. You will be asked to confirm.',
                    ),
                  ],
                  const SizedBox(height: 18),
                  OutlinedButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Close without applying changes made in this window.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'delete') {
      if (_rinks.length <= 1) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => PopScope(
            canPop: false,
            child: AlertDialog(
              title: const Text('Cannot delete the last team'),
              content: const Text(
                'This fixture must have at least one team. The team has not been deleted.',
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('OK'),
                ),
              ],
            ),
          ),
        );
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete team?'),
          content: Text(
            _usesPublishedCompositionStaging
                ? 'Players will remain selected without a position. Reassign them, make them reserves or remove them before confirming.\n\nEach affected player will then receive one Team withdrawn message explaining their final position or role.\n\nNothing is sent until you confirm all team changes.'
                : 'Positioned club members will remain selected but become unpositioned. External names in this team will be removed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    if (_usesPublishedCompositionStaging) {
      try {
        setState(() {
          stageTeamStructureChange(
            rinks: _rinks,
            assignmentsByRink: _assignmentsByRink,
            rinkId: rink?['id']?.toString() ?? const Uuid().v4(),
            action: action == 'delete'
                ? 'delete'
                : (rink == null ? 'add' : 'update'),
            format: format,
            homeRinkLabel: physical,
          );
          _refreshCompositionDirty();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Changes applied. Review your players, then press Confirm Team Changes to save and queue messages.',
            ),
          ),
        );
      } catch (error) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
      return;
    }

    setState(() => _changingStructure = true);
    try {
      await service.change(
        fixtureId: fixtureId,
        action: action == 'delete'
            ? 'delete'
            : (rink == null ? 'add' : 'update'),
        fixtureRinkId: rink?['id']?.toString(),
        format: format,
        homeRinkLabel: physical,
      );
      await _load();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Team structure change failed: $error')),
        );
    } finally {
      if (mounted) setState(() => _changingStructure = false);
    }
  }

  Widget _buildIntegratedTeamAssignmentsSection() {
    if (_selectionId == null) return const SizedBox.shrink();

    if (_rinks.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Team positions',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'No teams have been created for this fixture yet.',
                textAlign: TextAlign.center,
              ),
              if (!effectiveReadOnly && _canEditRinkSetup)
                TextButton.icon(
                  onPressed: _changingStructure ? null : _changeTeamStructure,
                  icon: const Icon(Icons.add),
                  label: const Text('Add Rink/Team'),
                ),
            ],
          ),
        ),
      );
    }

    final required = _rinks.fold<int>(
      0,
      (total, rink) => total + _asInt(rink['players_per_rink']),
    );

    final assigned = _currentAssignmentPayload().length;
    final remaining = required - assigned;

    return Card(
      margin: const EdgeInsets.only(top: 8, bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Team positions',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!effectiveReadOnly && _canEditRinkSetup)
                  ActionPill(
                    label: 'Add Rink/Team',
                    tone: ActionPillTone.green,
                    onPressed: _changingStructure || _confirmingTeamChanges
                        ? null
                        : _changeTeamStructure,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              remaining <= 0
                  ? '$assigned of $required positions filled'
                  : '$assigned of $required positions filled • $remaining remaining',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (_savingAssignments) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final useTwoColumns = constraints.maxWidth >= 720;
                final cardWidth = useTwoColumns
                    ? (constraints.maxWidth - 12) / 2
                    : constraints.maxWidth;

                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final rink in _rinks)
                      SizedBox(
                        width: cardWidth,
                        child: _buildTeamAssignmentCard(rink),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTeamAssignmentCard(Map<String, dynamic> rink) {
    final rinkId = rink['id']?.toString() ?? '';
    final teamNo = rink['fixture_rink_no']?.toString() ?? '';
    final playersPerRink = _asInt(rink['players_per_rink']);
    final physicalRink = (rink['home_rink_label'] ?? '').toString().trim();
    final teamHeading =
        widget.fixture['is_home'] == true && physicalRink.isNotEmpty
        ? 'Team $teamNo ($physicalRink)'
        : 'Team $teamNo';

    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    teamHeading,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (!effectiveReadOnly && _canEditRinkSetup)
                  ActionPill(
                    label: 'Edit Rink/Team',
                    onPressed: _changingStructure || _confirmingTeamChanges
                        ? null
                        : () => _changeTeamStructure(rink),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            for (var position = 1; position <= playersPerRink; position++) ...[
              _buildTeamPositionRow(
                rinkId: rinkId,
                position: position,
                playersPerRink: playersPerRink,
              ),
              if (position < playersPerRink) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTeamPositionRow({
    required String rinkId,
    required int position,
    required int playersPerRink,
  }) {
    final assignment = _assignmentFor(
      fixtureRinkId: rinkId,
      position: position,
    );

    final hasAssignment =
        assignment?['member_profile_id']?.toString().trim().isNotEmpty == true;

    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(_positionLabel(position, playersPerRink)),
        ),
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: _assignmentBackgroundColor(assignment),
              foregroundColor: _assignmentForegroundColor(assignment),
              side: _assignmentBorderColor(assignment) == null
                  ? null
                  : BorderSide(color: _assignmentBorderColor(assignment)!),
            ),
            onPressed:
                !effectiveReadOnly && _canAssignRinks && !_savingAssignments
                ? () => _selectAssignmentSlot(
                    context: context,
                    rinkId: rinkId,
                    position: position,
                    title: 'Select ${_positionLabel(position, playersPerRink)}',
                  )
                : null,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _assignmentLabel(assignment),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        if (hasAssignment &&
            !effectiveReadOnly &&
            _canAssignRinks &&
            !_savingAssignments) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.clear),
            onPressed: () => _clearAssignmentSlot(rinkId, position),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPublished = _status == 'published';

    final isHome = widget.fixture['is_home'] == true;

    final competitionType =
        widget.fixture['competition_type'] as Map<String, dynamic>?;
    final selectionMode = (competitionType?['selection_mode'] ?? '')
        .toString()
        .toLowerCase()
        .trim();

    final modeLabel = selectionMode == 'preselect'
        ? 'Pre-Select'
        : (widget.fixture['team_id'] != null ? 'Team' : 'RSVP');

    final pageTitle = effectiveReadOnly
        ? 'View Team'
        : '${isHome ? 'Home' : 'Away'} $modeLabel Management';

    final selectedIds = _selected
        .map((r) => r['member_profile_id']?.toString())
        .whereType<String>()
        .toSet();

    final visiblePool = _filterPool(
      _pool.where((r) {
        final id = r['member_profile_id']?.toString();
        return id != null && !selectedIds.contains(id);
      }).toList(),
    );

    final rinksRequired =
        int.tryParse(widget.fixture['rinks_required']?.toString() ?? '') ?? 0;
    final playersPerRink =
        int.tryParse(widget.fixture['players_per_rink']?.toString() ?? '') ?? 0;
    final requiredPlayers = rinksRequired * playersPerRink;

    final playersCount = _selected
        .where((s) => (s['role'] ?? 'player') == 'player')
        .length;
    final positionedPlayersCount = _selected
        .where(_isOperationalPositionedPlayer)
        .length;
    final selectedUnpositionedCount = playersCount - positionedPlayersCount;
    final opponentsCount = _selected
        .where((s) => (s['role'] ?? '') == 'opponent')
        .length;
    final markersCount = _selected
        .where((s) => (s['role'] ?? '') == 'marker')
        .length;
    final reservesCount = _selected
        .where((s) => (s['role'] ?? '') == 'reserve')
        .length;

    final requiredPerSide = rinksRequired * playersPerRink;
    final requiredMarkers = _isInternalFixture && _isPreselectFixture
        ? rinksRequired
        : 0;

    return PopScope(
      canPop: !_hasStagedChanges && !_confirmingTeamChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && _hasStagedChanges && !_confirmingTeamChanges) {
          await _requestLeaveWithStagedChanges();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(pageTitle),
          actions: [
            if (_selectionId != null)
              IconButton(
                tooltip: 'Open Team Sheet',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TeamSheetScreen(
                        fixtureId: widget.fixture['id'].toString(),
                        hasUnconfirmedChanges: _hasStagedChanges,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.picture_as_pdf),
              ),
            if (_usesPublishedCompositionStaging && _hasStagedChanges)
              FilledButton.icon(
                onPressed: _confirmingTeamChanges ? null : _confirmTeamChanges,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                ),
                icon: _confirmingTeamChanges
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle),
                label: const Text('Confirm Team Changes'),
              ),
            IconButton(
              onPressed: _hasStagedChanges ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text('Error: $_error'))
            : effectiveReadOnly && _selectionId == null
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No team has been selected yet.'),
                ),
              )
            : ListView(
                controller: _pageScrollController,
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Team position assignment is now integrated below.
                          if (!isPublished)
                            ElevatedButton(
                              onPressed: _canPublishTeam ? _publish : null,
                              child: const Text('Publish Team'),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () async {
                                      final msg = _buildPublishedTeamMessage();
                                      await Clipboard.setData(
                                        ClipboardData(text: msg),
                                      );
                                      if (mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Team message copied',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                    icon: const Icon(Icons.copy),
                                    label: const Text('Copy'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () {
                                      final msg = _buildPublishedTeamMessage();
                                      Share.share(msg);
                                    },
                                    icon: const Icon(Icons.share),
                                    label: const Text('Share'),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isInternalFixture && _isPreselectFixture
                                ? 'Players: $playersCount / $requiredPerSide'
                                : (requiredPlayers > 0
                                      ? 'Players: $positionedPlayersCount / $requiredPlayers'
                                      : 'Players: $positionedPlayersCount'),
                          ),
                          if (_usesPublishedCompositionStaging) ...[
                            const SizedBox(height: 4),
                            Text('Selected: $selectedUnpositionedCount'),
                            if (_hasStagedChanges)
                              const Text(
                                'Unconfirmed changes are staged locally.',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                          ],
                          if (_isInternalFixture && _isPreselectFixture) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Opponents: $opponentsCount / $requiredPerSide',
                            ),
                            const SizedBox(height: 4),
                            Text('Markers: $markersCount / $requiredMarkers'),
                          ] else ...[
                            const SizedBox(height: 4),
                            Text('Reserves: $reservesCount'),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  _buildIntegratedTeamAssignmentsSection(),

                  const SizedBox(height: 8),

                  if (!effectiveReadOnly)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All'),
                          selected: _selectedFilter == 'all',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'all'),
                        ),
                        ChoiceChip(
                          label: const Text('Players'),
                          selected: _selectedFilter == 'players',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'players'),
                        ),
                        if (_isInternalFixture && _isPreselectFixture)
                          ChoiceChip(
                            label: const Text('Opponents'),
                            selected: _selectedFilter == 'opponents',
                            onSelected: (_) =>
                                setState(() => _selectedFilter = 'opponents'),
                          ),
                        if (_isInternalFixture && _isPreselectFixture)
                          ChoiceChip(
                            label: const Text('Markers'),
                            selected: _selectedFilter == 'markers',
                            onSelected: (_) =>
                                setState(() => _selectedFilter = 'markers'),
                          ),
                        if (!(_isInternalFixture && _isPreselectFixture))
                          ChoiceChip(
                            label: const Text('Reserves'),
                            selected: _selectedFilter == 'reserves',
                            onSelected: (_) =>
                                setState(() => _selectedFilter = 'reserves'),
                          ),
                        ChoiceChip(
                          label: const Text('Not Allocated'),
                          selected: _selectedFilter == 'not_allocated',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'not_allocated'),
                        ),
                        ChoiceChip(
                          label: const Text('Pending'),
                          selected: _selectedFilter == 'pending',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'pending'),
                        ),
                        if (_selectedFilter == 'maybe' ||
                            _selected.any(_isCaptainManagedMaybe))
                          ChoiceChip(
                            label: const Text('Maybe'),
                            selected: _selectedFilter == 'maybe',
                            onSelected: (_) =>
                                setState(() => _selectedFilter = 'maybe'),
                          ),
                        ChoiceChip(
                          label: const Text('Accepted'),
                          selected: _selectedFilter == 'accepted',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'accepted'),
                        ),
                        ChoiceChip(
                          label: const Text('Declined'),
                          selected: _selectedFilter == 'declined',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'declined'),
                        ),
                      ],
                    ),

                  const SizedBox(height: 8),

                  if (_canModifySelection)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: const Text('Remind pending'),
                          onPressed: _canSendReminders
                              ? () => _sendAcceptanceReminders(_selected)
                              : null,
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.filter_alt_outlined),
                          label: const Text('Remind filtered'),
                          onPressed: _canSendReminders
                              ? () =>
                                    _sendAcceptanceReminders(_filteredSelected)
                              : null,
                        ),
                      ],
                    ),

                  const SizedBox(height: 8),

                  if (_selected.isEmpty)
                    const Text('No one selected yet.')
                  else
                    ...(effectiveReadOnly ? _selected : _filteredSelected).map((
                      s,
                    ) {
                      final memberId = s['member_profile_id'] as String;
                      final mp = s['member_profiles'] as Map<String, dynamic>?;
                      final name = _displayNameWithPreferredPosition(mp);
                      final role = s['role']?.toString() ?? 'player';
                      final acceptance =
                          s['acceptance']?.toString() ?? 'pending';
                      final phone = (mp?['phone'] as String?) ?? '';
                      final isAllocated = _isSelectedMemberAllocated(s);
                      final isPositionedPlayer = _isOperationalPositionedPlayer(
                        s,
                      );
                      final isSelectedUnpositioned =
                          role == 'player' && !isPositionedPlayer;
                      final placementLabel = _selectedMemberPlacementLabel(s);

                      final acceptedByProfile =
                          s['accepted_by_profile'] as Map<String, dynamic>?;
                      final acceptedByName =
                          (acceptedByProfile?['display_name'] as String?)
                              ?.trim() ??
                          '';
                      final playerOwnId = s['member_profile_id']?.toString();
                      final acceptanceById = s['acceptance_by']?.toString();

                      final acceptedOnBehalf =
                          acceptance == 'accepted' &&
                          acceptedByName.isNotEmpty &&
                          (acceptanceById?.isNotEmpty ?? false) &&
                          acceptanceById != playerOwnId;

                      final captainManagedMaybe = _isCaptainManagedMaybe(s);
                      Color bgColor;
                      if (captainManagedMaybe) {
                        bgColor = captainManagedMaybeColor(context);
                      } else if (role == 'reserve') {
                        bgColor = acceptance == 'accepted'
                            ? const Color(
                                0xFFBBDEFB,
                              ) // richer blue for accepted reserves
                            : const Color(0xFFE3F2FD);
                      } else if (isSelectedUnpositioned) {
                        bgColor = const Color(
                          0xFFFFE0CC,
                        ); // peach: selected, not allocated
                      } else if (acceptance == 'accepted') {
                        bgColor = const Color(0xFFE8F5E9); // soft green
                      } else if (acceptance == 'declined') {
                        bgColor = const Color(0xFFFFEBEE); // soft red
                      } else {
                        bgColor = const Color(0xFFFFF8E1); // soft amber
                      }

                      return SelectedMemberInteractionCard(
                        key: ValueKey('selected-member-$memberId'),
                        color: bgColor,
                        bottomTrailing: role == 'reserve'
                            ? const AppBadge(text: 'RESERVE')
                            : isSelectedUnpositioned
                            ? const AppBadge(text: 'SELECTED')
                            : isPositionedPlayer
                            ? const AppBadge(text: 'PLAYER')
                            : null,
                        title: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name),
                            if (_away[memberId] case final away?) ...[
                              Text(
                                away['included'] == true
                                    ? 'Away — captain has included this player'
                                    : 'Recorded absence on this date',
                                style: TextStyle(
                                  color: Colors.red.shade800,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (away['included'] != true &&
                                  !effectiveReadOnly)
                                TextButton(
                                  onPressed: () async {
                                    if (await confirmAwayPlayers(
                                      context,
                                      _client,
                                      widget.fixture['id'].toString(),
                                      [memberId],
                                    ))
                                      await _load();
                                  },
                                  child: const Text('Include anyway?'),
                                ),
                            ],
                            if (role == 'opponent') AppBadge(text: 'OPPONENT'),
                            if (role == 'marker') AppBadge(text: 'MARKER'),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (role != 'reserve') ...[
                              Text(
                                placementLabel,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: isAllocated
                                      ? Theme.of(context).colorScheme.onSurface
                                      : Colors.red.shade700,
                                ),
                              ),
                              const SizedBox(height: 2),
                            ],
                            Text(
                              captainManagedMaybe
                                  ? 'Maybe'
                                  : isSelectedUnpositioned
                                  ? 'Selected — not awaiting acceptance'
                                  : acceptance == 'accepted'
                                  ? 'Accepted'
                                  : acceptance == 'declined'
                                  ? 'Declined'
                                  : 'Awaiting response',
                            ),
                            if (acceptedOnBehalf)
                              Text(
                                'Accepted by $acceptedByName',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            if (mp?['is_captain_managed'] == true)
                              const Text(
                                'Captain-managed · Contact by telephone',
                              ),
                            if (phone.isNotEmpty)
                              Text(
                                phone,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                        trailing:
                            !_canModifySelection && !_canForceAcceptSelection
                            ? null
                            : Wrap(
                                spacing: 8,
                                children: [
                                  PopupMenuButton<String>(
                                    enabled: !_savingMemberAcceptance.contains(
                                      memberId,
                                    ),
                                    onSelected: (v) async {
                                      if (v == 'player' ||
                                          v == 'reserve' ||
                                          v == 'opponent' ||
                                          v == 'marker') {
                                        if (_canModifySelection) {
                                          await _setRole(memberId, v);
                                        }
                                      } else if (v == 'accept') {
                                        if (_canForceAcceptSelection) {
                                          await _acceptOnBehalf(memberId);
                                        }
                                      } else if (v == 'remind') {
                                        await _sendAcceptanceReminders([s]);
                                      } else if (v == 'return_to_pool') {
                                        await _returnUnallocatedMemberToPool(s);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      if (_canModifySelection)
                                        const PopupMenuItem(
                                          value: 'player',
                                          child: Text('Make player'),
                                        ),
                                      if (_canModifySelection &&
                                          _isInternalFixture &&
                                          _isPreselectFixture)
                                        const PopupMenuItem(
                                          value: 'opponent',
                                          child: Text('Make opponent'),
                                        ),
                                      if (_canModifySelection &&
                                          _isInternalFixture &&
                                          _isPreselectFixture)
                                        const PopupMenuItem(
                                          value: 'marker',
                                          child: Text('Make marker'),
                                        ),
                                      if (_canModifySelection &&
                                          !(_isInternalFixture &&
                                              _isPreselectFixture))
                                        const PopupMenuItem(
                                          value: 'reserve',
                                          child: Text('Make reserve'),
                                        ),
                                      if (!isAllocated && _canModifySelection)
                                        const PopupMenuItem(
                                          value: 'return_to_pool',
                                          child: Text('Return to pool'),
                                        ),
                                      if (_canForceAcceptSelection &&
                                          acceptance != 'accepted' &&
                                          (!_usesPublishedCompositionStaging ||
                                              isPositionedPlayer ||
                                              role == 'reserve'))
                                        const PopupMenuItem(
                                          value: 'accept',
                                          child: Text('Accept'),
                                        ),
                                      if (_canSendReminders &&
                                          canRemindSelectedMember(
                                            s,
                                            isAllocated: isAllocated,
                                          ))
                                        const PopupMenuItem(
                                          value: 'remind',
                                          child: Text('Send reminder'),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                      );
                    }),
                  const SizedBox(height: 16),

                  if (_canAddPeople &&
                      !effectiveReadOnly &&
                      !_hasStagedChanges) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: _openAddPlayersPicker,
                        icon: const Icon(Icons.person_add),
                        label: const Text('Add players'),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (!effectiveReadOnly && _isPreselectFixture) ...[
                    Text(
                      'Additional players',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Use the Add players button to search the club list and add more players.',
                    ),
                  ] else if (!effectiveReadOnly) ...[
                    Card(
                      key: _teamPoolHeaderKey,
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _isTeamFixture
                                  ? 'Team pool'
                                  : (_usesRsvpPool
                                        ? 'RSVP pool (Yes/Maybe)'
                                        : 'Club members'),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _searchCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Search members',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => setState(() => _search = v),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 420,
                              child: visiblePool.isEmpty
                                  ? Align(
                                      alignment: Alignment.topLeft,
                                      child: Text(
                                        _search.trim().isEmpty
                                            ? 'No eligible members found.'
                                            : 'No members match your search.',
                                      ),
                                    )
                                  : ListView.builder(
                                      primary: false,
                                      itemCount: visiblePool.length,
                                      itemBuilder: (context, index) =>
                                          _poolRow(visiblePool[index]),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
