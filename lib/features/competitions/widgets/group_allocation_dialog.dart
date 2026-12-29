import 'package:flutter/material.dart';
import '../competition_repository.dart';
import '../group_stage.dart';

class GroupAllocationChoice {
  final List<String> order;
  final List<int> groups;
  final bool generate;
  GroupAllocationChoice(this.order, this.groups, this.generate);
}

class GroupAllocationDialog extends StatefulWidget {
  final CompetitionData data;
  final GroupStageSettings settings;
  const GroupAllocationDialog({
    super.key,
    required this.data,
    required this.settings,
  });
  @override
  State<GroupAllocationDialog> createState() => _GroupAllocationDialogState();
}

class _GroupAllocationDialogState extends State<GroupAllocationDialog> {
  late final order = [...widget.data.orderedEntries];
  late final tags = <String, int>{
    for (final e in order) e['id'].toString(): (e['group_number'] as int?) ?? 0,
  };
  GroupStageSettings get config => widget.settings;
  GroupDrawPlan get plan => GroupDrawPlan(config, order, tags);
  void finish(bool generate) => Navigator.pop(
    context,
    GroupAllocationChoice(
      order.map((e) => e['id'].toString()).toList(),
      order.map((e) => tags[e['id']] ?? 0).toList(),
      generate,
    ),
  );
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: AlertDialog(
      title: const Text('Tag round-robin entries and preview draw'),
      content: SizedBox(
        width: 750,
        height: MediaQuery.sizeOf(context).height * .62,
        child: Column(
          children: [
            Text(
              '${config.entries} group places required · ${order.length} entries · ${config.qualifiers} qualify per group',
            ),
            Wrap(
              spacing: 12,
              children: [
                for (var g = 1; g <= config.groups; g++)
                  Text(
                    '${competitionGroupName(g)}: ${plan.count(g)}/${config.size}',
                  ),
              ],
            ),
            const TabBar(
              tabs: [
                Tab(text: 'Tag entries'),
                Tab(text: 'Later draw preview'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  ReorderableListView.builder(
                    itemCount: order.length,
                    onReorderItem: (a, b) =>
                        setState(() => order.insert(b, order.removeAt(a))),
                    itemBuilder: (context, i) {
                      final e = order[i];
                      final id = e['id'].toString();
                      return ListTile(
                        key: ValueKey(id),
                        title: Text('${i + 1}. ${e['name']}'),
                        subtitle: Row(
                          children: [
                            Expanded(
                              child: DropdownButton<int>(
                                key: ValueKey('group-tag-$id'),
                                value: tags[id],
                                isExpanded: true,
                                items: [
                                  const DropdownMenuItem(
                                    value: 0,
                                    child: Text('Direct to knockout'),
                                  ),
                                  for (var g = 1; g <= config.groups; g++)
                                    if (tags[id] == g ||
                                        plan.count(g) < config.size)
                                      DropdownMenuItem(
                                        value: g,
                                        child: Text(competitionGroupName(g)),
                                      ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => tags[id] = v);
                                },
                              ),
                            ),
                            if (tags[id] != 0)
                              IconButton(
                                key: ValueKey('unselect-group-$id'),
                                tooltip: 'Unselect round-robin player',
                                icon: const Icon(Icons.clear),
                                onPressed: () => setState(() => tags[id] = 0),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                  ListView(
                    children: [
                      if (!plan.complete)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Fill every group to preview the later draw. Untagged entries go directly to knockout.',
                          ),
                        )
                      else ...[
                        Text(config.summary),
                        const SizedBox(height: 8),
                        const Text(
                          'Knockout entry order',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          'Each group’s first tagged positions become qualifier 1, qualifier 2, and so on. Other group entries drop out. Direct entries keep their relative order. Drag entries on the tagging tab to change the order.',
                        ),
                        for (var i = 0; i < plan.slots.length; i++)
                          ListTile(
                            dense: true,
                            title: Text('${i + 1}. ${plan.slots[i]['name']}'),
                          ),
                        const Text(
                          'Opening knockout matches',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        for (var i = 0; i < plan.openingMatches.length; i++)
                          ListTile(
                            dense: true,
                            title: Text(
                              'Match ${i + 1}: ${plan.openingMatches[i].join(' v ')}',
                            ),
                          ),
                        Text(
                          'Final: ${widget.data.competition['settings']['final_label'] ?? 'Finals Weekend — to be confirmed'}',
                        ),
                        const Text(
                          'Preview only. No publication, bookings or messages. Qualifiers are filled by administrator confirmation.',
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => finish(false),
          child: const Text('Save tags'),
        ),
        FilledButton(
          onPressed: plan.complete ? () => finish(true) : null,
          child: const Text('Create group programme'),
        ),
      ],
    ),
  );
}
