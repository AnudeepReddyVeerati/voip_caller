import 'package:flutter/material.dart';

import '../models/contact.dart';
import '../theme.dart';

/// A person's initials on their colour.
class PersonTile extends StatelessWidget {
  const PersonTile(this.person, {super.key, this.size = 48});

  final Contact person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = PersonColor.of(person);
    return ExcludeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.fill,
              borderRadius: BorderRadius.circular(size * .32),
            ),
            child: Text(
              person.initials,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontFamily: displayFont,
                fontSize: size * .38,
                height: 1,
                fontWeight: FontWeight.w600,
                color: color.on,
              ),
            ),
          ),
          if (person.isOnline)
            Positioned(right: -3, bottom: -3, child: OnlineDot(size: size / 3)),
        ],
      ),
    );
  }
}

class OnlineDot extends StatelessWidget {
  const OnlineDot({super.key, this.size = 14, this.ring});

  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF2FBF71),
          shape: BoxShape.circle,
          border: Border.all(
            color: ring ?? Theme.of(context).colorScheme.surface,
            width: size * .19,
          ),
        ),
      );
}
