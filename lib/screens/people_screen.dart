import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../models/contact.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/person_tile.dart';
import '../widgets/when.dart';
import 'person_sheet.dart';

class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    return PageWidth(
      child: ListenableBuilder(
        listenable: Listenable.merge([c.people, c.settings, _search]),
        builder: (context, _) {
          final everyone = c.people.value;
          return CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              const SliverToBoxAdapter(child: PageTitle('People')),
              SliverToBoxAdapter(child: _searchField()),
              if (everyone == null)
                const SliverToBoxAdapter(child: LoadingNote())
              else
                ..._lists(c, everyone),
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          );
        },
      ),
    );
  }

  Widget _searchField() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search by name or email',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Clear search',
                    onPressed: _search.clear,
                  ),
          ),
        ),
      );

  List<Widget> _lists(CallCoordinator c, Map<String, Contact> everyone) {
    final others = everyone.values.where((p) => p.id != c.myId).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    if (others.isEmpty) {
      return const [
        SliverToBoxAdapter(
          child: EmptyNote(
            title: 'Nobody here yet',
            body: 'People show up here as soon as they create an account. '
                'Send a friend the app to make your first call.',
          ),
        ),
      ];
    }

    if (_search.text.trim().isNotEmpty) {
      final found = others.where((p) => p.matches(_search.text)).toList();
      return found.isEmpty
          ? [
              SliverToBoxAdapter(
                child: EmptyNote(
                  title: 'No match for "${_search.text.trim()}"',
                  body: 'Check the spelling, or try their email address.',
                ),
              ),
            ]
          : [_rows(found)];
    }

    final dial = [
      for (final id in c.settings.value.speedDial)
        if (everyone[id] != null && id != c.myId) everyone[id]!,
    ];
    final online = others.where((p) => p.isOnline).toList();
    final offline = others.where((p) => !p.isOnline).toList()
      ..sort((a, b) =>
          (b.lastSeen ?? DateTime(0)).compareTo(a.lastSeen ?? DateTime(0)));

    return [
      if (dial.isNotEmpty) ...[
        const SliverToBoxAdapter(child: SectionLabel('Speed dial')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
              mainAxisExtent: 104,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: dial.length,
            itemBuilder: (_, i) => _SpeedDialKey(dial[i]),
          ),
        ),
      ],
      if (online.isNotEmpty) ...[
        const SliverToBoxAdapter(child: SectionLabel('Online now')),
        _rows(online),
      ],
      if (offline.isNotEmpty) ...[
        SliverToBoxAdapter(
            child: SectionLabel(online.isEmpty ? 'Everyone' : 'Offline')),
        _rows(offline),
      ],
    ];
  }

  Widget _rows(List<Contact> people) => SliverList.builder(
        itemCount: people.length,
        itemBuilder: (_, i) => _PersonRow(people[i]),
      );
}

/// Tap to call straight away, hold for more.
class _SpeedDialKey extends StatelessWidget {
  const _SpeedDialKey(this.person);
  final Contact person;

  @override
  Widget build(BuildContext context) {
    final color = PersonColor.of(person);
    return Semantics(
      button: true,
      label: 'Voice call ${person.name}'
          '${person.isOnline ? ', online' : ''}',
      excludeSemantics: true,
      child: Material(
        color: color.fill,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => CallScope.of(context).call(person, video: false),
          onLongPress: () => showPerson(context, person),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(Icons.call_rounded, color: color.on, size: 22),
                    if (person.isOnline)
                      OnlineDot(size: 15, ring: Colors.white),
                  ],
                ),
                Text(
                  person.firstName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge!
                      .copyWith(color: color.on),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow(this.person);
  final Contact person;

  @override
  Widget build(BuildContext context) {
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
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    person.isOnline
                        ? (person.about.isEmpty ? 'Online' : person.about)
                        : lastActive(person.lastSeen, DateTime.now()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium!
                        .copyWith(color: colors.muted),
                  ),
                ],
              ),
            ),
            CallButtons(person),
          ],
        ),
      ),
    );
  }
}
