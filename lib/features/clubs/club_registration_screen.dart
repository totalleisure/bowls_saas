import 'club_online_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../secrets.dart';
import 'staging_club_onboarding_screen.dart';
import 'my_clubs_screen.dart';

bool get stagingClubRegistrationEnabled => const {
  'egxdkaotepgfjmszxlyn.supabase.co',
  'xfjelvvfoguzukgvxchh.supabase.co',
}.contains(Uri.parse(Secrets.supabaseUrl).host);

class ClubSetupEntry extends StatelessWidget {
  const ClubSetupEntry({super.key, this.welcome = false});
  final bool welcome;
  @override
  Widget build(BuildContext context) {
    if (!stagingClubRegistrationEnabled) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.center,
      child: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xff1e3a8a),
            backgroundColor: const Color(0xffdbeafe),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: const BorderSide(color: Color(0xff1e3a8a), width: 1.5),
            ),
          ),
          icon: const Icon(Icons.add_home_outlined, size: 19),
          label: Text(
            'Set up your club',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ClubRegistrationScreen(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Public entry in STAGING only. All verification and creation gates are server-enforced.
class ClubRegistrationScreen extends StatefulWidget {
  const ClubRegistrationScreen({
    super.key,
    this.request,
    this.verifySignIn,
    this.setupBuilder,
  });
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>)? request;
  final Future<void> Function(String)? verifySignIn;
  final WidgetBuilder? setupBuilder;
  @override
  State<ClubRegistrationScreen> createState() => _ClubRegistrationScreenState();
}

class _ClubRegistrationScreenState extends State<ClubRegistrationScreen> {
  final query = TextEditingController(),
      first = TextEditingController(),
      last = TextEditingController(),
      email = TextEditingController(),
      phone = TextEditingController(),
      websiteAddress = TextEditingController(),
      manualName = TextEditingController(),
      manualAddress = TextEditingController(),
      manualAddress2 = TextEditingController(),
      manualTown = TextEditingController(),
      manualPostcode = TextEditingController(),
      code = TextEditingController();
  bool busy = false, authority = false, sent = false, contact = false;
  bool usingWebsite = false, usingManual = false;
  String? error, requestId, duplicate, _manualMatchMessage;
  final _manualKeys = {for (final id in ['name','addressLine1','addressLine2','townCity','postcode']) id: GlobalKey()};
  final _manualFocus = {for (final id in ['name','addressLine1','addressLine2','townCity','postcode']) id: FocusNode()};
  Map<String,String> _manualErrors = {};
  Map<String,TextEditingController> get _manualInputs => {
    'name':manualName,'addressLine1':manualAddress,'addressLine2':manualAddress2,
    'townCity':manualTown,'postcode':manualPostcode,
  };
  Future<bool> _validateManual({bool checkAddress = true}) async {
    const rules = {'name':(3,160,'club name'),'addressLine1':(3,200,'playing address'),
      'addressLine2':(0,200,'second address line'),'townCity':(2,100,'town or city'),'postcode':(3,16,'postcode')};
    final problems = <String,String>{};
    for (final entry in rules.entries) {
      if (!checkAddress && entry.key != 'name') continue;
      final text = _manualInputs[entry.key]!.text.trim(); final (min,max,label) = entry.value;
      if (min>0 && text.isEmpty) { problems[entry.key]='Please enter the $label.'; }
      else if (text.length<min || text.length>max || RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) {
        problems[entry.key]='Please check the $label (between $min and $max characters).';
      }
    }
    setState(() { _manualErrors=problems; error=null; contact=false; });
    if (problems.isEmpty) return true;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return false;
    final id=problems.keys.first; final fieldContext=_manualKeys[id]!.currentContext;
    if (fieldContext!=null) await Scrollable.ensureVisible(fieldContext,duration: const Duration(milliseconds:200),alignment: .4);
    _manualFocus[id]!.requestFocus();
    return false;
  }
  List<Map<String, dynamic>> places = [];
  Map<String, dynamic>? selected;
  bool get _sameRegisteredClub {
    String key(String value) => value.toLowerCase().replaceAll(RegExp(r'\b(the|bowls|bowling|club|ltd|limited)\b'),'').replaceAll(RegExp('[^a-z0-9]'),'');
    final names = selected?['duplicates'];
    return names is List && names.any((n) => key('$n') == key('${selected?['name'] ?? ''}'));
  }
  @override
  void dispose() {
    for (final c in [
      query,
      first,
      last,
      email,
      phone,
      websiteAddress,
      manualName,
      manualAddress,
      manualAddress2,
      manualTown,
      manualPostcode,
      code,
    ]) {
      c.dispose();
    }
    for (final node in _manualFocus.values) { node.dispose(); }
    super.dispose();
  }

  Future<Map<String, dynamic>> call(Map<String, dynamic> data) async {
    if (widget.request != null) return widget.request!(data);
    if (!stagingClubRegistrationEnabled) throw StateError('Staging only');
    try {
      final result = await Supabase.instance.client.functions.invoke(
        'staging-club-registration',
        body: data,
      );
      return Map<String, dynamic>.from(result.data as Map);
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['error'] is String)
        return Map<String,dynamic>.from(details);
      rethrow;
    }
  }

  Future<void> run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted)
        setState(() {
          error =
              'We could not complete that check just now. Your details are still here. Please try again or contact Wayne.';
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> search() => findClub('search');
  Future<void> checkWebsite() => findClub('website');
  Future<void> findClub(String action) async {
    if (action == 'manual' && !await _validateManual()) return;
    await run(() async {
    final r = await call({
      'action': action,
      'query': query.text.trim(),
      if (action == 'website') 'website_url': websiteAddress.text.trim(),
      if (action == 'manual')
        'place': {
          'name': manualName.text.trim(),
          'addressLine1': manualAddress.text.trim(),
          'addressLine2': manualAddress2.text.trim(),
          'townCity': manualTown.text.trim(),
          'postcode': manualPostcode.text.trim(),
        },
    });
    if (!mounted) return;
    setState(() {
      error = r['error'] as String?;
      if (error == null) {
        places = (r['places'] as List? ?? [])
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList();
        requestId = r['request_id'] as String?;
        selected = null;
        _manualMatchMessage = action == 'manual'
            ? r['match_source'] == 'google'
                ? 'We found a club with the same name. Compare the addresses below and choose either your entered details or a found club. Nothing has been selected or changed.'
                : 'Choose your entered club details below after checking the address.'
            : null;
        sent = false;
        duplicate =
            selected?['duplicates'] is List &&
                (selected!['duplicates'] as List).isNotEmpty
            ? (selected!['duplicates'] as List).join(', ')
            : null;
      }
      contact = duplicate != null || (action != 'manual' && (error != null || places.isEmpty));
      if (action == 'manual' && r['field'] is String && error != null) { _manualErrors = {r['field'] as String: error!}; error = null; }
    });
    });
    if (action == 'manual' && _manualErrors.isNotEmpty) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final id = _manualErrors.keys.first;
      final fieldContext = _manualKeys[id]?.currentContext;
      if (fieldContext != null) await Scrollable.ensureVisible(fieldContext,duration: const Duration(milliseconds:200),alignment:.4);
      _manualFocus[id]?.requestFocus();
    }
  }

  void manualChanged(String _) => setState(() {
    _manualErrors = {};
    _manualMatchMessage = null;
    selected = null;
    places = [];
    requestId = null;
    duplicate = null;
    contact = false;
    error = null;
  });

  Future<void> send() => run(() async {
    final r = await call({
      'action': 'send',
      'request_id': requestId,
      'place_id': selected?['placeId'],
      'first_name': first.text.trim(),
      'last_name': last.text.trim(),
      'email': email.text.trim(),
      'phone': phone.text.trim(),
      'authority': authority,
    });
    if (!mounted) return;
    setState(() {
      error = r['error'] as String?;
      duplicate = r['duplicates'] is List
          ? (r['duplicates'] as List).join(', ')
          : null;
      contact = r['contact'] == true || duplicate != null;
      if (r['duplicates'] is List && selected != null) selected!['duplicates'] = r['duplicates'];
      sent = r['sent'] == true;
      if (sent) {
        code.clear();
        selected = Map<String, dynamic>.from(r['place'] as Map);
      }
    });
  });

  Future<void> verify() => run(() async {
    final r = await call({
      'action': 'verify',
      'request_id': requestId,
      'code': code.text.trim(),
    });
    if (!mounted) return;
    if (r['verified'] != true || r['token_hash'] is! String) {
      setState(
        () => error =
            r['error'] as String? ?? 'Please check your code and try again.',
      );
      return;
    }
    if (widget.verifySignIn != null) {
      await widget.verifySignIn!(r['token_hash'] as String);
    } else {
      await Supabase.instance.client.auth.verifyOTP(
        tokenHash: r['token_hash'] as String,
        type: r['token_type'] == 'signup' ? OtpType.signup : OtpType.magiclink,
      );
    }
    // A changed sign-in identity replaces AuthGate's navigator. For the same
    // signed-in identity, explicitly enter setup instead.
    if (mounted)
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder:
              widget.setupBuilder ?? (_) => const StagingClubOnboardingScreen(),
        ),
      );
  });

  Widget field(String label, TextEditingController c, {TextInputType? keyboard, ValueChanged<String>? onChanged}) {
    String? manualId;
    for (final entry in _manualInputs.entries) { if (identical(entry.value,c)) manualId=entry.key; }
    return Padding(padding: const EdgeInsets.symmetric(vertical:8),child:TextField(
      key: manualId == null ? null : _manualKeys[manualId],
      focusNode: manualId == null ? null : _manualFocus[manualId],
      controller:c, enabled:!busy && !sent, keyboardType:keyboard,onChanged:onChanged,
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder(),errorText:_manualErrors[manualId]),
    ));
  }

  @override
  Widget build(BuildContext context) => ClubOnlineScaffold(
    appBar: AppBar(title: const Text('Set up your club')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Let’s bring your club online',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'For Secretaries and authorised club representatives. First, we’ll help you find your club and verify your email. Then we’ll guide you through setup, at your pace.',
                ),
                const SizedBox(height: 12),
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'You’re in control. No club is created until you review and finish setup. Member invitations are a separate step. Staging only sends email to approved test addresses.',
                    ),
                  ),
                ),
                if (!sent) ...[
                  if (!usingManual) ...[
                    field('Club name and town or postcode', query),
                    FilledButton.icon(
                      onPressed: busy ? null : search,
                      icon: const Icon(Icons.search),
                      label: const Text('Find my club'),
                    ),
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => setState(() => usingWebsite = !usingWebsite),
                      icon: const Icon(Icons.language),
                      label: const Text('Use my club’s website'),
                    ),
                    if (usingWebsite || contact) ...[
                      const Text(
                        'If Maps cannot find your club, enter its own website. We will check the club name and published contact address, then show you what we found.',
                      ),
                      field(
                        'Club website address',
                        websiteAddress,
                        keyboard: TextInputType.url,
                      ),
                      OutlinedButton(
                        onPressed: busy ? null : checkWebsite,
                        child: const Text('Check club website'),
                      ),
                    ],
                  ],
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            usingManual = !usingManual;
                            usingWebsite = false;
                            if (usingManual && manualName.text.isEmpty)
                              manualName.text = query.text.trim();
                            selected = null;
                            places = [];
                            requestId = null;
                            duplicate = null;
                            contact = false;
                            error = null;
                          }),
                    icon: Icon(
                      usingManual
                          ? Icons.search
                          : Icons.edit_location_alt_outlined,
                    ),
                    label: Text(
                      usingManual
                          ? 'Search for my club instead'
                          : 'Enter my club details manually',
                    ),
                  ),
                  if (usingManual) ...[
                    const Text(
                      'You can continue even if your club has no website or cannot be found. Enter your club’s name and the address where it plays. We will still check for an existing registration and verify your email.',
                    ),
                    field('Club name', manualName, onChanged: manualChanged),
                    field(
                      'Playing address line 1',
                      manualAddress,
                      onChanged: manualChanged,
                    ),
                    field(
                      'Playing address line 2 (optional)',
                      manualAddress2,
                      onChanged: manualChanged,
                    ),
                    field('Town or city', manualTown, onChanged: manualChanged),
                    field('Postcode', manualPostcode, onChanged: manualChanged),
                    FilledButton(
                      onPressed: busy ? null : () => findClub('manual'),
                      child: const Text('Check my club details'),
                    ),
                  ],
                  if (_manualMatchMessage != null) Padding(padding: const EdgeInsets.symmetric(vertical:12),child:Text(_manualMatchMessage!,style:const TextStyle(fontWeight:FontWeight.bold))),
                  if (places.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: Text('Choose your club and check its address:'),
                    ),
                  for (final p in places)
                    Card(
                      child: ListTile(
                        title: Text('${p['name']}'),
                        subtitle: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${p['formattedAddress'] ?? ''}'),
                            if (p['source'] != 'manual' && p['source'] != 'saved_venue' && p['source'] != 'website')
                              const Text('Found on Google — check this is your club'),
                            if (p['source'] == 'manual')
                              const Text('Your entered club and address'),
                            if (p['source'] == 'saved_venue')
                              const Text(
                                'Address already held in the Bowls App',
                              ),
                            if (p['source'] == 'website') ...[
                              const Text('Confirmed from the club’s website'),
                              SelectableText('${p['websiteUrl']}'),
                              TextButton(
                                onPressed: () async {
                                  final url = Uri.tryParse(
                                    '${p['evidenceUrl'] ?? p['websiteUrl']}',
                                  );
                                  if (url != null && url.scheme == 'https')
                                    await launchUrl(url);
                                },
                                child: const Text('View the published address'),
                              ),
                            ],
                          ],
                        ),
                        selected: selected?['placeId'] == p['placeId'],
                        trailing: selected?['placeId'] == p['placeId']
                            ? const Icon(Icons.check_circle)
                            : const Icon(Icons.chevron_right),
                        onTap: busy
                            ? null
                            : () => setState(() {
                                selected = p;
                                if (usingManual) {
                                  for (final entry in _manualInputs.entries) { entry.value.text = '${p[entry.key] ?? ''}'; }
                                  _manualErrors = {};
                                  _manualMatchMessage = p['source'] == 'manual'
                                      ? 'Using the club and address you entered.'
                                      : 'Using the club and address you selected. Please check the details before continuing.';
                                }
                                duplicate =
                                    p['duplicates'] is List &&
                                        (p['duplicates'] as List).isNotEmpty
                                    ? (p['duplicates'] as List).join(', ')
                                    : null;
                                contact = duplicate != null;
                                error = null;
                              }),
                      ),
                    ),
                  if (places.isNotEmpty)
                    Text(
                      places.any((p) => p['source'] == 'manual')
                          ? 'Check the club name and playing address before requesting your email code.'
                          : places.any((p) => p['source'] == 'website')
                          ? 'Website details checked directly. Please review the club and address before continuing.'
                          : places.any((p) => p['source'] == 'saved_venue')
                          ? 'Results include addresses already held in the Bowls App. Please check the club name and address.'
                          : 'Club information from Google Maps',
                    ),
                  if (selected != null && !contact) ...[
                    const SizedBox(height: 20),
                    Text(
                      'A little about you',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    field('First name', first),
                    field('Surname', last),
                    field(
                      'Email address',
                      email,
                      keyboard: TextInputType.emailAddress,
                    ),
                    field(
                      'Telephone number',
                      phone,
                      keyboard: TextInputType.phone,
                    ),
                    const Text(
                      'We verify your email with a code. Your telephone number is for contact; it is not verified by text message.',
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: authority,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => authority = v ?? false),
                      title: const Text('I am authorised to set up this club'),
                    ),
                    FilledButton(
                      onPressed: busy ? null : send,
                      child: const Text('Send my verification code'),
                    ),
                  ],
                ] else ...[
                  const SizedBox(height: 16),
                  Text(
                    'Check your email',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    'We’ve sent a six-digit code to ${email.text.trim()}. It expires in 10 minutes. Entering it also signs you in for club setup.',
                  ),
                  TextField(
                    controller: code,
                    enabled: !busy,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Verification code',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy ? null : verify,
                    child: const Text('Verify email and continue'),
                  ),
                  TextButton(
                    onPressed: busy ? null : send,
                    child: const Text('Send another code'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => setState(() => sent = false),
                    child: const Text('Change my email or club'),
                  ),
                ],
                if (busy)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: LinearProgressIndicator(),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error!,
                      semanticsLabel: error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (contact) ClubRegistrationContact(duplicate: duplicate, existingClub: _sameRegisteredClub),
                if (!contact)
                  TextButton(
                    onPressed: () => setState(() => contact = true),
                    child: const Text('Need a hand? Contact Wayne'),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class ClubRegistrationContact extends StatelessWidget {
  const ClubRegistrationContact({super.key, this.duplicate, this.existingClub = false});
  final String? duplicate;
  final bool existingClub;
  Future<void> open(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {
      /* Contact details remain selectable. */
    }
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please use the contact details shown below.'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            existingClub ? 'This club is already using the Bowls App' : 'Let’s help you get your club online',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Text(
            existingClub
                ? '$duplicate is already registered. Sign in using your existing membership, or ask a club administrator to add you. If you are the Secretary and need help with access, contact Wayne below. Please do not create another copy of the club.'
                : duplicate != null
                ? 'We found an existing club or home venue that may be yours: $duplicate. Contact Wayne so we can help you get the right access and avoid creating a duplicate.'
                : 'We couldn’t confidently confirm your club yet. Some clubs are listed under another name or share a venue. Contact Wayne and we’ll help you continue.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Your entered details are still here. No club has been created.',
          ),
          const SelectableText('+44 7710 325696\nwayne@totalleisure.com'),
          Wrap(
            spacing: 12,
            children: [
              FilledButton.icon(
                onPressed: () =>
                    open(context, Uri(scheme: 'tel', path: '+447710325696')),
                icon: const Icon(Icons.call),
                label: const Text('Call Wayne'),
              ),
              OutlinedButton.icon(
                onPressed: () => open(
                  context,
                  Uri(
                    scheme: 'mailto',
                    path: 'wayne@totalleisure.com',
                    queryParameters: {
                      'subject': 'Help setting up my bowls club',
                    },
                  ),
                ),
                icon: const Icon(Icons.email_outlined),
                label: const Text('Email Wayne'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Restore a verified Secretary's setup after the sign-in replaces navigation.
class StagingRegistrationLanding extends StatefulWidget {
  const StagingRegistrationLanding({super.key});
  @override
  State<StagingRegistrationLanding> createState() =>
      _StagingRegistrationLandingState();
}

class _StagingRegistrationLandingState
    extends State<StagingRegistrationLanding> {
  late Future<dynamic> registration = Supabase.instance.client.rpc(
    'my_staging_club_registration',
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: registration,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return ClubOnlineScaffold(
          body: Center(
            child: TextButton(
              onPressed: () => setState(
                () => registration = Supabase.instance.client.rpc(
                  'my_staging_club_registration',
                ),
              ),
              child: const Text('Retry loading your club setup'),
            ),
          ),
        );
      if (snapshot.connectionState != ConnectionState.done)
        return const ClubOnlineScaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      return snapshot.data is Map
          ? const StagingClubOnboardingScreen()
          : const MyClubsScreen();
    },
  );
}
