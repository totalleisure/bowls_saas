import 'package:flutter/material.dart';
import '../competition_repository.dart';

/// Club-wide settings, separate from any individual competition's rules.
class CompetitionReminderSettingsScreen extends StatefulWidget {
  final String clubId;
  final CompetitionRepository repository;
  const CompetitionReminderSettingsScreen({
    super.key,
    required this.clubId,
    required this.repository,
  });

  @override
  State<CompetitionReminderSettingsScreen> createState() =>
      _CompetitionReminderSettingsScreenState();
}

class _CompetitionReminderSettingsScreenState
    extends State<CompetitionReminderSettingsScreen> {
  Map<String, dynamic>? settings;
  bool enabled = false, busy = false;
  String? error, notice;
  final contactForm = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  bool contactChanged = false;

  void readContact(Map<String, dynamic> result) {
    final contact = result['secretary'] as Map?;
    name.text = '${contact?['name'] ?? ''}';
    email.text = '${contact?['email'] ?? ''}';
    phone.text = '${contact?['phone'] ?? ''}';
    contactChanged = false;
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    phone.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.repository.reminderSettings(widget.clubId);
      if (!mounted) return;
      setState(() {
        settings = result;
        enabled = result['enabled'] == true;
        readContact(result);
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Unable to load reminder settings. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> saveContact() async {
    if (!contactForm.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await widget.repository.saveReminderSecretary(
        widget.clubId,
        name.text.trim(),
        email.text.trim(),
        phone.text.trim(),
      );
      final result = await widget.repository.reminderSettings(widget.clubId);
      if (!mounted) return;
      setState(() {
        settings = result;
        enabled = result['enabled'] == true;
        readContact(result);
        notice = 'Competitions Secretary details saved to all home venues.';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Contact details could not be saved. Check the details and your home venue. If reminders are on, turn them off before using an address that is not approved for staging.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await widget.repository.setRemindersEnabled(widget.clubId, enabled);
      final result = await widget.repository.reminderSettings(widget.clubId);
      if (!mounted) return;
      setState(() {
        settings = result;
        enabled = result['enabled'] == true;
        notice = enabled
            ? 'Automatic reminders are on.'
            : 'Automatic reminders are off.';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'The change could not be saved. Check the Competitions Secretary email in your home venue, then try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = settings?['ready'] == true;
    final changed =
        settings != null && enabled != (settings!['enabled'] == true);
    return Scaffold(
      appBar: AppBar(title: const Text('Competition reminders')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'These settings apply to all published competitions at your club.',
              ),
              const SizedBox(height: 16),
              if (busy) const LinearProgressIndicator(),
              if (settings != null) ...[
                if (settings!['staging'] == true)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Staging: emails can only go to approved test addresses. These restrictions remain in place.',
                      ),
                    ),
                  ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: contactForm,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Competitions Secretary',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          for (final field in [
                            (name, 'Name', TextInputType.name),
                            (email, 'Email', TextInputType.emailAddress),
                            (
                              phone,
                              'Telephone (optional)',
                              TextInputType.phone,
                            ),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: TextFormField(
                                controller: field.$1,
                                enabled: !busy,
                                keyboardType: field.$3,
                                decoration: InputDecoration(
                                  labelText: field.$2,
                                  border: const OutlineInputBorder(),
                                ),
                                onChanged: (_) => setState(() {
                                  contactChanged = true;
                                  notice = null;
                                }),
                                validator: (value) {
                                  final v = (value ?? '').trim();
                                  if (field.$1 == name &&
                                      (v.isEmpty || v.length > 200)) {
                                    return 'Enter a name (up to 200 characters).';
                                  }
                                  if (field.$1 == email &&
                                      (v.length > 254 ||
                                          !RegExp(
                                            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                          ).hasMatch(v))) {
                                    return 'Enter a valid email address.';
                                  }
                                  if (field.$1 == phone && v.length > 80) {
                                    return 'Enter up to 80 characters.';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          if (!ready)
                            Text(
                              settings!['reason']?.toString() ??
                                  'A Competitions Secretary email is needed before reminders can be turned on.',
                            ),
                          const SizedBox(height: 8),
                          const Text(
                            'These details are saved in your home venue → Club Officers & Key Contacts → Competitions Secretary. Saving here updates every home venue for this club, including replacing different existing contacts.',
                          ),
                          const SizedBox(height: 12),
                          FilledButton.tonal(
                            onPressed:
                                busy ||
                                    !contactChanged ||
                                    settings!['home_venue_count'] == 0
                                ? null
                                : saveContact,
                            child: const Text(
                              'Save contact to all home venues',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Send automatic competition reminders'),
                  subtitle: const Text(
                    'Checked daily at 09:00 UTC. Switching off stops future checks; emails already prepared remain in the queue.',
                  ),
                  value: enabled,
                  onChanged: busy || contactChanged || (!ready && !enabled)
                      ? null
                      : (v) => setState(() {
                          enabled = v;
                          notice = null;
                        }),
                ),
                const SizedBox(height: 16),
                const Text(
                  'How the reminders work',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  '• Within seven days of a round deadline, check whether each unfinished match has a booking.\n\n'
                  '• If one unlinked booking exactly matches both sets of players and the competition Fixture Type, link it automatically when safe. Uncertain matches go to the Competitions Secretary for review.\n\n'
                  '• If no booking is found, remind the players of the play-by date, showing the Challengers, Opponents and their contact details. The Challengers are gently asked to take the lead in arranging the match.\n\n'
                  '• If a linked booking has passed but the deadline has not, ask the players to record the result or contact the Competitions Secretary.\n\n'
                  '• Overdue matches, bookings after the deadline and matches with an agreed reminder hold go to the Competitions Secretary for review, without an overdue chase to players.\n\n'
                  'Each reminder is prepared once for a match and its saved deadline. Turning this setting off and on does not resend it.',
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: busy || contactChanged || !changed ? null : save,
                  child: const Text('Save reminder settings'),
                ),
              ],
              if (error != null) ...[
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                if (settings == null)
                  TextButton(
                    onPressed: busy ? null : load,
                    child: const Text('Try again'),
                  ),
              ],
              if (notice != null) Text(notice!, semanticsLabel: notice),
            ],
          ),
        ),
      ),
    );
  }
}
