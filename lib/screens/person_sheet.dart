import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../models/contact.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/when.dart';
import 'calls_screen.dart';

Future<void> showPerson(BuildContext context, Contact person) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PersonSheet(person),
    );

class PersonSheet extends StatelessWidget {
  const PersonSheet(this.person, {super.key});
  final Contact person;

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    final color = PersonColor.of(person);
    final text = Theme.of(context).textTheme;

    void callThem({required bool video}) {
      Navigator.pop(context);
      c.call(person, video: video);
    }

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: color.fill,
            padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(person.name,
                    style: text.displaySmall!.copyWith(color: color.on)),
                const SizedBox(height: 8),
                Text(
                  person.isOnline
                      ? 'Online now'
                      : lastActive(person.lastSeen, DateTime.now()),
                  style: text.bodyLarge!.copyWith(color: color.on),
                ),
                if (person.about.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(person.about,
                      style: text.bodyLarge!.copyWith(color: color.on)),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => callThem(video: false),
                          icon: const Icon(Icons.call_rounded),
                          label: const Text('Voice call'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => callThem(video: true),
                          icon: const Icon(Icons.videocam_rounded),
                          label: const Text('Video call'),
                        ),
                      ),
                    ],
                  ),
                ),
                ValueListenableBuilder(
                  valueListenable: c.settings,
                  builder: (_, settings, __) => SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    title: const Text('On speed dial'),
                    value: settings.speedDial.contains(person.id),
                    onChanged: (on) => c.peopleService
                        .setSpeedDial(person.id, on)
                        .catchError((_) {}),
                  ),
                ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: const Text('Remind me to call'),
                  trailing: const Icon(Icons.alarm_add_rounded),
                  onTap: () async {
                    final at = await pickReminder(context, person.firstName);
                    if (at == null || !context.mounted) return;
                    Navigator.pop(context);
                    c.remind(person, at);
                  },
                ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: const Text('Email'),
                  subtitle: SelectableText(person.email),
                ),
                ValueListenableBuilder(
                  valueListenable: c.logs,
                  builder: (_, logs, __) {
                    final recent = (logs ?? const [])
                        .where((l) => l.otherId == person.id)
                        .take(3)
                        .toList();
                    if (recent.isEmpty) return const SizedBox(height: 12);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: SectionLabel('Recent calls'),
                          ),
                          for (final l in recent)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 6, 24, 6),
                              child: CallOutcome(l, showDay: true),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
