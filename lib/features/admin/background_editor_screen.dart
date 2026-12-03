import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../services/backgrounds/app_background_service.dart';

class BackgroundEditorScreen extends StatefulWidget {
  const BackgroundEditorScreen({super.key});
  @override
  State<BackgroundEditorScreen> createState() => _BackgroundEditorScreenState();
}

class _BackgroundEditorScreenState extends State<BackgroundEditorScreen> {
  final _client = Supabase.instance.client;
  late final Future<bool> _allowed = _client
      .rpc('is_app_superuser')
      .then((v) => v == true);
  List<Map<String, dynamic>>? _rows;
  String? _error;
  bool _loading = false;
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!AppBackgroundService.instance.enabled || !await _allowed)
        throw Exception('Superuser access required.');
      final rows = await _client.from('app_backgrounds').select().order('name');
      if (mounted)
        setState(() => _rows = List<Map<String, dynamic>>.from(rows));
    } catch (_) {
      if (mounted)
        setState(
          () => _error = 'Unable to load backgrounds. Please try again.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => _BackgroundForm(row: row)));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('App backgrounds'),
      actions: [
        IconButton(
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh backgrounds',
        ),
      ],
    ),
    body: FutureBuilder<bool>(
      future: _allowed,
      builder: (context, access) {
        if (access.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (access.data != true || !AppBackgroundService.instance.enabled)
          return const Center(child: Text('Superuser access required.'));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Choose standard or seasonal artwork. Seasonal artwork only appears on app pages; sign-in keeps the organisation’s standard background. Changes apply when the app next checks for backgrounds, normally within five minutes. Uploaded artwork is public: use images without personal information.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Add background'),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            for (final row in _rows ?? <Map<String, dynamic>>[])
              Card(
                child: ListTile(
                  leading: Icon(
                    row['enabled'] == true
                        ? Icons.image
                        : Icons.image_not_supported_outlined,
                  ),
                  title: Text(row['name'].toString()),
                  subtitle: Text(
                    '${row['enabled'] == true ? 'Enabled' : 'Disabled'} · ${row['starts_on'] ?? 'No start date'} – ${row['ends_on'] ?? 'No end date'}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _edit(row),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _BackgroundForm extends StatefulWidget {
  final Map<String, dynamic>? row;
  const _BackgroundForm({this.row});
  @override
  State<_BackgroundForm> createState() => _BackgroundFormState();
}

class _BackgroundFormState extends State<_BackgroundForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.row?['name']?.toString() ?? '',
  );
  late final _priority = TextEditingController(
    text: '${widget.row?['priority'] ?? 0}',
  );
  late final _brand = TextEditingController(
    text: widget.row?['branding_set_no']?.toString() ?? '',
  );
  late final Map<String, String> _paths = {
    for (final d in ['phone', 'tablet', 'pc'])
      d: widget.row?['${d}_path']?.toString() ?? '',
  };
  final _uploads = <String, Uint8List>{};
  final _extensions = <String, String>{};
  late bool _enabled = widget.row?['enabled'] == true;
  late bool _seasonal = widget.row?['is_seasonal'] == true;
  late String _purpose = widget.row?['purpose']?.toString() ?? 'both';
  late DateTime? _start = DateTime.tryParse(
    widget.row?['starts_on']?.toString() ?? '',
  );
  late DateTime? _end = DateTime.tryParse(
    widget.row?['ends_on']?.toString() ?? '',
  );
  bool _busy = false, _dirty = false;
  String? _error;
  void _changed() => setState(() => _dirty = true);
  @override
  void dispose() {
    _name.dispose();
    _priority.dispose();
    _brand.dispose();
    super.dispose();
  }

  String _date(DateTime? d) =>
      d == null ? 'Not set' : '${d.day}/${d.month}/${d.year}';
  String? _iso(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  Future<void> _pick(String device) async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        withData: true,
      );
      if (picked == null) return;
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty || bytes.length > 8388608)
        throw Exception('Choose an image smaller than 8 MB.');
      await AppBackgroundService.validateImage(bytes);
      if (!mounted) return;
      setState(() {
        _uploads[device] = bytes;
        _extensions[device] = file.extension!.toLowerCase();
        _dirty = true;
        _error = null;
      });
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Please choose a valid PNG, JPEG or WebP image smaller than 8 MB.',
        );
    }
  }

  Future<void> _pickDate(bool start) async {
    final d = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null && mounted)
      setState(() {
        if (start) {
          _start = d;
        } else {
          _end = d;
        }
        _dirty = true;
      });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_start != null && _end != null && _end!.isBefore(_start!)) {
      setState(
        () => _error = 'The end date must be on or after the start date.',
      );
      return;
    }
    if (_paths.keys.any(
      (d) => _paths[d]!.isEmpty && !_uploads.containsKey(d),
    )) {
      setState(
        () => _error = 'Please choose an image for phone, tablet and PC.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = Supabase.instance.client;
      if (!AppBackgroundService.instance.enabled ||
          await client.rpc('is_app_superuser') != true)
        throw Exception('Access denied');
      final paths = Map<String, String>.from(_paths);
      for (final device in _uploads.keys) {
        final ext = _extensions[device]!;
        final path = '${const Uuid().v4()}_$device.$ext';
        await client.storage
            .from('app-backgrounds')
            .uploadBinary(
              path,
              _uploads[device]!,
              fileOptions: FileOptions(
                contentType: ext == 'jpg' || ext == 'jpeg'
                    ? 'image/jpeg'
                    : 'image/$ext',
                upsert: false,
              ),
            );
        paths[device] = path;
      }
      final values = <String, dynamic>{
        'name': _name.text.trim(),
        'branding_set_no': _brand.text.trim().isEmpty
            ? null
            : int.parse(_brand.text.trim()),
        'purpose': _purpose,
        'enabled': _enabled,
        'is_seasonal': _seasonal,
        'starts_on': _iso(_start),
        'ends_on': _iso(_end),
        'priority': int.parse(_priority.text),
        'revision': (widget.row?['revision'] as int? ?? 0) + 1,
        for (final d in paths.keys) '${d}_path': paths[d],
      };
      late final Map<String, dynamic> saved;
      if (widget.row == null) {
        saved = await client
            .from('app_backgrounds')
            .insert(values)
            .select()
            .single();
      } else {
        final result = await client
            .from('app_backgrounds')
            .update(values)
            .eq('id', widget.row!['id'])
            .eq('updated_at', widget.row!['updated_at'])
            .select();
        if (result.isEmpty)
          throw Exception(
            'This background was changed elsewhere. Reopen it before saving.',
          );
        saved = result.single;
      }
      await AppBackgroundService.instance.applySavedDefinition(saved);
      if (mounted) {
        setState(() => _dirty = false);
        Navigator.pop(this.context);
      }
    } catch (e) {
      if (mounted)
        setState(
          () => _error =
              'Could not save the background. Your changes remain here. ${e is PostgrestException && e.code == '23505' ? 'Please use a different name.' : e.toString()}',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _preview(String device, String label, double ratio) {
    final bytes = _uploads[device];
    final path = _paths[device]!;
    final image = bytes != null
        ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
        : path.isEmpty
        ? const Center(child: Text('Choose an image'))
        : Image.network(
            Supabase.instance.client.storage
                .from('app-backgrounds')
                .getPublicUrl(path),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                const Center(child: Text('Preview unavailable')),
          );
    return SizedBox(
      width: device == 'pc' ? 340 : 200,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(label, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              AspectRatio(
                aspectRatio: ratio,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      image,
                      Center(
                        child: Container(
                          margin: const EdgeInsets.all(12),
                          padding: const EdgeInsets.all(8),
                          color: Theme.of(context).colorScheme.surface,
                          child: const Text(
                            'Example fixture card',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _pick(device),
                icon: const Icon(Icons.upload),
                label: const Text('Choose image'),
              ),
              if (bytes != null) const Text('New image — not saved yet'),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && !_dirty,
    onPopInvokedWithResult: (didPop, result) async {
      if (didPop || _busy) return;
      final discard = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Discard unsaved changes?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard == true && mounted) {
        setState(() => _dirty = false);
        Navigator.pop(this.context);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.row == null ? 'Add background' : 'Edit background'),
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: Form(
          key: _form,
          onChanged: _changed,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Preview all three sizes before saving. Landscape phones and tablets use the wide PC image. Resizing chooses the appropriate image automatically. Dates include both the start and end day.',
              ),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Background name'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter a name' : null,
              ),
              TextFormField(
                controller: _brand,
                decoration: const InputDecoration(
                  labelText: 'Branding set number',
                  helperText:
                      'Leave blank for all branding. Total Leisure: 0; Lewisham: 2.',
                ),
                keyboardType: TextInputType.number,
                validator: (v) =>
                    v!.trim().isNotEmpty &&
                        (int.tryParse(v.trim()) == null ||
                            int.parse(v.trim()) < 0)
                    ? 'Enter a positive number or leave blank'
                    : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: _purpose,
                decoration: const InputDecoration(labelText: 'Where to use it'),
                items: const [
                  DropdownMenuItem(
                    value: 'both',
                    child: Text('Sign-in and app pages'),
                  ),
                  DropdownMenuItem(value: 'auth', child: Text('Sign-in pages')),
                  DropdownMenuItem(value: 'blank', child: Text('App pages')),
                ],
                onChanged: (v) => setState(() => _purpose = v!),
              ),
              TextFormField(
                controller: _priority,
                decoration: const InputDecoration(
                  labelText: 'Priority',
                  helperText:
                      'Higher numbers take precedence when dates overlap.',
                ),
                keyboardType: TextInputType.number,
                validator: (v) => int.tryParse(v ?? '') == null
                    ? 'Enter a whole number'
                    : null,
              ),
              SwitchListTile(
                title: const Text('Enabled'),
                subtitle: const Text(
                  'Artwork is used only within its date range.',
                ),
                value: _enabled,
                onChanged: (v) => setState(() {
                  _enabled = v;
                  _dirty = true;
                }),
              ),
              SwitchListTile(
                title: const Text('Seasonal artwork'),
                subtitle: const Text(
                  'Use a soft border and a clear centre to keep writing readable.',
                ),
                value: _seasonal,
                onChanged: (v) => setState(() {
                  _seasonal = v;
                  _dirty = true;
                }),
              ),
              for (final start in [true, false])
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () => _pickDate(start),
                        child: Text(
                          '${start ? 'Start' : 'End'} date: ${_date(start ? _start : _end)}',
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        if (start) {
                          _start = null;
                        } else {
                          _end = null;
                        }
                        _dirty = true;
                      }),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _preview('phone', 'Phone', 9 / 16),
                  _preview('tablet', 'Tablet', 3 / 4),
                  _preview('pc', 'PC / landscape', 16 / 9),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_busy) const LinearProgressIndicator(),
              FilledButton.icon(
                onPressed: _busy ? null : _save,
                icon: const Icon(Icons.save),
                label: Text(_busy ? 'Saving…' : 'Save background'),
              ),
              const Text(
                'Uploaded artwork is public. Previous image files are retained when you replace them.',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

