import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../models/contact.dart';
import '../theme.dart';

/// Keeps lists readable on tablets and desktops.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: child,
        ),
      );
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 8, 12),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(text,
                      style: Theme.of(context).textTheme.displaySmall),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.of(context).muted),
          ),
        ),
      );
}

/// What a list says when there's nothing in it.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 40, 40, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(body,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge!
                    .copyWith(color: AppColors.of(context).muted)),
          ],
        ),
      );
}

/// Shown until a list has loaded, or if it can't.
class LoadingNote extends StatelessWidget {
  const LoadingNote({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: CallScope.of(context).loadFailed,
        builder: (context, failed, _) => failed
            ? const EmptyNote(
                title: "Couldn't load this",
                body: 'Check your connection. This page fills in by itself '
                    'once you are back online.',
              )
            : const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
      );
}

/// Voice and video buttons at the end of a row.
class CallButtons extends StatelessWidget {
  const CallButtons(this.person, {super.key});
  final Contact person;

  @override
  Widget build(BuildContext context) {
    final coordinator = CallScope.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.call_outlined),
          tooltip: 'Voice call ${person.name}',
          onPressed: () => coordinator.call(person, video: false),
        ),
        IconButton(
          icon: const Icon(Icons.videocam_outlined),
          tooltip: 'Video call ${person.name}',
          onPressed: () => coordinator.call(person, video: true),
        ),
      ],
    );
  }
}

/// Choices offered wherever you can set a reminder.
List<(String, DateTime)> reminderChoices(DateTime now) => [
      ('In 10 minutes', now.add(const Duration(minutes: 10))),
      ('In 1 hour', now.add(const Duration(hours: 1))),
      if (now.hour < 18)
        ('This evening', DateTime(now.year, now.month, now.day, 19)),
      ('Tomorrow morning', DateTime(now.year, now.month, now.day + 1, 9)),
    ];

Future<DateTime?> pickReminder(BuildContext context, String name) =>
    showModalBottomSheet<DateTime>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
              child: Text('Remind me to call $name',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final (label, at) in reminderChoices(DateTime.now()))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(label),
                onTap: () => Navigator.pop(context, at),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
