import 'package:cloud_firestore/cloud_firestore.dart';

/// Someone you can call. Backed by a document in `users`.
class Contact {
  final String id;
  final String name;
  final String email;
  final String about;
  final bool isOnline;
  final DateTime? lastSeen;

  /// Index into the person palette, or null if they haven't picked one.
  final int? colorIndex;

  const Contact({
    required this.id,
    required this.name,
    required this.email,
    this.about = '',
    this.isOnline = false,
    this.lastSeen,
    this.colorIndex,
  });

  factory Contact.fromMap(String id, Map<String, dynamic> data) {
    final email = (data['email'] as String?) ?? '';
    final lastSeen = data['lastSeen'];
    return Contact(
      id: id,
      name: displayNameFrom(data['displayName'] as String?, email),
      email: email,
      about: (data['bio'] as String?) ?? '',
      isOnline: (data['isOnline'] as bool?) ?? false,
      lastSeen: lastSeen is Timestamp ? lastSeen.toDate() : null,
      colorIndex: (data['color'] as num?)?.toInt(),
    );
  }

  /// Older accounts have no name, or the placeholder "User". Fall back to the
  /// part of the email before the @ so nobody shows up as "User".
  static String displayNameFrom(String? name, String email) {
    final trimmed = name?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed != 'User' && !trimmed.contains('@')) {
      return trimmed;
    }
    final source = trimmed.contains('@') ? trimmed : email;
    final local = source.split('@').first;
    return local.isEmpty ? 'Unknown' : local;
  }

  String get firstName => name.split(RegExp(r'\s+')).first;

  String get initials {
    final parts =
        name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2).toList();
    if (parts.isEmpty) return '?';
    return parts.map((p) => p.characters1.toUpperCase()).join();
  }

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        name.toLowerCase().contains(q) ||
        email.toLowerCase().contains(q);
  }
}

extension on String {
  /// First full character, safe for emoji and other surrogate pairs.
  String get characters1 => String.fromCharCode(runes.first);
}
