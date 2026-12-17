import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/contact_book.dart';
import '../models/contact.dart';
import '../theme/brand.dart';
import '../widgets/avatar.dart';
import 'contact_call.dart';
import 'contact_detail_screen.dart';
import 'contact_edit_screen.dart';

/// Contacts tab: search, call, add.
class ContactsView extends StatefulWidget {
  const ContactsView({super.key});

  @override
  State<ContactsView> createState() => _ContactsViewState();
}

class _ContactsViewState extends State<ContactsView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _add() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const ContactEditScreen()));

  void _open(Contact c) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => ContactDetailScreen(contactId: c.id)));

  @override
  Widget build(BuildContext context) {
    final book = Provider.of<ContactBook?>(context);
    final scheme = Theme.of(context).colorScheme;
    final all = book?.all ?? const <Contact>[];
    final list = book?.search(_search.text) ?? const <Contact>[];

    final rows = <Widget>[];
    String? letter;
    for (final c in list) {
      final l = c.name.trim().isEmpty ? '#' : c.name.trim()[0].toUpperCase();
      final head = RegExp(r'[A-Z]').hasMatch(l) ? l : '#';
      if (head != letter) {
        letter = head;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: Text(head,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: scheme.primary)),
        ));
      }
      rows.add(_ContactRow(contact: c, onTap: () => _open(c), onCall: () => callContact(context, c)));
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: TextField(
                key: const Key('contacts-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Search name, number or SIP username',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() => _search.clear()),
                        ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(28),
                    borderSide: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            Expanded(
              child: all.isEmpty
                  ? _Empty(onAdd: _add)
                  : list.isEmpty
                      ? Center(
                          child: Text('No contacts match "${_search.text}"',
                              style: TextStyle(color: scheme.onSurfaceVariant)))
                      : ListView(padding: const EdgeInsets.only(bottom: 96), children: rows),
            ),
          ]),
        ),
      ),
      floatingActionButton: all.isEmpty
          ? null
          : FloatingActionButton(
              heroTag: 'add_contact',
              tooltip: 'Add contact',
              onPressed: _add,
              child: const Icon(Icons.add_rounded),
            ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({required this.contact, required this.onTap, required this.onCall});

  final Contact contact;
  final VoidCallback onTap;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
        child: Row(children: [
          Avatar(name: contact.name, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(contact.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              if (contact.summary.isNotEmpty)
                Text(contact.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            ]),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Call ${contact.name}',
            style: IconButton.styleFrom(
              backgroundColor: Brand.green.withValues(alpha: 0.12),
              foregroundColor: Brand.green,
            ),
            icon: const Icon(Icons.call_rounded),
            onPressed: contact.entries.isEmpty ? null : onCall,
          ),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.contacts_outlined, size: 56, color: scheme.primary),
          const SizedBox(height: 16),
          Text('No contacts yet', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Save SIP accounts and phone numbers you call often.',
              textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add contact'),
          ),
        ]),
      ),
    );
  }
}
