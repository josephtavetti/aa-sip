import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/contact_book.dart';
import '../models/contact.dart';

/// Add or edit a contact: name, company, SIP accounts, phone numbers, notes.
class ContactEditScreen extends StatefulWidget {
  const ContactEditScreen({super.key, this.contact});

  final Contact? contact;

  @override
  State<ContactEditScreen> createState() => _ContactEditScreenState();
}

class _Row {
  _Row(this.kind, String value, this.label) : ctl = TextEditingController(text: value);
  final ContactKind kind;
  final TextEditingController ctl;
  String label;
}

class _ContactEditScreenState extends State<ContactEditScreen> {
  static const phoneLabels = ['Mobile', 'Work', 'Home', 'Other'];

  late final TextEditingController _name;
  late final TextEditingController _company;
  late final TextEditingController _notes;
  final _rows = <_Row>[];
  String? _nameError;
  String? _entryError;

  bool get _isNew => widget.contact == null;

  @override
  void initState() {
    super.initState();
    final c = widget.contact;
    _name = TextEditingController(text: c?.name ?? '');
    _company = TextEditingController(text: c?.company ?? '');
    _notes = TextEditingController(text: c?.notes ?? '');
    for (final e in c?.entries ?? const <ContactEntry>[]) {
      _rows.add(_Row(e.kind, e.value, e.label));
    }
    if (!_rows.any((r) => r.kind == ContactKind.sip)) _rows.add(_Row(ContactKind.sip, '', ''));
    if (!_rows.any((r) => r.kind == ContactKind.phone)) _rows.add(_Row(ContactKind.phone, '', 'Mobile'));
  }

  @override
  void dispose() {
    _name.dispose();
    _company.dispose();
    _notes.dispose();
    for (final r in _rows) {
      r.ctl.dispose();
    }
    super.dispose();
  }

  void _addRow(ContactKind k) =>
      setState(() => _rows.add(_Row(k, '', k == ContactKind.phone ? 'Mobile' : '')));

  void _removeRow(_Row r) => setState(() {
        _rows.remove(r);
        r.ctl.dispose();
      });

  Future<void> _save() async {
    final name = _name.text.trim();
    final entries = [
      for (final r in _rows)
        if (r.ctl.text.trim().isNotEmpty)
          ContactEntry(
            kind: r.kind,
            value: r.kind == ContactKind.sip
                ? r.ctl.text.replaceAll(RegExp(r'\s'), '')
                : r.ctl.text.trim(),
            label: r.kind == ContactKind.phone ? r.label : '',
          ),
    ];
    setState(() {
      _nameError = name.isEmpty ? 'Enter a name' : null;
      _entryError = entries.isEmpty ? 'Add a SIP account or a phone number' : null;
    });
    if (_nameError != null || _entryError != null) return;
    final c = Contact(
      id: widget.contact?.id ?? ContactBook.newId(),
      name: name,
      company: _company.text.trim(),
      notes: _notes.text.trim(),
      entries: entries,
    );
    await context.read<ContactBook>().upsert(c);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _section(String title, String? help) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          if (help != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(help,
                  style: TextStyle(
                      fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
        ]),
      );

  Widget _removeButton(_Row r) => IconButton(
        tooltip: 'Remove',
        icon: const Icon(Icons.remove_circle_outline_rounded),
        onPressed: () => _removeRow(r),
      );

  @override
  Widget build(BuildContext context) {
    final sipRows = _rows.where((r) => r.kind == ContactKind.sip).toList();
    final phoneRows = _rows.where((r) => r.kind == ContactKind.phone).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Add contact' : 'Edit contact'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const Key('contact-save'),
              onPressed: _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              TextField(
                key: const Key('contact-name'),
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'Name', errorText: _nameError),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _company,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Company (optional)'),
              ),
              _section('SIP accounts', 'Calls over the internet to another Avetti Talk / SIP account'),
              for (final r in sipRows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        key: Key('contact-sip-${sipRows.indexOf(r)}'),
                        controller: r.ctl,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'SIP username or address',
                          hintText: 'e.g. dsopuch2',
                          prefixIcon: Icon(Icons.language_rounded),
                        ),
                      ),
                    ),
                    _removeButton(r),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('contact-add-sip'),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add SIP account'),
                  onPressed: () => _addRow(ContactKind.sip),
                ),
              ),
              _section('Phone numbers', 'Calls through the phone network'),
              for (final r in phoneRows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    SizedBox(
                      width: 116,
                      child: DropdownButtonFormField<String>(
                        value: phoneLabels.contains(r.label) ? r.label : 'Other',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Label'),
                        items: [
                          for (final l in phoneLabels) DropdownMenuItem(value: l, child: Text(l)),
                        ],
                        onChanged: (v) => setState(() => r.label = v ?? 'Other'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        key: Key('contact-phone-${phoneRows.indexOf(r)}'),
                        controller: r.ctl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone number',
                          hintText: '+1 647 555 1234',
                          prefixIcon: Icon(Icons.call_outlined),
                        ),
                      ),
                    ),
                    _removeButton(r),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('contact-add-phone'),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add phone number'),
                  onPressed: () => _addRow(ContactKind.phone),
                ),
              ),
              if (_entryError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Text(_entryError!,
                      key: const Key('contact-entry-error'),
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 20),
              TextField(
                controller: _notes,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
