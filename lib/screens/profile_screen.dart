import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../calls/call_coordinator.dart';
import '../models/contact.dart';
import '../services/notification_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  final _about = TextEditingController();
  int? _color;
  Contact? _saved;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  /// Fills the form in once, and again after saving, but never over edits.
  void _load(Contact me) {
    if (_saved != null && _changed) return;
    _saved = me;
    if (_name.text != me.name) _name.text = me.name;
    if (_about.text != me.about) _about.text = me.about;
    _color = PersonColor.indexFor(me);
  }

  bool get _changed =>
      _saved != null &&
      (_name.text.trim() != _saved!.name ||
          _about.text.trim() != _saved!.about ||
          _color != PersonColor.indexFor(_saved!));

  Future<void> _save(CallCoordinator c) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await c.peopleService.saveProfile(
        name: _name.text.trim(),
        about: _about.text.trim(),
        color: _color!,
      );
      messenger.showSnackBar(const SnackBar(content: Text('Profile saved.')));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
          content:
              Text("Couldn't save. Check your connection and try again.")));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut(CallCoordinator c) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text("This phone won't ring until you sign in again."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay signed in'),
          ),
          TextButton(
            style: TextButton.styleFrom(
                foregroundColor: AppColors.of(context).endText),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    // Both need you to still be signed in.
    await c.peopleService.setPresence(false).catchError((_) {});
    await NotificationService.instance.stop();
    await FirebaseAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final c = CallScope.of(context);
    return PageWidth(
      child: ListenableBuilder(
        listenable: Listenable.merge([c.people, _name, _about]),
        builder: (context, _) {
          final me = c.people.value?[c.myId];
          if (me == null) {
            return ListView(children: const [PageTitle('You'), LoadingNote()]);
          }
          _load(me);
          final color = PersonColor.all[_color!];
          final text = Theme.of(context).textTheme;
          final name = _name.text.trim();
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              const PageTitle('You'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 168,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: color.fill,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('What people see when you call',
                          style: text.bodyMedium!.copyWith(color: color.on)),
                      Text(
                        name.isEmpty ? 'Your name' : name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.displaySmall!.copyWith(color: color.on),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (var i = 0; i < PersonColor.all.length; i++)
                      Expanded(
                        child: _Swatch(
                          PersonColor.all[i],
                          selected: i == _color,
                          onTap: () => setState(() => _color = i),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 40,
                  decoration: InputDecoration(
                    labelText: 'Name',
                    counterText: '',
                    errorText:
                        name.length < 2 ? 'Use at least 2 characters' : null,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: TextField(
                  controller: _about,
                  textCapitalization: TextCapitalization.sentences,
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    hintText: 'Free after 6',
                    counterText: '',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: FilledButton(
                  onPressed: _changed && !_saving && name.length >= 2
                      ? () => _save(c)
                      : null,
                  child: Text(_saving ? 'Saving…' : 'Save profile'),
                ),
              ),
              const Divider(height: 32),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                title: const Text('Signed in as'),
                subtitle: Text(me.email),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                textColor: AppColors.of(context).endText,
                title: const Text('Sign out'),
                onTap: () => _signOut(c),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color, {required this.selected, required this.onTap});
  final PersonColor color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: color.name,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                color: color.fill,
                borderRadius: BorderRadius.circular(14),
              ),
              child:
                  selected ? Icon(Icons.check_rounded, color: color.on) : null,
            ),
          ),
        ),
      );
}
