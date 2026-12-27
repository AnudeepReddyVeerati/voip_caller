import 'dart:async';

import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../models/reminder.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/person_tile.dart';
import '../widgets/when.dart';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  // Moves reminders up to "Due now" as their time comes.
  late final Timer _tick = Timer.periodic(
      const Duration(seconds: 20), (_) => mounted ? setState(() {}) : null);

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    return PageWidth(
      child: ListenableBuilder(
        listenable: Listenable.merge([c.reminders, c.people]),
        builder: (context, _) {
          final all = c.reminders.value;
          final now = DateTime.now();
          final due = (all ?? const <Reminder>[]).where((r) => r.isDue(now));
          final later = (all ?? const <Reminder>[]).where((r) => !r.isDue(now));
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageTitle('Reminders'),
              if (all == null)
                const LoadingNote()
              else if (all.isEmpty)
                const EmptyNote(
                  title: 'Nobody to call back',
                  body: "When you can't take a call, choose Reply and set a "
                      'reminder. You can also set one from anyone in People.',
                ),
              if (due.isNotEmpty) const SectionLabel('Due now'),
              for (final r in due) _ReminderRow(r, due: true),
              if (later.isNotEmpty) const SectionLabel('Coming up'),
              for (final r in later) _ReminderRow(r, due: false),
            ],
          );
        },
      ),
    );
  }
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow(this.reminder, {required this.due});
  final Reminder reminder;
  final bool due;

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    final person = c.contact(reminder.targetId,
        name: reminder.targetName, email: reminder.targetEmail);
    final muted = Theme.of(context)
        .textTheme
        .bodyMedium!
        .copyWith(color: AppColors.of(context).muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 9, 8, 9),
      child: Row(
        children: [
          PersonTile(person),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(person.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium),
                Text(
                  '${dayLabel(reminder.at, DateTime.now())}, '
                  '${clock(context, reminder.at)}',
                  style: muted,
                ),
                if (reminder.note.isNotEmpty)
                  Text(reminder.note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: muted),
              ],
            ),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'Change reminder',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              for (final (label, by) in const [
                ('Snooze 10 minutes', Duration(minutes: 10)),
                ('Snooze 1 hour', Duration(hours: 1)),
              ])
                PopupMenuItem(
                  value: () =>
                      c.reminderService.snooze(reminder, by).catchError((_) {}),
                  child: Text(label),
                ),
              PopupMenuItem(
                value: () =>
                    c.reminderService.complete(reminder.id).catchError((_) {}),
                child: const Text('Mark as done'),
              ),
            ],
          ),
          IconButton(
            icon: Icon(due ? Icons.call_rounded : Icons.call_outlined),
            tooltip: 'Voice call ${person.name}',
            onPressed: () {
              c.reminderService.complete(reminder.id).catchError((_) {});
              c.call(person, video: false);
            },
          ),
        ],
      ),
    );
  }
}
