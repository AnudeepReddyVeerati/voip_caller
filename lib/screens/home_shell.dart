import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../theme.dart';
import 'calls_screen.dart';
import 'people_screen.dart';
import 'profile_screen.dart';
import 'reminders_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  void _select(int tab) {
    setState(() => _tab = tab);
    if (tab == 1) _markSeen();
  }

  void _markSeen() {
    final c = CallScope.of(context);
    if (c.newMissedCalls > 0) {
      c.peopleService.markMissedSeen().catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _tab,
          children: const [
            PeopleScreen(),
            CallsScreen(),
            RemindersScreen(),
            ProfileScreen(),
          ],
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: Listenable.merge([c.logs, c.settings, c.reminders]),
        builder: (context, _) {
          final missed = c.newMissedCalls;
          final due = (c.reminders.value ?? const [])
              .where((r) => r.isDue(DateTime.now()))
              .length;
          return NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _select,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_rounded),
                label: 'People',
              ),
              NavigationDestination(
                icon: _count(missed, Icons.call_outlined),
                selectedIcon: _count(missed, Icons.call_rounded),
                label: 'Calls',
              ),
              NavigationDestination(
                icon: _count(due, Icons.alarm_rounded),
                label: 'Reminders',
              ),
              const NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'You',
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _count(int n, IconData icon) => Badge(
        isLabelVisible: n > 0,
        backgroundColor: AppColors.of(context).end,
        textColor: Colors.white,
        label: Text('$n', semanticsLabel: '$n new'),
        child: Icon(icon),
      );
}
