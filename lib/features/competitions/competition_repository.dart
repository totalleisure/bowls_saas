import 'package:supabase_flutter/supabase_flutter.dart';

typedef CompetitionRow = Map<String, dynamic>;

class CompetitionData {
  final CompetitionRow competition;
  final List<CompetitionRow> entries, rounds, matches;
  final Set<String> enteredMemberIds;
  final List<CompetitionRow> qualifiers;
  const CompetitionData(
    this.competition,
    this.entries,
    this.rounds,
    this.matches, [
    this.enteredMemberIds = const {},
    this.qualifiers = const [],
  ]);

  // A saved draw position is authoritative, regardless of transport row order.
  List<CompetitionRow> get orderedEntries {
    final result = [...entries];
    if (result.every((entry) => entry['entry_order'] is num)) {
      result.sort(
        (a, b) => (a['entry_order'] as num).compareTo(b['entry_order'] as num),
      );
    }
    return result;
  }

  List<CompetitionRow> get orderedRounds => [...rounds]
    ..sort(
      (a, b) => (a['round_number'] as num).compareTo(b['round_number'] as num),
    );

  List<CompetitionRow> matchesForRound(String roundId) =>
      matches.where((m) => m['round_id'] == roundId).toList()..sort(
        (a, b) =>
            (a['match_number'] as num).compareTo(b['match_number'] as num),
      );

  bool get usesIndividualHandicaps =>
      (competition['settings'] as Map?)?['handicap_mode'] == 'team_difference';

  String playerLabel(String name, Object? handicap) =>
      usesIndividualHandicaps ? '$name (Hcp ${handicap ?? "not set"})' : name;

  String entrant(String? id) {
    final entry = entries.where((e) => e['id'] == id).firstOrNull;
    if (entry == null) return 'Awaiting entrant';
    final name = entry['name'].toString();
    if (!usesIndividualHandicaps) return name;
    final members = (entry['handicap_members'] as List?) ?? const [];
    // Keep the saved playing order, including Lead / Skip order for pairs.
    final labels = name
        .split(' / ')
        .map((part) {
          final member = members
              .cast<Map>()
              .where(
                (m) =>
                    m['name'].toString().toLowerCase() ==
                    part.trim().toLowerCase(),
              )
              .firstOrNull;
          return members.isEmpty
              ? part
              : playerLabel(part, member?['individual_handicap']);
        })
        .join(' / ');
    return '$labels [Hcp ${entry['handicap'] ?? "not set"}]';
  }

  String? startingScores(CompetitionRow match) {
    if (!usesIndividualHandicaps) return null;
    final a = entries
        .where((e) => e['id'] == match['side_a_entry_id'])
        .firstOrNull?['handicap'];
    final b = entries
        .where((e) => e['id'] == match['side_b_entry_id'])
        .firstOrNull?['handicap'];
    if (a is! num || b is! num) return null;
    return 'Starting scores: ${b > a ? b - a : 0}–${a > b ? a - b : 0}';
  }

  String side(CompetitionRow match, String side) {
    final id = match['side_${side}_entry_id'] as String?;
    if (id != null) return entrant(id);
    if (match['side_${side}_kind'] == 'bye') return 'Bye';
    if (match['side_${side}_group'] is num) {
      final letter = String.fromCharCode(
        64 + (match['side_${side}_group'] as num).toInt(),
      );
      return 'Group $letter · Qualifier ${match['side_${side}_position']}';
    }
    final source = matches
        .where((m) => m['id'] == match['side_${side}_source_id'])
        .firstOrNull;
    if (source == null) return 'Awaiting entrant';
    return 'Winner of ${reference(source)}';
  }

  String reference(CompetitionRow match) {
    final round = rounds.where((r) => r['id'] == match['round_id']).firstOrNull;
    return '${round?['name'] ?? 'Round'} ${match['match_number']}';
  }

  CompetitionRow? bookedFixture(CompetitionRow match) {
    final fixture = match['fixture'];
    if (fixture is! Map ||
        fixture['id'] != match['fixture_id'] ||
        fixture['id'] == null ||
        fixture['cancelled_at'] != null ||
        fixture['archived_at'] != null) {
      return null;
    }
    return Map<String, dynamic>.from(fixture);
  }

  String status(CompetitionRow match, {DateTime? now}) {
    final label = switch (match['status']) {
      'bye' => 'Bye',
      'completed' =>
        match['result_kind'] == 'walkover' ? 'Walkover (W/O)' : 'Completed',
      'result_pending' => 'Result pending confirmation',
      'not_required' => 'Not required — group qualifiers confirmed',
      _ => match['fixture_id'] != null ? 'Fixture arranged' : 'To be arranged',
    };
    final round = rounds.where((r) => r['id'] == match['round_id']).firstOrNull;
    final deadline = DateTime.tryParse('${round?['play_by']}');
    final today = now ?? DateTime.now();
    if (deadline != null &&
        deadline.isBefore(DateTime(today.year, today.month, today.day)) &&
        !['bye', 'completed', 'not_required'].contains(match['status'])) {
      return '$label · Overdue';
    }
    return label;
  }
}

class CompetitionRepository {
  final SupabaseClient client;
  CompetitionRepository(this.client);

  Future<List<CompetitionRow>> groupStandings(String id) async =>
      List<CompetitionRow>.from(
        await client.rpc(
          'competition_group_standings',
          params: {'p_competition_id': id},
        ),
      );
  Future<List<CompetitionRow>> groupQualifiers(String id) async => await client
      .from('competition_group_qualifiers')
      .select()
      .eq('competition_id', id);
  Future<void> buildGroups(String id, List<String> order) async {
    await client.rpc(
      'build_competition_group_programme',
      params: {'p_competition_id': id, 'p_entry_order': order},
    );
  }

  Future<void> saveGroupAllocation(
    String id,
    List<String> order,
    List<int> groups,
  ) async {
    await client.rpc(
      'save_competition_group_allocation',
      params: {
        'p_competition_id': id,
        'p_entry_order': order,
        'p_group_numbers': groups,
      },
    );
  }

  Future<void> buildMixedGroups(
    String id,
    List<String> order,
    List<int> groups,
  ) async {
    await client.rpc(
      'build_mixed_competition_group_programme',
      params: {
        'p_competition_id': id,
        'p_entry_order': order,
        'p_group_numbers': groups,
      },
    );
  }

  Future<void> confirmGroupQualifiers(
    String id,
    int group,
    List<String> entries,
    String reason,
  ) async {
    await client.rpc(
      'confirm_competition_group_qualifiers',
      params: {
        'p_competition_id': id,
        'p_group': group,
        'p_entries': entries,
        'p_reason': reason,
      },
    );
  }

  Future<void> undoGroupQualification(
    String id,
    int group,
    String reason,
  ) async {
    await client.rpc(
      'undo_competition_group_qualification',
      params: {'p_competition_id': id, 'p_group': group, 'p_reason': reason},
    );
  }

  Future<void> groupResult(
    String id,
    int a,
    int b,
    int endsA,
    int endsB, {
    bool confirm = false,
  }) async {
    await client.rpc(
      'record_competition_group_result',
      params: {
        'p_match_id': id,
        'p_score_a': a,
        'p_score_b': b,
        'p_ends_a': endsA,
        'p_ends_b': endsB,
        'p_confirm': confirm,
      },
    );
  }

  Future<void> matchSchedule(String id, String label, String? date) async {
    await client.rpc(
      'update_competition_match_schedule',
      params: {'p_match_id': id, 'p_label': label, 'p_planned_date': date},
    );
  }

  Future<void> publishGroupsForReview(String id) async {
    await client.rpc(
      'publish_competition_group_review',
      params: {'p_competition_id': id},
    );
  }

  Future<void> groupDeadline(String roundId, String? date) async {
    await client.rpc(
      'update_competition_group_deadline',
      params: {'p_round_id': roundId, 'p_play_by': date},
    );
  }

  Future<void> discardGroupProgramme(String id) async {
    await client.rpc(
      'discard_competition_group_programme',
      params: {'p_competition_id': id},
    );
  }

  Future<void> correctGroupResult(
    CompetitionRow match,
    List<int> scores,
    String reason,
  ) async {
    await client.rpc(
      'correct_competition_group_result',
      params: {
        'p_match_id': match['id'],
        'p_expected': {
          for (final k in ['score_a', 'score_b', 'ends_a', 'ends_b', 'status'])
            k: match[k],
        },
        'p_scores': scores,
        'p_reason': reason,
      },
    );
  }

  Future<CompetitionRow> reminderSettings(String clubId) async =>
      Map<String, dynamic>.from(
        await client.rpc(
              'get_competition_reminder_settings',
              params: {'p_club': clubId},
            )
            as Map,
      );

  Future<void> setRemindersEnabled(String clubId, bool enabled) async {
    await client.rpc(
      'set_competition_reminders_enabled',
      params: {'p_club': clubId, 'p_enabled': enabled},
    );
  }

  Future<void> saveReminderSecretary(
    String clubId,
    String name,
    String email,
    String phone,
  ) async {
    await client.rpc(
      'save_competition_reminder_secretary',
      params: {
        'p_club': clubId,
        'p_name': name,
        'p_email': email,
        'p_phone': phone,
      },
    );
  }

  Future<void> update(
    String id,
    String name,
    String season,
    CompetitionRow settings, {
    String? fixtureTypeId,
  }) async {
    await client.rpc(
      'update_club_competition',
      params: {
        'p_competition_id': id,
        'p_name': name,
        'p_season': season,
        'p_settings': settings,
        if (fixtureTypeId != null) 'p_fixture_type_id': fixtureTypeId,
      },
    );
  }

  Future<List<CompetitionRow>> fixtureTypes(String clubId) async => await client
      .from('competition_types')
      .select(
        'id,name,colour_scheme:fixture_colour_schemes(background_hex,foreground_hex)',
      )
      .eq('club_id', clubId)
      .order('name', ascending: true);

  Future<void> removeEntry(String id) async {
    await client.rpc('remove_competition_entry', params: {'p_entry_id': id});
  }

  Future<CompetitionRow> replacePlayer({
    required CompetitionRow entry,
    required List<String> expectedMembers,
    required String outgoingId,
    required String incomingId,
    required int? handicap,
    required String reason,
  }) async => Map<String, dynamic>.from(
    await client.rpc(
          'replace_competition_entry_player',
          params: {
            'p_entry_id': entry['id'],
            'p_outgoing_member_id': outgoingId,
            'p_incoming_member_id': incomingId,
            'p_expected_members': expectedMembers,
            'p_expected_name': entry['name'],
            'p_expected_handicap': entry['handicap'],
            'p_individual_handicap': handicap,
            'p_reason': reason,
          },
        )
        as Map,
  );

  Future<CompetitionRow> addPreliminary({
    required String matchId,
    required String entryId,
    required String sourceId,
    required List<String> members,
    required String? playBy,
    required String reason,
  }) async => Map<String, dynamic>.from(
    await client.rpc(
          'add_competition_preliminary',
          params: {
            'p_match_id': matchId,
            'p_entry_id': entryId,
            'p_expected_source_id': sourceId,
            'p_members': members,
            'p_play_by': playBy,
            'p_reason': reason,
          },
        )
        as Map,
  );

  Future<void> discardDraftDraw(String id) async {
    await client.rpc(
      'discard_unused_competition_draw',
      params: {'p_competition_id': id},
    );
  }

  Future<List<CompetitionRow>> list(String clubId) async => await client
      .from('club_competitions')
      .select()
      .eq('club_id', clubId)
      .order('season', ascending: false)
      .order('name');

  /// Reads only the selected club's published draws, using the caller's RLS.
  /// Page every table so a large season cannot silently hide later matches.
  Future<List<CompetitionData>> resultSearchData(String clubId) async {
    final competitions = <CompetitionRow>[];
    for (var offset = 0; ; offset += 500) {
      final page = await client
          .from('club_competitions')
          .select()
          .eq('club_id', clubId)
          .eq('status', 'published')
          .order('id')
          .range(offset, offset + 499);
      competitions.addAll(page);
      if (page.length < 500) break;
    }
    final result = <CompetitionData>[];
    // Keep URL filters bounded for clubs retaining many seasons.
    for (var start = 0; start < competitions.length; start += 40) {
      final batch = competitions.skip(start).take(40).toList();
      final ids = batch.map((c) => c['id'].toString()).toList();
      Future<List<CompetitionRow>> read(String table, String fields) async {
        final rows = <CompetitionRow>[];
        for (var offset = 0; ; offset += 500) {
          final page = await client
              .from(table)
              .select(fields)
              .inFilter('competition_id', ids)
              .order('competition_id')
              .order(
                table == 'competition_entry_members'
                    ? 'member_profile_id'
                    : 'id',
              )
              .range(offset, offset + 499);
          rows.addAll(page);
          if (page.length < 500) return rows;
        }
      }

      final entries = await read('competition_entries', '*');
      final rounds = await read('competition_rounds', '*');
      final matches = await read('competition_draw_matches', '*');
      final members = await read(
        'competition_entry_members',
        'competition_id,entry_id,member_profile_id,member:member_profiles(first_name,last_name)',
      );
      for (final entry in entries) {
        entry['result_search_names'] = [
          for (final member in members.where(
            (m) => m['entry_id'] == entry['id'],
          ))
            if (member['member'] is Map)
              '${member['member']['first_name'] ?? ''} ${member['member']['last_name'] ?? ''}'
                  .trim(),
        ];
      }
      for (final competition in batch) {
        final id = competition['id'];
        result.add(
          CompetitionData(
            competition,
            entries.where((e) => e['competition_id'] == id).toList(),
            rounds.where((r) => r['competition_id'] == id).toList(),
            matches.where((m) => m['competition_id'] == id).toList(),
          ),
        );
      }
    }
    return result;
  }

  Future<List<CompetitionRow>> myEntries(
    String memberId,
    List<String> competitionIds,
  ) async {
    if (memberId.isEmpty || competitionIds.isEmpty) return [];
    return await client
        .from('competition_entry_members')
        .select('competition_id,entry_id,competition_entries(name)')
        .eq('member_profile_id', memberId)
        .inFilter('competition_id', competitionIds);
  }

  Future<CompetitionData> load(String clubId, String id) async {
    final competition = await client
        .from('club_competitions')
        .select(
          '*,fixture_type:competition_types!club_competitions_fixture_type_id_fkey(id,name,colour_scheme:fixture_colour_schemes(background_hex,foreground_hex))',
        )
        .eq('club_id', clubId)
        .eq('id', id)
        .single();
    final entries = await client
        .from('competition_entries')
        .select()
        .eq('competition_id', id)
        .order('entry_order');
    final rounds = await client
        .from('competition_rounds')
        .select()
        .eq('competition_id', id)
        .order('round_number');
    final matches = await client
        .from('competition_draw_matches')
        .select(
          '*,fixture:fixtures!competition_draw_matches_fixture_id_fkey(id,start_at,cancelled_at,archived_at)',
        )
        .eq('competition_id', id)
        .order('match_number');
    final memberIds = <String>{};
    for (var offset = 0; ; offset += 500) {
      final page = await client
          .from('competition_entry_members')
          .select(
            (competition['settings'] as Map?)?['handicap_mode'] ==
                    'team_difference'
                ? 'member_profile_id,entry_id,individual_handicap,member:member_profiles(first_name,last_name)'
                : 'member_profile_id',
          )
          .eq('competition_id', id)
          .order('member_profile_id')
          .range(offset, offset + 499);
      memberIds.addAll(page.map((m) => m['member_profile_id'].toString()));
      for (final member in page) {
        final profile = member['member'] as Map?;
        if (profile == null) continue;
        final entry = entries
            .where((e) => e['id'] == member['entry_id'])
            .firstOrNull;
        if (entry == null) continue;
        (entry['handicap_members'] ??= <Map<String, dynamic>>[]).add({
          'name': '${profile['first_name'] ?? ''} ${profile['last_name'] ?? ''}'
              .trim(),
          'individual_handicap': member['individual_handicap'],
        });
      }
      if (page.length < 500) break;
    }
    final qualifiers = competition['structure'] == 'groups_knockout'
        ? await groupQualifiers(id)
        : <CompetitionRow>[];
    return CompetitionData(
      competition,
      entries,
      rounds,
      matches,
      memberIds,
      qualifiers,
    );
  }

  Future<int> addSingles(String id, List<String> members) async =>
      (await client.rpc(
            'add_competition_singles',
            params: {'p_competition_id': id, 'p_members': members},
          ))
          as int;

  Future<int> addTeams(String id, List<String> members) async =>
      (await client.rpc(
            'add_competition_teams',
            params: {'p_competition_id': id, 'p_members': members},
          ))
          as int;

  Future<void> setPaid(String entryId, bool paid) async {
    await client.rpc(
      'update_competition_entry_options',
      params: {'p_entry_id': entryId, 'p_paid': paid},
    );
  }

  Future<void> setHandicap(String entryId, num? handicap) async {
    await client.rpc(
      'update_competition_entry_options',
      params: {
        'p_entry_id': entryId,
        'p_handicap': handicap,
        'p_set_handicap': true,
      },
    );
  }

  Future<List<CompetitionRow>> entryHandicaps(
    String entryId,
  ) async => await client
      .from('competition_entry_members')
      .select(
        'member_profile_id,individual_handicap,member:member_profiles(first_name,last_name)',
      )
      .eq('entry_id', entryId);

  Future<void> setMemberHandicaps(
    String entryId,
    Map<String, int> values,
  ) async {
    await client.rpc(
      'set_competition_member_handicaps',
      params: {'p_entry_id': entryId, 'p_handicaps': values},
    );
  }

  Future<String> create(
    String clubId,
    String name,
    String season,
    CompetitionRow settings, {
    String? fixtureTypeId,
  }) async => (await client.rpc(
    'create_club_competition',
    params: {
      'p_club_id': clubId,
      'p_name': name,
      'p_season': season,
      'p_settings': settings,
      if (fixtureTypeId != null) 'p_fixture_type_id': fixtureTypeId,
    },
  )).toString();

  Future<void> addEntry(
    String id,
    String name,
    List<String> members,
    String payment,
    num? handicap,
  ) async {
    await client.rpc(
      'add_competition_entry',
      params: {
        'p_competition_id': id,
        'p_name': name,
        'p_members': members,
        'p_payment': payment,
        'p_handicap': handicap,
      },
    );
  }

  Future<void> build(String id, List<String> order) async {
    await client.rpc(
      'build_competition_draw',
      params: {'p_competition_id': id, 'p_entry_order': order},
    );
  }

  Future<void> publish(String id) async {
    await client.rpc(
      'publish_club_competition',
      params: {'p_competition_id': id},
    );
  }

  Future<void> updateRound(
    String id,
    String? deadline,
    CompetitionRow overrides,
  ) async {
    await client.rpc(
      'update_competition_round',
      params: {
        'p_round_id': id,
        'p_play_by': deadline,
        'p_rule_overrides': overrides,
      },
    );
  }

  Future<CompetitionRow?> walkoverAudit(String matchId) async => await client
      .from('competition_walkover_events')
      .select('reason,note,recorded_at')
      .eq('match_id', matchId)
      .maybeSingle();

  Future<bool> publicationEnabled(String clubId) async =>
      await client.rpc(
        'competition_release_status',
        params: {'p_club_id': clubId},
      ) ==
      true;

  Future<void> awardWalkover(
    CompetitionRow match,
    String winner,
    String reason,
    String note,
  ) async {
    await client.rpc(
      'award_competition_walkover',
      params: {
        'p_match_id': match['id'],
        'p_winner_entry_id': winner,
        'p_reason': reason,
        'p_note': note,
        'p_expected_side_a': match['side_a_entry_id'],
        'p_expected_side_b': match['side_b_entry_id'],
      },
    );
  }

  Future<Map<String, dynamic>> adminResultReview(String matchId) async =>
      Map<String, dynamic>.from(
        await client.rpc(
              'competition_admin_result_review',
              params: {'p_match_id': matchId},
            )
            as Map,
      );

  Future<void> confirmAdminResult(
    String matchId,
    int a,
    int b,
    String winner,
    String reason,
    String reviewToken,
  ) async {
    await client.rpc(
      'confirm_competition_admin_result',
      params: {
        'p_match_id': matchId,
        'p_score_a': a,
        'p_score_b': b,
        'p_winner_entry_id': winner,
        'p_reason': reason,
        'p_review_token': reviewToken,
      },
    );
  }

  Future<void> result(
    String id,
    int scoreA,
    int scoreB,
    String winner, {
    bool confirm = false,
  }) async {
    await client.rpc(
      'record_competition_result',
      params: {
        'p_match_id': id,
        'p_score_a': scoreA,
        'p_score_b': scoreB,
        'p_winner_entry_id': winner,
        'p_confirm': confirm,
      },
    );
  }

  Future<CompetitionRow> previewResultCorrection(
    String matchId,
    int a,
    int b,
  ) async => Map<String, dynamic>.from(
    await client.rpc(
          'preview_competition_result_correction',
          params: {'p_match_id': matchId, 'p_score_a': a, 'p_score_b': b},
        )
        as Map,
  );

  Future<void> correctResult(
    String matchId,
    int a,
    int b,
    String reason,
    String token,
  ) async {
    await client.rpc(
      'correct_competition_result',
      params: {
        'p_match_id': matchId,
        'p_score_a': a,
        'p_score_b': b,
        'p_reason': reason,
        'p_review_token': token,
      },
    );
  }

  Future<List<CompetitionRow>> resultCorrections(String matchId) async =>
      List<CompetitionRow>.from(
        await client.rpc(
              'get_competition_result_corrections',
              params: {'p_match_id': matchId},
            )
            as List,
      );

  Future<int> retryCorrectionEmails(String correctionId) async =>
      (await client.rpc(
            'retry_competition_correction_emails',
            params: {'p_correction_id': correctionId},
          ))
          as int;
}
