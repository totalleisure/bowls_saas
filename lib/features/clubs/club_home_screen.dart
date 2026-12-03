import '../config/venues_screen.dart';
import '../members/members_screen.dart';
import '../fixtures/fixtures_screen.dart';
import '../reports/club_reports_screen.dart';
import '../fixtures/deleted_fixture_bookings_screen.dart';
import '../team/teams_screen.dart';
import '../config/green_areas_screen.dart';
import '../communications/mailing_lists_screen.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../competitions/screens/competition_type_list_screen.dart';
import '../competitions/screens/competitions_screen.dart';
import '../admin/superuser_screen.dart';
import 'club_access.dart';
import 'club_onboarding_screen.dart';
import 'pending_onboarding_members_screen.dart';
import '../../secrets.dart';

class ClubHomeScreen extends StatefulWidget {
  final String clubId;
  final String clubName;

  const ClubHomeScreen({
    super.key,
    required this.clubId,
    required this.clubName,
  });

  @override
  State<ClubHomeScreen> createState() => _ClubHomeScreenState();
}

class _ClubHomeScreenState extends State<ClubHomeScreen> {
  bool _loadingPermissions = true;
  bool _isSuperuser = false;
  bool _canWrite = false;
  bool _canSetUpClub = false;

  Future<void> _loadPermissions() async {
    final client = Supabase.instance.client;
    try {
      final access = await loadClubAccess(
        clubId: widget.clubId,
        client: client,
      );

      if (!mounted) return;

      setState(() {
        _isSuperuser = access.isSuperuser;
        _canWrite = access.canWrite;
        _canSetUpClub =
            access.isSuperuser ||
            (access.hasActiveMembership && access.isClubAdmin);
        _loadingPermissions = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSuperuser = false;
        _canWrite = false;
        _loadingPermissions = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingPermissions) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.clubName)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (!_canWrite) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.clubName)),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This membership is view-only. Processing controls are not available.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.clubName)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Club ID: ${widget.clubId}'),
          const SizedBox(height: 16),
          if (_canSetUpClub &&
              const {
                'egxdkaotepgfjmszxlyn.supabase.co',
                'xfjelvvfoguzukgvxchh.supabase.co',
              }.contains(Uri.parse(Secrets.supabaseUrl).host))
            Card(
              child: ListTile(
                leading: const Icon(Icons.people_outline),
                title: const Text('Onboarding members'),
                subtitle: const Text(
                  'Existing member matches · Inactive memberships · Invitations separate',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        PendingOnboardingMembersScreen(clubId: widget.clubId),
                  ),
                ),
              ),
            ),
          if (_canSetUpClub)
            Card(
              child: ListTile(
                leading: const Icon(Icons.assistant_outlined),
                title: const Text('Get your club ready'),
                subtitle: const Text(
                  'A guided setup you can pause and return to',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ClubOnboardingScreen(
                      clubId: widget.clubId,
                      clubName: widget.clubName,
                    ),
                  ),
                ),
              ),
            ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.location_on_outlined),
              title: const Text('Venues'),
              subtitle: const Text('Opponents, addresses, directions'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => VenuesScreen(
                      clubId: widget.clubId,
                      clubName: widget.clubName,
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.grass_outlined),
              title: const Text('Greens / Rinks'),
              subtitle: const Text('Indoor/outdoor, rink naming, orientation'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GreenAreasScreen(
                      clubId: widget.clubId,
                      clubName: widget.clubName,
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.emoji_events_outlined),
              title: const Text('Fixture Types'),
              subtitle: const Text('(Matches, Competitions and Leagues)'),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CompetitionTypeListScreen(
                      clubId: widget.clubId,
                      readOnly: false,
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.emoji_events_outlined),
              title: const Text('Competitions'),
              subtitle: const Text('Seasons, entries, draws and results'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CompetitionsScreen(
                    clubId: widget.clubId,
                    clubName: widget.clubName,
                  ),
                ),
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.event),
              title: const Text('Fixtures'),
              subtitle: const Text('Schedule fixtures + allocate greens'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FixturesScreen(
                      clubId: widget.clubId,
                      clubName: widget.clubName,
                    ),
                  ),
                );
              },
            ),
          ),
          if (_canSetUpClub)
            Card(child: ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('Deleted bookings'),
              subtitle: const Text('Restore unused fixtures and events within three days'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(
                builder: (_) => DeletedFixtureBookingsScreen(clubId: widget.clubId))),
            )),
          if (_canSetUpClub)
            Card(
              child: ListTile(
                leading: const Icon(Icons.assessment_outlined),
                title: const Text('Club reports and App usage'),
                subtitle: const Text('Membership, activity and reported App revisions'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(
                  builder: (_) => ClubReportsScreen(clubId: widget.clubId))),
              ),
            ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Members'),
              subtitle: const Text(
                'Roster + roles (admin/captain/selector/member)',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => MembersScreen(clubId: widget.clubId),
                  ),
                );
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.groups_2_outlined),
              title: const Text('Teams'),
              subtitle: const Text('Team pools + captains/vice/manager'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TeamsScreen(
                      clubId: widget.clubId,
                      clubName: widget.clubName,
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.mark_email_read_outlined),
              title: const Text('Mailing Lists'),
              subtitle: const Text(
                'Manage recipient groups and group communications',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MailingListsScreen(
                      clubId: widget.clubId,
                      clubName: widget.clubName,
                    ),
                  ),
                );
              },
            ),
          ),
          if (_isSuperuser)
            Card(
              child: ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Superuser'),
                subtitle: const Text(
                  'Audit, archived fixtures and administration',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SuperuserScreen(clubId: widget.clubId),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
