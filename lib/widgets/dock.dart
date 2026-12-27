import 'package:flutter/material.dart';

import '../theme.dart';

/// The dark panel at the bottom of every call screen. Its colours never
/// change, so Answer and End look the same whoever is calling.
class Dock extends StatelessWidget {
  const Dock({super.key, required this.child, this.overVideo = false});
  final Widget child;
  final bool overVideo;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: ink.withValues(alpha: overVideo ? .82 : 1),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: child,
              ),
            ),
          ),
        ),
      );
}

/// Buttons side by side, sharing the width equally.
class DockRow extends StatelessWidget {
  const DockRow({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final c in children) Expanded(child: c)],
      );
}

/// A square button with its name underneath.
class DockButton extends StatelessWidget {
  const DockButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.fill,
    this.selected,
    this.size = 60,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? fill;

  /// For on/off buttons. Null for buttons that just do something.
  final bool? selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    final background =
        fill ?? (on ? Colors.white : Colors.white.withValues(alpha: .16));
    final foreground = on && fill == null ? ink : Colors.white;
    return MergeSemantics(
      child: Semantics(
        button: true,
        toggled: selected,
        enabled: onPressed != null,
        child: Opacity(
          opacity: onPressed == null ? .4 : 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: background,
                borderRadius: BorderRadius.circular(size * .34),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onPressed,
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Icon(icon, color: foreground, size: size * .45),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Shrinks rather than overflows when system text is large.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
