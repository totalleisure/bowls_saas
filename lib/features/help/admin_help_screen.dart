import 'video_guides_screen.dart';
import 'package:bowls_saas/services/backgrounds/app_background_service.dart';
// lib/features/help/admin_help_screen.dart

import 'package:flutter/material.dart';

class AdminHelpScreen extends StatefulWidget {
  const AdminHelpScreen({super.key});

  @override
  State<AdminHelpScreen> createState() => _AdminHelpScreenState();
}

class _AdminHelpScreenState extends State<AdminHelpScreen> {
  final _scrollController = ScrollController();

  final _indexKey = GlobalKey();
  final _topic1Key = GlobalKey();
  final _topic2Key = GlobalKey();
  final _topic3Key = GlobalKey();
  final _topic4Key = GlobalKey();
  final _topic5Key = GlobalKey();
  final _topic6Key = GlobalKey();
  final _topic7Key = GlobalKey();
  final _topic8Key = GlobalKey();
  final _topic9Key = GlobalKey();
  final _topic10Key = GlobalKey();
  final _topic11Key = GlobalKey();
  final _topic12Key = GlobalKey();
  final _topic13Key = GlobalKey();
  final _topic14Key = GlobalKey();
  final _topic15Key = GlobalKey();
  final _topic16Key = GlobalKey();

  String _backgroundImageForWidth(BuildContext context) =>
      builtinBackgroundForSize(
        MediaQuery.sizeOf(context),
        branding: 2,
        auth: false,
      );

  Future<void> _jumpTo(GlobalKey key) async {
    final ctx = key.currentContext;
    if (ctx == null) return;

    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
      alignment: 0.05,
    );
  }

  Widget _p(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          height: 1.45,
          color: Colors.black.withValues(alpha: 0.85),
        ),
      ),
    );
  }

  Widget _bullet(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 7),
            child: Icon(Icons.circle, size: 7),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                height: 1.4,
                color: Colors.black.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _subHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: Colors.black.withValues(alpha: 0.9),
        ),
      ),
    );
  }

  Widget _topicButton(String label, GlobalKey key) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _jumpTo(key),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSection({
    required GlobalKey key,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 26),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.4)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w900,
              color: Colors.black.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: 14),
          ...children,
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: () => _jumpTo(_indexKey),
            icon: const Icon(Icons.arrow_upward),
            label: const Text('Back to Topics'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin User Guide')),
      body: Stack(
        children: [
          Positioned.fill(
            child: Transform.scale(
              scale: 1.05,
              child: Image(
                image: appBackgroundProvider(
                  context,
                  _backgroundImageForWidth(context),
                ),
                fit: BoxFit.cover,
                color: Colors.black.withValues(alpha: 0.20),
                colorBlendMode: BlendMode.darken,
              ),
            ),
          ),
          Positioned.fill(
            child: Container(color: Colors.white.withValues(alpha: 0.62)),
          ),
          SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Container(
                  key: _indexKey,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.82),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Bowls App Admin User Guide',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 10),
                      _p(
                        'This user guide explains how club admins, selectors, fixture secretaries and captains set up and manage the Bowls App, from venues and greens through to fixtures, teams, rinks, captains and notifications.',
                      ),
                      const SizedBox(height: 8),
                      Card(
                        color: const Color(0xffe9e1fa),
                        child: ListTile(
                          key: const Key('open-video-guides'),
                          leading: const Icon(
                            Icons.ondemand_video,
                            color: Color(0xff6650a4),
                          ),
                          title: const Text('Video guides'),
                          subtitle: const Text(
                            'Browse all the short guides and full walkthroughs. Play videos here or download them for offline viewing.',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const VideoGuidesScreen(),
                            ),
                          ),
                        ),
                      ),
                      _topicButton(
                        "1. Administration and Member Navigation",
                        _topic1Key,
                      ),
                      _topicButton(
                        "2. Club Setup, Venues and Greens",
                        _topic2Key,
                      ),
                      _topicButton(
                        "3. Fixture Types, Tags and Participation Modes",
                        _topic3Key,
                      ),
                      _topicButton(
                        "4. Creating Fixtures, Events and Open Sessions",
                        _topic4Key,
                      ),
                      _topicButton(
                        "5. Teams, Captains and Selection",
                        _topic5Key,
                      ),
                      _topicButton(
                        "6. Publishing and Confirming Team Changes",
                        _topic6Key,
                      ),
                      _topicButton(
                        "7. Rink Capacity, Positions and Maintenance",
                        _topic7Key,
                      ),
                      _topicButton(
                        "8. Fixture Sheets, Responses and Reminders",
                        _topic8Key,
                      ),
                      _topicButton(
                        "9. Rescheduling and Cancellation",
                        _topic9Key,
                      ),
                      _topicButton(
                        "10. Member-Booked Internal Fixtures",
                        _topic10Key,
                      ),
                      _topicButton(
                        "11. Membership Imports, Invitations and Accounts",
                        _topic11Key,
                      ),
                      _topicButton(
                        "12. Communication and Volunteer Lists",
                        _topic12Key,
                      ),
                      _topicButton(
                        "13. Supporting Members: Diary, Filters and Starting Screens",
                        _topic13Key,
                      ),
                      _topicButton(
                        "14. Club Competitions and Results",
                        _topic14Key,
                      ),
                      _topicButton(
                        "15. Electronic and Shared Scorecards",
                        _topic15Key,
                      ),
                      _topicButton(
                        "16. Reports and App Revisions",
                        _topic16Key,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                _buildSection(
                  key: _topic1Key,
                  title: "1. Administration and Member Navigation",
                  children: [
                    _p(
                      "This guide covers club setup and fixture management. Use Options → Club administration where your permissions allow it. A club role, team responsibility and responsibility for one fixture are not interchangeable.",
                    ),
                    _bullet(
                      "Options is the three-dot control at the right of the Dashboard and Diary toolbars. It provides view switching, Starting screen, membership/account actions, notifications and User Guide. Member booking and volunteer actions depend on access.",
                    ),
                    _bullet(
                      "Members can start in Dashboard, Monthly Diary or Diary List. The preference is saved per member and club on that device. Changing the current view does not change the preference.",
                    ),
                    _bullet(
                      "A fixture captain or vice-captain can have fixture-specific responsibilities without becoming a club administrator. Club administration and editing actions remain subject to permissions.",
                    ),
                    _bullet(
                      "An inactive membership or a view-only role must not be treated as an active playing membership. Check access when a member reports missing controls.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic2Key,
                  title: "2. Club Setup, Venues and Greens",
                  children: [
                    _subHeading("Bring your club online"),
                    _bullet(
                      "A Secretary or authorised representative can start with Set up your club on the sign-in screen, or the club-setup choice during registration. Find the real club, complete email verification and check any duplicate-club warning before continuing. An existing opponent venue is not proof that the club already has an App account.",
                    ),
                    _bullet(
                      "If the Maps search misses a real club, use Use my club’s website and review the details returned. If verification still cannot be completed, use the contact screen: wayne@totalleisure.com or +44 7710 325696. Email verification alone does not prove authority to represent a club.",
                    ),
                    _bullet(
                      "Work through all ten setup stages. Review the club details, fixture types, greens and members before Create club and finish. You can save a draft and return later, or discard an abandoned draft using its delete/discard action; this does not delete an already created club.",
                    ),
                    _bullet(
                      "The illustrated onboarding and first Friendly Match handbooks can be downloaded after email verification. The Secretary becomes an active administrator. The support administrator is added separately; imported playing members follow the invitation and acceptance process in topic 11.",
                    ),
                    _subHeading("Venues and operating layout"),
                    _bullet(
                      "Create the club’s home venue and check its address and contact information. Mark the home venue correctly and maintain opponent venues for away matches.",
                    ),
                    _bullet(
                      "Add the relevant greens, indoor/outdoor settings, rink capacity and rink numbering or custom labels. If rink widths vary, use the supported maximum capacity and check the operating layout.",
                    ),
                    _bullet(
                      "Set up fixture types, colour schemes, participation modes and member-booking rules before loading the season.",
                    ),
                    _bullet(
                      "Create teams and maintain their member pools. Link season fixtures to the correct team where team availability and selection should apply.",
                    ),
                    _bullet(
                      "Review the club’s communications settings and responsible officers. Verify key details with a sample fixture before creating a large batch.",
                    ),
                    _bullet(
                      "Find opponent clubs is an optional active search, not an automatic import. Choose a search location and radius, review up to 20 nearby results and their known-venue matches, then add the opponents you want. Search for another club by name or return through Venues later; Google results are not a complete directory.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic3Key,
                  title: "3. Fixture Types, Tags and Participation Modes",
                  children: [
                    _p(
                      "A Fixture Type defines behaviour as well as appearance. Its settings affect the creation form, participation controls, rink requirements and visibility under member filters.",
                    ),
                    _bullet(
                      "Team Selection: team availability and selection lead to publication and acceptance of selected places.",
                    ),
                    _bullet(
                      "RSVP: members offer playing availability using Available and Not available before the captain selects players. Attendance at a no-rinks event has its own Yes, No and Maybe controls where enabled. Availability is not acceptance of a selected place.",
                    ),
                    _bullet(
                      "Pre-Select: choose participants directly using the fixture’s supported controls, without relying on an RSVP pool.",
                    ),
                    _bullet(
                      "Open Session: activity without team-selection acceptance or RSVP attendance controls. Choose another supported mode if responses are required.",
                    ),
                    _bullet(
                      "Uses rinks distinguishes playing/green bookings from no-rinks events. Check default rink numbers, formats, player numbers, internal status and whether members may create bookings.",
                    ),
                    _bullet(
                      "Colours identify fixture types on cards and in the diary. Use readable foreground/background combinations.",
                    ),
                    _bullet(
                      "Tags group fixture types in filters. They are not separate fixture counts. A type can belong to more than one tag; overlapping groups affect the selected-type counts.",
                    ),
                    _bullet(
                      "Check section and tag settings carefully. They influence what members see when filtering; a misclassified event or fixture can be hidden by an otherwise reasonable filter.",
                    ),
                    _bullet(
                      "Onboarding starts with all offered fixture types selected. Friendly matches start as RSVP, four rinks, home triples and a four-hour duration; participation and duration are locked. League matches use Team selection; Team Trials use RSVP; Roll-ups/Open Sessions, Drives, Aggregates and Coaching use Open. Practice, Member Fixtures and Internal Competitions use Pre-Select. Review your club’s saved settings rather than assuming every club has identical defaults.",
                    ),
                    _bullet(
                      "A member must stay within a locked rink limit. An administrator may be offered an override with a warning that the selection exceeds the normal member limit. A participation lock is a separate setting: use another Fixture Type when a different participation mode is required.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic4Key,
                  title: "4. Creating Fixtures, Events and Open Sessions",
                  children: [
                    _bullet(
                      "Start from the diary or My Fixture Bookings and Competitions. Choose the Fixture Type and, for an external playing fixture, Home or Away early in the process. Internal types do not need a Home/Away question. For an away match choose the opponent venue; it does not reserve your home rinks.",
                    ),
                    _bullet(
                      "For a home rink booking, Book a rink shows the chosen date, times and actual rink availability. Increase or decrease the rink count with the arrows where permitted, and select that many free rinks for the full duration. Continue to fixture details retains the chosen date, time and rinks. Changing the time or duration requires availability to be checked again.",
                    ),
                    _bullet(
                      "From Monthly Diary, open the day and its Rinks view to inspect other matches. Book away fixture lets you choose an away match even if every home rink is occupied; set its own accurate start and finish times in the details. Past bookings are rejected with a message asking for a future date and time.",
                    ),
                    _bullet(
                      "For a first RSVP Friendly Match, check opponent, venue, date, duration, format and number of rinks, then save. Eligible members can now offer availability. Saving the fixture is not publication of a team and does not send a selected-player Accept/Decline request. Review availability before choosing players and reserves.",
                    ),
                    _bullet(
                      "Fixture label gives an event or open session a useful name. Check how the saved card reads rather than relying only on a generic type name.",
                    ),
                    _bullet(
                      "For playing fixtures, check green, rink requirements, playing formats and captain/vice-captain. Selecting players and assigning them to positions are separate checks.",
                    ),
                    _bullet(
                      "For a no-rinks Club Event, assign an Organiser. A Deputy Organiser is optional and must be a different member. The event cannot be left without an Organiser.",
                    ),
                    _bullet(
                      "Use Request RSVPs for an event when attendance numbers are needed. When enabled, members can answer Yes, No or Maybe; when disabled, attendance is open without a response requirement.",
                    ),
                    _bullet(
                      "For a genuine Open Session, check the label, time and relevant rink/green details. Do not expect team-acceptance or RSVP attendance buttons.",
                    ),
                    _bullet(
                      "Read any playing-format warning before continuing. Format changes can remove draft rink, player, opponent or marker assignments that no longer fit; inspect the resulting arrangement.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic5Key,
                  title: "5. Teams, Captains and Selection",
                  children: [
                    _p(
                      "A team is a reusable member pool. A fixture’s selection is the group chosen for that particular match. Keeping the team pool current does not remove the need to review each fixture.",
                    ),
                    _bullet(
                      "Enter known season fixtures early and link them to the intended team so eligible members can respond to availability requests.",
                    ),
                    _bullet(
                      "Review Yes, Maybe and No responses. The available selection pool depends on whether the fixture uses a team, RSVP or direct selection.",
                    ),
                    _bullet(
                      "Select the required players and reserves. Allocate playing members to the correct rink/team and position; being selected alone does not prove the positions are filled.",
                    ),
                    _bullet(
                      "Manage team places Not yet positioned players first to make gaps easier to finish. Triples positions are Lead, Second and Skip. Check the selected players and positions before publishing, including when deliberately publishing an incomplete team.",
                    ),
                    _bullet(
                      "Check mixed-format arrangements rink by rink. Do not assume every rink has the same number of players.",
                    ),
                    _bullet(
                      "The fixture captain manages that match; the vice-captain supports them. Events use Organiser and Deputy Organiser terminology. Verify the nominated people and contacts.",
                    ),
                    _bullet(
                      "Before publication, selections are drafts. Members should not receive a published-team acceptance request merely because they were selected or put in a position.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic6Key,
                  title: "6. Publishing and Confirming Team Changes",
                  children: [
                    _subHeading("First publication"),
                    _bullet(
                      "Review selected players, reserves, positions, rinks and contacts before publishing. Publication is the point at which selected members are formally asked to respond.",
                    ),
                    _bullet(
                      "Selected players and reserves respond in the App or through the active Accept/Decline choices in their selection email. An email choice opens a prepared reply: the member must send it, without changing its response code, from the intended account. Clicking alone does not submit the response. Accepting as a reserve does not make that person a playing member; do not treat a forwarded response as somebody else’s acceptance.",
                    ),
                    _bullet(
                      "The app can warn that the team is incomplete and offer Publish anyway. Treat this as a deliberate decision after checking the gaps, not evidence that the fixture is fully staffed.",
                    ),
                    _bullet(
                      "Publishing an incomplete team is not, by itself, a new rule to keep RSVP recruitment open. Check the fixture’s actual participation and rescheduling state.",
                    ),
                    _subHeading("Changes to an already published team"),
                    _bullet(
                      "Where Confirm Team Changes is shown, player, reserve, position and team-structure edits are staged for review. Apply in a sub-dialog applies the draft change; it is not the final save.",
                    ),
                    _bullet(
                      "Resolve any unpositioned players, then press Confirm Team Changes. Read Review team changes, including affected players and the messages that will be queued.",
                    ),
                    _bullet(
                      "Confirm and save saves the reviewed changes together. Keep editing returns without saving or sending them. Do not leave assuming staged changes have already been applied.",
                    ),
                    _bullet(
                      "Publication controls are unavailable while staged changes still need confirmation. Finish the review rather than repeatedly trying Publish.",
                    ),
                    _bullet(
                      "For promotions, removals, reserve changes and replacements, use the current review to see who will be notified. Do not assume every small edit sends the same message to everyone.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic7Key,
                  title: "7. Rink Capacity, Positions and Maintenance",
                  children: [
                    _p(
                      "Rink capacity, physical rink assignment and player position are different things. A fixture can reserve a number of rinks before the actual rink labels are assigned.",
                    ),
                    _bullet(
                      "Check the fixture’s start/end time and required rink capacity. Review availability before choosing physical rinks.",
                    ),
                    _bullet(
                      "Assign the actual rink numbers or labels when known. Check player positions within each playing team separately.",
                    ),
                    _bullet(
                      "Use Diary → Rinks to inspect usage and active maintenance. Check that bookings do not conflict with blocked periods or the operating layout.",
                    ),
                    _bullet(
                      "Active green maintenance also appears in Diary List for members permitted to see it. Its details show the green, rink, reason and time interval.",
                    ),
                    _bullet(
                      "If changing a published team’s formats or structure, review the affected assignments and complete Confirm Team Changes where offered. Recheck the resulting fixture sheet.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic8Key,
                  title: "8. Fixture Sheets, Responses and Reminders",
                  children: [
                    _bullet(
                      "Review the current fixture sheet for date/time, venue, home/away status, team/rink groupings, formats, positions, reserves and captain details.",
                    ),
                    _bullet(
                      "A downloaded or emailed sheet reflects the details at the time it was produced. Issue or view the current sheet after confirmed changes as appropriate.",
                    ),
                    _bullet(
                      "Where an email provides a calendar attachment, members can add it using their calendar application. Check the current App details after timing or venue changes; accepting a calendar attachment or update is separate from accepting a place in the team.",
                    ),
                    _bullet(
                      "Monitor pending, accepted and declined responses. An RSVP Yes is availability, not acceptance of a published selection.",
                    ),
                    _bullet(
                      "Use Send reminder where offered for members who still need to respond. Do not assume an automatic reminder has been sent or that a delivered email has been read.",
                    ),
                    _bullet(
                      "If someone declines or withdraws, review the replacement and affected positions. Complete the applicable confirmation process before treating the new team as final.",
                    ),
                    _bullet(
                      "Email and teamsheet delivery depend on club settings, valid addresses and processing. A queued message is not a guarantee of inbox delivery.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic9Key,
                  title: "9. Rescheduling and Cancellation",
                  children: [
                    _bullet(
                      "Use only the change controls actually offered for that booking. Reschedule is available for supported member/internal bookings and competition fixtures; general Cancel fixture and Reschedule fixture actions are not currently offered on ordinary fixtures. Check the current booking and seek administrator help if the required action is absent.",
                    ),
                    _bullet(
                      "A changed date can reopen availability for eligible, unselected members. Published selected players must use their selection-response process and the captain’s instructions; changing availability does not remove a selection or change an acceptance.",
                    ),
                    _bullet(
                      "When two playing availability requests overlap, the member is asked which availability to keep. Switching sets the new request to Available and the overlapping open requests to Not available. It never changes published selections or acceptance records, including after a reschedule.",
                    ),
                    _bullet(
                      "Review player acceptance requirements and communications after the change; do not assume old availability still applies to the new date.",
                    ),
                    _bullet(
                      "Cancelled entries are labelled in Diary List and excluded from its Next match lookup. Remind members to check the latest fixture details rather than an old PDF or email.",
                    ),
                    _subHeading("Deletion and accidental deletion"),
                    _bullet(
                      "Read the Delete warning: it identifies the date, start/finish times and affected rinks, and explains whether recovery is possible. Ordinary deletion is restricted when players are attached. Force Delete is a separate Superuser action, not a routine way to change a populated fixture.",
                    ),
                    _bullet(
                      "Admin → Deleted bookings allows an administrator to restore an eligible unused fixture or open event within three days. The original time and rinks must still be available. Recovery will not move a newer booking. After 72 hours the recovery option expires; the audit history remains.",
                    ),
                    _bullet(
                      "Bookings with players, responses, selections or scorecards cannot be safely restored. The warning explains why. If deleted by mistake, create a new fixture or event and invite the players again where needed. Competition, cancellation and rescheduling history can also prevent recovery. Do not assume every deleted booking can be reinstated.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic10Key,
                  title: "10. Member-Booked Internal Fixtures",
                  children: [
                    _bullet(
                      "Enable member booking only for the intended fixture types. Check sensible rink, format and participant requirements.",
                    ),
                    _bullet(
                      "Members enter through Options → My Fixture Bookings and Competitions where their membership permits it. View-only members do not have the same booking controls.",
                    ),
                    _bullet(
                      "The creating member normally becomes the fixture captain. Check actual player, opponent and marker assignments; captaincy is not itself a playing position.",
                    ),
                    _bullet(
                      "Members choose an eligible Fixture Type, then use Book a rink to select a future date, time and free rink or rinks. The arrows respect the type’s member limit, and the full duration must be free. Continue to fixture details keeps those selections; check the label, players, opponents and any marker before saving.",
                    ),
                    _bullet(
                      "For subsequent changes, review availability, rink usage and any confirmation or publication requirements. Use the current fixture details as the source of truth.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic11Key,
                  title: "11. Membership Imports, Invitations and Accounts",
                  children: [
                    _bullet(
                      "Maintain accurate names, contact details, membership roles and active status. Check for an existing member before creating a duplicate.",
                    ),
                    _bullet(
                      "Importing member data and sending invitations are separate operations. Review the import results and choose the appropriate invitation tool; importing alone does not prove that anybody has been invited.",
                    ),
                    _subHeading("Onboarding contacts and inactive members"),
                    _bullet(
                      "During onboarding, email matching recognises existing profiles without changing their other club memberships. Imported people are Members of the new club, not automatically Guests merely because they use another club. They remain inactive here until invitation acceptance; existing roles and status of people already in this club are preserved.",
                    ),
                    _bullet(
                      "Newsletter membership is requested automatically for imported contacts. The actual list entry is enrolled when the profile is linked and the club membership is active and eligible. Importing a list sends no invitations and creates no sign-in accounts for completely new contacts.",
                    ),
                    _bullet(
                      "Use Admin → Members → Invite inactive members, or the same action under Onboarding members. Review the individual recipients and invitation/sending status before sending or deliberately resending. A new user’s sign-in account and initial password are created when invited; an existing account keeps its password. Sending alone leaves membership inactive.",
                    ),
                    _bullet(
                      "The initial password has three letters, with the first capitalised, followed by five digits. On sign-in the recipient can change an administrator-provided password or keep it and continue, and can save the chosen login on their device. Password choice does not accept the club invitation. The person must accept under My clubs; the App then opens the joined club without another club-selection step.",
                    ),
                    _subHeading("Other membership invitation tools"),
                    _bullet(
                      "If using Review member invitations for other membership records, choose and preview the appropriate guide/email content, then Prepare invitation review. Resolve exceptions and select the intended recipients before Send invitations. This is a separate review from the onboarding contacts list above.",
                    ),
                    _bullet(
                      "Leave Resend invitations to previously invited members unchecked unless a deliberate resend is needed. Previously accepted invitations are skipped by default.",
                    ),
                    _bullet(
                      "Review the sending results. If sending stops after a rejected or uncertain result, prepare a new review before retrying; do not blindly resend the entire batch.",
                    ),
                    _bullet(
                      "Accepted for sending means the email service accepted the request, not that the invitation reached the inbox. Check delivery information and contact details when investigating a missing invitation.",
                    ),
                    _bullet(
                      "Members change login email and password through Options → Account and Security. Changing a directory contact value is not the same as changing the sign-in email.",
                    ),
                    _bullet(
                      "Membership directory contact visibility follows members’ sharing choices and your access. Use appropriate permissions rather than sharing administrator credentials.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic12Key,
                  title: "12. Communication and Volunteer Lists",
                  children: [
                    _bullet(
                      "Use Options → Notifications. Active shows current items; History includes dismissed messages, closed marker requests, recovered delivery issues and read messages older than 30 days. Dismissal does not accept a selection or cancel a fixture. Marker requests show a short summary without Open fixture; respond through the request email. Use All / Admin only to filter delivery issues on the same screen.",
                    ),
                    _bullet(
                      "Published selections, confirmed composition changes, reserves, response changes, cancellations and rescheduling can generate notifications and email. Check the review/results rather than assuming every edit sends a message.",
                    ),
                    _bullet(
                      "Members use Options → Volunteer Lists to join or leave available lists. Club mailing-list administration is a separate responsibility.",
                    ),
                    _bullet(
                      "Check recipients and content before sending. Investigate delivery shows attempts, next retry, errors and history; Copy report shares these details with authorised support. It does not resend. Temporary failures retry automatically; uncertain sends need Sent Items reconciliation. Exhausted, permanent or manual-review states need investigation. Sent does not prove inbox receipt. A failed welcome email does not revoke an approved membership.",
                    ),
                    _bullet(
                      "Do not promise mobile push alerts, automatic reminders or inbox delivery solely because a message was queued. Ask members to check the app’s current fixture details and notifications.",
                    ),
                  ],
                ),

                _buildSection(
                  key: _topic13Key,
                  title:
                      "13. Supporting Members: Diary, Filters and Starting Screens",
                  children: [
                    _p(
                      "The Dashboard is personal and action-focused. Month, List, Day and Rinks are diary views. A member who wants general club activity can choose Monthly Diary or Diary List as their starting screen.",
                    ),
                    _bullet(
                      "The Dashboard protects acceptance requests, accepted upcoming fixtures and managed fixtures from its filters. Diary List applies filters strictly to every entry, including those commitments.",
                    ),
                    _bullet(
                      "Type tags select groups using OR between selected types. Section, period and the Diary’s home/team/search controls further narrow the results. None is a deliberate empty selection.",
                    ),
                    _bullet(
                      "Next calendar month excludes this month. Next 3 months is a rolling range from today, not this month plus three complete months. Diary All dates also supports browsing backwards.",
                    ),
                    _bullet(
                      "Diary filters are separate from Dashboard filters. Diary filters and starting-screen choices are saved per account and club on the device; they do not automatically follow a member to a second device.",
                    ),
                    _bullet(
                      "Diary List counts cover its displayed loaded-date range. Use Earlier dates, Later dates, Choose date, Today and Refresh diary when investigating missing activity.",
                    ),
                    _bullet(
                      "Diary involvement badges distinguish playing, reserve, pending acceptance and managing/organising. Draft selections are not shown as published involvement.",
                    ),
                    _bullet(
                      "Next match finds the next upcoming accepted selection, including reserves, and excludes cancelled fixtures. If filters/search hide it, members can open details without the filters being changed.",
                    ),
                    _bullet(
                      "Ask which view, date range, filters and account the member is using before changing a fixture. Check type/section/tag settings, membership access and publication status if the entry is still missing.",
                    ),
                  ],
                ),
                _buildSection(
                  key: _topic14Key,
                  title: "14. Club Competitions and Results",
                  children: [
                    _p(
                      "Use Admin → Competitions for a club competition, its season, entries, draw and results. An Internal Competitions Fixture Type used to reserve a member’s rink is not the same as creating a competition draw.",
                    ),
                    _bullet(
                      "Create the competition/season and check entry format, rules, handicaps and round play-by dates. Review entries and any preliminary round before generating or publishing the draw. Draft work is not a published invitation.",
                    ),
                    _bullet(
                      "Use the competition’s publication/preview controls and check recipients and email results. Publication of a competition draw is separate from publishing an ordinary Friendly Match team.",
                    ),
                    _bullet(
                      "Members follow their competition match’s arranging instructions and agree arrangements before booking. The competition booking flow checks the green, rinks and play-by warning. Use its management screen for subsequent timing, rink or marker changes; do not create an unrelated duplicate fixture.",
                    ),
                    _bullet(
                      "Markers can be requested and appointed using the competition controls. Check the current appointment rather than treating an unanswered request as confirmation. Competition reminders are off until an administrator enables them through the competition bell and saves the Secretary contact. The daily 09:00 UTC check starts seven days before each unfinished round deadline. No booking prompts both sides to arrange; a past booking before the deadline prompts a result. Overdue matches, late bookings, holds and uncertain links go to the Secretary. Each category is prepared once per match and saved deadline, not every day.",
                    ),
                    _bullet(
                      "Enter results by player searches outstanding and recorded matches, showing scores and the winner. Final scores include handicap adjustments and the higher score determines the winner. Admin-only Correct result requires a reason and Review correction and next round before Save correction and queue emails. Later bookings or play can block a winner change. Original scorecards and signatures are retained; correction history records the change and email status. Affected and previously notified recipients receive corrected information.",
                    ),
                  ],
                ),
                _buildSection(
                  key: _topic15Key,
                  title: "15. Electronic and Shared Scorecards",
                  children: [
                    _p(
                      "Options → Electronic Scorecards (offline) opens local cards on that device. A manual card can be used without a fixture link. For a fixture, open its Scorecards controls and check the prepared playing conditions before starting.",
                    ),
                    _bullet(
                      "For a shared rink card, one authorised player or assigned marker scores on one device. Prepare/claim it while connected, then scoring can continue offline on that device. Other reviewers see the last upload, not live offline changes.",
                    ),
                    _bullet(
                      "The scorer finishes and uploads when connected. Both sides review and agree the final shared card before submission for Admin confirmation. A saved local card, signature or PDF alone does not confirm the competition result.",
                    ),
                    _bullet(
                      "A correction can clear earlier agreements/signatures and require a fresh review. Follow the correction workflow; do not overwrite a confirmed result or assume the opponent has seen a change made offline.",
                    ),
                    _bullet(
                      "Local cards and unfinished-card recovery belong to that device. Keep the scoring device and its data until upload and confirmation are complete. The current scorecard list has no delete-old-entries action; do not clear application storage as a cleanup method. Hiding the sign-in Offline scorecards shortcut does not delete cards, and opening scorecards brings the shortcut back.",
                    ),
                  ],
                ),
                _buildSection(
                  key: _topic16Key,
                  title: "16. Reports and App Revisions",
                  children: [
                    _p(
                      "Admin → Club reports and App usage contains Membership, Bookings and App Usage tabs. Select the reporting dates, refresh when needed, and download Excel for the detailed rows. Refresh existing reconciled workbook preserves supported source data, added notes and other sheets; check the result before replacing your copy.",
                    ),
                    _bullet(
                      "App Usage → App versions and builds shows each member’s reported device/platform, version, build and last-reported time. All, Older reported build and Unknown filter that list. A newer phone report does not erase an older PC observation; check the dates before contacting a member.",
                    ),
                    _bullet(
                      "Older reported build compares with the highest reported build for the same club/platform or the configured latest release, whichever is higher. It does not guarantee that an update is already available in every store. These are the latest observations, independent of the activity date range.",
                    ),
                    _bullet(
                      "Unknown means no revision was supplied. Older installed apps cannot report their version retrospectively, and no report does not prove that an app is old. Version reporting starts when a reporting-capable App build is used. App revisions are also included in downloaded and refreshed Excel reports.",
                    ),
                    _bullet(
                      "Recorded visits and screen views are not downloads or time spent. Token refresh is not a new visit. No typed content or passwords are collected. Notifications has Active and History, Mark read, Dismiss, Undo and Restore, plus bulk read/dismiss controls. The badge counts unread active items. Administrators can toggle All and Admin only; Investigate delivery and Copy report inspect a delivery issue without resending it.",
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
