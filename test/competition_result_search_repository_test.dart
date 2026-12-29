import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:bowls_saas/features/competitions/competition_repository.dart';
import 'package:bowls_saas/features/competitions/competition_result_search.dart';

void main() {
  test(
    'Search scopes published club data and pages matches and member names beyond 500 rows',
    () async {
      final requests = <Uri>[];
      final client = SupabaseClient(
        'https://example.invalid',
        'test',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final uri = request.url;
          requests.add(uri);
          final table = uri.pathSegments.last;
          final offset = int.parse(uri.queryParameters['offset'] ?? '0');
          List<Map<String, dynamic>> rows;
          switch (table) {
            case 'club_competitions':
              expect(uri.queryParameters['club_id'], 'eq.club');
              expect(uri.queryParameters['status'], 'eq.published');
              rows = [
                {'id': 'c', 'name': 'Pairs', 'status': 'published'},
              ];
            case 'competition_entries':
              rows = [
                {'id': 'a', 'competition_id': 'c', 'name': 'Team A'},
                {'id': 'b', 'competition_id': 'c', 'name': 'Team B'},
              ];
            case 'competition_rounds':
              rows = [
                {'id': 'r', 'competition_id': 'c', 'name': 'Round 1'},
              ];
            case 'competition_draw_matches':
              rows = List.generate(
                offset == 0 ? 500 : 1,
                (i) => {
                  'id': 'm${offset + i}',
                  'competition_id': 'c',
                  'round_id': 'r',
                  'match_number': offset + i + 1,
                  'status': 'to_be_arranged',
                  'side_a_entry_id': 'a',
                  'side_b_entry_id': 'b',
                },
              );
            case 'competition_entry_members':
              expect(
                uri.queryParameters['order'],
                contains('member_profile_id'),
              );
              rows = List.generate(
                offset == 0 ? 500 : 1,
                (i) => {
                  'competition_id': 'c',
                  'entry_id': 'a',
                  'member_profile_id': 'p${offset + i}',
                  'member': {
                    'first_name': offset == 0 ? 'Other' : 'Andrew',
                    'last_name': 'Warren',
                  },
                },
              );
            default:
              throw StateError('Unexpected request $uri');
          }
          if (table != 'club_competitions') {
            expect(uri.queryParameters['competition_id'], 'in.("c")');
          }
          return http.Response(
            jsonEncode(rows),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final data = await CompetitionRepository(client).resultSearchData('club');
      final matches = outstandingCompetitionMatches(data);
      expect(matches, hasLength(501));
      expect(matches.last.match['id'], 'm500');
      expect(matches.last.matchesName('Andrew Warren'), isTrue);
      expect(
        requests.where(
          (u) => u.pathSegments.last == 'competition_draw_matches',
        ),
        hasLength(2),
      );
      await client.dispose();
    },
  );
}
