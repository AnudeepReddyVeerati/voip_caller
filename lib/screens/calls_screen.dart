import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../models/call_log.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/person_tile.dart';
import '../widgets/when.dart';
import 'person_sheet.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({super.key});

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  bool _missedOnly = false;

  /// Swiped away, but the database hasn't caught up yet.
  final _removed = <String>{};

  Future<void> _clear(CallCoordinator c, List<CallLog> logs) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear call history?'),
        content: const Text(
            'This removes every call from your list. The people you called '
            'keep theirs.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            style: TextButton.styleFrom(
                foregroundColor: AppColors.of(context).endText),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear history'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await c.logService.deleteAll(logs).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    return PageWidth(
      child: ListenableBuilder(
        listenable: Listenable.merge([c.logs, c.people]),
        builder: (context, _) {
          final all = c.logs.value;
          final logs = [
            for (final l in all ?? const <CallLog>[])
              if (!_removed.contains(l.id) && (!_missedOnly || l.missed)) l,
          ];
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: PageTitle(
                  'Calls',
                  trailing: all == null || all.isEmpty
                      ? null
                      : PopupMenuButton<void>(
                          tooltip: 'More',
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              onTap: () => _clear(c, all),
                              child: const Text('Clear history'),
                            ),
                          ],
                        ),
                ),
              ),
              if (all == null)
                const SliverToBoxAdapter(child: LoadingNote())
              else if (all.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyNote(
                    title: 'No calls yet',
                    body: 'Calls you make, take and miss are listed here. '
                        'Only you can see them.',
                  ),
                )
              else ...[
                SliverToBoxAdapter(child: _filter()),
                if (logs.isEmpty)
                  const SliverToBoxAdapter(
                    child: EmptyNote(
                      title: 'No missed calls',
                      body: 'Calls you have already returned are under All.',
                    ),
                  )
                else
                  _list(c, logs),
              ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          );
        },
      ),
    );
  }

  Widget _filter() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            for (final (label, missed) in const [
              ('All', false),
              ('Missed', true)
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: _missedOnly == missed,
                  onSelected: (_) => setState(() => _missedOnly = missed),
                ),
              ),
          ],
        ),
      );

  Widget _list(CallCoordinator c, List<CallLog> logs) {
    final now = DateTime.now();
    return SliverList.builder(
      itemCount: logs.length,
      itemBuilder: (context, i) {
        final log = logs[i];
        final day = dayLabel(log.at, now);
        final newDay = i == 0 || dayLabel(logs[i - 1].at, now) != day;
        return Column(
          key: ValueKey(log.id),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (newDay) SectionLabel(day),
            Dismissible(
              key: ValueKey(log.id),
              direction: DismissDirection.endToStart,
              background: Container(
                color: AppColors.of(context).end,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 24),
                child: const Icon(Icons.delete_outline_rounded,
                    color: Colors.white),
              ),
              onDismissed: (_) {
                setState(() => _removed.add(log.id));
                c.logService.delete(log.id).catchError((_) {
                  if (mounted) setState(() => _removed.remove(log.id));
                });
              },
              child: _CallRow(log),
            ),
          ],
        );
      },
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow(this.log);
  final CallLog log;

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    final person =
        c.contact(log.otherId, name: log.otherName, email: log.otherEmail);
    final colors = AppColors.of(context);
    return InkWell(
      onTap: () => showPerson(context, person),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 9, 8, 9),
        child: Row(
          children: [
            PersonTile(person),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium!
                        .copyWith(color: log.missed ? colors.endText : null),
                  ),
                  CallOutcome(log),
                ],
              ),
            ),
            IconButton(
              icon: Icon(
                  log.video ? Icons.videocam_outlined : Icons.call_outlined),
              tooltip: log.video
                  ? 'Video call ${person.name}'
                  : 'Voice call ${person.name}',
              onPressed: () => c.call(person, video: log.video),
            ),
          ],
        ),
      ),
    );
  }
}

/// How a call went and when, on one or two lines.
class CallOutcome extends StatelessWidget {
  const CallOutcome(this.log, {super.key, this.showDay = false});
  final CallLog log;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final style =
        Theme.of(context).textTheme.bodyMedium!.copyWith(color: colors.muted);
    final time = clock(context, log.at);
    final when = showDay ? '${dayLabel(log.at, DateTime.now())}, $time' : time;
    final join = showDay ? ', ' : ' at ';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              log.missed
                  ? Icons.call_missed_rounded
                  : log.outgoing
                      ? Icons.call_made_rounded
                      : Icons.call_received_rounded,
              size: 17,
              color: log.missed
                  ? colors.endText
                  : log.answered
                      ? colors.answerText
                      : colors.muted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                log.answered
                    ? '${spoken(log.duration)}$join$when'
                    : '${log.summary}$join$when',
                semanticsLabel: '${log.summary}, $when'
                    '${log.answered ? ', ${spoken(log.duration)}' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ],
        ),
        if (log.note.isNotEmpty)
          Text('“${log.note}”',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      ],
    );
  }
}
