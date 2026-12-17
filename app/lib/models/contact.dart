/// A saved contact: a name plus any number of SIP accounts (calls over the
/// internet) and phone numbers (calls through the phone network).
enum ContactKind { sip, phone }

class ContactEntry {
  ContactEntry({required this.kind, required this.value, this.label = ''});

  final ContactKind kind;

  /// SIP: a username (dsopuch2), user@domain or sip:user@domain.
  /// Phone: the number as typed (+1 647 555 1234).
  String value;

  /// Phone: Mobile, Work, Home, Other. SIP: not shown.
  String label;

  bool get isSip => kind == ContactKind.sip;

  /// What to dial. A bare SIP username gets the account's domain.
  String dialTarget(String accountDomain) {
    final v = value.trim();
    if (!isSip) return v;
    if (v.startsWith('sip:') || v.startsWith('sips:')) return v;
    if (v.contains('@')) return 'sip:$v';
    return accountDomain.isEmpty ? v : 'sip:$v@$accountDomain';
  }

  /// Shown in lists: "dsopuch2" (domain left out) or the number.
  String get display {
    final v = value.trim();
    if (!isSip) return v;
    return v.replaceFirst(RegExp(r'^sips?:'), '');
  }

  String get digits => value.replaceAll(RegExp(r'\D'), '');

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'value': value,
        if (label.isNotEmpty) 'label': label,
      };

  factory ContactEntry.fromJson(Map<String, dynamic> j) => ContactEntry(
        kind: j['kind'] == 'sip' ? ContactKind.sip : ContactKind.phone,
        value: (j['value'] ?? '') as String,
        label: (j['label'] ?? '') as String,
      );
}

class Contact {
  Contact({
    required this.id,
    required this.name,
    this.company = '',
    this.notes = '',
    List<ContactEntry>? entries,
  }) : entries = entries ?? [];

  final String id;
  String name;
  String company;
  String notes;
  final List<ContactEntry> entries;

  List<ContactEntry> get sip => entries.where((e) => e.isSip).toList();
  List<ContactEntry> get phones => entries.where((e) => !e.isSip).toList();

  /// Second line in the list: "Acme Inc. · dsopuch2 · +1 647 555 1234".
  String get summary => [
        if (company.isNotEmpty) company,
        ...entries.take(2).map((e) => e.display),
      ].join(' · ');

  String get sortKey => name.trim().toLowerCase();

  /// Search by name, company, SIP username or phone number (digits only,
  /// so "6475551" finds "+1 (647) 555-1234").
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (name.toLowerCase().contains(q) || company.toLowerCase().contains(q)) return true;
    for (final e in entries) {
      if (e.value.toLowerCase().contains(q)) return true;
    }
    final qd = q.replaceAll(RegExp(r'\D'), '');
    if (qd.length >= 3 && qd.length == q.replaceAll(RegExp(r'[\s()+.-]'), '').length) {
      return entries.any((e) => !e.isSip && e.digits.contains(qd));
    }
    return false;
  }

  Contact copy() => Contact.fromJson(toJson());

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (company.isNotEmpty) 'company': company,
        if (notes.isNotEmpty) 'notes': notes,
        'entries': [for (final e in entries) e.toJson()],
      };

  factory Contact.fromJson(Map<String, dynamic> j) => Contact(
        id: j['id'] as String,
        name: (j['name'] ?? '') as String,
        company: (j['company'] ?? '') as String,
        notes: (j['notes'] ?? '') as String,
        entries: [
          for (final e in (j['entries'] as List? ?? const []))
            ContactEntry.fromJson((e as Map).cast<String, dynamic>()),
        ],
      );
}
