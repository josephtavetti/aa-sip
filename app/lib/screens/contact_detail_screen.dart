import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/contact_book.dart';
import '../models/contact.dart';
import '../theme/brand.dart';
import '../widgets/avatar.dart';
import 'contact_call.dart';
import 'contact_edit_screen.dart';

/// One contact: each SIP account and number with its own call button.
class ContactDetailScreen extends StatelessWidget {
  const ContactDetailScreen({super.key, required this.contactId});

  final String contactId;

  Future<void> _delete(BuildContext context, ContactBook book, Contact c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${c.name}?'),
        content: const Text('This removes the contact from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Brand.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    Navigator.of(context).pop();
    await book.remove(c.id);
  }

  @override
  Widget build(BuildContext context) {
    final book = context.watch<ContactBook>();
    final c = book.byId(contactId);
    final scheme = Theme.of(context).colorScheme;
    if (c == null) return const Scaffold(body: SizedBox.shrink());

    final entries = c.entries.where((e) => e.value.trim().isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contact'),
        actions: [
          TextButton.icon(
            key: const Key('contact-edit'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit'),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ContactEditScreen(contact: c))),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 28, 16, 24),
            children: [
              Center(child: Avatar(name: c.name, size: 88)),
              const SizedBox(height: 14),
              Text(c.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              if (c.company.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(c.company,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
              ],
              const SizedBox(height: 24),
              if (entries.isNotEmpty)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (var i = 0; i < entries.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 66),
                      ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
                        leading: CircleAvatar(
                          backgroundColor: scheme.primary.withValues(alpha: 0.12),
                          foregroundColor: scheme.primary,
                          child: Icon(entryIcon(entries[i]), size: 20),
                        ),
                        title: Text(entries[i].display, style: const TextStyle(fontSize: 16)),
                        subtitle: Text(entryKind(entries[i])),
                        trailing: IconButton.filledTonal(
                          tooltip: 'Call ${entries[i].display}',
                          style: IconButton.styleFrom(
                            backgroundColor: Brand.green.withValues(alpha: 0.12),
                            foregroundColor: Brand.green,
                          ),
                          icon: const Icon(Icons.call_rounded),
                          onPressed: () => callEntry(context, entries[i]),
                        ),
                        onTap: () => callEntry(context, entries[i]),
                      ),
                    ],
                  ]),
                ),
              if (c.notes.isNotEmpty) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Notes', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text(c.notes, style: const TextStyle(fontSize: 15)),
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 32),
              Center(
                child: TextButton(
                  key: const Key('contact-delete'),
                  style: TextButton.styleFrom(foregroundColor: Brand.red),
                  onPressed: () => _delete(context, book, c),
                  child: const Text('Delete contact', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
