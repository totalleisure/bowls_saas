import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../fixtures/fixture_details_page.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  bool _loading = true, _refreshing = false, _busy = false;
  bool _canAdmin = false, _adminOnly = false, _history = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  Timer? _timer;
  final _scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final result = Map<String, dynamic>.from(
        await Supabase.instance.client.rpc('get_notification_centre') as Map,
      );
      if (!mounted) return;
      setState(() {
        _rows = List<Map<String, dynamic>>.from(result['rows'] as List);
        _canAdmin = result['can_admin'] == true;
        if (!_canAdmin) _adminOnly = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Notifications could not be refreshed. Please try again.',
        );
      }
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _visible => _rows
      .where(
        (r) =>
            (r['history_reason'] != null) == _history &&
            (!_adminOnly || r['admin_only'] == true),
      )
      .toList();
  Future<void> _change(List<String> ids, {bool? archive}) async {
    if (_busy || ids.isEmpty) return;
    setState(() => _busy = true);
    try {
      for (var i = 0; i < ids.length; i += 500) {
        await Supabase.instance.client.rpc(
          'set_notification_centre_state',
          params: {
            'p_ids': ids.sublist(
              i,
              i + 500 > ids.length ? ids.length : i + 500,
            ),
            'p_archived': archive,
          },
        );
      }
      await _load();
      if (!mounted || archive != true) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ids.length == 1
                ? 'Notification moved to History'
                : '${ids.length} notifications moved to History',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _change(ids, archive: false),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'The change could not be saved. Refresh and try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _date(dynamic value) {
    final d = DateTime.tryParse('$value')?.toLocal();
    if (d == null) return '';
    return '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _investigate(Map<String, dynamic> row) async {
    try {
      final r = Map<String, dynamic>.from(
        await Supabase.instance.client.rpc(
              'notification_delivery_investigation',
              params: {'p_notification': row['id']},
            )
            as Map,
      );
      if (!mounted) return;
      final report = [
        'Delivery reference: ${r['id']}',
        'Subject: ${r['subject']}',
        'Recipient: ${r['recipient']}',
        'Status: ${r['status']}',
        'Recovery: ${r['retry_state'] ?? 'None'}',
        'Attempts: ${r['attempts']}',
        'Last attempt: ${_date(r['last_attempt_at'])}',
        'Next check / retry: ${_date(r['next_attempt_at'])}',
        'Accepted / located in Sent Items: ${_date(r['sent_at'])}',
        'Latest error: ${r['last_error'] ?? 'None recorded'}',
        for (final a in r['attempt_history'] as List)
          '${_date(a['recorded_at'])}: ${a['outcome']} - ${a['error'] ?? ''}',
      ].join('\n\n');
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Investigate delivery'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This checks the latest recorded status. It does not resend the email. Temporary failures retry automatically. Uncertain sends are checked against Sent Items before retrying. Permanent failures or manual review need investigation of the recorded error.',
                ),
                const SizedBox(height: 16),
                SelectableText(report),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: report));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Delivery report copied')),
                  );
                }
              },
              child: const Text('Copy report'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Delivery report unavailable. Refresh and check your administrator access.',
            ),
          ),
        );
      }
    }
  }

  Widget _card(Map<String, dynamic> r) {
    final marker = r['type'] == 'marker_request_opened',
        admin = r['admin_only'] == true;
    final id = r['id'].toString(), fixtureId = r['fixture_id']?.toString();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  admin
                      ? Icons.admin_panel_settings_outlined
                      : marker
                      ? Icons.sports
                      : Icons.notifications_outlined,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    marker
                        ? 'Volunteer marker request'
                        : '${r['title'] ?? 'Notification'}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: r['is_read'] == true
                          ? FontWeight.w500
                          : FontWeight.bold,
                    ),
                  ),
                ),
                if (r['is_read'] != true)
                  const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.circle, size: 9),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _date(r['created_at']),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (marker) ...[
              Text('${r['fixture_label']} - ${_date(r['start_at'])}'),
              const SizedBox(height: 6),
              Text(
                r['history_reason'] == null
                    ? 'A marker is needed. Respond to the request email if you can help. An offer is not an appointment.'
                    : '${r['history_reason']}.',
              ),
            ] else if (admin) ...[
              Text(
                'Status: ${r['delivery_status'] ?? 'Unavailable'} - ${r['retry_state'] ?? 'No recovery state'}',
              ),
              const Text(
                'Check the delivery report for the affected email and recovery details.',
              ),
            ] else
              Text(
                '${r['body'] ?? ''}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            if (_history && !marker)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${r['history_reason']}'),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (admin)
                  TextButton.icon(
                    onPressed: _busy ? null : () => _investigate(r),
                    icon: const Icon(Icons.troubleshoot),
                    label: const Text('Investigate delivery'),
                  ),
                if (!marker && !admin)
                  TextButton(
                    onPressed: () async {
                      await _change([id]);
                      if (!mounted) return;
                      await showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text('${r['title']}'),
                          content: SingleChildScrollView(
                            child: Text('${r['body'] ?? ''}'),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text('Close'),
                            ),
                          ],
                        ),
                      );
                    },
                    child: const Text('Details'),
                  ),
                if (!marker &&
                    !admin &&
                    fixtureId != null &&
                    fixtureId.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      await _change([id]);
                      if (!mounted) return;
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              FixtureDetailsPage(fixtureId: fixtureId),
                        ),
                      );
                      await _load();
                    },
                    child: const Text('Open fixture'),
                  ),
                if (r['is_read'] != true)
                  TextButton(
                    onPressed: _busy ? null : () => _change([id]),
                    child: const Text('Mark read'),
                  ),
                if (!_history)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _change([id], archive: true),
                    child: const Text('Dismiss'),
                  ),
                if (_history && r['archived'] == true)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _change([id], archive: false),
                    child: const Text('Restore'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (_canAdmin)
            TextButton.icon(
              onPressed: () => setState(() => _adminOnly = !_adminOnly),
              icon: Icon(
                _adminOnly
                    ? Icons.admin_panel_settings
                    : Icons.admin_panel_settings_outlined,
              ),
              label: Text(_adminOnly ? 'Admin only' : 'All'),
            ),
          IconButton(
            tooltip: 'Refresh notifications',
            onPressed: _refreshing ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Active')),
                      ButtonSegment(value: true, label: Text('History')),
                    ],
                    selected: {_history},
                    onSelectionChanged: (v) =>
                        setState(() => _history = v.single),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Notification controls',
                  enabled: !_busy && rows.isNotEmpty,
                  onSelected: (value) {
                    final ids = rows
                        .where(
                          (r) => value == 'read'
                              ? r['is_read'] != true
                              : r['is_read'] == true,
                        )
                        .map((r) => r['id'].toString())
                        .toList();
                    _change(ids, archive: value == 'dismiss' ? true : null);
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'read',
                      child: Text('Mark all shown as read'),
                    ),
                    if (!_history)
                      const PopupMenuItem(
                        value: 'dismiss',
                        child: Text('Dismiss read messages'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (_canAdmin)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _adminOnly
                    ? 'Administrator delivery messages'
                    : 'Your messages and administrator messages',
              ),
            ),
          if (_error != null)
            MaterialBanner(
              content: Text(_error!),
              actions: [
                TextButton(onPressed: _load, child: const Text('Retry')),
              ],
            ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : rows.isEmpty
                ? Center(
                    child: Text(
                      _history
                          ? 'No notification history'
                          : 'You are up to date',
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _card(rows[i]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
