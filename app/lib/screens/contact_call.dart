import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/contact.dart';

/// Calls one of a contact's SIP accounts or numbers from the first enabled
/// SIP account. SIP entries go over the internet (sip:user@domain), phone
/// numbers through the phone network.
void callEntry(BuildContext context, ContactEntry e) {
  final engine = context.read<SoftphoneEngine>();
  final accounts = engine.accounts.where((a) => a.enabled).toList();
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (accounts.isEmpty) {
    messenger?.showSnackBar(const SnackBar(content: Text('Add a SIP account first, under Accounts.')));
    return;
  }
  final acc = accounts.first;
  final err = engine.dial(acc, e.dialTarget(acc.domain));
  if (err != null) messenger?.showSnackBar(SnackBar(content: Text(err)));
}

IconData entryIcon(ContactEntry e) => e.isSip ? Icons.language_rounded : Icons.call_outlined;

String entryKind(ContactEntry e) =>
    e.isSip ? 'SIP · over the internet' : '${e.label.isEmpty ? 'Phone' : e.label} · phone call';

/// One entry: call it. Several: ask which.
Future<void> callContact(BuildContext context, Contact c) async {
  final entries = c.entries.where((e) => e.value.trim().isNotEmpty).toList();
  if (entries.isEmpty) return;
  if (entries.length == 1) return callEntry(context, entries.first);
  final picked = await showModalBottomSheet<ContactEntry>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Call ${c.name}', style: Theme.of(ctx).textTheme.titleMedium),
        ),
        for (final e in entries)
          ListTile(
            leading: Icon(entryIcon(e)),
            title: Text(e.display),
            subtitle: Text(entryKind(e)),
            trailing: const Icon(Icons.call_rounded, color: Color(0xFF1FA855)),
            onTap: () => Navigator.pop(ctx, e),
          ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (picked != null && context.mounted) callEntry(context, picked);
}
