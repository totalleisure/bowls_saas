import 'package:flutter/material.dart';
import '../competition_repository.dart';
import '../competition_result_search.dart';
import 'competition_season_screen.dart';

class CompetitionResultSearchScreen extends StatefulWidget {
  final String clubId;
  final CompetitionRepository repository;
  const CompetitionResultSearchScreen({
    super.key,
    required this.clubId,
    required this.repository,
  });

  @override
  State<CompetitionResultSearchScreen> createState() =>
      _CompetitionResultSearchScreenState();
}

class _CompetitionResultSearchScreenState
    extends State<CompetitionResultSearchScreen> {
  final search = TextEditingController();
  final focus = FocusNode();
  List<OutstandingCompetitionMatch> matches = [];
  bool loading = true, opening = false;
  String? error, savedMessage;

  @override
  void initState() {
    super.initState();
    load();
    focusPlayerName();
  }

  void focusPlayerName() {
    // Focus after the field is attached and enabled, including route returns.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !opening) focus.requestFocus();
    });
  }

  @override
  void dispose() {
    search.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.repository.resultSearchData(widget.clubId);
      if (!mounted) return;
      setState(() {
        matches = competitionSearchMatches(data);
        loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          matches = [];
          loading = false;
          error = 'Unable to load competition matches. Please try again.';
        });
      }
    }
  }

  Future<void> open(OutstandingCompetitionMatch selected) async {
    setState(() {
      opening = true;
      error = null;
      savedMessage = null;
    });
    try {
      // Reload the actual draw before editing: another organiser may have
      // entered a result or changed an entry since the search was loaded.
      final data = await widget.repository.load(
        widget.clubId,
        selected.data.competition['id'].toString(),
      );
      if (!mounted) return;
      final current = competitionSearchMatches([
        data,
      ]).where((m) => m.match['id'] == selected.match['id']).firstOrNull;
      if (current == null) {
        await load();
        if (mounted) {
          setState(
            () => error =
                'This match has changed or is no longer available. The list has been refreshed.',
          );
        }
        return;
      }
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => CompetitionMatchScreen(
            data: data,
            match: current.match,
            canManage: true,
            repository: widget.repository,
            returnAfterResult: true,
          ),
        ),
      );
      if (!mounted) return;
      if (saved == true) {
        search.clear();
        savedMessage =
            'Result saved. Enter a player’s name for the next scorecard.';
      }
      await load();
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Unable to open this draw. Please try again.');
      }
    } finally {
      if (mounted) {
        setState(() => opening = false);
        focusPlayerName();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = matches.where((m) => m.matchesName(search.text)).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Enter competition results'),
        actions: [
          IconButton(
            tooltip: 'Refresh competition matches',
            onPressed: loading || opening ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Find matches by any player on the scorecard. Green cards have confirmed results; amber cards await confirmation. Other cards still need a result.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('competition-result-player-search'),
                  controller: search,
                  focusNode: focus,
                  autofocus: true,
                  enabled: !opening,
                  decoration: InputDecoration(
                    labelText: 'Player name',
                    hintText: 'First name, surname or part of a name',
                    prefixIcon: const Icon(Icons.person_search),
                    suffixIcon: IconButton(
                      tooltip: 'Clear player name',
                      onPressed: () => setState(search.clear),
                      icon: const Icon(Icons.clear),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() => savedMessage = null),
                ),
                if (savedMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(savedMessage!),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (error != null)
                  TextButton(
                    onPressed: loading || opening ? null : load,
                    child: const Text('Try again'),
                  ),
              ],
            ),
          ),
          if (loading || opening) const LinearProgressIndicator(),
          Expanded(
            child: loading
                ? const SizedBox.shrink()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      if (search.text.trim().isEmpty)
                        const Text(
                          'Enter a player’s name to find their competition matches and results.',
                        )
                      else if (found.isEmpty && error == null)
                        const Text(
                          'No competition matches found for this name.',
                        )
                      else
                        for (final result in found) matchCard(result),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget matchCard(OutstandingCompetitionMatch result) {
    final m = result.match;
    final completed = m['status'] == 'completed';
    final pending = m['status'] == 'result_pending';
    final bye = m['status'] == 'bye';
    final walkover = m['result_kind'] == 'walkover';
    final winner = completed || bye
        ? m['winner_entry_id']
        : pending
        ? m['proposed_winner_entry_id']
        : null;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = completed || bye
        ? (dark ? const Color(0xFF193D28) : const Color(0xFFE6F3E8))
        : pending
        ? (dark ? const Color(0xFF493B16) : const Color(0xFFFFF4D6))
        : Theme.of(context).colorScheme.surfaceContainerLow;
    final playable =
        m['side_a_entry_id'] != null && m['side_b_entry_id'] != null;
    final status = bye
        ? 'Bye — no score required'
        : completed
        ? (walkover
              ? 'Result entered — walkover (W/O)'
              : 'Result entered — confirmed')
        : pending
        ? 'Scores entered — awaiting confirmation'
        : playable
        ? 'Result to enter'
        : 'Awaiting opponent';
    return Card(
      key: ValueKey('result-card-${m['id']}'),
      color: color,
      surfaceTintColor: Colors.transparent,
      child: InkWell(
        key: ValueKey('result-search-${m['id']}'),
        borderRadius: BorderRadius.circular(12),
        onTap: opening ? null : () => open(result),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${result.data.competition['name']} · ${result.data.competition['season'] ?? ''}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(result.data.reference(m)),
              const SizedBox(height: 8),
              for (final side in ['a', 'b'])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          result.sideLabel(side),
                          key: ValueKey('result-player-${m['id']}-$side'),
                          style: TextStyle(
                            fontWeight:
                                winner != null &&
                                    winner == m['side_${side}_entry_id']
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        walkover || bye
                            ? (winner == m['side_${side}_entry_id']
                                  ? (bye ? 'Bye' : 'W/O')
                                  : '—')
                            : '${m['score_$side'] ?? '—'}',
                        key: ValueKey('result-score-${m['id']}-$side'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (winner != null &&
                          winner == m['side_${side}_entry_id']) ...[
                        const SizedBox(width: 8),
                        Icon(
                          Icons.emoji_events_outlined,
                          semanticLabel: pending ? 'Proposed winner' : 'Winner',
                          size: 20,
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(status, style: const TextStyle(fontWeight: FontWeight.bold)),
              if (winner != null)
                Text(
                  '${pending ? 'Proposed winner' : 'Winner'}: ${result.data.entrant(winner.toString())}',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
