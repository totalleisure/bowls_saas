import 'package:flutter/material.dart';
import '../../../core/utils/hex_color.dart';
import '../competition_repository.dart';

/// Uses the same labelled colour swatch and sheet as fixture creation.
class CompetitionFixtureTypeField extends StatelessWidget {
  final List<CompetitionRow> types;
  final String? value;
  final bool enabled;
  final ValueChanged<String> onChanged;
  const CompetitionFixtureTypeField({
    super.key,
    required this.types,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  Widget swatch(CompetitionRow type, {bool selected = false}) {
    final scheme = type['colour_scheme'] as Map?;
    final bg = colorFromHex(
      scheme?['background_hex']?.toString(),
      fallback: scheme == null ? Colors.grey.shade100 : Colors.grey.shade200,
    );
    final fg = colorFromHex(
      scheme?['foreground_hex']?.toString(),
      fallback: Colors.black87,
    );
    return Container(
      width: double.infinity,
      constraints: selected ? const BoxConstraints(minHeight: 56) : null,
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: selected ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: fg.withValues(alpha: .20)),
      ),
      child: Text(
        '${type['name'] ?? ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.w600,
          fontSize: selected ? 18 : 16,
          height: selected ? 1.2 : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FormField<String>(
    key: ValueKey('fixture-type-${types.length}-$value'),
    initialValue: value,
    validator: (v) => v == null ? 'Select a Fixture Type' : null,
    builder: (field) {
      final selected = types.where((t) => t['id'] == field.value).firstOrNull;
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: !enabled
            ? null
            : () async {
                final id = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  builder: (sheetContext) => SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        height: MediaQuery.sizeOf(context).height * .70,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Select Fixture Type',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              child: ListView.separated(
                                itemCount: types.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (_, i) => InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => Navigator.pop(
                                    sheetContext,
                                    types[i]['id'].toString(),
                                  ),
                                  child: swatch(types[i]),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
                if (id != null && context.mounted) {
                  field.didChange(id);
                  onChanged(id);
                }
              },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Fixture Type',
            border: const OutlineInputBorder(),
            errorText: field.errorText,
          ),
          child: selected == null
              ? const Text('Select Fixture Type')
              : swatch(selected, selected: true),
        ),
      );
    },
  );
}
