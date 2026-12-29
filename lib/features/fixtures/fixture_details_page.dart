import 'fixture_heading.dart';
import '../diary/absences/diary_away.dart';
import 'member_fixture_workflow.dart';
import 'fixture_availability_service.dart';
import 'widgets/fixture_deletion_summary.dart';
import 'fixture_type_booking_policy.dart';
import 'widgets/fixture_time_picker.dart';
import '../competitions/widgets/competition_deadline_warning.dart';
import '../scorecards/fixture_scorecard_screen.dart';
import 'widgets/preselect_leave_guard.dart';
import 'widgets/external_preselect_name_dialog.dart';
import '../competitions/screens/competition_fixture_management_screen.dart';
import 'widgets/fixture_information_dialog.dart';
import 'widgets/fixture_timing_controls.dart';
import 'widgets/fixture_response_panel.dart';
// Fixture team refresh integration: 20260730-v2.
// PageStorage collision fix: 20260730-event-attendance-key.
import '../../core/widgets/app_badge.dart';
import '../../core/widgets/action_pill.dart';
import 'widgets/match_fee_field.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

import 'captain_view_section.dart';
import 'set_captain_section.dart';
import 'steward_volunteer_section.dart';
import 'fixture_official_labels.dart';
import 'fixture_display.dart';
import 'open_session_communications.dart';
import 'open_fixture_rinks_dialog.dart';
import 'fixture_message_screen.dart';
import 'repeat_existing_fixture_service.dart';
import 'repeat_fixture_planner_page.dart';
import 'fixture_team_structure_service.dart';
import '../team/team_section.dart';
import '../team/publication_instructions_dialog.dart';
import 'package:uuid/uuid.dart';
import '../team/manage_team_screen.dart';
import '../diary/rinks_day_view.dart';
import '../rinks/rinks_setup_screen.dart';
import '../rinks/rink_assignments_screen.dart';
import '../../core/utils/date_format.dart';
import '../../core/utils/hex_color.dart';
import '../../core/widgets/club_member_picker_page.dart';
import '../../features/fixtures/fixture_rsvp_section.dart';
import '../../features/clubs/club_access.dart';
import '../../services/fixture_readiness_service.dart';
import '../../services/fixture_communications_service.dart';
import '../../services/venue_actions_service.dart';
import '../../data/repositories/fixtures_repository.dart';

String _formatLocalDateTime(DateTime dt) {
  final d = dt.day.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final y = dt.year.toString();
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$d/$m/$y $hh:$mm';
}

String _formatLocalDisplay(DateTime dt) {
  return formatClubDateTime(dt);
}

enum _CancelFixtureChoice { cancel, reschedule }

// Cancellation and rescheduling are currently unavailable in the app.
const _showFixtureCancellationOptions = false;

class FixtureDetailsPage extends StatefulWidget {
  final String fixtureId;
  const FixtureDetailsPage({super.key, required this.fixtureId});

  @override
  State<FixtureDetailsPage> createState() => _FixtureDetailsPageState();
}

class _FixtureDetailsPageState extends State<FixtureDetailsPage> {
  int _loadCount = 0;

  String? _currentMemberId;
  String _currentMemberName = '';

  List<Map<String, dynamic>> _bookingWindows = [];
  bool get _bookingRulesPrivileged =>
      _isSuperuser || _isClubAdmin || _isSuper || _isAdmin;
  bool _typeLocked(String key) =>
      !_bookingRulesPrivileged && _selectedCompetitionType?[key] == true;

  bool _isSuperuser = false;
  bool _isClubAdmin = false;
  bool _isSelector = false;
  bool _isFixtureCreator = false;
  bool _canWrite = false;

  bool _hasClubMembership = false;
  String? _mySexAtBirth;

  bool _loadingPermissions = true;

  bool _isAdmin = false;
  bool _isSuper = false;

  bool _canEditFixture = false;
  bool _canDeleteFixture = false;
  bool _canAssignCaptaincy = false;
  bool _canManageTeam = false;
  bool _canManageCompetitionBooking = false;
  String? _competitionPlayBy;
  bool _canViewTeam = false;

  bool _loading = true;
  String? _error;

  Map<String, dynamic>? _fixture;
  Map<String, dynamic>? _rescheduledToFixture;
  Map<String, dynamic>? _rescheduledFromFixture;

  bool _didChangeFixture = false;
  bool _repeatingFixture = false;
  bool _loadingReadiness = false;
  FixtureReadinessResult? _readiness;

  String? _myMemberProfileId;
  Map<String, dynamic>? _myTeamSelection;
  String? _myTeamSelectionStatus;
  bool _loadingMyTeamSelection = false;

  // Club Event attendance
  List<Map<String, dynamic>> _eventRsvps = [];
  bool _loadingEventRsvps = false;

  // Team name editing
  final TextEditingController _teamNameCtrl = TextEditingController();
  bool _savingTeamName = false;
  bool _teamNameLocked = true;

  // Team fixtures: allow choosing a team (else free-text fixture label)
  List<Map<String, dynamic>> _teams = [];
  String? _selectedTeamId;
  bool _savingTeam = false;
  String _dressCode = 'open';
  String _savedFixtureLabel = '';
  String _savedDressCode = 'open';
  String? _savedTeamId;
  bool _isTeamFixtureUi = false;

  static const Color _unsavedSaveButtonColor = Color(0xFF2E7D32);

  List<Map<String, dynamic>> _clubMembers = [];

  List<Map<String, dynamic>> _memberPreselectRinks = [];
  List<Map<String, dynamic>> _memberPreselectAssignments = [];

  final Map<String, bool> _markerRequiredByRinkId = {};
  final Map<String, bool> _markerRequestByRinkId = {};

  bool _refreshingDetails = false;
  int _detailsRefreshVersion = 0;
  bool _preselectDirty = false;
  bool _savingPreselect = false;
  bool _changingPreselectStructure = false;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _rinksSectionKey = GlobalKey();

  final _client = Supabase.instance.client;
  late final FixturesRepository _fixturesRepository;

  List<Map<String, dynamic>> _greenAreas = [];
  String? _greenAreaId;
  String? _orientation;

  Map<String, dynamic>? _selectedBookedRink;

  List<Map<String, dynamic>> _rinkAvailability = [];
  bool _loadingRinkAvailability = false;
  String? _rinkAvailabilityError;

  String? _currentTeamSelectionId() {
    final ts = _fixture?['ts'];

    if (ts is Map<String, dynamic>) {
      return ts['id']?.toString();
    }

    if (ts is List && ts.isNotEmpty) {
      final first = ts.first;
      if (first is Map<String, dynamic>) {
        return first['id']?.toString();
      }
    }

    return null;
  }

  final Map<String, String> _selectedHomeRinkByFixtureRinkId = {};

  Map<String, dynamic>? get _selectedCompetitionType {
    final ct = _fixture?['competition_type'];
    return ct is Map<String, dynamic> ? ct : null;
  }

  bool get _isEventStyleFixture =>
      _selectedCompetitionType?['uses_rinks'] == false;

  bool get _isCancelledFixture => _fixture?['cancelled_at'] != null;
  bool get _canModifyActiveFixture => _canWrite && !_isCancelledFixture;

  bool get _canManageEventAttendance =>
      _canWrite &&
      _isEventStyleFixture &&
      (_hasAdminFixtureAuthority || _isFixtureCaptain || _isFixtureViceCaptain);

  bool get _canEditFixtureInformation =>
      _canModifyActiveFixture &&
      (_isSuperuser ||
          _isClubAdmin ||
          _isAdmin ||
          _isSuper ||
          _isFixtureCaptain ||
          _isFixtureViceCaptain);

  bool get _canViewFixtureMaintenanceStatus {
    return _canWrite &&
        (_isSuperuser ||
            _isClubAdmin ||
            _isSelector ||
            _isFixtureCaptain ||
            _isFixtureViceCaptain ||
            _canManageTeam ||
            _canEditFixtureOperationalDetails);
  }

  String get _fixtureMessageSenderName {
    final role = _fixtureMessageSenderRole;
    return _currentMemberName.isEmpty ? role : '$_currentMemberName — $role';
  }

  String get _fixtureMessageSenderRole {
    if (_isEventStyleFixture) {
      if (_isFixtureCaptain) return 'Organiser';
      if (_isFixtureViceCaptain) return 'Deputy Organiser';
    }

    final labels = FixtureOfficialLabels.forFixture(_fixture ?? {});
    if (_isFixtureCaptain) return labels.captain;
    if (_isFixtureViceCaptain) return labels.vice;
    if (_isSelector) return 'Selector';
    if (_isClubAdmin) return 'Club Admin';
    if (_isSuperuser) return 'Superuser';
    return _isEventStyleFixture ? 'Club event organiser' : 'Club official';
  }

  String get _selectedCompetitionSelectionMode =>
      (_fixture?['participation_mode'] ??
              _selectedCompetitionType?['selection_mode'] ??
              '')
          .toString()
          .trim()
          .toLowerCase();

  bool get _selectedCompetitionIsInternal =>
      _selectedCompetitionType?['is_internal'] == true;

  bool get _canRescheduleMemberBooking =>
      !_isCancelledFixture &&
      (_canManageCompetitionBooking ||
          (_selectedCompetitionIsInternal &&
              _selectedCompetitionType?['bookable_by_members'] == true &&
              _selectedCompetitionType?['uses_rinks'] != false &&
              _selectedCompetitionSelectionMode == 'preselect' &&
              _canEditFixtureOperationalDetails));

  Future<void> _rescheduleMemberBooking() async {
    if (!_canRescheduleMemberBooking) return;
    if (_canManageCompetitionBooking) {
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              CompetitionFixtureManagementScreen(fixtureId: widget.fixtureId),
        ),
      );
      if (!mounted) return;
      if (changed == true) _didChangeFixture = true;
      await _refreshDetails();
    } else {
      // Move the same booking, without creating a cancelled predecessor.
      await _editStartTime();
    }
  }

  /// WORKFLOW (this replaces the old logic)
  bool get _usesSimpleBookingWorkflow => usesMemberFixtureWorkflow(
    _selectedCompetitionType,
    _selectedCompetitionSelectionMode,
  );

  bool get _isHome {
    return _fixture?['is_home'] == true;
  }

  String? get _homeVenueId {
    return _fixture?['venue_id']?.toString();
  }

  DateTime? get _startAtLocal {
    final raw = _fixture?['start_at']?.toString();
    if (raw == null || raw.isEmpty) return null;
    return parseClubTime(raw);
  }

  DateTime? get _endAtLocal {
    final raw = _fixture?['end_at']?.toString();
    if (raw == null || raw.isEmpty) {
      final start = _startAtLocal;
      return start == null ? null : start.add(const Duration(hours: 2));
    }
    return parseClubTime(raw);
  }

  bool get _hasAdminFixtureAuthority =>
      _canWrite &&
      (_isSuperuser || _isClubAdmin || _isSelector || _isFixtureCreator);

  bool get _canEditAdminFixtureDetails =>
      !_isCancelledFixture && _hasAdminFixtureAuthority;

  bool get _canRepeatFixture =>
      _canWrite && (_isSuperuser || _isClubAdmin || _isSuper || _isAdmin);

  bool get _canEditFixtureOperationalDetails {
    final isCancelled = _fixture?['cancelled_at'] != null;

    return _canWrite &&
        !isCancelled &&
        (_canEditAdminFixtureDetails ||
            _ownsFixture ||
            _isFixtureCaptain ||
            _isFixtureViceCaptain);
  }

  bool get _canMaintainMemberPreselectFixture {
    return _canModifyActiveFixture &&
        _usesSimpleBookingWorkflow &&
        (_canUseFullAdminTools || _canManageTeam || _isFixtureCaptain);
  }

  bool get _canViewMemberPreselectFixture {
    // Club members can follow every fixture; assignment grants no extra viewing
    // rights here. Editing remains guarded separately below.
    if (_usesSimpleBookingWorkflow && _canViewTeam) return true;
    if (!_usesSimpleBookingWorkflow) return false;

    if (_canMaintainMemberPreselectFixture ||
        (_isCancelledFixture &&
            _canWrite &&
            (_hasAdminFixtureAuthority ||
                _isFixtureCaptain ||
                _isFixtureViceCaptain)))
      return true;

    final myId = _currentMemberId ?? _myMemberProfileId;
    if (myId == null || myId.isEmpty) return false;

    for (final assignment in _memberPreselectAssignments) {
      final memberId = assignment['member_profile_id']?.toString();

      if (memberId == myId) {
        return true;
      }
    }

    return false;
  }

  bool get _isCurrentMemberNamedMarker {
    final myId = _currentMemberId ?? _myMemberProfileId;
    if (myId == null || myId.isEmpty) return false;

    return _memberPreselectAssignments.any(
      (assignment) =>
          assignment['position'] == 201 &&
          assignment['member_profile_id']?.toString() == myId,
    );
  }

  bool get _canMaintainFixtureRinks {
    final isCancelled = _fixture?['cancelled_at'] != null;

    if (isCancelled) return false;

    return _canWrite &&
        (_canEditAdminFixtureDetails ||
            _canEditFixtureOperationalDetails ||
            _canMaintainMemberPreselectFixture);
  }

  bool get _isFixtureCaptain {
    final captainId = _fixture?['captain_member_profile_id']?.toString();

    return _currentMemberId != null &&
        captainId != null &&
        captainId == _currentMemberId;
  }

  bool get _isFixtureViceCaptain {
    final viceCaptainId = _fixture?['vice_captain_member_profile_id']
        ?.toString();

    return _currentMemberId != null &&
        viceCaptainId != null &&
        viceCaptainId == _currentMemberId;
  }

  bool get _canUseFullAdminTools {
    return _canWrite && (_isSuper || _isAdmin);
  }

  bool _canSelectBookedRink(Map<String, dynamic> rink) {
    final bookedFixtureId = rink['booked_fixture_id']?.toString();

    debugPrint(
      'CAN SELECT BOOKED RINK: '
      'bookedFixtureId=$bookedFixtureId '
      'thisFixture=${widget.fixtureId} '
      'canAdmin=$_canEditAdminFixtureDetails '
      'canOps=$_canEditFixtureOperationalDetails',
    );

    if (bookedFixtureId == null || bookedFixtureId.isEmpty) {
      return false;
    }

    // Admin-level users can select/move any booked rink.
    if (_canEditAdminFixtureDetails) {
      return true;
    }

    // Captains / vice / operational editors can only select their own fixture's rinks.
    if (_canEditFixtureOperationalDetails) {
      return bookedFixtureId == widget.fixtureId;
    }

    return false;
  }

  bool _isEligibleForFixtureSection(Map<String, dynamic> fixture) {
    final section = (fixture['section'] ?? '').toString().trim().toLowerCase();

    if (section.isEmpty || section == 'mixed' || section == 'open') {
      return true;
    }

    final sex = (_mySexAtBirth ?? '').trim().toLowerCase();

    final isMale = sex == 'male' || sex == 'm';
    final isFemale = sex == 'female' || sex == 'f';

    if (section == 'mens' || section == 'men' || section == 'male') {
      return isMale;
    }

    if (section == 'ladies' || section == 'women' || section == 'female') {
      return isFemale;
    }

    return false;
  }

  bool _canSwapBookedRinks(
    Map<String, dynamic> selected,
    Map<String, dynamic> clicked,
  ) {
    final selectedFixtureId = selected['booked_fixture_id']?.toString();
    final clickedFixtureId = clicked['booked_fixture_id']?.toString();

    if (selectedFixtureId == null ||
        selectedFixtureId.isEmpty ||
        clickedFixtureId == null ||
        clickedFixtureId.isEmpty) {
      return false;
    }

    // Admin-level users can swap across fixtures.
    if (_canEditAdminFixtureDetails) {
      return true;
    }

    // Operational users can only swap within this fixture.
    if (_canEditFixtureOperationalDetails) {
      return selectedFixtureId == widget.fixtureId &&
          clickedFixtureId == widget.fixtureId;
    }

    return false;
  }

  bool _canUnassignBookedRink(Map<String, dynamic> rink) {
    if (!_canMaintainFixtureRinks) return false;

    final bookedFixtureId = rink['booked_fixture_id']?.toString();
    final isBookedByThisFixture =
        bookedFixtureId != null && bookedFixtureId == widget.fixtureId;

    // Admin / superuser: can unassign any booked rink
    if (_isAdmin || _isSuper) return true;

    // Captain / vice: only this fixture's rinks
    if ((_isFixtureCaptain || _isFixtureViceCaptain) && isBookedByThisFixture) {
      return true;
    }

    // Member pre-select maintainer: only this fixture's rinks
    if (_canMaintainMemberPreselectFixture && isBookedByThisFixture) {
      return true;
    }

    return false;
  }

  bool get _canRsvpToFixture {
    return _canModifyActiveFixture && _hasClubMembership;
  }

  bool get _canViewFixtureSettings {
    return _canWrite &&
        (_isSuperuser ||
            _isClubAdmin ||
            _isSelector ||
            _isFixtureCaptain ||
            _isFixtureViceCaptain);
  }

  bool get _canEditFixtureLabel =>
      !_isCancelledFixture && _canViewFixtureSettings;

  String _normaliseDressCode(dynamic value) {
    dynamic raw = value;
    if (value is List && value.isNotEmpty) raw = value.first;

    final code = (raw ?? '').toString().trim().toLowerCase();
    return const {'whites', 'greys', 'blacks', 'jackets'}.contains(code)
        ? code
        : 'open';
  }

  List<String> _dressCodeValue(String code) {
    return code == 'open' ? const <String>[] : <String>[code];
  }

  bool get _fixtureDetailsDirty {
    if (_loading) return false;
    final primaryDetailsChanged = _isTeamFixtureUi
        ? _selectedTeamId != _savedTeamId
        : _teamNameCtrl.text.trim() != _savedFixtureLabel;
    final dressCodeChanged = _normaliseDressCode(_dressCode) != _savedDressCode;

    return primaryDetailsChanged ||
        (_usesSimpleBookingWorkflow && dressCodeChanged);
  }

  Future<void> _saveFixtureDetails({bool includeDressCode = false}) async {
    if (_savingTeam || !_canEditFixtureLabel) return;
    var persistedLabel = _teamNameCtrl.text.trim();

    setState(() => _savingTeam = true);

    try {
      if (_isTeamFixtureUi) {
        if (_selectedTeamId == null) {
          throw Exception('Please select a team.');
        }

        final selectedTeam = _teams.firstWhere(
          (team) => team['id'].toString() == _selectedTeamId,
          orElse: () => <String, dynamic>{},
        );
        final selectedTeamName = (selectedTeam['name'] ?? '').toString().trim();
        persistedLabel = selectedTeamName;

        await _fixturesRepository.updateFixtureTeam(
          fixtureId: widget.fixtureId,
          teamId: _selectedTeamId,
          teamName: selectedTeamName.isEmpty ? null : selectedTeamName,
        );
      } else {
        final label = persistedLabel;
        final saved = Map<String, dynamic>.from(
          await _client.rpc(
                'save_fixture_label_safe',
                params: {
                  'p_fixture_id': widget.fixtureId,
                  'p_label': label,
                  'p_expected_label': _savedFixtureLabel,
                  'p_dress_code': includeDressCode
                      ? _dressCodeValue(_dressCode)
                      : null,
                },
              )
              as Map,
        );
        if (saved['id'] != widget.fixtureId ||
            (saved['team_name'] ?? '') != label) {
          throw StateError(
            'The fixture label was not saved. Please try again.',
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _didChangeFixture = true;
        _savedTeamId = _selectedTeamId;
        _savedFixtureLabel = persistedLabel;
        _fixture?['team_id'] = _selectedTeamId;
        _fixture?['team_name'] = _savedFixtureLabel;
        if (includeDressCode) {
          _savedDressCode = _normaliseDressCode(_dressCode);
          _fixture?['dress_code'] = _dressCodeValue(_dressCode);
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to save: $e')));
    } finally {
      if (mounted) setState(() => _savingTeam = false);
    }
  }

  bool get _canCancelFixture {
    final isCancelled = _fixture?['cancelled_at'] != null;

    return _showFixtureCancellationOptions &&
        _canWrite &&
        !isCancelled &&
        (_canEditAdminFixtureDetails ||
            _ownsFixture ||
            _isFixtureCaptain ||
            _isFixtureViceCaptain);
  }

  bool get _ownsFixture =>
      _client.auth.currentUser != null &&
      _fixture?['created_by_user_id'] == _client.auth.currentUser!.id;

  bool get _canRescheduleFixture {
    final isCancelled = _fixture?['cancelled_at'] != null;
    final replacementId = _fixture?['rescheduled_to_fixture_id']?.toString();

    return _showFixtureCancellationOptions &&
        _canWrite &&
        isCancelled &&
        (replacementId == null || replacementId.isEmpty) &&
        (_isClubAdmin || _isSuperuser || _isAdmin || _isSuper || _ownsFixture);
  }

  bool get _canCancelAndRescheduleFixture {
    final isCancelled = _fixture?['cancelled_at'] != null;

    return _canWrite &&
        !isCancelled &&
        (_isClubAdmin || _isSuperuser || _isAdmin || _isSuper || _ownsFixture);
  }

  void _handleRinkTap(Map<String, dynamic> rink) {
    if (_preselectDirty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Save the player, opponent and marker changes before changing rink bookings.',
          ),
        ),
      );
      return;
    }

    final rinkLabel =
        (rink['rink_label'] ?? rink['label'] ?? rink['name'] ?? '').toString();

    final isBooked = rink['is_booked'] == true;

    debugPrint(
      'DETAIL RINK TAP label=$rinkLabel isBooked=$isBooked '
      'admin=$_canEditAdminFixtureDetails ops=$_canEditFixtureOperationalDetails '
      'selectedBooked=${_selectedBookedRink != null}',
    );

    if (rinkLabel.isEmpty) return;

    if (isBooked) {
      if (!_canSelectBookedRink(rink)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You cannot move this rink booking.')),
        );
        return;
      }

      final selectedLabel =
          (_selectedBookedRink?['rink_label'] ??
                  _selectedBookedRink?['label'] ??
                  _selectedBookedRink?['name'] ??
                  '')
              .toString();

      if (selectedLabel == rinkLabel) {
        setState(() {
          _selectedBookedRink = null;
        });
        return;
      }

      if (_selectedBookedRink != null) {
        if (!_canSwapBookedRinks(_selectedBookedRink!, rink)) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('You can only swap rinks within your own fixture.'),
            ),
          );
          return;
        }

        _swapBookedRinks(_selectedBookedRink!, rink);
        return;
      }

      setState(() {
        _selectedBookedRink = rink;
      });
      return;
    }

    if (_selectedBookedRink != null) {
      _moveBookedRinkToFreeRink(_selectedBookedRink!, rinkLabel);
      return;
    }

    _toggleHomeRinkSelection(rinkLabel);
  }

  double? _anchorTop(GlobalKey key) {
    final anchorContext = key.currentContext;
    if (anchorContext == null) return null;

    final renderObject = anchorContext.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.attached) return null;

    return renderObject.localToGlobal(Offset.zero).dy;
  }

  Future<void> _refreshKeepingAnchor({
    required GlobalKey anchorKey,
    required Future<void> Function() refresh,
  }) async {
    final beforeTop = _anchorTop(anchorKey);

    await refresh();

    if (!mounted) return;

    // Wait until every setState triggered by the refresh has completed layout.
    await WidgetsBinding.instance.endOfFrame;

    if (!mounted || !_scrollController.hasClients || beforeTop == null) return;

    final afterTop = _anchorTop(anchorKey);
    if (afterTop == null) return;

    final correction = afterTop - beforeTop;
    if (correction.abs() < 0.5) return;

    final position = _scrollController.position;
    final target = (_scrollController.offset + correction).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );

    _scrollController.jumpTo(target);
  }

  Future<void> _moveBookedRinkToFreeRink(
    Map<String, dynamic> booked,
    String newRinkLabel,
  ) async {
    if (!_canSelectBookedRink(booked)) return;

    final oldLabel =
        (booked['rink_label'] ?? booked['label'] ?? booked['name'] ?? '')
            .toString();

    final fixtureRinkId = booked['fixture_rink_id']?.toString();

    if (fixtureRinkId == null || fixtureRinkId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot move this booking. Missing fixture rink id.'),
        ),
      );
      return;
    }

    try {
      await Supabase.instance.client
          .from('fixture_rinks')
          .update({'home_rink_label': newRinkLabel})
          .eq('id', fixtureRinkId);

      setState(() {
        _selectedBookedRink = null;
        for (final rink in _memberPreselectRinks) {
          if (rink['id']?.toString() == fixtureRinkId) {
            rink['home_rink_label'] = newRinkLabel;
            break;
          }
        }
      });

      await _loadRinkAvailability(showLoading: false);
      if (!_isEventStyleFixture) {
        await _loadFixtureReadiness();
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Moved $oldLabel to $newRinkLabel')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Move failed: $e')));
    }
  }

  Future<void> _swapBookedRinks(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) async {
    if (!_canSwapBookedRinks(a, b)) return;

    final aId = a['fixture_rink_id']?.toString();
    final bId = b['fixture_rink_id']?.toString();

    final aLabel = (a['rink_label'] ?? a['label'] ?? a['name'] ?? '')
        .toString();
    final bLabel = (b['rink_label'] ?? b['label'] ?? b['name'] ?? '')
        .toString();

    if (aId == null || aId.isEmpty || bId == null || bId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot swap. Missing fixture rink id.')),
      );
      return;
    }

    try {
      await Supabase.instance.client.rpc(
        'swap_fixture_rink_labels',
        params: {'p_a_fixture_rink_id': aId, 'p_b_fixture_rink_id': bId},
      );

      setState(() {
        _selectedBookedRink = null;
        for (final rink in _memberPreselectRinks) {
          final id = rink['id']?.toString();
          if (id == aId) {
            rink['home_rink_label'] = bLabel;
          } else if (id == bId) {
            rink['home_rink_label'] = aLabel;
          }
        }
      });

      await _loadRinkAvailability(showLoading: false);
      if (!_isEventStyleFixture) {
        await _loadFixtureReadiness();
      }

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Swapped $aLabel with $bLabel')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Swap failed: $e')));
    }
  }

  Map<String, dynamic>? get _fixtureVenueForActions =>
      VenueActionsService.fixtureVenue(_fixture);

  String get _fixtureVenueHeading {
    if (_isEventStyleFixture) return 'Event venue';
    return _isHome ? 'Home venue' : 'Away venue';
  }

  Widget _buildFixtureVenueCard() {
    final venue = _fixtureVenueForActions;

    if (venue == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.location_off_outlined),
          title: Text(_fixtureVenueHeading),
          subtitle: const Text('No venue has been set for this fixture.'),
        ),
      );
    }

    final name = VenueActionsService.text(venue['name']);
    final address = VenueActionsService.address(venue);
    final contactName = VenueActionsService.text(venue['contact_name']);
    final phone = VenueActionsService.phone(venue);
    final email = VenueActionsService.email(venue);

    final hasWebsite = VenueActionsService.hasWebsite(venue);
    final hasMaps = VenueActionsService.hasGoogleMapsListing(venue);
    final canNavigate = VenueActionsService.canNavigate(venue);
    final canCopyAddress = VenueActionsService.hasAddress(venue);
    final canShare = VenueActionsService.hasShareableDetails(venue);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fixtureVenueHeading,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        name.isEmpty ? 'Unnamed venue' : name,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (address.isNotEmpty) ...[
              const SizedBox(height: 10),
              SelectableText(address),
            ],
            if (contactName.isNotEmpty ||
                phone.isNotEmpty ||
                email.isNotEmpty) ...[
              const SizedBox(height: 10),
              if (contactName.isNotEmpty) SelectableText(contactName),
              if (phone.isNotEmpty) SelectableText(phone),
              if (email.isNotEmpty) SelectableText(email),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (hasWebsite)
                  OutlinedButton.icon(
                    onPressed: () => VenueActionsService.openWebsite(
                      context: context,
                      venue: venue,
                    ),
                    icon: const Icon(Icons.language),
                    label: const Text('Website'),
                  ),
                if (hasMaps)
                  OutlinedButton.icon(
                    onPressed: () => VenueActionsService.openGoogleMapsListing(
                      context: context,
                      venue: venue,
                    ),
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Google Maps'),
                  ),
                FilledButton.icon(
                  onPressed: canNavigate
                      ? () => VenueActionsService.navigate(
                          context: context,
                          venue: venue,
                        )
                      : null,
                  icon: const Icon(Icons.directions),
                  label: const Text('Navigate'),
                ),
                if (phone.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => VenueActionsService.call(
                      context: context,
                      venue: venue,
                    ),
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Call'),
                  ),
                if (email.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => VenueActionsService.sendEmail(
                      context: context,
                      venue: venue,
                    ),
                    icon: const Icon(Icons.email_outlined),
                    label: const Text('Email'),
                  ),
                if (canCopyAddress)
                  OutlinedButton.icon(
                    onPressed: () => VenueActionsService.copyAddress(
                      context: context,
                      venue: venue,
                    ),
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Copy address'),
                  ),
                if (canShare)
                  OutlinedButton.icon(
                    onPressed: () => VenueActionsService.shareVenue(
                      context: context,
                      venue: venue,
                    ),
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadGreenAreas() async {
    if (_isEventStyleFixture) {
      if (!mounted) return;
      setState(() {
        _greenAreas = [];
        _greenAreaId = null;
        _orientation = null;
        _rinkAvailability = [];
        _rinkAvailabilityError = null;
      });
      return;
    }

    debugPrint(
      'GREEN LOAD DETAILS: '
      'isHome=$_isHome '
      'homeVenueId=$_homeVenueId '
      'venue=${_fixture?['venue_id']} '
      'opponentVenue=${_fixture?['opponent_venue_id']} '
      'fixture=${_fixture?['id']}',
    );

    if (!_isHome || _homeVenueId == null) {
      if (!mounted) return;
      setState(() {
        _greenAreas = [];
        _greenAreaId = null;
        _orientation = null;
      });
      return;
    }

    final greens = await _client
        .from('green_areas')
        .select(
          'id, name, venue_id, discipline, orientation_mode, allowed_orientations',
        )
        .eq('venue_id', _homeVenueId!)
        .order('name');

    final loadedGreens = List<Map<String, dynamic>>.from(greens);

    if (!mounted) return;

    setState(() {
      _greenAreas = loadedGreens;

      // Prefer fixture green_area_id if it exists, otherwise default first green.
      final fixtureGreenId = _fixture?['green_area_id']?.toString();

      if (fixtureGreenId != null &&
          loadedGreens.any((g) => g['id'].toString() == fixtureGreenId)) {
        _greenAreaId = fixtureGreenId;
      } else {
        _greenAreaId = loadedGreens.isNotEmpty
            ? loadedGreens.first['id'].toString()
            : null;
      }

      _syncOrientationToSelectedGreen();
    });

    await _loadRinkAvailability();
  }

  void _syncOrientationToSelectedGreen() {
    if (_greenAreaId == null) {
      _orientation = null;
      return;
    }

    final matches = _greenAreas
        .where((g) => g['id'].toString() == _greenAreaId)
        .toList();

    if (matches.isEmpty) {
      _orientation = null;
      return;
    }

    final green = matches.first;
    final allowed = green['allowed_orientations'];

    if (allowed is List && allowed.isNotEmpty) {
      _orientation = allowed.first.toString();
    } else {
      _orientation = null;
    }
  }

  Future<void> _enqueueFixtureSelectedNotification({
    required String memberProfileId,
    required String fixtureRinkId,
    required int position,
  }) async {
    final rink = _memberPreselectRinks.firstWhere(
      (r) => r['id'].toString() == fixtureRinkId,
      orElse: () => <String, dynamic>{},
    );

    final teamNo = rink['fixture_rink_no']?.toString();
    final homeRinkLabel = (rink['home_rink_label'] ?? '').toString();
    final playersPerRink = rink['players_per_rink']?.toString();
    final roleLabel = position == 201
        ? 'marker'
        : position >= 100
        ? 'opponent'
        : 'player';

    await _client.from('notification_queue').insert({
      'event_type': 'fixture_selected',
      'member_profile_id': _currentMemberId ?? memberProfileId,
      'target_member_profile_id': memberProfileId,
      'fixture_id': widget.fixtureId,
      'team_selection_id': await _teamSelectionIdForFixture(),
      'payload': {
        'fixture_label': fixtureTitleUnified(
          _fixture!,
          myClubName: (_fixture?['opponent_venue']?['name'] ?? '').toString(),
        ),
        'start_at': _fixture?['start_at']?.toString(),
        'fixture_rink_id': fixtureRinkId,
        'team_no': teamNo,
        'home_rink_label': homeRinkLabel,
        'players_per_rink': playersPerRink,
        'position': position,
        'role': roleLabel,
      },
      'status': 'pending',
    });
  }

  Future<void> _showSaveErrorDialog(String message) async {
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _isEventStyleFixture
              ? 'Event update not allowed'
              : 'Selection not allowed',
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic>? _existingAssignmentForMember({
    required String memberProfileId,
    required String fixtureRinkId,
    required int position,
  }) {
    for (final a in _memberPreselectAssignments) {
      final existingMemberId = a['member_profile_id']?.toString();
      final existingRinkId = a['fixture_rink_id']?.toString();
      final existingPosition = a['position'];

      if (existingMemberId == memberProfileId &&
          !(existingRinkId == fixtureRinkId && existingPosition == position)) {
        return a;
      }
    }

    return null;
  }

  Map<String, dynamic>? _clubMemberById(String memberProfileId) {
    for (final member in _clubMembers) {
      if (member['id']?.toString() == memberProfileId) {
        return member;
      }
    }
    return null;
  }

  void _setDraftPreselectAssignment({
    required String fixtureRinkId,
    required int position,
    String? memberProfileId,
    String? displayName,
  }) {
    final trimmedName = displayName?.trim();
    final existing = _assignmentFor(
      fixtureRinkId: fixtureRinkId,
      position: position,
    );

    if (memberProfileId != null && memberProfileId.isNotEmpty) {
      final duplicate = _existingAssignmentForMember(
        memberProfileId: memberProfileId,
        fixtureRinkId: fixtureRinkId,
        position: position,
      );

      if (duplicate != null) {
        _showSaveErrorDialog(
          'This member has already been selected elsewhere in this fixture. Please choose a different member.',
        );
        return;
      }
    }

    final oldMemberId = existing?['member_profile_id']?.toString();
    final oldDisplayName = existing?['display_name']?.toString().trim();

    final unchanged =
        oldMemberId == memberProfileId &&
        (oldDisplayName ?? '') == (trimmedName ?? '');

    if (unchanged) return;

    setState(() {
      _memberPreselectAssignments.removeWhere(
        (assignment) =>
            assignment['fixture_rink_id']?.toString() == fixtureRinkId &&
            assignment['position'] == position,
      );

      if ((memberProfileId != null && memberProfileId.isNotEmpty) ||
          (trimmedName != null && trimmedName.isNotEmpty)) {
        final member = memberProfileId == null
            ? null
            : _clubMemberById(memberProfileId);

        final captainId = _fixture?['captain_member_profile_id']?.toString();

        dynamic acceptance;
        if (memberProfileId == null) {
          acceptance = null;
        } else if (memberProfileId == captainId) {
          acceptance = 'accepted';
        } else if (existing != null &&
            existing['member_profile_id']?.toString() == memberProfileId) {
          acceptance = existing['acceptance'];
        } else {
          acceptance = 'pending';
        }

        _memberPreselectAssignments.add({
          'fixture_rink_id': fixtureRinkId,
          'position': position,
          'member_profile_id': memberProfileId,
          'display_name': trimmedName,
          'member': member,
          'acceptance': acceptance,
        });
      }

      if (position == 201 &&
          memberProfileId != null &&
          memberProfileId.isNotEmpty) {
        _markerRequiredByRinkId[fixtureRinkId] = true;
        _markerRequestByRinkId[fixtureRinkId] = false;
      }

      _preselectDirty = true;
    });
  }

  void _clearDraftPreselectAssignment({
    required String fixtureRinkId,
    required int position,
  }) {
    final existing = _assignmentFor(
      fixtureRinkId: fixtureRinkId,
      position: position,
    );

    if (existing == null) return;

    setState(() {
      _memberPreselectAssignments.removeWhere(
        (assignment) =>
            assignment['fixture_rink_id']?.toString() == fixtureRinkId &&
            assignment['position'] == position,
      );
      _preselectDirty = true;
    });
  }

  Future<void> _editExternalPreselectSlot({
    required String fixtureRinkId,
    required int position,
    required String title,
    required String roleLabel,
  }) async {
    final existing = _assignmentFor(
      fixtureRinkId: fixtureRinkId,
      position: position,
    );

    final value = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => ExternalPreselectNameDialog(
        title: title,
        roleLabel: roleLabel,
        initialName: (existing?['display_name'] ?? '').toString(),
        canClear: existing != null,
      ),
    );

    if (!mounted || value == null) return;

    if (value.trim().isEmpty) {
      _clearDraftPreselectAssignment(
        fixtureRinkId: fixtureRinkId,
        position: position,
      );
      return;
    }

    _setDraftPreselectAssignment(
      fixtureRinkId: fixtureRinkId,
      position: position,
      displayName: value,
    );
  }

  Future<void> _editOpponentPreselectSlot({
    required BuildContext context,
    required String fixtureRinkId,
    required int position,
    required int opponentNo,
  }) async {
    final assignment = _assignmentFor(
      fixtureRinkId: fixtureRinkId,
      position: position,
    );

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.person_search),
                title: const Text('Select club member'),
                onTap: () => Navigator.pop(sheetContext, 'member'),
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Enter external opponent name'),
                onTap: () => Navigator.pop(sheetContext, 'external'),
              ),
              if (assignment != null)
                ListTile(
                  leading: const Icon(Icons.clear),
                  title: const Text('Clear opponent'),
                  onTap: () => Navigator.pop(sheetContext, 'clear'),
                ),
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('Cancel'),
                onTap: () => Navigator.pop(sheetContext),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || action == null) return;

    switch (action) {
      case 'member':
        await _selectMemberPreselectSlot(
          context: context,
          fixtureRinkId: fixtureRinkId,
          position: position,
          pickerTitle: 'Select Opponent $opponentNo',
          useFixtureSection: true,
        );
        break;

      case 'external':
        await _editExternalPreselectSlot(
          fixtureRinkId: fixtureRinkId,
          position: position,
          title: 'Opponent $opponentNo',
          roleLabel: 'Opponent',
        );
        break;

      case 'clear':
        _clearDraftPreselectAssignment(
          fixtureRinkId: fixtureRinkId,
          position: position,
        );
        break;
    }
  }

  Future<void> _editPlayerPreselectSlot({
    required BuildContext context,
    required String fixtureRinkId,
    required int position,
    required int playerNo,
  }) async {
    final assignment = _assignmentFor(
      fixtureRinkId: fixtureRinkId,
      position: position,
    );
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_search),
              title: const Text('Select club member'),
              onTap: () => Navigator.pop(sheetContext, 'member'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Enter external player name'),
              onTap: () => Navigator.pop(sheetContext, 'external'),
            ),
            if (assignment != null)
              ListTile(
                leading: const Icon(Icons.clear),
                title: const Text('Clear player'),
                onTap: () => Navigator.pop(sheetContext, 'clear'),
              ),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Cancel'),
              onTap: () => Navigator.pop(sheetContext),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;

    if (action == 'member') {
      await _selectMemberPreselectSlot(
        context: context,
        fixtureRinkId: fixtureRinkId,
        position: position,
        pickerTitle: 'Select Player $playerNo',
        useFixtureSection: true,
      );
    } else if (action == 'external') {
      await _editExternalPreselectSlot(
        fixtureRinkId: fixtureRinkId,
        position: position,
        title: 'Player $playerNo',
        roleLabel: 'Player',
      );
    } else if (action == 'clear') {
      _clearDraftPreselectAssignment(
        fixtureRinkId: fixtureRinkId,
        position: position,
      );
    }
  }

  List<Map<String, dynamic>> _buildPreselectSavePayload() {
    final payload = <Map<String, dynamic>>[];

    for (final rink in _memberPreselectRinks) {
      final rinkId = rink['id'].toString();
      final playersPerRink =
          int.tryParse((rink['players_per_rink'] ?? '1').toString()) ?? 1;

      for (var position = 1; position <= playersPerRink; position++) {
        final assignment = _assignmentFor(
          fixtureRinkId: rinkId,
          position: position,
        );

        if (assignment != null) {
          payload.add({
            'fixture_rink_id': rinkId,
            'position': position,
            if (assignment['member_profile_id'] != null)
              'member_profile_id': assignment['member_profile_id'],
            if ((assignment['display_name'] ?? '').toString().trim().isNotEmpty)
              'display_name': assignment['display_name'].toString().trim(),
          });
        }
      }

      for (var opponentNo = 1; opponentNo <= playersPerRink; opponentNo++) {
        final position = 100 + opponentNo;
        final assignment = _assignmentFor(
          fixtureRinkId: rinkId,
          position: position,
        );

        if (assignment != null) {
          final memberId = assignment['member_profile_id']?.toString();
          final displayName = assignment['display_name']?.toString().trim();

          payload.add({
            'fixture_rink_id': rinkId,
            'position': position,
            if (memberId != null && memberId.isNotEmpty)
              'member_profile_id': memberId,
            if (displayName != null && displayName.isNotEmpty)
              'display_name': displayName,
          });
        }
      }

      final markerAssignment = _assignmentFor(
        fixtureRinkId: rinkId,
        position: 201,
      );

      final markerRequired = _markerRequiredByRinkId[rinkId] == true;
      final requestMarker = _markerRequestByRinkId[rinkId] == true;
      final markerMemberId = markerAssignment?['member_profile_id']?.toString();

      if ((markerMemberId != null && markerMemberId.isNotEmpty) ||
          markerRequired ||
          requestMarker) {
        payload.add({
          'fixture_rink_id': rinkId,
          'position': 201,
          if (markerMemberId != null && markerMemberId.isNotEmpty)
            'member_profile_id': markerMemberId,
          'marker_required': markerRequired,
          'request_marker':
              requestMarker &&
              (markerMemberId == null || markerMemberId.isEmpty),
        });
      }
    }

    return payload;
  }

  Future<String?> _queueOpenMarkerRequestCommunications() async {
    try {
      debugPrint('MARKER REQUEST RPC START: fixture=${widget.fixtureId}');

      final rawResult = await _client.rpc(
        'queue_open_marker_request_communications',
        params: {'p_fixture_id': widget.fixtureId},
      );

      debugPrint('MARKER REQUEST RPC RESULT: $rawResult');

      final result = rawResult is Map
          ? Map<String, dynamic>.from(rawResult)
          : <String, dynamic>{};

      int asInt(dynamic value) {
        if (value is int) return value;
        return int.tryParse((value ?? '0').toString()) ?? 0;
      }

      final openRequestCount = asInt(result['open_request_count']);
      final volunteerCount = asInt(result['active_marker_volunteer_count']);
      final queuedCount = asInt(result['communications_queued']);

      debugPrint(
        'MARKER REQUEST COMMUNICATIONS: '
        'open=$openRequestCount '
        'volunteers=$volunteerCount '
        'queued=$queuedCount',
      );

      if (openRequestCount > 0 && volunteerCount == 0) {
        return 'The marker request was saved, but there are no active marker '
            'volunteers registered for this club.';
      }

      return null;
    } catch (e) {
      debugPrint('Marker request communications could not be queued: $e');

      return 'The marker request was saved, but its volunteer notifications '
          'could not be queued. The Communications Control Centre can identify '
          'and repair this.';
    }
  }

  Future<String?> _queuePreselectChangeNotifications(
    Map<String, dynamic> result,
  ) async {
    final memberIds = <String>{};

    void collect(dynamic raw) {
      if (raw is! List) return;
      for (final item in raw) {
        if (item is! Map) continue;
        final memberId = item['member_profile_id']?.toString();
        if (memberId != null && memberId.isNotEmpty) {
          memberIds.add(memberId);
        }
      }
    }

    collect(result['added']);
    collect(result['role_changed']);

    if (memberIds.isEmpty) return null;

    final failures = <String>[];

    for (final memberId in memberIds) {
      Map<String, dynamic>? assignment;

      for (final item in _memberPreselectAssignments) {
        if (item['member_profile_id']?.toString() == memberId) {
          assignment = item;
          break;
        }
      }

      if (assignment == null) continue;

      try {
        await _enqueueFixtureSelectedNotification(
          memberProfileId: memberId,
          fixtureRinkId: assignment['fixture_rink_id'].toString(),
          position: assignment['position'] as int,
        );
      } catch (e) {
        failures.add(memberId);
        debugPrint(
          'PRESELECT SAVE: state saved but selection notification failed '
          'for $memberId: $e',
        );
      }
    }

    if (failures.isEmpty) return null;

    return 'The selection was saved, but ${failures.length} communication'
        '${failures.length == 1 ? '' : 's'} could not be queued. '
        'The Communications Control Centre can identify and repair them.';
  }

  Future<void> _savePreselectState() async {
    if (!_canWrite || _savingPreselect || !_preselectDirty) return;

    final payload = _buildPreselectSavePayload();

    setState(() => _savingPreselect = true);

    Map<String, dynamic> result;

    // The RPC is the authoritative save. Do not mix a later refresh or
    // communications failure up with the database transaction itself.
    try {
      debugPrint('PRESELECT SAVE payload=$payload');

      final rawResult = await _client.rpc(
        'save_preselect_fixture_state',
        params: {'p_fixture_id': widget.fixtureId, 'p_assignments': payload},
      );

      debugPrint('PRESELECT SAVE result=$rawResult');

      result = rawResult is Map
          ? Map<String, dynamic>.from(rawResult)
          : <String, dynamic>{};
    } catch (e) {
      if (!mounted) return;

      setState(() => _savingPreselect = false);

      await _showSaveErrorDialog(
        e is PostgrestException && e.message.isNotEmpty
            ? e.message
            : e.toString(),
      );
      return;
    }

    if (!mounted) return;

    // The transaction has committed at this point. Clear the dirty state
    // immediately so the screen never claims that successfully saved data is
    // still unsaved merely because a later refresh or notification failed.
    setState(() {
      _preselectDirty = false;
      _didChangeFixture = true;
    });

    final warnings = <String>[];

    // Communications are now reconciled atomically by
    // save_preselect_fixture_state. Flutter must not create or repair
    // communication rows after the save has committed.
    final communications = result['communications'];
    debugPrint('PRESELECT SAVE communications=$communications');

    try {
      final postPublishResult = await _client.rpc(
        'process_fixture_post_publish_communications',
        params: {
          'p_fixture_id': widget.fixtureId,
          'p_changed_by_member_profile_id': _currentMemberId,
        },
      );

      debugPrint(
        'PRESELECT SAVE post-publish communications=$postPublishResult',
      );

      final attachmentResult = await FixtureCommunicationsService(
        _client,
      ).rebuildTeamSheetAttachmentForFixture(fixtureId: widget.fixtureId);
      debugPrint(
        'PRESELECT SAVE: revision ${attachmentResult.compositionVersion} '
        'attached to ${attachmentResult.notificationRowsUpdated} queued '
        'row(s) and ${attachmentResult.emailRowsUpdated} unsent email row(s)',
      );
    } catch (e) {
      debugPrint('PRESELECT SAVE: post-publish communications sync failed: $e');

      warnings.add(
        'The selection was saved, but fixture communications could not be '
        'fully checked. They will be picked up by the communications process.',
      );
    }

    try {
      await _loadMemberPreselectData();
      await _loadMyTeamSelection();
      await _loadFixtureReadiness();
    } catch (e) {
      debugPrint('PRESELECT SAVE: state saved but refresh failed: $e');
      warnings.add(
        'The selection was saved, but this screen could not refresh fully. '
        'Reopen the fixture to reload the saved state.',
      );
    }

    if (!mounted) return;

    setState(() => _savingPreselect = false);

    if (warnings.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Selection saved'),
          content: Text(warnings.join('\n\n')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pre-Select fixture saved.')),
      );
    }
  }

  Future<void> _loadClubMembers() async {
    final clubId = _fixture?['club_id']?.toString();
    if (clubId == null || clubId.isEmpty) return;

    final rows = await _client
        .from('club_memberships')
        .select('''
          member_profile:member_profiles(
            id,
            first_name,
            last_name,
            display_name,
            email_address
          )
        ''')
        .eq('club_id', clubId)
        .eq('is_active', true);

    final members = <Map<String, dynamic>>[];

    for (final row in rows) {
      final profile = row['member_profile'];
      if (profile is Map<String, dynamic>) {
        members.add(profile);
      }
    }

    members.sort((a, b) => _memberLabel(a).compareTo(_memberLabel(b)));

    _clubMembers = members;
  }

  Future<void> _loadMyMemberProfileId() async {
    try {
      final id = await Supabase.instance.client.rpc('my_member_profile_id');
      if (!mounted) return;
      setState(() {
        _myMemberProfileId = id?.toString();
      });
    } catch (_) {
      // ignore for now
    }
  }

  Future<void> _loadMyTeamSelection() async {
    try {
      setState(() => _loadingMyTeamSelection = true);

      final client = Supabase.instance.client;
      final myId = (await client.rpc('my_member_profile_id')).toString();
      final teamSelectionId = _currentTeamSelectionId();

      if (teamSelectionId == null) {
        if (!mounted) return;
        setState(() {
          _myTeamSelection = null;
          _myTeamSelectionStatus = null;
          _loadingMyTeamSelection = false;
        });
        return;
      }

      final row = await client
          .from('team_selection_members')
          .select(
            'id, team_selection_id, member_profile_id, role, acceptance, responded_at, created_at',
          )
          .eq('team_selection_id', teamSelectionId)
          .eq('member_profile_id', myId)
          .eq('is_selected', true)
          .maybeSingle();

      if (!mounted) return;

      setState(() {
        _myTeamSelection = row == null ? null : Map<String, dynamic>.from(row);
        _myTeamSelectionStatus = row?['acceptance']?.toString();
        _loadingMyTeamSelection = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _myTeamSelection = null;
        _myTeamSelectionStatus = null;
        _loadingMyTeamSelection = false;
      });
    }
  }

  Future<void> _loadMemberPreselectData() async {
    final rinks = await _client
        .from('fixture_rinks')
        .select(
          'id, fixture_rink_no, players_per_rink, home_rink_label, marker_required',
        )
        .eq('fixture_id', widget.fixtureId)
        .order('fixture_rink_no');

    final rinkRows = List<Map<String, dynamic>>.from(rinks);
    final rinkIds = rinkRows.map((r) => r['id'].toString()).toList();

    if (rinkIds.isEmpty) {
      if (!mounted) return;

      setState(() {
        _memberPreselectRinks = [];
        _memberPreselectAssignments = [];
        _markerRequiredByRinkId.clear();
        _markerRequestByRinkId.clear();
        _preselectDirty = false;
      });

      return;
    }

    final assignments = await _client
        .from('fixture_rink_assignments')
        .select('''
          fixture_rink_id,
          member_profile_id,
          display_name,
          position,
          member:member_profiles(
            id,
            first_name,
            last_name,
            display_name
          )
        ''')
        .inFilter('fixture_rink_id', rinkIds);

    final assignmentRows = List<Map<String, dynamic>>.from(assignments);

    final namedMarkerRinkIds = assignmentRows
        .where((row) {
          final position = int.tryParse((row['position'] ?? '').toString());

          final memberId = row['member_profile_id']?.toString();

          return position == 201 && memberId != null && memberId.isNotEmpty;
        })
        .map((row) => row['fixture_rink_id']?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();

    final openMarkerRequests = await _client
        .from('fixture_marker_requests')
        .select('fixture_rink_id')
        .inFilter('fixture_rink_id', rinkIds)
        .eq('status', 'open');

    final requestedRinkIds = List<Map<String, dynamic>>.from(openMarkerRequests)
        .map((row) => row['fixture_rink_id']?.toString())
        .whereType<String>()
        .toSet();

    final selection = await _client
        .from('team_selections')
        .select('id')
        .eq('fixture_id', widget.fixtureId)
        .maybeSingle();

    final acceptanceByMemberId = <String, String>{};

    if (selection != null) {
      final teamSelectionId = selection['id'].toString();

      final selectionRows = await _client
          .from('team_selection_members')
          .select('member_profile_id, role, acceptance, is_selected')
          .eq('team_selection_id', teamSelectionId)
          .eq('is_selected', true);

      for (final row in List<Map<String, dynamic>>.from(selectionRows)) {
        final memberId = row['member_profile_id']?.toString();
        final acceptance = row['acceptance']?.toString();

        if (memberId != null && memberId.isNotEmpty && acceptance != null) {
          acceptanceByMemberId[memberId] = acceptance;
        }
      }
    }

    for (final row in assignmentRows) {
      final memberId = row['member_profile_id']?.toString();

      row['acceptance'] = memberId == null
          ? null
          : acceptanceByMemberId[memberId];
    }

    if (!mounted) return;

    setState(() {
      _memberPreselectRinks = rinkRows;
      _memberPreselectAssignments = assignmentRows;

      debugPrint(
        'MARKER LOAD fixture=${widget.fixtureId} '
        'rinks=${rinkRows.map((r) => {'id': r['id'], 'team': r['fixture_rink_no'], 'required': r['marker_required']}).toList()} '
        'openRequests=$requestedRinkIds '
        'namedMarkers=$namedMarkerRinkIds',
      );

      _markerRequiredByRinkId
        ..clear()
        ..addEntries(
          rinkRows.map((rink) {
            final rinkId = rink['id'].toString();

            return MapEntry(
              rinkId,
              rink['marker_required'] == true ||
                  requestedRinkIds.contains(rinkId) ||
                  namedMarkerRinkIds.contains(rinkId),
            );
          }),
        );

      _markerRequestByRinkId
        ..clear()
        ..addEntries(
          rinkRows.map(
            (rink) => MapEntry(
              rink['id'].toString(),
              requestedRinkIds.contains(rink['id'].toString()),
            ),
          ),
        );

      _preselectDirty = false;
    });
  }

  Future<void> _loadTeamNameLocked() async {
    final client = Supabase.instance.client;

    // 1) Any RSVPs for this fixture?
    final rsvps = await client
        .from('fixture_rsvps')
        .select('id')
        .eq('fixture_id', widget.fixtureId);

    // 2) Any rink assignments for this fixture?
    final rinkAssignments = await client
        .from('fixture_rink_assignments')
        .select('id')
        .eq('fixture_id', widget.fixtureId);

    final locked =
        (rsvps as List).isNotEmpty || (rinkAssignments as List).isNotEmpty;

    if (!mounted) return;
    setState(() => _teamNameLocked = locked);
  }

  Future<void> _loadUserPermissions() async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;

    if (user == null) {
      throw Exception('No logged-in user');
    }

    final myProfileId = (await supabase.rpc('my_member_profile_id')).toString();

    debugPrint('PROFILE RAW myProfileId = $myProfileId');
    debugPrint('FIXTURE club_id = ${_fixture?['club_id']}');
    debugPrint('FIXTURE captain = ${_fixture?['captain_member_profile_id']}');
    debugPrint(
      'FIXTURE vice    = ${_fixture?['vice_captain_member_profile_id']}',
    );

    final profile = await supabase
        .from('member_profiles')
        .select('sex_at_birth, display_name, first_name, last_name')
        .eq('id', myProfileId)
        .maybeSingle();

    _mySexAtBirth = profile?['sex_at_birth']?.toString().trim().toLowerCase();
    final displayName = (profile?['display_name'] ?? '').toString().trim();
    final fullName = [profile?['first_name'], profile?['last_name']]
        .map((value) => (value ?? '').toString().trim())
        .where((value) => value.isNotEmpty)
        .join(' ');
    _currentMemberName = displayName.isNotEmpty ? displayName : fullName;

    // 1) Global superuser
    final superuserRow = await supabase
        .from('app_superusers')
        .select('user_id')
        .eq('user_id', user.id)
        .maybeSingle();

    _isSuperuser = superuserRow != null;

    // 2) Club membership for this club, using member_profile_id
    final membership = await supabase
        .from('club_memberships')
        .select('id, club_id, member_profile_id, role')
        .eq('member_profile_id', myProfileId)
        .eq('club_id', _fixture!['club_id'])
        .eq('is_active', true)
        .maybeSingle();

    debugPrint('AUTH user.id       = ${user.id}');
    debugPrint('PROFILE myProfileId = $myProfileId');
    debugPrint('MEMBERSHIP row      = $membership');

    if (membership != null) {
      _hasClubMembership = true;
      _currentMemberId = myProfileId;

      final role = (membership['role'] ?? '').toString().trim().toLowerCase();

      debugPrint('MEMBERSHIP role raw = ${membership['role']}');
      debugPrint('MEMBERSHIP role norm= $role');

      _isClubAdmin = role == 'admin';
      _isSelector = role == 'selector';

      _isFixtureCreator = _isSuperuser || _isClubAdmin || _isSelector;

      final captainId = _fixture?['captain_member_profile_id']?.toString();

      final viceCaptainId = _fixture?['vice_captain_member_profile_id']
          ?.toString();
    } else {
      _hasClubMembership = false;
      _currentMemberId = myProfileId;
      _isClubAdmin = false;
      _isSelector = false;
      _isFixtureCreator = _isSuperuser;
    }

    final captainId = _fixture?['captain_member_profile_id']?.toString();
    final viceCaptainId = _fixture?['vice_captain_member_profile_id']
        ?.toString();

    debugPrint(
      'Dashboard perms: super=$_isSuperuser '
      'admin=$_isClubAdmin '
      'selector=$_isSelector '
      'fixtureCreator=$_isFixtureCreator '
      'captain=$_isFixtureCaptain '
      'vice=$_isFixtureViceCaptain '
      'memberId=$_currentMemberId',
    );

    if (mounted) {
      setState(() {
        _loadingPermissions = false;
      });
    }
  }

  Future<void> _loadFixtureReadiness() async {
    if (!mounted) return;

    if (_isEventStyleFixture ||
        _selectedCompetitionSelectionMode == 'open' ||
        !_canViewFixtureMaintenanceStatus) {
      setState(() {
        _readiness = null;
        _loadingReadiness = false;
      });
      return;
    }

    setState(() => _loadingReadiness = true);

    try {
      final result = await FixtureReadinessService(
        _client,
      ).checkForFixtureManager(widget.fixtureId);

      if (!mounted) return;
      setState(() {
        _readiness = result;
        _loadingReadiness = false;
      });
    } catch (e) {
      debugPrint('Fixture readiness load failed: $e');
      if (!mounted) return;
      setState(() {
        _readiness = null;
        _loadingReadiness = false;
      });
    }
  }

  Future<void> _refreshFixtureRecord() async {
    final pendingLabel =
        _fixture != null && _teamNameCtrl.text.trim() != _savedFixtureLabel
        ? _teamNameCtrl.text
        : null;
    final f = await _client
        .from('fixtures')
        .select(
          'id, club_id, created_by_user_id, venue_id, opponent_venue_id, green_area_id, '
          'start_at, end_at, archived_at, cancelled_at, cancelled_by_member_profile_id, cancellation_reason, '
          'rescheduled_to_fixture_id, rescheduled_from_fixture_id, rescheduled_at, '
          'is_home, section, rinks_required, players_per_rink, orientation, match_fee_pence, '
          'team_id, team_name, dress_code, notes, participation_mode, '
          'captain_member_profile_id, vice_captain_member_profile_id, requires_rsvp, '
          'competition_type:competition_types!fixtures_competition_type_id_fkey('
          'id, name, is_internal, selection_mode, uses_rinks, bookable_by_members, uses_stewards, dress_code, lock_participation, lock_rinks, lock_format, lock_duration, default_duration_minutes, default_format, default_players_per_rink, booking_start_times_enabled, '
          'colour_scheme:fixture_colour_schemes('
          'id, name, background_hex, foreground_hex'
          ')'
          '), '
          'team:teams!fixtures_team_id_fkey(name), '
          'venue:venues!fixtures_venue_id_fkey('
          'id, name, address_line1, address_line2, town_city, postcode, '
          'contact_name, contact_phone, contact_email, website_url, directions_url, '
          'google_maps_url, google_place_id, latitude, longitude'
          '), '
          'opponent_venue:venues!fixtures_opponent_venue_id_fkey('
          'id, name, address_line1, address_line2, town_city, postcode, '
          'contact_name, contact_phone, contact_email, website_url, directions_url, '
          'google_maps_url, google_place_id, latitude, longitude'
          '), '
          'green_areas(name, discipline, orientation_mode), '
          'captain:member_profiles!fixtures_captain_member_profile_id_fkey(display_name), '
          'vice:member_profiles!fixtures_vice_captain_member_profile_id_fkey(display_name), '
          'ts:team_selections(id, status)',
        )
        .eq('id', widget.fixtureId)
        .single();

    if (!mounted) return;

    _bookingWindows = await loadBookingWindows(
      _client,
      f['club_id'].toString(),
    );
    _rescheduledToFixture = null;
    _rescheduledFromFixture = null;

    final rescheduledToId = f['rescheduled_to_fixture_id']?.toString();

    final rescheduledFromId = f['rescheduled_from_fixture_id']?.toString();

    debugPrint(
      'RESCHEDULE LINK: '
      'fixture=${f['id']} '
      'to=$rescheduledToId '
      'from=$rescheduledFromId',
    );

    if (rescheduledToId != null && rescheduledToId.isNotEmpty) {
      final row = await Supabase.instance.client
          .from('fixtures')
          .select('id, start_at, end_at, cancelled_at')
          .eq('id', rescheduledToId)
          .maybeSingle();

      if (row != null) {
        _rescheduledToFixture = Map<String, dynamic>.from(row);
      }
    }

    if (rescheduledFromId != null && rescheduledFromId.isNotEmpty) {
      final row = await Supabase.instance.client
          .from('fixtures')
          .select('id, start_at, end_at, cancelled_at')
          .eq('id', rescheduledFromId)
          .maybeSingle();

      if (row != null) {
        _rescheduledFromFixture = Map<String, dynamic>.from(row);
      }
    }

    debugPrint(
      'RESCHEDULE LOADED: '
      'to=$_rescheduledToFixture '
      'from=$_rescheduledFromFixture',
    );

    setState(() {
      _fixture = Map<String, dynamic>.from(f);
      final savedLabel = (_fixture?['team_name'] ?? '').toString();
      _teamNameCtrl.text = pendingLabel ?? savedLabel;
      _dressCode = _normaliseDressCode(_fixture?['dress_code']);
      _selectedTeamId = _fixture?['team_id']?.toString();
      _savedFixtureLabel = savedLabel.trim();
      _savedDressCode = _dressCode;
      _savedTeamId = _selectedTeamId;

      final loadedCompetitionType =
          _fixture?['competition_type'] as Map<String, dynamic>?;
      final loadedSelectionMode =
          (_fixture?['participation_mode'] ??
                  loadedCompetitionType?['selection_mode'] ??
                  '')
              .toString()
              .trim();

      _isTeamFixtureUi =
          loadedSelectionMode == 'team' || _selectedTeamId != null;
    });
  }

  Future<void> _load() async {
    _loadCount++;
    print('FixtureDetails _load() count=$_loadCount id=${widget.fixtureId}');
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _refreshFixtureRecord();

      if (!mounted) return;
      setState(() => _loading = false);

      // run post-load checks
      await _loadPermissions();
      await _loadMyMemberProfileId();
      await _loadMyTeamSelection();
      await _loadTeamNameLocked();
      await _loadTeams();
      await _loadMyRsvp();

      if (_usesSimpleBookingWorkflow || _isEventStyleFixture) {
        await _loadClubMembers();
      }

      if (_isEventStyleFixture && _canManageEventAttendance) {
        await _loadEventRsvps();
      }

      final fixtureRinksRequired =
          int.tryParse((_fixture?['rinks_required'] ?? '0').toString()) ?? 0;

      if (fixtureRinksRequired > 0) {
        await _loadMemberPreselectData();
      }

      if (_isEventStyleFixture) {
        if (mounted) {
          setState(() {
            _readiness = null;
            _loadingReadiness = false;
          });
        }
      } else {
        await _loadFixtureReadiness();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadTeams() async {
    final clubId = _fixture?['club_id']?.toString();
    if (clubId == null) return;

    try {
      final rows = await Supabase.instance.client
          .from('teams')
          .select('id, name, is_active')
          .eq('club_id', clubId)
          .eq('is_active', true)
          .order('name');

      if (!mounted) return;
      setState(() {
        _teams = List<Map<String, dynamic>>.from(rows);
        _selectedTeamId ??= _fixture?['team_id']?.toString();
        if (_selectedTeamId == null &&
            _teams.isNotEmpty &&
            (_fixture?['team_id'] != null)) {
          _selectedTeamId = _teams.first['id'].toString();
        }
      });
    } catch (_) {}
  }

  String? _myRsvp; // 'yes' | 'maybe' | 'no' | null

  String _formatLabel(int p) {
    if (p == 2) return 'Pairs';
    if (p == 3) return 'Triples';
    return 'Rinks';
  }

  String _friendlyFixtureUpdateError(Object e) {
    final raw = bookingErrorMessage(e);

    if (raw.contains('Not enough rinks available')) {
      return 'There are not enough rinks available for the new date/time.\n\n'
          'Please choose another date/time or reduce the number of rinks required.';
    }

    if (raw.contains('fixtures_no_overlap') ||
        raw.contains('overlap') ||
        raw.contains('conflict')) {
      return 'The new date/time conflicts with an existing fixture or rink booking.\n\n'
          'Please choose another date/time.';
    }

    return 'The fixture could not be updated.\n\n$raw';
  }

  String _memberLabel(Map<String, dynamic> m) {
    final first = (m['first_name'] ?? '').toString().trim();
    final last = (m['last_name'] ?? '').toString().trim();
    final display = (m['display_name'] ?? '').toString().trim();

    if (last.isNotEmpty && first.isNotEmpty) return '$last, $first';
    if (display.isNotEmpty) return display;
    return 'Unnamed member';
  }

  String _selectedMemberLabel(String? memberProfileId) {
    if (memberProfileId == null) return 'Select player';

    final match = _clubMembers.where(
      (m) => m['id'].toString() == memberProfileId,
    );

    if (match.isEmpty) return 'Select player';

    return _memberLabel(match.first);
  }

  @override
  void initState() {
    super.initState();
    _fixturesRepository = FixturesRepository(_client);
    _initPage();
  }

  Future<void> _initPage() async {
    await _load();
    if (!mounted || _fixture == null) return;

    await _loadUserPermissions();

    if (!_isEventStyleFixture) {
      await _loadGreenAreas();
    } else if (_canManageEventAttendance) {
      await _loadEventRsvps();
    }
  }

  @override
  void dispose() {
    _teamNameCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _editDateTime() async {
    final currentStartAtStr = _fixture?['start_at']?.toString();
    if (currentStartAtStr == null || currentStartAtStr.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fixture has no valid date/time.')),
      );
      return;
    }

    final currentLocal = parseClubTime(currentStartAtStr);

    final window = await pickFixtureStart(
      context,
      start: currentLocal,
      end: _endAtLocal,
    );
    if (window == null || !mounted) return;
    final newLocal = window.start;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm new fixture date/time'),
        content: Text('Change fixture to:\n${_formatLocalDateTime(newLocal)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _changeFixtureTime(newLocal, window.end);

      _didChangeFixture = true;

      await _reloadPreservingScroll();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fixture date/time updated.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to update fixture: $e')));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadPermissions() async {
    void resetPermissions() {
      _isAdmin = false;
      _isSuper = false;
      _canWrite = false;
      _canEditFixture = false;
      _canDeleteFixture = false;
      _canAssignCaptaincy = false;
      _canManageTeam = false;
      _canManageCompetitionBooking = false;
      _competitionPlayBy = null;
      _canViewTeam = false;
    }

    try {
      final clubId = _fixture?['club_id']?.toString();

      if (clubId == null || clubId.isEmpty) {
        if (!mounted) return;
        setState(resetPermissions);
        return;
      }

      final access = await loadClubAccess(clubId: clubId, client: _client);

      var canManageCompetition = false;
      String? competitionPlayBy;
      try {
        final competitionAccess = Map<String, dynamic>.from(
          await _client.rpc(
                'competition_fixture_access',
                params: {'p_fixture_id': widget.fixtureId},
              )
              as Map,
        );
        competitionPlayBy = competitionAccess['play_by']?.toString();
        canManageCompetition =
            access.canWrite &&
            !_isCancelledFixture &&
            competitionAccess['can_manage'] == true;
      } catch (e) {
        debugPrint('Competition booking permissions unavailable: $e');
      }

      final fixtureCaptainId = _fixture?['captain_member_profile_id']
          ?.toString();

      final fixtureViceCaptainId = _fixture?['vice_captain_member_profile_id']
          ?.toString();

      final isFixtureCaptain =
          fixtureCaptainId != null &&
          fixtureCaptainId == access.currentMemberId;

      final isFixtureVice =
          fixtureViceCaptainId != null &&
          fixtureViceCaptainId == access.currentMemberId;

      final canAdminManage = access.canAdminManageFixtures;

      final isCancelled = _isCancelledFixture;
      final canEditFixture = access.canWrite && !isCancelled && canAdminManage;
      final isCreator =
          _fixture?['created_by_user_id'] == _client.auth.currentUser?.id;
      final canManageFixture =
          canAdminManage || isFixtureCaptain || isFixtureVice || isCreator;
      var canDeleteFixture = false;
      if (access.canWrite && (access.isSuperuser || canManageFixture)) {
        try {
          final preview = Map<String, dynamic>.from(
            await _client.rpc(
                  'fixture_deletion_preview',
                  params: {'p_fixture_id': widget.fixtureId},
                )
                as Map,
          );
          canDeleteFixture =
              preview['can_delete'] == true ||
              preview['can_force_delete'] == true;
        } catch (e) {
          debugPrint('Fixture deletion preview failed: $e');
        }
      }

      final canAssignCaptaincy =
          access.canWrite && !isCancelled && canAdminManage;

      final canManageTeam =
          access.canWrite &&
          !isCancelled &&
          (canAdminManage || isFixtureCaptain || isFixtureVice);

      // Team visibility belongs to club members, not just selected players.
      final canViewTeam = canManageTeam || access.canViewTeams;

      if (!mounted) return;

      setState(() {
        _myMemberProfileId = access.currentMemberId;

        _isAdmin = access.isClubAdmin;
        _isSuper = access.isSuperuser;

        // If you have this field in fixture_details_page.dart, keep this line.
        // If it errors, remove this one line.
        _isSelector = access.isSelector;
        _canWrite = access.canWrite;

        _canEditFixture = canEditFixture;
        _canDeleteFixture = canDeleteFixture;
        _canAssignCaptaincy = canAssignCaptaincy;
        _canManageTeam = canManageTeam;
        _canManageCompetitionBooking = canManageCompetition;
        _competitionPlayBy = competitionPlayBy;
        _canViewTeam = canViewTeam;
      });
    } catch (e) {
      debugPrint('Fixture permissions load failed: $e');

      if (!mounted) return;

      setState(resetPermissions);
    }

    debugPrint(
      'Fixture permissions: '
      'admin=$_isAdmin '
      'super=$_isSuper '
      'edit=$_canEditFixture '
      'delete=$_canDeleteFixture '
      'assignCaptain=$_canAssignCaptaincy '
      'manageTeam=$_canManageTeam '
      'viewTeam=$_canViewTeam',
    );
  }

  Future<void> _confirmAndDelete() async {
    if (!_canDeleteFixture) return;
    late final Map<String, dynamic> preview;
    try {
      preview = Map<String, dynamic>.from(
        await _client.rpc(
              'fixture_deletion_preview',
              params: {'p_fixture_id': widget.fixtureId},
            )
            as Map,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not check fixture deletion: $e')),
      );
      return;
    }
    if (!mounted) return;
    final canDelete = preview['can_delete'] == true;
    final captainMemberDelete = preview['captain_member_delete'] == true;
    final canForceDelete = !canDelete && preview['can_force_delete'] == true;
    final rsvps = preview['rsvps'] ?? 0;
    final selected = preview['selected_members'] ?? 0;
    final emailRows = preview['email_queue'] ?? 0;
    final notificationRows = preview['notification_queue'] ?? 0;
    final reasonController = TextEditingController();
    final confirmationController = TextEditingController();
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, updateDialog) => AlertDialog(
          title: Text(
            canForceDelete ? 'Force delete fixture?' : 'Delete fixture?',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FixtureDeletionSummary(preview: preview),
                const SizedBox(height: 12),
                Text(
                  captainMemberDelete
                      ? 'Delete ${_fixture?['team_name'] ?? 'this fixture'} on ${_startAtLocal == null ? '' : DateFormat('d MMM yyyy HH:mm').format(_startAtLocal!)} and release its booked rinks? Selected players and markers will be told that the fixture has been cancelled, including anyone who has confirmed.'
                      : canDelete
                      ? 'No players are attached. This fixture can be deleted.'
                      : 'Players are attached, so ordinary deletion is not allowed. As a superuser, you can Force Delete it.',
                ),
                const SizedBox(height: 10),
                if (!captainMemberDelete)
                  Text(
                    'Linked records: $rsvps RSVPs, $selected selected members, '
                    '$emailRows email queue rows, $notificationRows notification queue rows.',
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                  ),
                ),
                if (canForceDelete) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Force Delete permanently removes linked records. The fixture snapshot and impact counts remain in the audit journal.',
                  ),
                  TextField(
                    controller: confirmationController,
                    decoration: const InputDecoration(
                      labelText: 'Type DELETE FIXTURE to force delete',
                    ),
                    onChanged: (_) => updateDialog(() {}),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Back'),
            ),
            if (canDelete)
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: const Text('Delete'),
              ),
            if (canForceDelete)
              TextButton(
                onPressed:
                    confirmationController.text.trim() == 'DELETE FIXTURE'
                    ? () => Navigator.pop(ctx, 'force')
                    : null,
                child: const Text('Force Delete'),
              ),
          ],
        ),
      ),
    );
    final reason = reasonController.text.trim();

    // Let the dialog route finish deactivating before its text controllers are
    // disposed. The closing animation can otherwise rebuild a TextField with
    // a controller that has already been disposed.
    await WidgetsBinding.instance.endOfFrame;
    reasonController.dispose();
    confirmationController.dispose();
    if (choice == null || !mounted) return;
    setState(() => _loading = true);
    try {
      if (choice == 'delete') {
        await _client.rpc(
          'delete_fixture',
          params: {'p_fixture_id': widget.fixtureId, 'p_reason': reason},
        );
      } else {
        await _client.rpc(
          'admin_force_delete_fixture',
          params: {
            'p_fixture_id': widget.fixtureId,
            'p_reason': reason,
            'p_confirm': 'DELETE FIXTURE',
          },
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not remove fixture: $e')));
    }
  }

  Future<void> _setRsvp(String status, String label) async {
    if (!_canRsvpToFixture) return;

    final previous = _myRsvp;

    try {
      final changes = await saveFixtureAvailability(
        context,
        fixtureId: widget.fixtureId,
        status: status,
      );
      if (!mounted || changes == null) return;
      setState(() => _myRsvp = changes[widget.fixtureId] ?? status);

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('RSVP set to $label')));
      _didChangeFixture = true;
    } catch (e) {
      // Revert highlight if DB write fails
      if (mounted) {
        setState(() => _myRsvp = previous);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('RSVP error: $e')));
      }
    }
    await _loadMyRsvp();

    if (_isEventStyleFixture && _canManageEventAttendance) {
      await _loadEventRsvps();
    }
  }

  Future<void> _loadMyRsvp() async {
    try {
      final client = Supabase.instance.client;
      final fixtureId = widget.fixtureId;
      final myId = (await client.rpc('my_member_profile_id')).toString();

      final row = await client
          .from('fixture_rsvps')
          .select('status')
          .eq('fixture_id', fixtureId)
          .eq('member_profile_id', myId)
          .maybeSingle();

      if (!mounted) return;
      setState(() => _myRsvp = row?['status'] as String?);
    } catch (_) {
      // ignore load errors for now (no highlight is fine)
    }
  }

  Future<void> _openTeamFromFixture() async {
    if (!_canViewTeam || _fixture == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManageTeamScreen(
          fixture: _fixture!,
          readOnly: !_canManageTeam || _fixture?['cancelled_at'] != null,
        ),
      ),
    );
    if (mounted) await _refreshAfterTeamManagement();
  }

  Future<void> _openSpecialInstructions(bool published) async {
    final expectedNotes = _fixture?['notes'] as String?;
    final requestId = const Uuid().v4();
    int? recipients;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PublicationInstructionsDialog(
        initialInstructions: expectedNotes ?? '',
        published: published,
        readOnly: !_canEditFixtureInformation,
        onSave: (notes, sendUpdate) async {
          if (sendUpdate) {
            recipients =
                (await _client.rpc(
                          'send_fixture_instructions_update',
                          params: {
                            'p_fixture_id': widget.fixtureId,
                            'p_notes': notes,
                            'p_expected_notes': expectedNotes,
                            'p_request_id': requestId,
                          },
                        )
                        as num)
                    .toInt();
          } else {
            await _fixturesRepository.updateFixtureNotes(
              fixtureId: widget.fixtureId,
              notes: notes.isEmpty ? null : notes,
              expectedNotes: expectedNotes,
            );
          }
        },
      ),
    );
    if (result == null || !mounted) return;
    _didChangeFixture = true;
    await _reloadPreservingScroll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          recipients == null
              ? 'Special instructions saved. No email sent.'
              : 'Special instructions saved. Update queued for $recipients team member(s). Members without email will need a phone call.',
        ),
      ),
    );
  }

  Future<void> _editFixtureInformation() async {
    if (!_canEditFixtureInformation) return;

    final updatedText = await showDialog<String>(
      context: context,
      builder: (_) => FixtureInformationDialog(
        initialText: (_fixture?['notes'] ?? '').toString(),
        isEvent: _isEventStyleFixture,
      ),
    );

    if (updatedText == null || !mounted) return;

    final notes = updatedText.trim();

    try {
      await _fixturesRepository.updateFixtureNotes(
        fixtureId: widget.fixtureId,
        notes: notes.isEmpty ? null : notes,
        expectedNotes: _fixture?['notes'] as String?,
      );

      _didChangeFixture = true;
      await _reloadPreservingScroll();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEventStyleFixture
                ? 'Event information updated.'
                : 'Special instructions updated.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save information: $e')));
    }
  }

  Future<void> _loadEventRsvps() async {
    if (!_isEventStyleFixture || !_canManageEventAttendance) {
      if (!mounted) return;
      setState(() {
        _eventRsvps = [];
        _loadingEventRsvps = false;
      });
      return;
    }

    setState(() => _loadingEventRsvps = true);

    try {
      final rsvpRowsRaw = await _client
          .from('fixture_rsvps')
          .select('member_profile_id, status, responded_at')
          .eq('fixture_id', widget.fixtureId);

      final rsvpRows = List<Map<String, dynamic>>.from(rsvpRowsRaw);
      final profilesById = <String, Map<String, dynamic>>{
        for (final member in _clubMembers)
          if (member['id']?.toString().isNotEmpty == true)
            member['id'].toString(): member,
      };

      for (final row in rsvpRows) {
        final memberId = row['member_profile_id']?.toString();
        row['member'] = memberId == null ? null : profilesById[memberId];
      }

      const statusOrder = {'yes': 0, 'maybe': 1, 'no': 2};

      rsvpRows.sort((a, b) {
        final aStatus = (a['status'] ?? '').toString().toLowerCase();
        final bStatus = (b['status'] ?? '').toString().toLowerCase();

        final statusCompare = (statusOrder[aStatus] ?? 99).compareTo(
          statusOrder[bStatus] ?? 99,
        );
        if (statusCompare != 0) return statusCompare;

        final aMember = a['member'];
        final bMember = b['member'];

        final aLabel = aMember is Map<String, dynamic>
            ? _memberLabel(aMember)
            : 'Unknown member';
        final bLabel = bMember is Map<String, dynamic>
            ? _memberLabel(bMember)
            : 'Unknown member';

        return aLabel.compareTo(bLabel);
      });

      if (!mounted) return;
      setState(() {
        _eventRsvps = rsvpRows;
        _loadingEventRsvps = false;
      });
    } catch (e) {
      debugPrint('Event RSVP summary load failed: $e');

      if (!mounted) return;
      setState(() {
        _eventRsvps = [];
        _loadingEventRsvps = false;
      });
    }
  }

  String _eventOfficialLabel(String? memberProfileId, String emptyLabel) {
    if (memberProfileId == null || memberProfileId.isEmpty) {
      return emptyLabel;
    }

    for (final member in _clubMembers) {
      if (member['id']?.toString() == memberProfileId) {
        return _memberLabel(member);
      }
    }

    return emptyLabel;
  }

  Future<void> _pickEventOfficial({required bool deputy}) async {
    if (!_canAssignCaptaincy) return;

    final fieldName = deputy
        ? 'vice_captain_member_profile_id'
        : 'captain_member_profile_id';

    final currentId = _fixture?[fieldName]?.toString();

    final selected = await Navigator.of(context).push<List<String>?>(
      MaterialPageRoute(
        builder: (_) => ClubMemberPickerPage(
          clubId: _fixture!['club_id'].toString(),
          title: deputy ? 'Select Deputy Organiser' : 'Select Organiser',
          fixtureId: widget.fixtureId,
          useFixtureSection: false,
          initialSectionFilter: MemberPickerSectionFilter.open,
          allowMultiple: false,
          initialSelectedIds: {
            if (currentId != null && currentId.isNotEmpty) currentId,
          },
        ),
      ),
    );

    if (!mounted || selected == null) return;

    final selectedId = selected.isEmpty ? null : selected.first;
    final otherId =
        _fixture?[deputy
                ? 'captain_member_profile_id'
                : 'vice_captain_member_profile_id']
            ?.toString();

    if (selectedId != null && selectedId.isNotEmpty && selectedId == otherId) {
      await _showSaveErrorDialog(
        'The Organiser and Deputy Organiser must be different members.',
      );
      return;
    }

    if (!deputy && (selectedId == null || selectedId.isEmpty)) {
      await _showSaveErrorDialog('A Club Event must have an Organiser.');
      return;
    }

    try {
      await _fixturesRepository.updateEventOfficial(
        fixtureId: widget.fixtureId,
        deputy: deputy,
        memberProfileId: selectedId,
      );

      _didChangeFixture = true;
      await _reloadPreservingScroll();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deputy
                ? (selectedId == null
                      ? 'Deputy Organiser cleared.'
                      : 'Deputy Organiser updated.')
                : 'Organiser updated.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update event organiser: $e')),
      );
    }
  }

  String _eventRsvpStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'yes':
        return 'Yes';
      case 'maybe':
        return 'Maybe';
      case 'no':
        return 'No';
      default:
        return 'No response';
    }
  }

  Color _eventRsvpColor(String status) {
    switch (status.trim().toLowerCase()) {
      case 'yes':
        return Colors.green;
      case 'maybe':
        return Colors.orange;
      case 'no':
        return Colors.red;
      default:
        return Colors.blueGrey;
    }
  }

  Widget _buildEventOrganisersCard() {
    final organiserId = _fixture?['captain_member_profile_id']?.toString();
    final deputyId = _fixture?['vice_captain_member_profile_id']?.toString();

    final organiserName = _eventOfficialLabel(
      organiserId,
      (_fixture?['captain']?['display_name'] ?? 'No organiser selected')
          .toString(),
    );

    final deputyName = _eventOfficialLabel(
      deputyId,
      (_fixture?['vice']?['display_name'] ?? 'No deputy organiser').toString(),
    );

    Widget officialControl({
      required String title,
      required String name,
      required bool deputy,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _canAssignCaptaincy
            ? () => _pickEventOfficial(deputy: deputy)
            : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.black12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                deputy ? Icons.person_outline : Icons.event_available_outlined,
                size: 21,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (_canAssignCaptaincy) ...[
                const SizedBox(width: 4),
                const Icon(Icons.edit_outlined, size: 18),
              ],
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: officialControl(
                title: 'Organiser',
                name: organiserName,
                deputy: false,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: officialControl(
                title: 'Deputy Organiser',
                name: deputyName,
                deputy: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventAttendanceSummary() {
    if (_fixture?['requires_rsvp'] != true) return const SizedBox.shrink();
    if (!_canManageEventAttendance) return const SizedBox.shrink();

    int count(String status) => _eventRsvps
        .where(
          (row) =>
              (row['status'] ?? '').toString().trim().toLowerCase() == status,
        )
        .length;

    final yesCount = count('yes');
    final maybeCount = count('maybe');
    final noCount = count('no');

    return Card(
      child: ExpansionTile(
        key: PageStorageKey<String>(
          'fixture-event-attendance-${widget.fixtureId}',
        ),
        leading: const Icon(Icons.groups_outlined),
        title: Text(
          'Attendance responses',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          _loadingEventRsvps
              ? 'Loading responses...'
              : '$yesCount Yes · $maybeCount Maybe · $noCount No',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Refresh responses',
              onPressed: _loadingEventRsvps ? null : _loadEventRsvps,
              icon: const Icon(Icons.refresh),
            ),
          ),
          if (_loadingEventRsvps)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_eventRsvps.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('No members have responded yet.'),
              ),
            )
          else
            for (final response in _eventRsvps)
              Builder(
                builder: (context) {
                  final status = (response['status'] ?? '').toString();
                  final member = response['member'];
                  final name = member is Map<String, dynamic>
                      ? _memberLabel(member)
                      : 'Unknown member';
                  final respondedAtRaw = response['responded_at']?.toString();
                  final respondedAt =
                      respondedAtRaw == null || respondedAtRaw.isEmpty
                      ? null
                      : DateTime.tryParse(respondedAtRaw);

                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      status == 'yes'
                          ? Icons.check_circle
                          : status == 'maybe'
                          ? Icons.help
                          : Icons.cancel,
                      color: _eventRsvpColor(status),
                    ),
                    title: Text(name),
                    subtitle: respondedAt == null
                        ? null
                        : Text(
                            'Responded ${_formatLocalDisplay(respondedAt.toLocal())}',
                          ),
                    trailing: Text(
                      _eventRsvpStatusLabel(status),
                      style: TextStyle(
                        color: _eventRsvpColor(status),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }

  Widget _buildEventRsvpCard() {
    if (_fixture?['requires_rsvp'] != true) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Open attendance - no RSVP required.'),
        ),
      );
    }
    final canRespond =
        _canRsvpToFixture && _isEligibleForFixtureSection(_fixture!);

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Will you be attending?',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              _myRsvp == null
                  ? 'Please let the organisers know whether you plan to attend.'
                  : 'Your current response is ${_eventRsvpStatusLabel(_myRsvp!)}.',
            ),
            const SizedBox(height: 14),
            if (canRespond)
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  _rsvpChoiceButton('yes', 'Yes'),
                  _rsvpChoiceButton('maybe', 'Maybe'),
                  _rsvpChoiceButton('no', 'No'),
                ],
              )
            else
              const Text(
                'RSVP responses are available to active club members.',
                style: TextStyle(fontStyle: FontStyle.italic),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _editStartTime() async {
    final startLocal = parseClubTime(_fixture!['start_at'].toString());
    final endLocal = _endAtLocal ?? startLocal.add(const Duration(hours: 2));

    final window = await pickFixtureStart(
      context,
      start: startLocal,
      end: endLocal,
    );
    if (window == null || !mounted) return;
    final newStart = window.start;
    final newEnd = window.end;

    if (newStart.isAtSameMomentAs(startLocal)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _isEventStyleFixture
              ? 'Change event date/time?'
              : 'Change fixture date/time?',
        ),
        content: Text(
          _isEventStyleFixture
              ? 'Change event to:\n'
                    '${_formatLocalDateTime(newStart)} – ${DateFormat('HH:mm').format(newEnd)}'
              : 'Change fixture to:\n'
                    '${_formatLocalDateTime(newStart)} – ${DateFormat('HH:mm').format(newEnd)}\n\n'
                    'Any physical rink assignments will be cleared. '
                    'Teams and player assignments will remain unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _changeFixtureTime(newStart, newEnd);

      _didChangeFixture = true;

      if (_isEventStyleFixture) {
        await _reloadPreservingScroll();
      } else {
        await _reloadRinksPreservingScroll();
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEventStyleFixture
                ? 'Event date/time updated.'
                : 'Fixture date/time updated. Rinks were unassigned.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cannot change fixture time'),
          content: Text(_friendlyFixtureUpdateError(e)),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _loadRinkAvailability({bool showLoading = true}) async {
    if (_isEventStyleFixture) {
      if (!mounted) return;
      setState(() {
        _rinkAvailability = [];
        _rinkAvailabilityError = null;
        _loadingRinkAvailability = false;
      });
      return;
    }

    if (_greenAreaId == null || _startAtLocal == null || _endAtLocal == null) {
      setState(() {
        _rinkAvailability = [];
        _rinkAvailabilityError = null;
      });
      return;
    }

    if (showLoading) {
      setState(() {
        _loadingRinkAvailability = true;
        _rinkAvailabilityError = null;
      });
    } else if (_rinkAvailabilityError != null) {
      setState(() {
        _rinkAvailabilityError = null;
      });
    }

    debugPrint(
      'RINK AVAILABILITY RPC: '
      'fixture=${widget.fixtureId} '
      'green=$_greenAreaId '
      'startLocal=$_startAtLocal '
      'endLocal=$_endAtLocal '
      'startUtc=${_startAtLocal!.toUtc().toIso8601String()} '
      'endUtc=${_endAtLocal!.toUtc().toIso8601String()}',
    );

    try {
      final startAtUtc = _fixture?['start_at']?.toString();
      final endAtUtc = _fixture?['end_at']?.toString();

      final rows = await _client.rpc(
        'get_green_rink_availability',
        params: {
          'p_green_area_id': _greenAreaId,
          'p_start_at': startAtUtc,
          'p_end_at': endAtUtc,

          // Include this fixture when calculating capacity.
          // We still want to know that these rinks are already reserved.
          'p_exclude_fixture_id': null,
        },
      );

      debugPrint('RINK AVAILABILITY RPC rows=$rows');
      debugPrint('RINK AVAILABILITY RPC type=${rows.runtimeType}');

      if (!mounted) return;

      setState(() {
        _rinkAvailability = List<Map<String, dynamic>>.from(rows);
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _rinkAvailabilityError = e.toString();
        _rinkAvailability = [];
      });
    } finally {
      if (mounted && showLoading) {
        setState(() {
          _loadingRinkAvailability = false;
        });
      }
    }
  }

  Future<void> _respondToTeamSelection(String acceptance) async {
    if (!_canWrite) return;

    final previous = _myTeamSelectionStatus;

    setState(() => _myTeamSelectionStatus = acceptance);

    try {
      final client = Supabase.instance.client;
      if (acceptance == 'accepted') {
        final dates =
            await client.rpc(
                  'my_diary_absence_dates',
                  params: {
                    'p_start': _fixture?['start_at'],
                    'p_end': _fixture?['end_at'],
                  },
                )
                as List;
        if (!mounted) return;
        if (dates.isNotEmpty) {
          setState(() => _myTeamSelectionStatus = previous);
          await showAwaySignupBlocked(context, acceptingSelection: true);
          return;
        }
      }
      final myId = (await client.rpc('my_member_profile_id')).toString();
      final teamSelectionId = _currentTeamSelectionId();

      if (teamSelectionId == null) {
        throw Exception('No team selection exists for this fixture.');
      }

      await client
          .from('team_selection_members')
          .update({
            'acceptance': acceptance,
            'responded_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('team_selection_id', teamSelectionId)
          .eq('member_profile_id', myId);

      if (!mounted) return;
      _didChangeFixture = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            acceptance == 'accepted'
                ? 'Team selection accepted'
                : 'Team selection declined',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _myTeamSelectionStatus = previous);
      if (e is PostgrestException &&
          e.code == '23514' &&
          e.message.contains('recorded an absence')) {
        await showAwaySignupBlocked(context, acceptingSelection: true);
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to respond: $e')));
    }

    await _load();
  }

  Future<void> _editEndTime() async {
    final startLocal = parseClubTime(_fixture!['start_at'].toString());

    final endStr = _fixture!['end_at']?.toString();
    final endLocal = (endStr == null || endStr.isEmpty)
        ? startLocal.add(const Duration(hours: 2))
        : parseClubTime(endStr);

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(endLocal),
    );

    if (pickedTime == null || !mounted) return;

    final newEnd = DateTime(
      startLocal.year,
      startLocal.month,
      startLocal.day,
      pickedTime.hour,
      pickedTime.minute,
    );

    if (newEnd.isAtSameMomentAs(endLocal)) return;

    if (!newEnd.isAfter(startLocal)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('End time must be after start time.')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _isEventStyleFixture
              ? 'Change event end time?'
              : 'Change fixture end time?',
        ),
        content: Text(
          _isEventStyleFixture
              ? 'Change event end time to:\n'
                    '${DateFormat('HH:mm').format(newEnd)}'
              : 'Change fixture end time to:\n'
                    '${DateFormat('HH:mm').format(newEnd)}\n\n'
                    'Any physical rink assignments will be cleared. '
                    'Teams and player assignments will remain unchanged.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _changeFixtureTime(startLocal, newEnd);

      _didChangeFixture = true;

      if (_isEventStyleFixture) {
        await _reloadPreservingScroll();
      } else {
        await _reloadRinksPreservingScroll();
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEventStyleFixture
                ? 'Event end time updated.'
                : 'Fixture end time updated. Rinks were unassigned.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cannot change fixture end time'),
          content: Text(_friendlyFixtureUpdateError(e)),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _changeFixtureTime(DateTime start, DateTime end) async {
    final ruleError = fixtureTypeTimingError(
      _selectedCompetitionType,
      _bookingWindows,
      start,
      end,
      privileged: _bookingRulesPrivileged,
      home: _isHome,
    );
    if (ruleError != null) throw Exception(ruleError);

    final oldStart = parseClubTime(_fixture!['start_at'].toString());
    final timingError = fixtureTimingError(
      start,
      end,
      requireFuture:
          !DateUtils.isSameDay(start, oldStart) ||
          start.hour != oldStart.hour ||
          start.minute != oldStart.minute,
    );
    if (timingError != null) throw StateError(timingError);
    await _client.rpc(
      'change_fixture_time_safe',
      params: {
        'p_fixture_id': widget.fixtureId,
        'p_new_start_at': clubTimeToUtc(start).toIso8601String(),
        'p_new_end_at': clubTimeToUtc(end).toIso8601String(),
        'p_expected_start_at': _fixture!['start_at'],
        'p_expected_end_at': _fixture!['end_at'],
      },
    );
  }

  Widget _rsvpChoiceButton(String status, String label) {
    final isSelected = _myRsvp == status;

    final selectedColor = switch (status) {
      'yes' => Colors.green,
      'maybe' => Colors.orange,
      'no' => Colors.red,
      _ => Theme.of(context).colorScheme.primary,
    };

    return ElevatedButton.icon(
      style: isSelected
          ? ElevatedButton.styleFrom(
              backgroundColor: selectedColor,
              foregroundColor: Colors.white,
            )
          : null,
      onPressed: () => _setRsvp(status, label),
      icon: Icon(
        status == 'yes'
            ? Icons.check
            : status == 'maybe'
            ? Icons.help_outline
            : Icons.close,
      ),
      label: Text(label),
    );
  }

  String _memberLabelFromAssignment(Map<String, dynamic>? assignment) {
    if (assignment == null) return 'Not selected';

    final externalName = (assignment['display_name'] ?? '').toString().trim();
    if (externalName.isNotEmpty) return externalName;

    final member = assignment['member'];
    if (member is! Map<String, dynamic>) return 'Not selected';

    final first = (member['first_name'] ?? '').toString().trim();
    final last = (member['last_name'] ?? '').toString().trim();
    final display = (member['display_name'] ?? '').toString().trim();

    if (last.isNotEmpty && first.isNotEmpty) return '$last, $first';
    if (display.isNotEmpty) return display;
    return 'Unnamed member';
  }

  Map<String, dynamic>? _assignmentFor({
    required String fixtureRinkId,
    required int position,
  }) {
    for (final a in _memberPreselectAssignments) {
      if (a['fixture_rink_id'].toString() == fixtureRinkId &&
          a['position'] == position) {
        return a;
      }
    }
    return null;
  }

  Color _colourFromHex(String hex) {
    var value = hex.replaceAll('#', '').trim();
    if (value.length == 6) value = 'FF$value';
    return Color(int.parse(value, radix: 16));
  }

  Color get _selectedFixtureBgColor {
    final cs = _fixture?['competition_type']?['colour_scheme'];
    return colorFromHex(
      cs?['background_hex']?.toString(),
      fallback: Colors.grey.shade300,
    );
  }

  Color get _selectedFixtureFgColor {
    final cs = _fixture?['competition_type']?['colour_scheme'];
    return colorFromHex(
      cs?['foreground_hex']?.toString(),
      fallback: const Color(0xFF212121),
    );
  }

  Color _acceptanceBackgroundColor(String? acceptance) {
    switch ((acceptance ?? 'pending').toLowerCase()) {
      case 'accepted':
        return const Color(0xFFE8F5E9); // light green

      case 'declined':
        return const Color(0xFFFFEBEE); // light red

      default:
        return const Color(0xFFFFE0B2); // light amber
    }
  }

  Color _acceptanceForegroundColor(String? acceptance) {
    switch ((acceptance ?? 'pending').toLowerCase()) {
      case 'accepted':
        return Colors.green.shade900;

      case 'declined':
        return Colors.red.shade900;

      default:
        return Colors.orange.shade900;
    }
  }

  int? _teamNoForSelectedRink(String rinkLabel) {
    final label = rinkLabel.trim();

    for (final rink in _memberPreselectRinks) {
      final selectedLabel = (rink['home_rink_label'] ?? '').toString().trim();

      if (selectedLabel == label) {
        final teamNo = rink['fixture_rink_no'];
        return teamNo is int ? teamNo : int.tryParse(teamNo.toString());
      }
    }

    return null;
  }

  Future<void> _reloadRinksPreservingScroll() async {
    await _refreshKeepingAnchor(
      anchorKey: _rinksSectionKey,
      refresh: () async {
        await _refreshFixtureRecord();
        await _loadMemberPreselectData();
        await _loadRinkAvailability();

        if (!_isEventStyleFixture) {
          await _loadFixtureReadiness();
        }
      },
    );
  }

  Future<void> _toggleHomeRinkSelection(String rinkLabel) async {
    final label = rinkLabel.trim();

    final selected = _memberPreselectRinks.where((r) {
      return (r['home_rink_label'] ?? '').toString().trim() == label;
    }).toList();

    // Toggle OFF if this rink is already selected
    if (selected.isNotEmpty) {
      final rink = selected.first;

      await Supabase.instance.client
          .from('fixture_rinks')
          .update({'home_rink_label': null})
          .eq('id', rink['id']);

      if (!mounted) return;
      setState(() {
        rink['home_rink_label'] = null;
        _selectedBookedRink = null;
      });

      await _loadRinkAvailability(showLoading: false);
      if (!_isEventStyleFixture) {
        await _loadFixtureReadiness();
      }

      return;
    }

    debugPrint(
      'ASSIGN FREE RINK DEBUG fixture=${widget.fixtureId} '
      'selectedLabel=$label '
      'memberPreselectRinks=${_memberPreselectRinks.map((r) => {'id': r['id'], 'fixture_rink_no': r['fixture_rink_no'], 'home_rink_label': r['home_rink_label']}).toList()}',
    );

    // Toggle ON: assign to first team/rink without a physical rink
    final unassigned = _memberPreselectRinks.where((r) {
      return (r['home_rink_label'] ?? '').toString().trim().isEmpty;
    }).toList();

    if (unassigned.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All teams already have a rink.')),
      );
      return;
    }

    final rink = unassigned.first;

    await Supabase.instance.client
        .from('fixture_rinks')
        .update({'home_rink_label': label})
        .eq('id', rink['id']);

    if (!mounted) return;
    setState(() {
      rink['home_rink_label'] = label;
      _selectedBookedRink = null;
    });

    await _loadRinkAvailability(showLoading: false);
    if (!_isEventStyleFixture) {
      await _loadFixtureReadiness();
    }
  }

  MemberPickerSectionFilter _memberPickerSectionFilterForFixture() {
    final section = (_fixture?['section'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    if (section == 'mens' ||
        section == "men's" ||
        section == 'men' ||
        section == 'male') {
      return MemberPickerSectionFilter.mens;
    }

    if (section == 'ladies' ||
        section == "ladies'" ||
        section == 'women' ||
        section == 'female') {
      return MemberPickerSectionFilter.ladies;
    }

    if (section == 'mixed') {
      return MemberPickerSectionFilter.mixed;
    }

    return MemberPickerSectionFilter.open;
  }

  Future<String?> _teamSelectionIdForFixture() async {
    final row = await Supabase.instance.client
        .from('team_selections')
        .select('id')
        .eq('fixture_id', widget.fixtureId)
        .maybeSingle();

    return row?['id']?.toString();
  }

  Future<void> _changeHomeOpponent() async {
    if (!_isHome) return;
    if (!_canEditFixture) return;
    if (_selectedCompetitionIsInternal) return;
    if (_isEventStyleFixture) return;

    try {
      final rows = await _client
          .from('venues')
          .select('id, name, town_city, postcode')
          .eq('club_id', _fixture!['club_id'])
          .eq('is_home_venue', false)
          .order('name');

      final venues = List<Map<String, dynamic>>.from(rows);

      if (!mounted) return;

      final currentOpponentId = _fixture?['opponent_venue_id']?.toString();

      final selectedId = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) {
          String search = '';
          var filtered = List<Map<String, dynamic>>.from(venues);

          return StatefulBuilder(
            builder: (context, setSheetState) {
              return SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 16,
                    bottom: MediaQuery.of(context).viewInsets.bottom + 16,
                  ),
                  child: SizedBox(
                    height: MediaQuery.of(context).size.height * 0.7,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          currentOpponentId == null
                              ? 'Set opponent'
                              : 'Change opponent',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Choose the club that will play against the home side.',
                        ),
                        const SizedBox(height: 14),

                        // Allow an existing opponent to be cleared.
                        if (currentOpponentId != null &&
                            currentOpponentId.isNotEmpty) ...[
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.help_outline),
                            title: const Text('Opponent to be confirmed'),
                            subtitle: const Text(
                              'Clear the currently selected opponent.',
                            ),
                            onTap: () =>
                                Navigator.pop(sheetContext, '__CLEAR__'),
                          ),
                          const Divider(),
                          const SizedBox(height: 6),
                        ],

                        TextField(
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'Search clubs...',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) {
                            search = value.trim().toLowerCase();

                            setSheetState(() {
                              filtered = venues.where((v) {
                                final name = (v['name'] ?? '')
                                    .toString()
                                    .toLowerCase();

                                final town = (v['town_city'] ?? '')
                                    .toString()
                                    .toLowerCase();

                                final postcode = (v['postcode'] ?? '')
                                    .toString()
                                    .toLowerCase();

                                return name.contains(search) ||
                                    town.contains(search) ||
                                    postcode.contains(search);
                              }).toList();
                            });
                          },
                        ),

                        const SizedBox(height: 12),

                        Expanded(
                          child: filtered.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No matching opponent clubs found.',
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: filtered.length,
                                  itemBuilder: (context, index) {
                                    final venue = filtered[index];

                                    final id = venue['id'].toString();

                                    final name =
                                        (venue['name'] ?? 'Unnamed venue')
                                            .toString();

                                    final town = (venue['town_city'] ?? '')
                                        .toString()
                                        .trim();

                                    final postcode = (venue['postcode'] ?? '')
                                        .toString()
                                        .trim();

                                    return ListTile(
                                      leading: Icon(
                                        id == currentOpponentId
                                            ? Icons.check_circle
                                            : Icons.sports,
                                      ),
                                      title: Text(name),
                                      subtitle:
                                          [
                                            town,
                                            postcode,
                                          ].where((s) => s.isNotEmpty).isEmpty
                                          ? null
                                          : Text(
                                              [
                                                if (town.isNotEmpty) town,
                                                if (postcode.isNotEmpty)
                                                  postcode,
                                              ].join(' • '),
                                            ),
                                      onTap: () =>
                                          Navigator.pop(sheetContext, id),
                                    );
                                  },
                                ),
                        ),

                        const SizedBox(height: 8),

                        OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );

      if (selectedId == null || !mounted) return;

      final clearingOpponent = selectedId == '__CLEAR__';

      // Nothing actually changed.
      if (!clearingOpponent && selectedId == currentOpponentId) {
        return;
      }

      final oldName =
          (_fixture?['opponent_venue']?['name'] ?? 'To be confirmed')
              .toString();

      String newName;

      if (clearingOpponent) {
        newName = 'To be confirmed';
      } else {
        final selectedVenue = venues.firstWhere(
          (v) => v['id'].toString() == selectedId,
        );

        newName = (selectedVenue['name'] ?? 'Selected opponent').toString();
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            clearingOpponent
                ? 'Set opponent to be confirmed?'
                : 'Change opponent?',
          ),
          content: Text(
            'Change the opponent from:\n\n'
            '$oldName\n\n'
            'to:\n\n'
            '$newName\n\n'
            'The fixture, rink bookings and team selections will remain unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(
                clearingOpponent ? 'Set to be confirmed' : 'Change opponent',
              ),
            ),
          ],
        ),
      );

      if (confirmed != true || !mounted) return;

      await _client
          .from('fixtures')
          .update({'opponent_venue_id': clearingOpponent ? null : selectedId})
          .eq('id', widget.fixtureId);

      try {
        await _client.rpc(
          'queue_fixture_opponent_changed_notifications',
          params: {
            'p_fixture_id': widget.fixtureId,
            'p_old_opponent_venue_id': currentOpponentId,
            'p_new_opponent_venue_id': clearingOpponent ? null : selectedId,
          },
        );
      } catch (e) {
        debugPrint(
          'Opponent changed but notifications could not be queued: $e',
        );
      }

      _didChangeFixture = true;

      await _reloadPreservingScroll();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            clearingOpponent
                ? 'Opponent set to To be confirmed.'
                : 'Opponent changed to $newName.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not change opponent: $e')));
    }
  }

  Future<void> _selectMemberPreselectSlot({
    required BuildContext context,
    required String fixtureRinkId,
    required int position,
    required String pickerTitle,
    required bool useFixtureSection,
    MemberPickerSectionFilter? initialSectionFilter,
  }) async {
    final oldMemberProfileId = _assignmentFor(
      fixtureRinkId: fixtureRinkId,
      position: position,
    )?['member_profile_id']?.toString();

    final selected = await Navigator.of(context).push<List<String>?>(
      MaterialPageRoute(
        builder: (_) => ClubMemberPickerPage(
          clubId: _fixture!['club_id'].toString(),
          title: pickerTitle,
          fixtureId: widget.fixtureId,
          useFixtureSection: useFixtureSection,
          initialSectionFilter:
              initialSectionFilter ?? _memberPickerSectionFilterForFixture(),
          allowMultiple: false,
          initialSelectedIds: {
            if (oldMemberProfileId != null && oldMemberProfileId.isNotEmpty)
              oldMemberProfileId,
          },
        ),
      ),
    );

    if (!mounted || selected == null) return;

    final newMemberProfileId = selected.isEmpty ? null : selected.first;

    if (newMemberProfileId == null || newMemberProfileId.isEmpty) {
      _clearDraftPreselectAssignment(
        fixtureRinkId: fixtureRinkId,
        position: position,
      );
      return;
    }

    _setDraftPreselectAssignment(
      fixtureRinkId: fixtureRinkId,
      position: position,
      memberProfileId: newMemberProfileId,
    );
  }

  Future<void> _changePreselectTeamStructure([
    Map<String, dynamic>? rink,
  ]) async {
    if (!_canMaintainMemberPreselectFixture ||
        _preselectDirty ||
        _changingPreselectStructure)
      return;
    final service = FixtureTeamStructureService(_client);
    final labels = await service.availablePhysicalRinks(widget.fixtureId);
    if (!mounted) return;
    if (rink == null && _typeLocked('lock_rinks')) return;
    String format =
        (rink?['format'] ??
                _selectedCompetitionType?['default_format'] ??
                'rinks')
            .toString();
    if (!FixtureTeamStructureService.formats.containsKey(format))
      format = 'rinks';
    String? physical = rink?['home_rink_label']?.toString();

    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            rink == null ? 'Add team' : 'Edit team ${rink['fixture_rink_no']}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: format,
                decoration: const InputDecoration(labelText: 'Format'),
                items: FixtureTeamStructureService.formats.entries
                    .map(
                      (entry) => DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                    )
                    .toList(),
                onChanged: _typeLocked('lock_format')
                    ? null
                    : (value) => setDialogState(() => format = value ?? format),
              ),
              if (_isHome) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: physical?.isEmpty == true ? null : physical,
                  decoration: const InputDecoration(
                    labelText: 'Physical rink (optional)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Not assigned'),
                    ),
                    ...{
                      ...labels,
                      if (physical != null && physical!.isNotEmpty) physical!,
                    }.map(
                      (label) => DropdownMenuItem<String?>(
                        value: label,
                        child: Text(label),
                      ),
                    ),
                  ],
                  onChanged: (value) => setDialogState(() => physical = value),
                ),
              ],
            ],
          ),
          actions: [
            if (rink != null && !_typeLocked('lock_rinks'))
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'delete'),
                child: const Text('Delete team'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete team?'),
          content: const Text(
            'Club members will remain in the selection but become unpositioned. External player and opponent names in this team will be removed.',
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
    setState(() => _changingPreselectStructure = true);
    try {
      await service.change(
        fixtureId: widget.fixtureId,
        action: choice == 'delete'
            ? 'delete'
            : (rink == null ? 'add' : 'update'),
        fixtureRinkId: rink?['id']?.toString(),
        format: format,
        homeRinkLabel: physical,
      );
      await _refreshFixtureRecord();
      await _loadMemberPreselectData();
      if (_isHome) await _loadRinkAvailability(showLoading: false);
      _didChangeFixture = true;
    } catch (error) {
      if (mounted) await _showSaveErrorDialog(error.toString());
    } finally {
      if (mounted) setState(() => _changingPreselectStructure = false);
    }
  }

  Widget _buildMemberPreselectEditorPlaceholder() {
    debugPrint(
      'MEMBER PRESELECT EDITOR: '
      'isMemberBookable=$_usesSimpleBookingWorkflow '
      'canManageTeam=$_canManageTeam '
      'canMaintain=$_canMaintainMemberPreselectFixture '
      'myMember=$_myMemberProfileId '
      'captain=${_fixture?['captain_member_profile_id']}',
    );

    return Card(
      margin: const EdgeInsets.only(top: 8, bottom: 20),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Players, opponents and rinks',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                ),
                if (_canMaintainMemberPreselectFixture &&
                    !_typeLocked('lock_rinks'))
                  ActionPill(
                    label: 'Add Team/Rink',
                    tone: ActionPillTone.green,
                    onPressed: _preselectDirty || _changingPreselectStructure
                        ? null
                        : _changePreselectTeamStructure,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _canMaintainMemberPreselectFixture
                  ? 'Make all selection changes, then use Confirm Team Changes at the top.'
                  : 'Current Pre-Select fixture assignments.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),

            if (_memberPreselectRinks.isEmpty)
              const Text(
                'No teams/rinks have been created for this fixture yet.',
                textAlign: TextAlign.center,
              )
            else
              for (final rink in _memberPreselectRinks) ...[
                Builder(
                  builder: (context) {
                    final rinkId = rink['id'].toString();
                    final teamNo = rink['fixture_rink_no'] ?? '';
                    final rinkLabel = (rink['home_rink_label'] ?? '')
                        .toString()
                        .trim();
                    final playersPerSide =
                        int.tryParse(
                          (rink['players_per_rink'] ?? '2').toString(),
                        ) ??
                        2;

                    final markerAssignment = _assignmentFor(
                      fixtureRinkId: rinkId,
                      position: 201,
                    );

                    final markerRequired =
                        _markerRequiredByRinkId[rinkId] == true;
                    final markerRequested =
                        _markerRequestByRinkId[rinkId] == true;
                    final markerMemberId =
                        markerAssignment?['member_profile_id']?.toString();
                    final markerAssigned =
                        markerMemberId != null && markerMemberId.isNotEmpty;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.black12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _fixture?['is_home'] == false
                                      ? 'Team $teamNo (Away fixture)'
                                      : rinkLabel.isEmpty
                                      ? 'Team $teamNo (Rink not assigned)'
                                      : 'Team $teamNo (Rink $rinkLabel)',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (_canMaintainMemberPreselectFixture)
                                ActionPill(
                                  label: 'Team setup',
                                  onPressed:
                                      _preselectDirty ||
                                          _changingPreselectStructure
                                      ? null
                                      : () =>
                                            _changePreselectTeamStructure(rink),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          for (
                            var playerNo = 1;
                            playerNo <= playersPerSide;
                            playerNo++
                          ) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Player $playerNo',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 3),
                                      Builder(
                                        builder: (context) {
                                          final assignment = _assignmentFor(
                                            fixtureRinkId: rinkId,
                                            position: playerNo,
                                          );

                                          final acceptance =
                                              assignment?['acceptance']
                                                  ?.toString();

                                          return OutlinedButton(
                                            style: assignment == null
                                                ? null
                                                : OutlinedButton.styleFrom(
                                                    backgroundColor:
                                                        _acceptanceBackgroundColor(
                                                          acceptance,
                                                        ),
                                                    foregroundColor:
                                                        _acceptanceForegroundColor(
                                                          acceptance,
                                                        ),
                                                  ),
                                            onPressed:
                                                _canMaintainMemberPreselectFixture
                                                ? () =>
                                                      _editPlayerPreselectSlot(
                                                        context: context,
                                                        fixtureRinkId: rinkId,
                                                        position: playerNo,
                                                        playerNo: playerNo,
                                                      )
                                                : null,
                                            child: Text(
                                              _memberLabelFromAssignment(
                                                assignment,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),

                                const SizedBox(width: 6),

                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        'Opponent $playerNo',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      const SizedBox(height: 3),
                                      Builder(
                                        builder: (context) {
                                          final assignment = _assignmentFor(
                                            fixtureRinkId: rinkId,
                                            position: 100 + playerNo,
                                          );

                                          final acceptance =
                                              assignment?['acceptance']
                                                  ?.toString();

                                          final isExternal =
                                              (assignment?['display_name'] ??
                                                      '')
                                                  .toString()
                                                  .trim()
                                                  .isNotEmpty;

                                          return OutlinedButton(
                                            style: assignment == null
                                                ? null
                                                : OutlinedButton.styleFrom(
                                                    backgroundColor: isExternal
                                                        ? Colors
                                                              .blueGrey
                                                              .shade50
                                                        : _acceptanceBackgroundColor(
                                                            acceptance,
                                                          ),
                                                    foregroundColor: isExternal
                                                        ? Colors
                                                              .blueGrey
                                                              .shade900
                                                        : _acceptanceForegroundColor(
                                                            acceptance,
                                                          ),
                                                  ),
                                            onPressed:
                                                _canMaintainMemberPreselectFixture
                                                ? () =>
                                                      _editOpponentPreselectSlot(
                                                        context: context,
                                                        fixtureRinkId: rinkId,
                                                        position:
                                                            100 + playerNo,
                                                        opponentNo: playerNo,
                                                      )
                                                : null,
                                            child: Text(
                                              _memberLabelFromAssignment(
                                                assignment,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],

                          const Divider(height: 24),

                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Marker required',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              markerRequired
                                  ? 'This rink needs one marker.'
                                  : 'No marker is needed for this rink.',
                            ),
                            value: markerRequired,
                            onChanged: !_canMaintainMemberPreselectFixture
                                ? null
                                : (value) {
                                    setState(() {
                                      _markerRequiredByRinkId[rinkId] = value;

                                      if (!value) {
                                        _markerRequestByRinkId[rinkId] = false;
                                        _memberPreselectAssignments.removeWhere(
                                          (assignment) =>
                                              assignment['fixture_rink_id']
                                                      ?.toString() ==
                                                  rinkId &&
                                              assignment['position'] == 201,
                                        );
                                      }

                                      _preselectDirty = true;
                                    });
                                  },
                          ),

                          if (markerRequired) ...[
                            Row(
                              children: [
                                const SizedBox(
                                  width: 80,
                                  child: Text('Marker'),
                                ),
                                Expanded(
                                  child: OutlinedButton(
                                    style: markerAssignment == null
                                        ? null
                                        : OutlinedButton.styleFrom(
                                            backgroundColor:
                                                _acceptanceBackgroundColor(
                                                  markerAssignment['acceptance']
                                                      ?.toString(),
                                                ),
                                            foregroundColor:
                                                _acceptanceForegroundColor(
                                                  markerAssignment['acceptance']
                                                      ?.toString(),
                                                ),
                                          ),
                                    onPressed:
                                        !_canMaintainMemberPreselectFixture
                                        ? null
                                        : () => _selectMemberPreselectSlot(
                                            context: context,
                                            fixtureRinkId: rinkId,
                                            position: 201,
                                            pickerTitle: 'Select Marker',
                                            useFixtureSection: false,
                                            initialSectionFilter:
                                                MemberPickerSectionFilter.open,
                                          ),
                                    child: Text(
                                      _memberLabelFromAssignment(
                                        markerAssignment,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),

                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: const Text('Ask for a marker'),
                              subtitle: Text(
                                markerAssigned
                                    ? 'Clear the named marker before opening a request.'
                                    : markerRequested
                                    ? 'An open request will be maintained for this rink.'
                                    : 'Request a volunteer marker for this rink.',
                              ),
                              value: markerRequested,
                              onChanged:
                                  !_canMaintainMemberPreselectFixture ||
                                      markerAssigned
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _markerRequestByRinkId[rinkId] =
                                            value == true;
                                        _markerRequiredByRinkId[rinkId] = true;
                                        _preselectDirty = true;
                                      });
                                    },
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],

            if (_isHome) ...[
              const SizedBox(height: 8),
              KeyedSubtree(
                key: _rinksSectionKey,
                child: _buildRinkAvailabilityCard(embedded: true),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showRinkBookingActions(Map<String, dynamic> rink) async {
    if (_preselectDirty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Save the player, opponent and marker changes before changing rink bookings.',
          ),
        ),
      );
      return;
    }

    final rinkLabel =
        (rink['rink_label'] ?? rink['label'] ?? rink['name'] ?? 'Rink')
            .toString();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 5,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade400,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),

                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade100,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.amber.shade700),
                      ),
                      child: Text(
                        rinkLabel,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.amber.shade900,
                        ),
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Rink booking actions',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Choose what you want to do with this rink booking.',
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),

                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => Navigator.pop(context, true),
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.orange.shade300),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.link_off,
                          color: Colors.orange.shade900,
                          size: 28,
                        ),

                        const SizedBox(width: 16),

                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Unassign rink',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                  color: Colors.orange.shade900,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _selectedCompetitionSelectionMode == 'open'
                                    ? 'Release the physical rink; keep the number of rinks required unchanged.'
                                    : 'Leave this team without a physical rink assignment.',
                                style: TextStyle(color: Colors.orange.shade800),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, false),
                  icon: const Icon(Icons.close),
                  label: const Text('Cancel'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed == true) {
      await _unassignRink(rink);
    }
  }

  Future<void> _unassignRink(Map<String, dynamic> rink) async {
    final fixtureRinkId = rink['fixture_rink_id']?.toString();

    if (fixtureRinkId == null || fixtureRinkId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not identify the rink assignment.'),
        ),
      );
      return;
    }

    try {
      await Supabase.instance.client
          .from('fixture_rinks')
          .update({'home_rink_label': null})
          .eq('id', fixtureRinkId);

      _didChangeFixture = true;

      if (!mounted) return;
      setState(() {
        _selectedBookedRink = null;
        for (final localRink in _memberPreselectRinks) {
          if (localRink['id']?.toString() == fixtureRinkId) {
            localRink['home_rink_label'] = null;
            break;
          }
        }
      });

      await _loadRinkAvailability(showLoading: false);
      if (!_isEventStyleFixture) {
        await _loadFixtureReadiness();
      }

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Rink unassigned.')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not unassign rink: $e')));
    }
  }

  bool _openingRinksDay = false;

  Future<void> _openRinksDay() async {
    final clubId = _fixture?['club_id']?.toString();
    final date = _startAtLocal;
    if (_openingRinksDay || clubId == null || date == null) return;
    _openingRinksDay = true;
    try {
      final club = await Supabase.instance.client
          .from('clubs')
          .select('name')
          .eq('id', clubId)
          .maybeSingle();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RinkDayViewScreen(
            clubId: clubId,
            clubName: club?['name']?.toString() ?? 'Club',
            date: DateTime(date.year, date.month, date.day),
            greenAreaId: _greenAreaId,
            fixtureId: widget.fixtureId,
          ),
        ),
      );
      if (mounted) await _loadRinkAvailability(showLoading: false);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open the Rinks view. Please try again.'),
          ),
        );
      }
    } finally {
      _openingRinksDay = false;
    }
  }

  Widget _buildRinkAvailabilitySection() {
    if (_greenAreaId == null || _startAtLocal == null || _endAtLocal == null) {
      return const Text(
        'Choose green, start time and end time to see rink availability.',
        textAlign: TextAlign.center,
      );
    }

    if (_loadingRinkAvailability) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_rinkAvailabilityError != null) {
      return Text(
        'Could not load rink availability: $_rinkAvailabilityError',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.red),
      );
    }

    if (_rinkAvailability.isEmpty) {
      return const Text(
        'No physical rinks found for this green.',
        textAlign: TextAlign.center,
      );
    }

    int asInt(dynamic v, int fallback) {
      if (v is int) return v;
      return int.tryParse((v ?? '').toString()) ?? fallback;
    }

    final first = _rinkAvailability.first;

    final totalRinks = asInt(first['total_rinks'], _rinkAvailability.length);

    final capacityBookedRinks = asInt(first['capacity_booked_rinks'], 0);

    final physicallyBookedRinks = asInt(first['physically_booked_rinks'], 0);

    final freeRinks = asInt(
      first['free_capacity_rinks'],
      totalRinks - capacityBookedRinks,
    );

    final unallocatedReservedRinks =
        (capacityBookedRinks - physicallyBookedRinks).clamp(0, totalRinks);

    // Capacity is valid when all overlapping fixture requirements fit
    // within the physical capacity of the green.
    final enoughRinks = capacityBookedRinks <= totalRinks;

    final isCancelled = _fixture?['cancelled_at'] != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'View rink bookings for this day',
          button: true,
          onLongPress: _openRinksDay,
          child: GestureDetector(
            onLongPress: _openRinksDay,
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: enoughRinks ? Colors.green.shade50 : Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: enoughRinks
                      ? Colors.green.shade300
                      : Colors.red.shade300,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    '$freeRinks of $totalRinks rinks free',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: enoughRinks
                          ? Colors.green.shade900
                          : Colors.red.shade900,
                    ),
                  ),

                  const SizedBox(height: 5),

                  Text(
                    '$capacityBookedRinks reserved by fixtures · '
                    '$physicallyBookedRinks physically allocated',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: enoughRinks
                          ? Colors.green.shade900
                          : Colors.red.shade900,
                    ),
                  ),

                  if (unallocatedReservedRinks > 0) ...[
                    const SizedBox(height: 5),
                    Text(
                      '$unallocatedReservedRinks reserved '
                      '${unallocatedReservedRinks == 1 ? 'rink is' : 'rinks are'} '
                      'still awaiting physical allocation',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.orange.shade900,
                      ),
                    ),
                  ],

                  if (!enoughRinks) ...[
                    const SizedBox(height: 5),
                    Text(
                      '${capacityBookedRinks - totalRinks} more '
                      '${capacityBookedRinks - totalRinks == 1 ? 'rink is' : 'rinks are'} '
                      'required than this green can provide',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.red.shade900,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        if (isCancelled) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
            child: Text(
              'Previously allocated rinks — no longer reserved',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Colors.grey.shade800,
              ),
            ),
          ),
        ],

        Column(
          children: _rinkAvailability.map((r) {
            final rinkLabel = (r['rink_label'] ?? r['label'] ?? r['name'] ?? '')
                .toString();
            final isBooked = r['is_booked'] == true;
            final bookedText = (r['booked_text'] ?? '').toString();

            final selectedTeamNo = _teamNoForSelectedRink(rinkLabel);

            final bookedFixtureId = r['booked_fixture_id']?.toString();

            final isBookedByThisFixture =
                bookedFixtureId != null && bookedFixtureId == widget.fixtureId;

            // Important:
            // If the rink is booked, trust the booking owner.
            // Only use _teamNoForSelectedRink for free/unbooked rink selection.
            final isSelected = isBooked
                ? isBookedByThisFixture
                : selectedTeamNo != null;

            final bgHex = (r['background_hex'] ?? '#FEE2E2').toString();
            final fgHex = (r['foreground_hex'] ?? '#991B1B').toString();

            final bookedBgColor = _colourFromHex(bgHex);
            final bookedFgColor = _colourFromHex(fgHex);

            final selectedBookedLabel =
                (_selectedBookedRink?['rink_label'] ??
                        _selectedBookedRink?['label'] ??
                        _selectedBookedRink?['name'] ??
                        '')
                    .toString();

            final isSelectedBooked =
                isBooked && selectedBookedLabel == rinkLabel;

            return InkWell(
              onTap: !_canMaintainFixtureRinks ? null : () => _handleRinkTap(r),
              onLongPress: !_canUnassignBookedRink(r)
                  ? null
                  : () => _showRinkBookingActions(r),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isSelectedBooked
                      ? Colors.amber.shade100
                      : isBooked
                      ? bookedBgColor
                      : isSelected
                      ? _selectedFixtureBgColor
                      : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    width: (isSelected || isSelectedBooked) ? 2 : 1,
                    color: isSelectedBooked
                        ? Colors.orange.shade700
                        : isBooked
                        ? bookedFgColor.withOpacity(isSelected ? 1 : 0.35)
                        : isSelected
                        ? _selectedFixtureFgColor
                        : Colors.green.shade300,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        isBooked
                            ? isSelectedBooked
                                  ? 'Selected booking — tap a free rink to move it, another booked rink to swap, or long-press to unassign'
                                  : bookedText
                            : isSelected
                            ? 'Selected for Team $selectedTeamNo'
                            : _selectedBookedRink != null
                            ? 'Free — tap to move selected booking here'
                            : 'Free',
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isSelectedBooked
                              ? Colors.orange.shade900
                              : isBooked
                              ? bookedFgColor
                              : isSelected
                              ? _selectedFixtureFgColor
                              : Colors.green.shade900,
                        ),
                      ),
                    ),

                    const SizedBox(width: 8),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isSelectedBooked
                            ? Colors.orange.shade100
                            : isBooked
                            ? Colors.white.withOpacity(0.28)
                            : Colors.green.shade100,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isSelectedBooked
                              ? Colors.orange.shade700
                              : isBooked
                              ? bookedFgColor.withOpacity(0.55)
                              : Colors.green.shade400,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isSelectedBooked) ...[
                            Icon(
                              Icons.swap_horiz,
                              size: 14,
                              color: Colors.orange.shade900,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            rinkLabel.isEmpty ? 'Rink' : rinkLabel,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: isSelectedBooked
                                  ? Colors.orange.shade900
                                  : isBooked
                                  ? bookedFgColor
                                  : Colors.green.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  bool _editingOpenRinks = false;

  bool get _canEditOpenRinkRequirements =>
      !_typeLocked('lock_rinks') &&
      _selectedCompetitionSelectionMode == 'open' &&
      !_isEventStyleFixture &&
      _fixture?['archived_at'] == null &&
      _canMaintainFixtureRinks;

  Future<void> _editOpenRinkRequirements() async {
    if (!_canEditOpenRinkRequirements || _editingOpenRinks) return;
    setState(() => _editingOpenRinks = true);
    try {
      // Fetch fresh slots, not the aggregated availability rows for the green.
      await _refreshFixtureRecord();
      await _loadMemberPreselectData();
      if (!mounted || !_canEditOpenRinkRequirements) return;
      final required = (_fixture?['rinks_required'] as int?) ?? 0;
      final snapshot = _memberPreselectRinks
          .map((r) => {'id': r['id'], 'home_rink_label': r['home_rink_label']})
          .toList();
      final assigned = snapshot
          .where(
            (r) => (r['home_rink_label'] ?? '').toString().trim().isNotEmpty,
          )
          .length;
      if (required < 1 || assigned > required) {
        throw StateError('The fixture rink records need checking.');
      }
      final changed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => OpenFixtureRinksDialog(
          initialRequired: required,
          assigned: assigned,
          maximum: 99,
          onSave: (count) async {
            try {
              await _client.rpc(
                'set_open_fixture_rinks_required',
                params: {
                  'p_fixture_id': widget.fixtureId,
                  'p_rinks_required': count,
                  'p_expected_rinks_required': required,
                  'p_expected_rinks': snapshot,
                },
              );
            } on PostgrestException catch (error) {
              throw error.message;
            }
          },
        ),
      );
      if (changed == true && mounted) {
        _didChangeFixture = true;
        _selectedBookedRink = null;
        await _reloadRinksPreservingScroll();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Rink requirements updated.')),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not edit rink requirements: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _editingOpenRinks = false);
    }
  }

  Future<void> _editMatchFee() async {
    if (!_canEditFixtureOperationalDetails) return;
    final previous = (_fixture?['match_fee_pence'] as num?)?.toInt();
    final result = await showDialog<MatchFeeEditResult>(
      context: context,
      builder: (_) => MatchFeeDialog(initialPence: previous),
    );
    if (result == null || !mounted || !_canEditFixtureOperationalDetails)
      return;
    try {
      await _client.rpc(
        'set_fixture_match_fee',
        params: {
          'p_fixture_id': widget.fixtureId,
          'p_match_fee_pence': result.pence,
          'p_expected_match_fee_pence': previous,
        },
      );
      await _refreshFixtureRecord();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update match fee: $error')),
        );
      }
    }
  }

  Widget _buildGreenAndRinkAvailabilityBlock(String greenName) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          greenName.isNotEmpty ? 'Rinks — $greenName' : 'Rinks',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 8),
        if (_canEditOpenRinkRequirements)
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              onPressed: _editingOpenRinks ? null : _editOpenRinkRequirements,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(
                'Rinks required: ${_fixture?['rinks_required']} · Edit',
              ),
            ),
          ),
        _buildRinkAvailabilitySection(),
      ],
    );
  }

  Widget _buildRinkAvailabilityCard({bool embedded = false}) {
    if (!_isHome || _greenAreaId == null) {
      return const SizedBox.shrink();
    }

    final rinksRequired =
        int.tryParse((_fixture?['rinks_required'] ?? '').toString()) ?? 0;

    if (rinksRequired <= 0) {
      return const SizedBox.shrink();
    }

    final content = _buildGreenAndRinkAvailabilityBlock(
      (_fixture?['green_areas']?['name'] ?? '').toString(),
    );

    if (embedded) {
      return content;
    }

    return Card(
      margin: const EdgeInsets.only(top: 8, bottom: 20),
      child: Padding(padding: const EdgeInsets.all(14), child: content),
    );
  }

  Future<void> _refreshCaptaincy() async {
    final officials = await _client
        .from('fixtures')
        .select(
          'captain_member_profile_id, vice_captain_member_profile_id, '
          'captain:member_profiles!fixtures_captain_member_profile_id_fkey(display_name), '
          'vice:member_profiles!fixtures_vice_captain_member_profile_id_fkey(display_name)',
        )
        .eq('id', widget.fixtureId)
        .single();
    if (!mounted) return;
    setState(() {
      _fixture = {...?_fixture, ...officials};
      _didChangeFixture = true;
    });
    // Keep the page and its scroll controller mounted. Recheck the controls
    // granted by this assignment without reloading unrelated fixture cards or
    // replacing any unsaved fixture/rink edits.
    await _loadPermissions();
  }

  Future<void> _refreshDetails() async {
    if (_refreshingDetails) return;
    if (_preselectDirty ||
        _teamNameCtrl.text.trim() != _savedFixtureLabel.trim() ||
        _dressCode != _savedDressCode ||
        _selectedTeamId != _savedTeamId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Save or discard your edits before refreshing.'),
        ),
      );
      return;
    }
    setState(() => _refreshingDetails = true);
    try {
      await _reloadPreservingScroll();
      if (!mounted) return;
      await _loadMyRsvp();
      if (!mounted) return;
      await _loadMemberPreselectData();
      if (!mounted) return;
      // Rink rows and the capacity summary must describe the same reload.
      // Assignments may have changed in another screen or admin session.
      await _loadRinkAvailability(showLoading: false);
      if (!mounted) return;
      setState(() => _detailsRefreshVersion++);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not refresh fixture: $e')),
        );
    } finally {
      if (mounted) setState(() => _refreshingDetails = false);
    }
  }

  Future<void> _reloadPreservingScroll() async {
    // Lightweight refresh: retain the mounted page and its natural scroll
    // position instead of replacing the body and restoring a pixel offset.
    await _refreshFixtureRecord();
    await _loadPermissions();
    await _loadMyTeamSelection();
    await _loadTeamNameLocked();

    if (_isEventStyleFixture) {
      if (_canManageEventAttendance) {
        await _loadEventRsvps();
      }
    } else {
      await _loadFixtureReadiness();
    }
  }

  Future<void> _refreshAfterTeamManagement() async {
    if (!mounted) return;

    try {
      // ManageTeamScreen can change the selection status, selected members,
      // rink assignments and publication/readiness state. Refresh every
      // parent-level value that depends on those records while preserving the
      // current fixture-details scroll position.
      await _refreshFixtureRecord();
      await _loadPermissions();
      await _loadMyTeamSelection();
      await _loadTeamNameLocked();

      final fixtureRinksRequired =
          int.tryParse((_fixture?['rinks_required'] ?? '0').toString()) ?? 0;

      if (fixtureRinksRequired > 0) {
        await _loadMemberPreselectData();
      } else if (mounted) {
        setState(() {
          _memberPreselectRinks = [];
          _memberPreselectAssignments = [];
          _markerRequiredByRinkId.clear();
          _markerRequestByRinkId.clear();
          _preselectDirty = false;
        });
      }

      if (_isEventStyleFixture) {
        if (_canManageEventAttendance) {
          await _loadEventRsvps();
        }
      } else {
        if (_isHome && _greenAreaId != null) {
          await _loadRinkAvailability(showLoading: false);
        }
        await _loadFixtureReadiness();
      }

      _didChangeFixture = true;
    } catch (e, stackTrace) {
      debugPrint('Fixture refresh after Manage Team failed: $e');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The team changes were saved, but the fixture details could not '
            'be fully refreshed. Reopen the fixture to reload them.',
          ),
        ),
      );
    }
  }

  Future<void> _confirmAndCancelFixture() async {
    final reasonController = TextEditingController();

    final choice = await showDialog<_CancelFixtureChoice>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Cancel or reschedule fixture?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose whether to cancel this fixture or reschedule it to '
                  'a new date and time.',
                ),
                const SizedBox(height: 12),
                const Text(
                  'Cancelling leaves the fixture visible in the diary as '
                  'cancelled and notifies the people involved.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Rescheduling creates a linked replacement fixture, carries '
                  'forward its assignments and notifies people of the new date.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: reasonController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    hintText:
                        'Why is the fixture being cancelled or rescheduled?',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.end,
          actionsOverflowAlignment: OverflowBarAlignment.end,
          actionsOverflowDirection: VerticalDirection.down,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Keep fixture'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(dialogContext).colorScheme.error,
              ),
              onPressed: () {
                Navigator.pop(dialogContext, _CancelFixtureChoice.cancel);
              },
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancel fixture'),
            ),
            FilledButton.icon(
              onPressed: _canCancelAndRescheduleFixture
                  ? () {
                      Navigator.pop(
                        dialogContext,
                        _CancelFixtureChoice.reschedule,
                      );
                    }
                  : null,
              icon: const Icon(Icons.event_repeat),
              label: const Text('Reschedule fixture'),
            ),
          ],
        );
      },
    );

    final reason = reasonController.text.trim();

    // Let the dialog route and its inherited widgets finish deactivating
    // before disposing its controller or pushing the reschedule page. Pushing
    // immediately can trip Flutter's `_dependents.isEmpty` assertion on
    // desktop even though the database request later succeeds.
    await WidgetsBinding.instance.endOfFrame;
    reasonController.dispose();

    if (choice == null || !mounted) return;

    if (choice == _CancelFixtureChoice.reschedule) {
      await _openRescheduleFixture(
        cancelBeforeReschedule: true,
        cancellationReason: reason.isEmpty ? null : reason,
      );
      return;
    }

    try {
      final queued = await _client.rpc(
        'cancel_fixture_safe',
        params: {
          'p_fixture_id': widget.fixtureId,
          'p_reason': reason.isEmpty ? null : reason,
        },
      );

      _didChangeFixture = true;

      await _reloadPreservingScroll();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Fixture cancelled. ${queued ?? 0} notification(s) queued.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not cancel fixture: $e')));
    }
  }

  Future<void> _openRescheduleFixture({
    bool cancelBeforeReschedule = false,
    String? cancellationReason,
  }) async {
    if (cancelBeforeReschedule) {
      if (!_canCancelAndRescheduleFixture) return;
    } else if (!_canRescheduleFixture) {
      return;
    }

    final startAt = _startAtLocal;
    final endAt = _endAtLocal;

    if (startAt == null || endAt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Fixture has no valid start/end time.')),
      );
      return;
    }

    final newFixtureId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _RescheduleFixturePage(
          fixtureId: widget.fixtureId,
          initialStartAt: startAt,
          initialEndAt: endAt,
          cancelBeforeReschedule: cancelBeforeReschedule,
          cancellationReason: cancellationReason,
        ),
      ),
    );

    if (!mounted || newFixtureId == null || newFixtureId.isEmpty) return;

    _didChangeFixture = true;
    await Navigator.of(context).pushReplacement<bool, bool>(
      MaterialPageRoute<bool>(
        builder: (_) => FixtureDetailsPage(fixtureId: newFixtureId),
      ),
      result: true,
    );
  }

  Future<void> _openLinkedFixture(String fixtureId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FixtureDetailsPage(fixtureId: fixtureId),
      ),
    );

    if (!mounted) return;

    await _reloadPreservingScroll();
  }

  Widget _buildRescheduleLinkCard() {
    final rescheduledTo = _rescheduledToFixture;
    final rescheduledFrom = _rescheduledFromFixture;

    // ------------------------------------------------------------
    // OLD CANCELLED FIXTURE -> NEW REPLACEMENT
    // ------------------------------------------------------------
    if (rescheduledTo != null) {
      final fixtureId = rescheduledTo['id']?.toString();
      final startRaw = rescheduledTo['start_at']?.toString();

      final newStart = startRaw == null || startRaw.isEmpty
          ? null
          : parseClubTime(startRaw);

      return Card(
        color: Colors.blue.shade50,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.event_repeat, color: Colors.blue.shade800),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'RESCHEDULED',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: Colors.blue.shade900,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              const Text('This cancelled fixture has been rescheduled.'),

              if (newStart != null) ...[
                const SizedBox(height: 6),
                Text(
                  'New fixture: '
                  '${DateFormat('EEEE d MMMM yyyy').format(newStart)} '
                  'at ${DateFormat('HH:mm').format(newStart)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],

              if (fixtureId != null && fixtureId.isNotEmpty) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _openLinkedFixture(fixtureId),
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('View rescheduled fixture'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // ------------------------------------------------------------
    // NEW FIXTURE -> OLD CANCELLED ORIGINAL
    // ------------------------------------------------------------
    if (rescheduledFrom != null) {
      final fixtureId = rescheduledFrom['id']?.toString();
      final startRaw = rescheduledFrom['start_at']?.toString();

      final oldStart = startRaw == null || startRaw.isEmpty
          ? null
          : parseClubTime(startRaw);

      return Card(
        color: Colors.blueGrey.shade50,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.history, color: Colors.blueGrey.shade800),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'RESCHEDULED FIXTURE',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: Colors.blueGrey.shade900,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              const Text(
                'This fixture replaces a previously cancelled fixture.',
              ),

              if (oldStart != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Originally scheduled for '
                  '${DateFormat('EEEE d MMMM yyyy').format(oldStart)} '
                  'at ${DateFormat('HH:mm').format(oldStart)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],

              if (fixtureId != null && fixtureId.isNotEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _openLinkedFixture(fixtureId),
                  icon: const Icon(Icons.history),
                  label: const Text('View original fixture'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildFixtureReadinessCard() {
    if (_selectedCompetitionSelectionMode == 'open') {
      return const OpenSessionCommunicationsCard();
    }
    final readiness = _readiness;

    if (_loadingReadiness) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('Checking fixture readiness...'),
            ],
          ),
        ),
      );
    }

    if (readiness == null) return const SizedBox.shrink();

    final Color color;
    final IconData icon;
    final String title;

    switch (readiness.status) {
      case 'communications_complete':
        color = Colors.green;
        icon = Icons.check_circle;
        title = 'Communications complete';
        break;
      case 'ready_to_publish':
        color = Colors.green;
        icon = Icons.check_circle_outline;
        title = 'Ready for publication';
        break;
      case 'ready_to_send':
      case 'preparation_required':
      case 'team_sheets_required':
        color = Colors.blue;
        icon = Icons.info_outline;
        title = 'Communications in progress';
        break;
      case 'fixture_correction_required':
      case 'draft_incomplete':
        color = Colors.orange;
        icon = Icons.warning_amber;
        title = 'Fixture setup needs attention';
        break;
      case 'email_failures':
        color = Colors.red;
        icon = Icons.error_outline;
        title = 'Email delivery problem';
        break;
      default:
        color = Colors.blueGrey;
        icon = Icons.info_outline;
        title = 'Fixture status';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(readiness.message),
                  if (readiness.blockingIssues.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final issue in readiness.blockingIssues.take(4))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('• '),
                            Expanded(child: Text(issue)),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _loadRepeatOpponentVenues() async {
    final clubId = _fixture?['club_id']?.toString();
    if (clubId == null || clubId.isEmpty) return const [];

    final rows = await _client
        .from('venues')
        .select('id, name')
        .eq('club_id', clubId)
        .eq('is_home_venue', false)
        .order('name');

    return List<Map<String, dynamic>>.from(rows);
  }

  Future<bool> _confirmRepeatFixtures(
    List<RepeatFixtureDate> dates,
    List<Map<String, dynamic>> opponentVenues,
  ) async {
    String? opponentName(String? id) {
      if (id == null) return null;
      for (final venue in opponentVenues) {
        if (venue['id']?.toString() == id) return venue['name']?.toString();
      }
      return null;
    }

    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Create ${dates.length} fixtures?'),
            content: SizedBox(
              width: 520,
              child: ListView(
                shrinkWrap: true,
                children: dates.map((date) {
                  final venue = opponentName(date.opponentVenueId);
                  return ListTile(
                    title: Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatFullDate(date.date),
                    ),
                    subtitle: Text(
                      repeatFixtureHeading(
                        isEvent: _isEventStyleFixture,
                        isInternal: _selectedCompetitionIsInternal,
                        isHome: date.isHome,
                        opponent: venue,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Back'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create fixtures'),
              ),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _showRepeatResults(
    List<ExistingFixtureRepeatResult> results,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Repeat fixture results'),
        content: SizedBox(
          width: 520,
          child: ListView(
            shrinkWrap: true,
            children: results.map((result) {
              return ListTile(
                leading: Icon(
                  result.success ? Icons.check_circle : Icons.error,
                  color: result.success ? Colors.green : Colors.red,
                ),
                title: Text(
                  MaterialLocalizations.of(context).formatFullDate(result.date),
                ),
                subtitle: Text(result.message),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _openRepeatFixturePlanner() async {
    final start = _startAtLocal;
    final end = _endAtLocal;
    if (start == null || end == null || _repeatingFixture) return;

    final requiresOpponent =
        !_isEventStyleFixture && !_selectedCompetitionIsInternal;

    try {
      final opponentVenues = requiresOpponent
          ? await _loadRepeatOpponentVenues()
          : <Map<String, dynamic>>[];
      if (!mounted) return;

      final planned = await Navigator.of(context).push<List<RepeatFixtureDate>>(
        MaterialPageRoute(
          builder: (_) => RepeatFixturePlannerPage(
            startDateTime: start,
            excludedDate: start,
            requiresOpponent: requiresOpponent,
            opponentVenues: opponentVenues,
          ),
        ),
      );
      if (!mounted || planned == null) return;

      final dates = planned.where((date) => date.enabled).toList();
      if (dates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No repeat dates were selected.')),
        );
        return;
      }

      if (!await _confirmRepeatFixtures(dates, opponentVenues) || !mounted) {
        return;
      }

      setState(() => _repeatingFixture = true);
      final preferredRinkLabels = _memberPreselectRinks
          .map((rink) => (rink['home_rink_label'] ?? '').toString().trim())
          .where((label) => label.isNotEmpty)
          .toList();

      final results = await RepeatExistingFixtureService(_client).create(
        sourceFixtureId: widget.fixtureId,
        sourceStart: start,
        duration: end.difference(start),
        dates: dates,
        preferredRinkLabels: preferredRinkLabels,
      );
      if (!mounted) return;

      if (results.any((result) => result.success)) {
        _didChangeFixture = true;
      }
      await _showRepeatResults(results);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not repeat fixture: $error')),
      );
    } finally {
      if (mounted) setState(() => _repeatingFixture = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Fixture details'),
          actions: [
            if (_canDeleteFixture)
              IconButton(
                tooltip: 'Delete fixture',
                icon: const Icon(Icons.delete_outline),
                onPressed: _confirmAndDelete,
              ),
          ],
        ),
        body: Center(child: Text('Error: $_error')),
      );
    }

    final fixture = _fixture!;

    final competitionType =
        fixture['competition_type'] as Map<String, dynamic>?;
    final competitionColourScheme =
        competitionType?['colour_scheme'] as Map<String, dynamic>?;
    final fixtureTypeBg = competitionColourScheme != null
        ? colorFromHex(
            competitionColourScheme['background_hex']?.toString(),
            fallback: Colors.grey.shade200,
          )
        : null;
    final fixtureTypeFg = competitionColourScheme != null
        ? colorFromHex(
            competitionColourScheme['foreground_hex']?.toString(),
            fallback: Colors.black87,
          )
        : null;

    final competitionTypeName = (competitionType?['name'] ?? '')
        .toString()
        .trim();
    final competitionSelectionMode =
        (fixture['participation_mode'] ??
                competitionType?['selection_mode'] ??
                '')
            .toString()
            .trim();
    final isInternalFixtureType = competitionType?['is_internal'] == true;

    final selectionMode = competitionSelectionMode
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');

    final usesRinks = competitionType?['uses_rinks'] != false;
    final isEventStyleFixture = !usesRinks;

    final isPreselectFixture = selectionMode == 'preselect';
    final isTeamFixture = selectionMode == 'team';
    final isOpenSessionFixture = selectionMode == 'open';

    final isRsvpFixture =
        selectionMode == 'rsvp' ||
        (fixture['requires_rsvp'] == true &&
            !isPreselectFixture &&
            !isTeamFixture &&
            !isOpenSessionFixture);

    final rawIsHome = fixture['is_home'];

    final isHome = switch (rawIsHome) {
      bool value => value,
      num value => value != 0,
      String value => value.toLowerCase() == 'true' || value == '1',
      _ => true,
    };

    final modeLabel = isPreselectFixture
        ? 'Pre-Select'
        : isTeamFixture
        ? 'Team'
        : isOpenSessionFixture
        ? 'Open Session'
        : 'RSVP';

    final pageTitle = isEventStyleFixture
        ? 'Event Details'
        : '${isHome ? 'Home' : 'Away'} $modeLabel Fixture Details';

    final fixtureLabel = (fixture['team_name'] ?? '').toString().trim();

    final displayFixtureLabel = isEventStyleFixture
        ? (fixtureLabel.isNotEmpty ? fixtureLabel : competitionTypeName)
        : isPreselectFixture
        ? (fixtureLabel.isNotEmpty ? fixtureLabel : competitionTypeName)
        : (competitionTypeName.isNotEmpty ? competitionTypeName : fixtureLabel);

    final teamRow = fixture['team'] as Map<String, dynamic>?;
    final teamName = (teamRow?['name'] ?? fixture['team_name'] ?? '')
        .toString()
        .trim();

    final startAt = fixture['start_at'] as String?;
    final when = startAt != null
        ? parseClubTime(startAt)
        : toClubTime(DateTime.now());

    final endAt = fixture['end_at'] as String?;
    final endWhen = endAt != null
        ? parseClubTime(endAt)
        : when.add(const Duration(hours: 2));

    final opponent = (fixture['opponent_venue']?['name'] ?? '')
        .toString()
        .trim();
    final green = (fixture['green_areas']?['name'] as String?) ?? '';
    final section = (fixture['section'] as String?) ?? '';

    final myClubName = opponent.trim();

    final matchHeader = isEventStyleFixture
        ? (displayFixtureLabel.isNotEmpty ? displayFixtureLabel : 'Event')
        : isPreselectFixture
        ? preselectFixtureHeading(displayFixtureLabel,
            isInternal: isInternalFixtureType)
        : fixtureTitleUnified(fixture, myClubName: myClubName);

    final fixtureTeamName =
        (fixture['team']?['name'] ?? fixture['team_name'] ?? '')
            .toString()
            .trim();

    final lockedFixtureLabel = isEventStyleFixture
        ? (competitionTypeName.isNotEmpty ? competitionTypeName : 'Event')
        : isPreselectFixture
        ? 'Pre-Select Fixture'
        : isTeamFixture
        ? 'Team Fixture'
        : isOpenSessionFixture
        ? 'Open Session'
        : 'RSVP Fixture';

    final isWorkflowLocked = _teamNameLocked || isPreselectFixture;

    final fixtureTypeLabel = isPreselectFixture
        ? 'Pre-Select Fixture'
        : isTeamFixture
        ? 'Team Fixture'
        : isOpenSessionFixture
        ? 'Open Session'
        : 'RSVP Fixture';

    final fixtureTypeHelpText = isPreselectFixture
        ? 'Players are pre-selected for this fixture.'
        : isOpenSessionFixture
        ? 'This fixture is an open session. Members do not need to RSVP or accept team selection.'
        : isWorkflowLocked
        ? 'This fixture workflow can no longer be changed.'
        : isTeamFixture
        ? 'This fixture uses a team-based workflow.'
        : 'This fixture uses RSVP availability.';

    final rinks = (fixture['rinks_required'] as int?) ?? 0;
    final ppr = (fixture['players_per_rink'] as int?) ?? 4;
    final fixtureTypeDressCode = _normaliseDressCode(
      competitionType?['dress_code'],
    );

    final orientation = fixture['orientation'] as String?;
    final ga = fixture['green_areas'] as Map<String, dynamic>?;
    final greenDiscipline = ga?['discipline'] as String?;
    final greenOrientationMode = ga?['orientation_mode'] as String?;

    final showOrientation =
        isHome &&
        greenDiscipline == 'outdoor' &&
        greenOrientationMode != 'not_applicable';

    final captainName = (fixture['captain']?['display_name'] as String?) ?? '';
    final viceName = (fixture['vice']?['display_name'] as String?) ?? '';

    final myTeamSelection = _myTeamSelection;
    final canRespondToTeamSelection = _canWrite && myTeamSelection != null;
    final canManageTeam = _canManageTeam;
    final canViewTeam = _canViewTeam;

    final ts = fixture['ts'];
    String? teamSelectionStatus;
    if (ts is Map<String, dynamic>) {
      teamSelectionStatus = ts['status']?.toString();
    } else if (ts is List && ts.isNotEmpty) {
      teamSelectionStatus = (ts.first as Map<String, dynamic>?)?['status']
          ?.toString();
    }

    final isPublished = teamSelectionStatus == 'published';

    final isRescheduledFixture = fixture['rescheduled_from_fixture_id'] != null;

    final showRsvpControls =
        isRsvpFixture && (!isPublished || isRescheduledFixture);

    final canChangeOpponent =
        isHome &&
        !isInternalFixtureType &&
        !isOpenSessionFixture &&
        !isEventStyleFixture &&
        _canEditFixture;

    final isCancelled = _fixture?['cancelled_at'] != null;
    final showAcceptance =
        isPublished &&
        !isCancelled &&
        !isEventStyleFixture &&
        !isOpenSessionFixture &&
        canRespondToTeamSelection;
    final showAvailability =
        !isCancelled &&
        !isEventStyleFixture &&
        !showAcceptance &&
        showRsvpControls &&
        _canRsvpToFixture &&
        _isEligibleForFixtureSection(fixture);
    final responseNeeded =
        (showAcceptance &&
            !['accepted', 'declined'].contains(_myTeamSelectionStatus)) ||
        (showAvailability && !['yes', 'maybe', 'no'].contains(_myRsvp));

    return PreselectLeaveGuard(
      hasChanges: _preselectDirty,
      saving: _savingPreselect,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () => Navigator.maybePop(context, _didChangeFixture),
          ),
          title: Text(pageTitle),
          actions: [
            if (_canMaintainMemberPreselectFixture && _preselectDirty)
              FilledButton.icon(
                onPressed: _savingPreselect ? null : _savePreselectState,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                ),
                icon: _savingPreselect
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle),
                label: Text(
                  _savingPreselect ? 'Saving...' : 'Confirm Team Changes',
                ),
              ),
            IconButton(
              tooltip: 'Refresh fixture',
              onPressed:
                  _refreshingDetails ||
                      _savingPreselect ||
                      _savingTeam ||
                      _savingTeamName
                  ? null
                  : _refreshDetails,
              icon: _refreshingDetails
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
            if (_canRepeatFixture)
              IconButton(
                tooltip: 'Repeat fixture',
                icon: _repeatingFixture
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.copy_all_outlined),
                onPressed: _repeatingFixture ? null : _openRepeatFixturePlanner,
              ),

            if (_canRescheduleMemberBooking)
              IconButton(
                tooltip: 'Reschedule booking',
                icon: const Icon(Icons.event_repeat),
                onPressed: _rescheduleMemberBooking,
              ),

            if (_canRescheduleFixture)
              IconButton(
                tooltip: 'Reschedule fixture',
                icon: const Icon(Icons.event_repeat),
                onPressed: _openRescheduleFixture,
              ),

            if (_canCancelFixture)
              IconButton(
                tooltip: 'Cancel or reschedule fixture',
                icon: const Icon(Icons.event_busy_outlined),
                onPressed: _confirmAndCancelFixture,
              ),

            if (_canDeleteFixture)
              IconButton(
                tooltip: 'Delete fixture',
                icon: const Icon(Icons.delete_outline),
                onPressed: _confirmAndDelete,
              ),

            IconButton(
              tooltip: isEventStyleFixture
                  ? 'Send Event Message'
                  : 'Send Fixture Message',
              icon: const Icon(Icons.message),
              onPressed: !_canEditFixtureOperationalDetails
                  ? null
                  : () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FixtureMessageScreen(
                            fixtureId: widget.fixtureId,
                            currentMemberProfileId: _currentMemberId,
                            senderName: _fixtureMessageSenderName,
                          ),
                        ),
                      );
                    },
            ),
          ],
        ),
        bottomNavigationBar: responseNeeded
            ? SafeArea(
                child: Material(
                  color: const Color(0xFFFFF3CD),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notification_important_outlined,
                          color: Colors.black87,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Response needed',
                            style: TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _scrollController.animateTo(
                            0,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                          ),
                          child: const Text('Respond'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : null,
        body: Stack(
          children: [
            Positioned.fill(
              child: ListView(
                key: PageStorageKey<String>(
                  'fixture-details-${widget.fixtureId}',
                ),
                controller: _scrollController,
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: fixtureTypeBg ?? Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color:
                            fixtureTypeFg?.withOpacity(0.25) ?? Colors.black12,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                lockedFixtureLabel,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      color: fixtureTypeFg,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                            if (isInternalFixtureType &&
                                isPreselectFixture &&
                                usesRinks &&
                                competitionType?['bookable_by_members'] == true)
                              Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: OutlinedButton.icon(
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => FixtureScorecardScreen(
                                        fixtureId: widget.fixtureId,
                                      ),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.scoreboard_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Score Card'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: const Color(0xfffff3b0),
                                    foregroundColor: const Color(0xff3a3210),
                                    side: const BorderSide(
                                      color: Color(0xff655516),
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            if ((canManageTeam ||
                                    (isPublished && canViewTeam)) &&
                                !isOpenSessionFixture &&
                                !_usesSimpleBookingWorkflow)
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'fixture-header-team-action',
                                ),
                                onPressed: _openTeamFromFixture,
                                icon: const Icon(Icons.groups_outlined),
                                label: Text(
                                  canManageTeam && !isCancelled
                                      ? 'Manage Team'
                                      : 'View Team',
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: fixtureTypeFg,
                                  side: BorderSide(
                                    color:
                                        fixtureTypeFg ??
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${DateFormat('EEEE d MMMM yyyy').format(when)} · '
                          '${DateFormat('HH:mm').format(when)}',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: fixtureTypeFg),
                        ),
                      ],
                    ),
                  ),

                  CompetitionDeadlineWarning(
                    scheduledClubTime: when,
                    playBy: _competitionPlayBy,
                  ),

                  if (showAcceptance)
                    FixtureResponsePanel(
                      acceptance: true,
                      status: _myTeamSelectionStatus,
                      onResponse: _respondToTeamSelection,
                    ),
                  if (showAvailability)
                    FixtureResponsePanel(
                      status: _myRsvp,
                      onResponse: (status) => _setRsvp(
                        status,
                        {
                          'yes': 'Available',
                          'maybe': 'Maybe',
                          'no': 'Not available',
                        }[status]!,
                      ),
                    ),

                  if (fixture['rescheduled_to_fixture_id'] != null ||
                      fixture['rescheduled_from_fixture_id'] != null) ...[
                    const SizedBox(height: 12),
                    _buildRescheduleLinkCard(),
                  ],

                  const SizedBox(height: 12),

                  if (_canViewFixtureMaintenanceStatus) ...[
                    _buildFixtureReadinessCard(),
                    const SizedBox(height: 16),
                  ],

                  if (_canManageCompetitionBooking) ...[
                    FilledButton.icon(
                      icon: const Icon(Icons.event_available),
                      label: const Text('Reschedule competition booking'),
                      onPressed: () async {
                        final changed = await Navigator.of(context).push<bool>(
                          MaterialPageRoute(
                            builder: (_) => CompetitionFixtureManagementScreen(
                              fixtureId: widget.fixtureId,
                            ),
                          ),
                        );
                        if (!mounted) return;
                        if (changed == true) _didChangeFixture = true;
                        await _refreshDetails();
                      },
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    matchHeader,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),

                  const SizedBox(height: 10),

                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!isEventStyleFixture)
                        AppBadge(text: isHome ? 'HOME' : 'AWAY'),

                      if (displayFixtureLabel.isNotEmpty)
                        AppBadge(text: displayFixtureLabel.toUpperCase()),

                      if (!isEventStyleFixture && section.isNotEmpty)
                        AppBadge(text: section.toUpperCase()),

                      if (isPreselectFixture && _dressCode != 'open')
                        AppBadge(text: _dressCode.toUpperCase()),

                      if (!isEventStyleFixture) ...[
                        AppBadge(text: _formatLabel(ppr).toUpperCase()),
                        AppBadge(text: '$rinks TEAMS'),
                      ],

                      if (!isEventStyleFixture && isHome && green.isNotEmpty)
                        AppBadge(text: 'GREEN: $green'),

                      if (!isEventStyleFixture)
                        _canEditFixtureOperationalDetails
                            ? ActionPill(
                                label: fixture['match_fee_pence'] == null
                                    ? 'Match fee: not set · Edit'
                                    : 'Match fee: £${matchFeeAmount((fixture['match_fee_pence'] as num).toInt())} · Edit',
                                onPressed: _editMatchFee,
                              )
                            : AppBadge(
                                text: fixture['match_fee_pence'] == null
                                    ? 'MATCH FEE: NOT SET'
                                    : 'MATCH FEE: £${matchFeeAmount((fixture['match_fee_pence'] as num).toInt())}',
                              ),

                      if (!isEventStyleFixture && showOrientation)
                        AppBadge(
                          text:
                              'ORIENTATION: ${(orientation ?? 'NOT SET').replaceAll('_', ' ').toUpperCase()}',
                        ),
                    ],
                  ),

                  if (isHome &&
                      !isInternalFixtureType &&
                      !isOpenSessionFixture &&
                      !isEventStyleFixture) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          Icons.sports_outlined,
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Opponent:',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            opponent.isEmpty ? 'To be confirmed' : opponent,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (canChangeOpponent)
                          TextButton.icon(
                            onPressed: _changeHomeOpponent,
                            icon: Icon(
                              opponent.isEmpty
                                  ? Icons.add
                                  : Icons.edit_outlined,
                              size: 17,
                            ),
                            label: Text(opponent.isEmpty ? 'Set' : 'Change'),
                          ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 12),

                  _buildFixtureVenueCard(),

                  if (!isEventStyleFixture) ...[
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () => _openSpecialInstructions(
                          isPublished && !isCancelled,
                        ),
                        style:
                            (fixture['notes'] ?? '')
                                .toString()
                                .trim()
                                .isNotEmpty
                            ? OutlinedButton.styleFrom(
                                backgroundColor: Colors.amber.shade100,
                                foregroundColor: Colors.brown.shade900,
                                side: BorderSide(color: Colors.amber.shade700),
                              )
                            : null,
                        icon: Icon(
                          (fixture['notes'] ?? '').toString().trim().isNotEmpty
                              ? Icons.info
                              : Icons.info_outline,
                        ),
                        label: Text(
                          (fixture['notes'] ?? '').toString().trim().isNotEmpty
                              ? 'Special Instructions • Added'
                              : 'Special Instructions',
                        ),
                      ),
                    ),
                  ],

                  if (isEventStyleFixture) ...[
                    const SizedBox(height: 12),
                    _buildEventRsvpCard(),
                    const SizedBox(height: 4),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Event information',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (_canEditFixtureInformation)
                                  TextButton.icon(
                                    onPressed: _editFixtureInformation,
                                    icon: const Icon(Icons.edit_outlined),
                                    label: const Text('Edit'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              (fixture['notes'] ?? '').toString().trim().isEmpty
                                  ? 'No information has been added.'
                                  : (fixture['notes'] ?? '').toString(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _buildEventOrganisersCard(),
                  ],

                  const SizedBox(height: 20),

                  if (!isEventStyleFixture &&
                      _canViewFixtureSettings &&
                      (isPreselectFixture || !isWorkflowLocked)) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Fixture settings',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              fixtureTypeHelpText,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),

                            if (isPreselectFixture) ...[
                              const SizedBox(height: 16),
                              const Text(
                                'Fixture label',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _teamNameCtrl,
                                enabled: _canEditFixtureLabel,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  hintText:
                                      'e.g. Club Championship Semi-final or Mixed Singles',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              if (_canEditFixtureLabel) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: ElevatedButton(
                                    style: _fixtureDetailsDirty
                                        ? ElevatedButton.styleFrom(
                                            backgroundColor:
                                                _unsavedSaveButtonColor,
                                            foregroundColor: Colors.white,
                                          )
                                        : null,
                                    onPressed: _savingTeam
                                        ? null
                                        : () => _saveFixtureDetails(
                                            includeDressCode: true,
                                          ),
                                    child: _savingTeam
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Save'),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                value: _dressCode,
                                decoration: const InputDecoration(
                                  labelText: 'Dress Code',
                                  border: OutlineInputBorder(),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'open',
                                    child: Text('Open'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'whites',
                                    child: Text('Whites'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'greys',
                                    child: Text('Greys'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'blacks',
                                    child: Text('Blacks'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'jackets',
                                    child: Text('Jackets'),
                                  ),
                                ],
                                onChanged: !_canEditFixtureLabel
                                    ? null
                                    : (value) {
                                        if (value == null) return;
                                        setState(() => _dressCode = value);
                                      },
                              ),
                              if (_canEditFixtureLabel) ...[
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () => setState(
                                      () => _dressCode = fixtureTypeDressCode,
                                    ),
                                    icon: const Icon(Icons.restart_alt),
                                    label: const Text(
                                      'Reset Dress Code to Fixture Type default',
                                    ),
                                  ),
                                ),
                              ],
                            ],

                            if (!isWorkflowLocked) ...[
                              const SizedBox(height: 16),

                              if (isTeamFixture) ...[
                                const Text(
                                  'Team',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 8),
                                DropdownButtonFormField<String>(
                                  value: _selectedTeamId,
                                  decoration: const InputDecoration(
                                    hintText: 'Select a team',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _teams.map((t) {
                                    return DropdownMenuItem(
                                      value: t['id'].toString(),
                                      child: Text(t['name'].toString()),
                                    );
                                  }).toList(),
                                  onChanged: (v) =>
                                      setState(() => _selectedTeamId = v),
                                ),
                              ] else ...[
                                const Text(
                                  'Fixture label',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _teamNameCtrl,
                                  enabled: _canEditFixtureLabel,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    hintText:
                                        'Enter fixture details (optional)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ],

                              const SizedBox(height: 8),

                              if (_canEditFixtureLabel)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: ElevatedButton(
                                    style: _fixtureDetailsDirty
                                        ? ElevatedButton.styleFrom(
                                            backgroundColor:
                                                _unsavedSaveButtonColor,
                                            foregroundColor: Colors.white,
                                          )
                                        : null,
                                    onPressed: _savingTeam
                                        ? null
                                        : _saveFixtureDetails,
                                    child: _savingTeam
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Save'),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEventStyleFixture
                                ? 'Event timing'
                                : 'Fixture timing',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          FixtureBookingRulesHint(
                            type: _selectedCompetitionType,
                            windows: _bookingWindows,
                            privileged: _bookingRulesPrivileged,
                            home: _fixture?['is_home'] != false,
                          ),
                          FixtureTimingControls(
                            start: DateFormat('EEE d MMM yyyy, h:mm a')
                                .format(when)
                                .replaceAll('AM', 'a.m.')
                                .replaceAll('PM', 'p.m.'),
                            end: DateFormat('EEE d MMM yyyy, h:mm a')
                                .format(endWhen)
                                .replaceAll('AM', 'a.m.')
                                .replaceAll('PM', 'p.m.'),
                            onEditStart: _canEditFixtureOperationalDetails
                                ? _editStartTime
                                : null,
                            onEditEnd: _canEditFixtureOperationalDetails
                                ? _editEndTime
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  if (isEventStyleFixture) ...[
                    _buildEventAttendanceSummary(),
                    const SizedBox(height: 8),
                  ],

                  if (!isEventStyleFixture) ...[
                    if (isRsvpFixture && isPublished && !showRsvpControls) ...[
                      const SizedBox(height: 24),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'RSVP closed — fixture has been published.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ),
                    ],

                    if (isRsvpFixture && !isPublished) ...[
                      CaptainViewSection(fixture: fixture),
                    ],

                    Text(
                      FixtureOfficialLabels.forFixture(fixture).heading,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 8),

                    SetCaptainSection(
                      key: ValueKey(
                        'captaincy-${fixture['captain_member_profile_id']}-${fixture['vice_captain_member_profile_id']}',
                      ),
                      fixture: fixture,
                      readOnly: isCancelled || !_canAssignCaptaincy,
                      onSaved: _refreshCaptaincy,
                    ),
                    if (!isCancelled &&
                        (competitionType?['uses_stewards'] == true))
                      StewardVolunteerSection(
                        labels: FixtureOfficialLabels.forFixture(fixture),
                        fixtureId: widget.fixtureId,
                        onAssigned: _refreshCaptaincy,
                      ),

                    if (!_usesSimpleBookingWorkflow) ...[
                      const SizedBox(height: 12),
                      KeyedSubtree(
                        key: _rinksSectionKey,
                        child: _buildRinkAvailabilityCard(),
                      ),
                    ],

                    if (_canViewMemberPreselectFixture) ...[
                      _buildMemberPreselectEditorPlaceholder(),
                    ],

                    if (!_usesSimpleBookingWorkflow &&
                        !isOpenSessionFixture &&
                        canViewTeam) ...[
                      const SizedBox(height: 12),
                      TeamSection(
                        key: ValueKey(
                          '${widget.fixtureId}-$_detailsRefreshVersion-'
                          '${_myTeamSelectionStatus ?? ''}-'
                          '${fixture['ts']?['status'] ?? ''}',
                        ),
                        fixture: fixture,
                        readOnly: isCancelled || !canManageTeam,
                        onTeamChanged: _refreshAfterTeamManagement,
                      ),
                    ],
                  ],
                ],
              ),
            ),

            // ------------------------------------------------------------
            // CANCELLED STAMP
            // ------------------------------------------------------------
            if (isCancelled)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Transform.rotate(
                      angle: -0.30,
                      child: Opacity(
                        opacity: 0.22,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 28,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Colors.red.shade700,
                              width: 5,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'CANCELLED',
                            style: TextStyle(
                              color: Colors.red.shade700,
                              fontSize: 42,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RescheduleFixturePage extends StatefulWidget {
  const _RescheduleFixturePage({
    required this.fixtureId,
    required this.initialStartAt,
    required this.initialEndAt,
    this.cancelBeforeReschedule = false,
    this.cancellationReason,
  });

  final String fixtureId;
  final DateTime initialStartAt;
  final DateTime initialEndAt;
  final bool cancelBeforeReschedule;
  final String? cancellationReason;

  @override
  State<_RescheduleFixturePage> createState() => _RescheduleFixturePageState();
}

class _RescheduleFixturePageState extends State<_RescheduleFixturePage> {
  late DateTime _startAtLocal;
  late DateTime _endAtLocal;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startAtLocal = widget.initialStartAt;
    _endAtLocal = widget.initialEndAt;
  }

  Future<void> _pickStartDateTime() async {
    final window = await pickFixtureStart(
      context,
      start: _startAtLocal,
      end: _endAtLocal,
    );
    if (window == null || !mounted) return;
    setState(() {
      _startAtLocal = window.start;
      _endAtLocal = window.end;
      _error = null;
    });
  }

  Future<void> _pickEndDateTime() async {
    final end = await pickFixtureEndTime(
      context,
      start: _startAtLocal,
      end: _endAtLocal,
    );
    if (end == null || !mounted) return;
    setState(() {
      _endAtLocal = end;
      _error = null;
    });
  }

  Future<void> _reschedule() async {
    if (_saving) return;

    if (_startAtLocal.isAtSameMomentAs(widget.initialStartAt) &&
        _endAtLocal.isAtSameMomentAs(widget.initialEndAt)) {
      setState(
        () => _error =
            'Choose a different start or end date/time before rescheduling.',
      );
      return;
    }

    final timingError = fixtureTimingError(_startAtLocal, _endAtLocal);
    if (timingError != null) {
      setState(() => _error = timingError);
      return;
    }

    if (_startAtLocal.isBefore(widget.initialStartAt)) {
      setState(() => _error = null);

      final continueReschedule = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Move fixture earlier?'),
          content: Text(
            'This fixture is being moved to an earlier date/time.\n\n'
            'Original: ${_formatLocalDateTime(widget.initialStartAt)}\n'
            'New: ${_formatLocalDateTime(_startAtLocal)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );

      if (continueReschedule != true || !mounted) return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (!await confirmAwayBooking(
        context,
        Supabase.instance.client,
        clubTimeToUtc(_startAtLocal),
        clubTimeToUtc(_endAtLocal),
      )) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      final rpcName = widget.cancelBeforeReschedule
          ? 'cancel_and_reschedule_fixture_safe'
          : 'reschedule_cancelled_fixture_safe';

      final result = await Supabase.instance.client.rpc(
        rpcName,
        params: {
          'p_fixture_id': widget.fixtureId,
          'p_new_start_at': clubTimeToUtc(_startAtLocal).toIso8601String(),
          'p_new_end_at': clubTimeToUtc(_endAtLocal).toIso8601String(),
          if (widget.cancelBeforeReschedule)
            'p_reason': widget.cancellationReason,
        },
      );

      final newFixtureId = result?.toString();
      if (newFixtureId == null || newFixtureId.isEmpty) {
        throw Exception('The reschedule did not return a replacement fixture.');
      }

      if (!mounted) return;
      Navigator.of(context).pop(newFixtureId);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is PostgrestException ? e.message : e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reschedule Fixture')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.cancelBeforeReschedule
                ? 'Choose the replacement fixture date and time. The original '
                      'fixture will only be cancelled after the replacement is '
                      'created successfully. Physical rink allocations will not '
                      'be carried forward.'
                : 'Choose the replacement fixture date and time. Physical rink '
                      'allocations will not be carried forward.',
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Start'),
                    const SizedBox(height: 6),
                    OutlinedButton(
                      onPressed: _saving ? null : _pickStartDateTime,
                      child: Text(_formatLocalDateTime(_startAtLocal)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('End'),
                    const SizedBox(height: 6),
                    OutlinedButton(
                      onPressed: _saving ? null : _pickEndDateTime,
                      child: Text(_formatLocalDateTime(_endAtLocal)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saving ? null : _reschedule,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.event_repeat),
            label: Text(_saving ? 'Rescheduling...' : 'Reschedule Fixture'),
          ),
        ],
      ),
    );
  }
}
