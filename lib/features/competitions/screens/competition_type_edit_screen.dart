import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/competition_type.dart';
import '../../../core/utils/hex_color.dart';
import '../widgets/competition_type_colour_chip.dart';
import 'colour_scheme_picker_screen.dart';
import 'fixture_booking_start_times_screen.dart';
import '../fixture_type_change_guidance.dart';

class CompetitionTypeEditScreen extends StatefulWidget {
  final String clubId;
  final String? competitionTypeId;
  final bool readOnly;
  final Map<String, dynamic>? initialTemplate;

  const CompetitionTypeEditScreen({
    super.key,
    required this.clubId,
    this.competitionTypeId,
    this.readOnly = false,
    this.initialTemplate,
  });

  @override
  State<CompetitionTypeEditScreen> createState() =>
      _CompetitionTypeEditScreenState();
}

class _CompetitionTypeEditScreenState extends State<CompetitionTypeEditScreen> {
  final _client = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _rinksController = TextEditingController();
  final _playersController = TextEditingController();
  final _durationController = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _hasUnsavedChanges = false;

  bool _initialising = true;
  Map<String, dynamic>? _originalType;

  void _markDirty() {
    if (_initialising) return;

    if (!_hasUnsavedChanges && mounted) {
      setState(() => _hasUnsavedChanges = true);
    }
  }

  String? _error;

  final Map<String, bool> _locks = {
    'lock_participation': false,
    'lock_rinks': false,
    'lock_format': false,
    'lock_duration': false,
  };
  bool _bookingStartTimesEnabled = false;

  bool _isInternal = false;
  bool _usesRinks = true;
  bool _bookableByMembers = false;
  bool _allowStewardVolunteering = false;

  bool get _stewardTypeEligible =>
      !_bookableByMembers &&
      (!_teamSelectionEnabled || _selectionMode != 'team');

  String _section = 'mens';
  String _dressCode = 'whites';
  bool _teamSelectionEnabled = false;
  String? _selectionMode;
  ColourScheme? _selectedColourScheme;

  String? _defaultFormat;

  bool get _isEdit => widget.competitionTypeId != null;

  final Set<String> _selectedTags = <String>{};

  @override
  void initState() {
    super.initState();
    _durationController.text = '180';
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _rinksController.dispose();
    _playersController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label) {
    return InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    );
  }

  InputDecoration _lockedDec(String label, String key) => _dec(label).copyWith(
    suffixIcon: SizedBox(
      width: 110,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            value: _locks[key],
            onChanged: widget.readOnly
                ? null
                : (v) {
                    setState(() => _locks[key] = v == true);
                    _markDirty();
                  },
          ),
          const Text('Lock'),
        ],
      ),
    ),
    helperText: key == 'lock_duration'
        ? 'Members can book a shorter duration, up to this maximum.'
        : 'Locked settings can be changed only by Admins and superusers.',
  );

  int? _parseInt(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  Widget _buildTagsSection() {
    Widget chip(String value, String label) {
      final selected = _selectedTags.contains(value);

      return FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: widget.readOnly
            ? null
            : (_) {
                setState(() {
                  if (selected) {
                    _selectedTags.remove(value);
                  } else {
                    _selectedTags.add(value);
                  }
                  _markDirty();
                });
              },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tags', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            chip('match', 'Matches'),
            chip('league', 'Leagues'),
            chip('competition', 'Competitions'),
            chip('drive', 'Drives'),
            chip('rollup', 'Roll-Ups'),
            chip('event', 'Events'),
            chip('friendly', 'Friendly'),
            chip('cup', 'Cup'),
            chip('social', 'Social'),
            chip('training', 'Training'),
            chip('meeting', 'Meetings'),
          ],
        ),
      ],
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (_isEdit || widget.initialTemplate != null) {
        final res = !_isEdit
            ? widget.initialTemplate!
            : await _client
                  .from('competition_types')
                  .select('''
              id,
              club_id,
              name,
              is_internal,
              uses_rinks,
              bookable_by_members,
              uses_stewards,
              section,
              tags,
              default_rinks_required,
              default_players_per_rink,
              default_format,
              default_duration_minutes, lock_participation, lock_rinks, lock_format, lock_duration, booking_start_times_enabled,
              dress_code,
              team_selection_enabled,
              selection_mode,
              is_active,
              colour_scheme:fixture_colour_schemes(
                id,
                name,
                background_hex,
                foreground_hex
              )
            ''')
                  .eq('id', widget.competitionTypeId!)
                  .eq('club_id', widget.clubId)
                  .single()
                  .order('name');

        if (_isEdit) _originalType = Map<String, dynamic>.from(res);

        final row = CompetitionType.fromMap(Map<String, dynamic>.from(res));

        final savedFormat = (res['default_format'] ?? '')
            .toString()
            .trim()
            .toLowerCase();

        if (savedFormat.isNotEmpty) {
          _defaultFormat = savedFormat;
        } else {
          final ppr = row.defaultPlayersPerRink;

          _defaultFormat = switch (ppr) {
            1 => 'singles',
            2 => 'pairs',
            3 => 'triples',
            4 => 'rinks',
            _ => null,
          };
        }

        _nameController.text = _isEdit ? row.name : '${row.name} — new type';
        _rinksController.text = row.defaultRinksRequired?.toString() ?? '';
        _playersController.text = row.defaultPlayersPerRink?.toString() ?? '';
        _durationController.text = row.defaultDurationMinutes?.toString() ?? '';
        for (final key in _locks.keys) {
          _locks[key] = res[key] == true;
        }
        _bookingStartTimesEnabled = res['booking_start_times_enabled'] == true;
        _isInternal = row.isInternal;

        _usesRinks = res['uses_rinks'] == true;
        _bookableByMembers = res['bookable_by_members'] == true;
        _allowStewardVolunteering = res['uses_stewards'] == true;

        _section = row.section;
        _dressCode = row.dressCode ?? 'whites';
        _teamSelectionEnabled = row.teamSelectionEnabled;
        _selectionMode = row.selectionMode;
        _selectedColourScheme = row.colourScheme;
        _selectedTags
          ..clear()
          ..addAll(
            (res['tags'] as List<dynamic>? ?? const []).map(
              (e) => e.toString().toLowerCase().trim(),
            ),
          );
      }

      setState(() {
        _initialising = false;
        _loading = false;
      });

      _initialising = false;
      if (!_isEdit && widget.initialTemplate != null) _markDirty();
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pickColours() async {
    final selected = await Navigator.of(context).push<ColourScheme>(
      MaterialPageRoute(
        builder: (_) => ColourSchemePickerScreen(
          initialSelectedId: _selectedColourScheme?.id,
          previewText: _nameController.text.trim(),
        ),
      ),
    );

    if (selected != null) {
      setState(() {
        _selectedColourScheme = selected;
        _markDirty();
      });
    }
  }

  Map<String, dynamic> _currentValues() => {
    ..._locks,
    'booking_start_times_enabled':
        _bookableByMembers && _bookingStartTimesEnabled,
    'club_id': widget.clubId,
    'name': _nameController.text.trim(),
    'is_internal': _isInternal,
    'uses_rinks': _usesRinks,
    'default_rinks_required': _usesRinks
        ? _parseInt(_rinksController.text)
        : null,
    'default_players_per_rink': _usesRinks
        ? _parseInt(_playersController.text)
        : null,
    'default_format': _usesRinks ? _defaultFormat : null,
    'default_duration_minutes': _parseInt(_durationController.text),
    'dress_code': _dressCode,
    'team_selection_enabled': _teamSelectionEnabled,
    'selection_mode': _teamSelectionEnabled ? _selectionMode : null,
    'bookable_by_members': _bookableByMembers,
    'uses_stewards': _stewardTypeEligible && _allowStewardVolunteering,
    'section': _section,
    'colour_scheme_id': _selectedColourScheme?.id,
    'tags': _selectedTags.toList()..sort(),
  };

  Future<void> _createNewType() async {
    final colour = _selectedColourScheme;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CompetitionTypeEditScreen(
          clubId: widget.clubId,
          initialTemplate: {
            ..._currentValues(),
            if (colour != null)
              'colour_scheme': {
                'id': colour.id,
                'name': colour.name,
                'background_hex': colour.backgroundHex,
                'foreground_hex': colour.foregroundHex,
              },
          },
        ),
      ),
    );
    if (changed == true && mounted) {
      setState(() => _hasUnsavedChanges = false);
      Navigator.of(context).pop(true);
    }
  }

  Future<bool> _reviewWorkflowChange(Map<String, dynamic> payload) async {
    if (!_isEdit || _originalType == null) return true;
    final changes = fixtureTypeWorkflowChanges(_originalType!, payload);
    if (changes.isEmpty) return true;
    // Count on Save, rather than trusting a possibly stale count from page load.
    final usage = await _client
        .from('fixtures')
        .count(CountOption.exact)
        .eq('club_id', widget.clubId)
        .eq('competition_type_id', widget.competitionTypeId!);
    if (!mounted) return false;
    final decision = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFFFF3E0),
        title: const Text('Create a new Fixture Type instead'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${usage == 0 ? 'No existing fixtures are visible for this type. ' : '$usage existing fixture${usage == 1 ? '' : 's'} use this type. '}'
                  'These changes can affect existing bookings, including historical fixtures, '
                  'not just bookings created in future.',
                ),
                const SizedBox(height: 12),
                for (final change in changes) ...[
                  Text(change),
                  const SizedBox(height: 12),
                ],
                const Text(
                  'Recommended: create a distinctly named Fixture Type for the new booking process. '
                  'The new form will copy your settings for review. The existing type and its bookings will stay unchanged.',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Repeat also refers to the Fixture Type. For the new process, start a new booking '
                  'with the new type rather than repeating an old fixture.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'back'),
            child: const Text('Return to editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'exception'),
            child: const Text('Review exceptional change…'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, 'new'),
            icon: const Icon(Icons.add),
            label: const Text('Create a new Fixture Type'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (decision == 'new') {
      setState(() => _saving = false);
      await _createNewType();
      return false;
    }
    if (decision != 'exception') return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Change the existing type deliberately?'),
            content: const Text(
              'Use this only to correct the behaviour of existing fixtures intentionally. '
              'Historical displays, player controls, Repeat and communications may be affected. '
              'This does not convert or reconcile existing player and response records. '
              'Creating a new type is the recommended choice.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Keep existing type unchanged'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Apply to existing type'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _save() async {
    if (widget.readOnly) return;
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    // RSVP is the participation mode for events that do not use rinks.
    // Normalise older records before validating them.
    if (!_usesRinks && _teamSelectionEnabled) {
      _selectionMode = 'rsvp';
    }

    if (_teamSelectionEnabled &&
        (_selectionMode == null || _selectionMode!.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please choose a participation mode')),
      );
      return;
    }

    if (!_usesRinks && _bookableByMembers) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Only fixture types that use rinks can be bookable by members.',
          ),
        ),
      );
      return;
    }

    if (_bookableByMembers &&
        (!_teamSelectionEnabled || _selectionMode != 'preselect')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Member-bookable fixture types must use Pre-Select mode.',
          ),
        ),
      );
      return;
    }

    if (!_usesRinks) {
      // Non-rink events may still collect Yes / No / Maybe responses.
      // RSVP is the only participation mode that makes sense without rinks.
      if (_teamSelectionEnabled) {
        _selectionMode = 'rsvp';
      }
      _bookableByMembers = false;
      _section = 'open';
      _dressCode = 'open';
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final payload = _currentValues();
      if (!await _reviewWorkflowChange(payload)) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      if (_isEdit) {
        await _client
            .from('competition_types')
            .update(payload)
            .eq('id', widget.competitionTypeId!)
            .eq('club_id', widget.clubId);
      } else {
        await _client.from('competition_types').insert(payload);
      }

      if (!mounted) return;

      setState(() {
        _hasUnsavedChanges = false;
        _saving = false;
      });

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _saving = false;
      });

      final rawMessage = e is PostgrestException ? e.message : e.toString();
      final message =
          rawMessage.toLowerCase().contains('competition_types_tags_allowed')
          ? 'One or more selected tags are not supported. Please review the tags and try again.'
          : 'The Fixture Type could not be saved. Please try again.\n\nDetails: $rawMessage';

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Unable to save Fixture Type'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewName = _nameController.text.trim().isEmpty
        ? 'Example Name'
        : _nameController.text.trim();

    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || !_hasUnsavedChanges) return;

        final leave = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Discard changes?'),
            content: const Text('Your unsaved changes will be lost.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Discard'),
              ),
            ],
          ),
        );

        if (leave == true && mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        floatingActionButton: _hasUnsavedChanges && !widget.readOnly
            ? FloatingActionButton.extended(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save),
                label: const Text('Save'),
              )
            : null,
        appBar: AppBar(
          title: Text(_isEdit ? 'Edit Fixture Type' : 'Add New Fixture Type'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text('Error: $_error'))
            : Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_isEdit && !widget.readOnly) ...[
                      Card(
                        color: const Color(0xFFE3F2FD),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'A different booking process needs a new Fixture Type',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF174A79),
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Changing participation mode, Internal / external or Uses rinks can alter '
                                'existing and historical fixtures. Create a new, distinctly named type for a different process. '
                                'Do not repurpose a type already used for bookings.',
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Names and colours also change existing displays. New defaults and locks can affect '
                                'later edits and Repeat; they do not automatically rewrite saved booking times or rink counts.',
                              ),
                              TextButton.icon(
                                onPressed: _saving ? null : _createNewType,
                                icon: const Icon(Icons.add),
                                label: const Text(
                                  'Create a new type using these settings',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Container(
                      decoration: BoxDecoration(
                        color: _selectedColourScheme == null
                            ? null
                            : colorFromHex(
                                _selectedColourScheme!.backgroundHex,
                                fallback: Colors.grey.shade200,
                              ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _selectedColourScheme == null
                              ? Colors.black26
                              : colorFromHex(
                                  _selectedColourScheme!.foregroundHex,
                                  fallback: Colors.black87,
                                ).withOpacity(0.35),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: TextFormField(
                        controller: _nameController,
                        readOnly: widget.readOnly,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: _selectedColourScheme == null
                              ? null
                              : colorFromHex(
                                  _selectedColourScheme!.foregroundHex,
                                  fallback: Colors.black87,
                                ),
                        ),
                        decoration: InputDecoration(
                          labelText: 'Fixture Type Name',
                          labelStyle: TextStyle(
                            color: _selectedColourScheme == null
                                ? null
                                : colorFromHex(
                                    _selectedColourScheme!.foregroundHex,
                                    fallback: Colors.black87,
                                  ).withOpacity(0.85),
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          focusedErrorBorder: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (_) {
                          setState(() {});
                          _markDirty();
                        },
                        validator: (v) {
                          if ((v ?? '').trim().isEmpty) {
                            return 'Please enter a name';
                          }
                          if (!_isEdit &&
                              widget.initialTemplate != null &&
                              (v ?? '').trim().toLowerCase() ==
                                  widget.initialTemplate!['name']
                                      .toString()
                                      .trim()
                                      .toLowerCase()) {
                            return 'Choose a distinct name for the new Fixture Type';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildTagsSection(),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Fixture behaviour',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile(
                              value: _usesRinks,
                              onChanged: widget.readOnly
                                  ? null
                                  : (v) {
                                      setState(() {
                                        _usesRinks = v;

                                        if (!_usesRinks) {
                                          // Keep member participation available.
                                          // A non-rink event can collect RSVP replies.
                                          if (_teamSelectionEnabled) {
                                            _selectionMode = 'rsvp';
                                          }
                                          _bookableByMembers = false;
                                          _section = 'open';
                                          _dressCode = 'open';

                                          _rinksController.clear();
                                          _playersController.clear();
                                        } else {
                                          _rinksController.text =
                                              _rinksController.text
                                                  .trim()
                                                  .isEmpty
                                              ? '1'
                                              : _rinksController.text;

                                          _playersController.text =
                                              _playersController.text
                                                  .trim()
                                                  .isEmpty
                                              ? '4'
                                              : _playersController.text;
                                        }
                                      });
                                      _markDirty();
                                    },
                              title: const Text('Uses green / rinks'),
                              subtitle: const Text(
                                'Turn this off for meetings, lunches, AGMs and other events that do not reserve rink space.',
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                            SwitchListTile(
                              value: _bookableByMembers,
                              onChanged: widget.readOnly || !_usesRinks
                                  ? null
                                  : (v) {
                                      setState(() {
                                        _bookableByMembers = v;
                                        if (v) {
                                          _teamSelectionEnabled = true;
                                          _selectionMode = 'preselect';
                                          _isInternal = true;
                                        }
                                        _markDirty();
                                      });
                                    },
                              title: const Text('Bookable by members'),
                              subtitle: const Text(
                                'Allows members to use this fixture type themselves, usually for club competition bookings and other general member bookings.',
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                            SwitchListTile(
                              value:
                                  _stewardTypeEligible &&
                                  _allowStewardVolunteering,
                              onChanged:
                                  widget.readOnly || !_stewardTypeEligible
                                  ? null
                                  : (value) {
                                      setState(
                                        () => _allowStewardVolunteering = value,
                                      );
                                      _markDirty();
                                    },
                              title: const Text('Use Stewards'),
                              subtitle: Text(
                                _stewardTypeEligible
                                    ? 'Approved Stewards can volunteer as captain or vice-captain, replacing an existing holder after confirmation, with the usual fixture rights. Open fixtures call these positions Steward and Vice-Steward; RSVP fixtures keep Captain and Vice-captain.'
                                    : 'Not available for team fixtures or member bookings.',
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                            if (!_usesRinks)
                              const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Text(
                                  'This event will not reserve rinks, but it can still collect member RSVPs.',
                                  style: TextStyle(fontStyle: FontStyle.italic),
                                ),
                              ),
                            SwitchListTile(
                              value: _isInternal,
                              onChanged: widget.readOnly
                                  ? null
                                  : (v) {
                                      setState(() => _isInternal = v);
                                      _markDirty();
                                    },
                              title: const Text('Internal fixture type'),
                              subtitle: const Text(
                                'Use this for club-internal fixtures with no opponent.',
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                            const SizedBox(height: 8),
                            SwitchListTile(
                              value: _teamSelectionEnabled,
                              onChanged: widget.readOnly
                                  ? null
                                  : (v) {
                                      setState(() {
                                        _teamSelectionEnabled = v;
                                        if (!v) {
                                          _selectionMode = null;
                                        } else if (!_usesRinks) {
                                          _selectionMode = 'rsvp';
                                        } else {
                                          _selectionMode ??= 'rsvp';
                                        }
                                        _markDirty();
                                      });
                                    },
                              title: Text(
                                _usesRinks
                                    ? 'Member participation / team selection'
                                    : 'Collect member RSVPs',
                              ),
                              subtitle: Text(
                                _usesRinks
                                    ? 'Choose whether members RSVP, a team is selected, or members pre-select places.'
                                    : 'Allows members to answer Yes, No or Maybe so organisers can see expected attendance.',
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                            if (_teamSelectionEnabled) ...[
                              const SizedBox(height: 8),
                              if (!_usesRinks)
                                const ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.how_to_reg_outlined),
                                  title: Text('RSVP attendance'),
                                  subtitle: Text(
                                    'Members will be offered Yes, No and Maybe responses.',
                                  ),
                                )
                              else
                                DropdownButtonFormField<String>(
                                  value: _selectionMode,
                                  decoration: _lockedDec(
                                    'Participation mode',
                                    'lock_participation',
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'team',
                                      child: Text('Team selection'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'rsvp',
                                      child: Text('RSVP'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'preselect',
                                      child: Text('Pre-Select'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'open',
                                      child: Text('Open Session'),
                                    ),
                                  ],
                                  onChanged: widget.readOnly
                                      ? null
                                      : (v) {
                                          setState(() => _selectionMode = v);
                                          _markDirty();
                                        },
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: _section,
                      decoration: _dec('Section'),
                      items: const [
                        DropdownMenuItem(value: 'mens', child: Text("Men's")),
                        DropdownMenuItem(
                          value: 'ladies',
                          child: Text('Ladies'),
                        ),
                        DropdownMenuItem(value: 'mixed', child: Text('Mixed')),
                        DropdownMenuItem(value: 'open', child: Text('Open')),
                      ],
                      onChanged: widget.readOnly
                          ? null
                          : (v) {
                              setState(() => _section = v ?? 'mens');
                              _markDirty();
                            },
                    ),
                    const SizedBox(height: 8),
                    if (_usesRinks) ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _rinksController,
                              readOnly: widget.readOnly,
                              keyboardType: TextInputType.number,
                              decoration: _lockedDec(
                                'Default rinks required',
                                'lock_rinks',
                              ),
                              onChanged: (_) => _markDirty(),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              value: _defaultFormat,
                              decoration: _lockedDec('Format', 'lock_format'),
                              items: const [
                                DropdownMenuItem(
                                  value: 'singles',
                                  child: Text('Singles'),
                                ),
                                DropdownMenuItem(
                                  value: 'pairs',
                                  child: Text('Pairs'),
                                ),
                                DropdownMenuItem(
                                  value: 'aussie_pairs',
                                  child: Text('Aussie Pairs'),
                                ),
                                DropdownMenuItem(
                                  value: 'triples',
                                  child: Text('Triples'),
                                ),
                                DropdownMenuItem(
                                  value: 'rinks',
                                  child: Text('Rinks'),
                                ),
                              ],
                              onChanged: widget.readOnly
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _defaultFormat = value;

                                        // ðŸ”‘ enforce players per rink automatically
                                        _playersController.text =
                                            switch (value) {
                                              'singles' => '1',
                                              'pairs' => '2',
                                              'aussie_pairs' => '2',
                                              'triples' => '3',
                                              'rinks' => '4',
                                              _ => '',
                                            };
                                        _markDirty();
                                      });
                                    },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _durationController,
                      readOnly: widget.readOnly,
                      keyboardType: TextInputType.number,
                      decoration: _lockedDec(
                        'Default duration (mins)',
                        'lock_duration',
                      ),
                      onChanged: (_) => _markDirty(),
                    ),
                    const SizedBox(height: 16),
                    if (_bookableByMembers)
                      Card(
                        color: Colors.teal.shade50,
                        child: Column(
                          children: [
                            SwitchListTile(
                              title: const Text('Fixture Booking Start Times'),
                              subtitle: const Text(
                                'Use permitted start times on the days selected in the Club timetable.',
                              ),
                              value: _bookingStartTimesEnabled,
                              onChanged: widget.readOnly
                                  ? null
                                  : (v) {
                                      setState(
                                        () => _bookingStartTimesEnabled = v,
                                      );
                                      _markDirty();
                                    },
                            ),
                            ListTile(
                              leading: const Icon(
                                Icons.timeline,
                                color: Colors.teal,
                              ),
                              title: const Text('Edit Club booking timetable'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      FixtureBookingStartTimesScreen(
                                        clubId: widget.clubId,
                                        readOnly: widget.readOnly,
                                      ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    DropdownButtonFormField<String>(
                      value: _dressCode,
                      decoration: _dec('Dress code'),
                      items: const [
                        DropdownMenuItem(
                          value: 'whites',
                          child: Text('Whites'),
                        ),
                        DropdownMenuItem(value: 'greys', child: Text('Greys')),
                        DropdownMenuItem(
                          value: 'blacks',
                          child: Text('Blacks'),
                        ),
                        DropdownMenuItem(value: 'open', child: Text('Open')),
                      ],
                      onChanged: widget.readOnly
                          ? null
                          : (v) {
                              setState(() => _dressCode = v ?? 'whites');
                              _markDirty();
                            },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _selectedColourScheme == null
                          ? 'Colour scheme'
                          : 'Colour scheme - ${_selectedColourScheme!.name}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        CompetitionTypeColourChip(
                          text: previewName,
                          backgroundHex: _selectedColourScheme?.backgroundHex,
                          foregroundHex: _selectedColourScheme?.foregroundHex,
                        ),
                        if (!widget.readOnly)
                          OutlinedButton.icon(
                            onPressed: _pickColours,
                            icon: const Icon(Icons.palette_outlined),
                            label: const Text('Choose colours'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}
