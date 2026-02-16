import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class FixCallsScreen extends StatelessWidget {
  final DocumentSnapshot<Map<String, dynamic>> callDoc;

  const FixCallsScreen({super.key, required this.callDoc});

  @override
  Widget build(BuildContext context) {
    final data = callDoc.data() ?? <String, dynamic>{};

    return Scaffold(
      appBar: AppBar(title: const Text("Fix Call Document")),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text("Call ID: ${data["callId"] ?? callDoc.id}"),
            const SizedBox(height: 8),
            Text("Caller ID: ${data["callerId"] ?? ""}"),
            const SizedBox(height: 8),
            Text("Caller Name: ${data["callerName"] ?? ""}"),
            const SizedBox(height: 8),
            Text("Receiver ID: ${data["receiverId"] ?? ""}"),
            const SizedBox(height: 8),
            Text("Receiver Name: ${data["receiverName"] ?? ""}"),
            const SizedBox(height: 8),
            Text("Call Type: ${data["callType"] ?? ""}"),
            const SizedBox(height: 8),
            Text("Status: ${data["status"] ?? ""}"),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () async {
                try {
                  final data = callDoc.data() ?? <String, dynamic>{};
                  final Map<String, Object?> patch = {};

                  if (data['callerId'] is! String) {
                    patch['callerId'] = (data['callerId'] ?? '').toString();
                  }
                  if (data['callerName'] is! String) {
                    patch['callerName'] =
                        (data['callerName'] ?? 'Unknown Caller').toString();
                  }
                  if (data['callerEmail'] is! String) {
                    patch['callerEmail'] =
                        (data['callerEmail'] ?? '').toString();
                  }

                  if (data['receiverId'] is! String) {
                    patch['receiverId'] = (data['receiverId'] ?? '').toString();
                  }
                  if (data['receiverName'] is! String) {
                    patch['receiverName'] =
                        (data['receiverName'] ?? 'Unknown Receiver').toString();
                  }
                  if (data['receiverEmail'] is! String) {
                    patch['receiverEmail'] =
                        (data['receiverEmail'] ?? '').toString();
                  }

                  if (data['status'] is! String) {
                    patch['status'] = (data['status'] ?? 'ended').toString();
                  }
                  if (data['callType'] is! String) {
                    patch['callType'] =
                        (data['callType'] ?? 'audio').toString();
                  }

                  if (data['createdAt'] is! Timestamp) {
                    patch['createdAt'] = FieldValue.serverTimestamp();
                  }

                  final offer = data['offer'];
                  if (offer is! Map ||
                      offer['sdp'] is! String ||
                      offer['type'] is! String) {
                    patch['offer'] = {
                      'sdp': offer is Map && offer['sdp'] is String
                          ? offer['sdp']
                          : '',
                      'type': offer is Map && offer['type'] is String
                          ? offer['type']
                          : 'offer',
                    };
                  }

                  if (patch.isNotEmpty) {
                    await callDoc.reference.set(patch, SetOptions(merge: true));
                  }

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          patch.isNotEmpty
                              ? "Call document fixed successfully!"
                              : "No fixes were needed.",
                        ),
                      ),
                    );
                    Navigator.pop(context);
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text("Failed to fix call: $e")),
                    );
                  }
                }
              },
              child: const Text("Fix Call Fields"),
            ),
          ],
        ),
      ),
    );
  }
}
