import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:softphone/core/contact_book.dart';
import 'package:softphone/core/softphone_engine.dart';
import 'package:softphone/models/contact.dart';
import 'package:softphone/screens/contact_detail_screen.dart';
import 'package:softphone/screens/contacts_view.dart';
import 'package:softphone/theme/brand.dart';

Contact jane() => Contact(id: 'j', name: 'Jane Doe', company: 'Acme Inc.', entries: [
      ContactEntry(kind: ContactKind.sip, value: 'janedoe'),
      ContactEntry(kind: ContactKind.phone, value: '+1 (647) 555-1234', label: 'Mobile'),
    ]);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ContactEntry.dialTarget', () {
    test('SIP usernames get the account domain; numbers are left alone', () {
      const d = 'avettianswer.sip.twilio.com';
      expect(ContactEntry(kind: ContactKind.sip, value: 'dsopuch2').dialTarget(d),
          'sip:dsopuch2@avettianswer.sip.twilio.com');
      expect(ContactEntry(kind: ContactKind.sip, value: 'bob@pbx.example.com').dialTarget(d),
          'sip:bob@pbx.example.com');
      expect(ContactEntry(kind: ContactKind.sip, value: 'sip:x@y.com').dialTarget(d), 'sip:x@y.com');
      expect(ContactEntry(kind: ContactKind.phone, value: '+1 647 555 1234').dialTarget(d),
          '+1 647 555 1234');
    });
  });

  group('Contact search', () {
    test('by name, company, SIP username and digits', () {
      final c = jane();
      expect(c.matches('jane'), isTrue);
      expect(c.matches('acme'), isTrue);
      expect(c.matches('janed'), isTrue);
      expect(c.matches('6475551'), isTrue);
      expect(c.matches('647 555'), isTrue);
      expect(c.matches('bob'), isFalse);
      expect(c.matches('999'), isFalse);
    });
    test('json round trip', () {
      final back = Contact.fromJson(jane().toJson());
      expect(back.name, 'Jane Doe');
      expect(back.entries.length, 2);
      expect(back.entries.first.isSip, isTrue);
      expect(back.entries.last.label, 'Mobile');
    });
  });

  group('ContactBook', () {
    test('saves, reloads, finds callers and suggests on the keypad', () async {
      final b = ContactBook();
      await b.load();
      await b.upsert(jane());
      await b.upsert(Contact(id: 'm', name: 'Maria Santos', entries: [
        ContactEntry(kind: ContactKind.phone, value: '+1 647 215 5895'),
      ]));
      final again = ContactBook();
      await again.load();
      expect(again.all.map((c) => c.name), ['Jane Doe', 'Maria Santos']);

      expect(again.forTarget('sip:janedoe@avettianswer.sip.twilio.com')?.name, 'Jane Doe');
      expect(again.forTarget('sip:+16475551234@avettianswer.sip.twilio.com')?.name, 'Jane Doe');
      expect(again.forTarget('+16472155895')?.name, 'Maria Santos');
      expect(again.forTarget('sip:nobody@x.com'), isNull);

      expect(again.suggest('64').isEmpty, isTrue); // too short
      expect(again.suggest('6475551').single.$1.name, 'Jane Doe');
      expect(again.suggest('jane').single.$2.isSip, isTrue);

      await again.remove('j');
      expect(again.all.single.name, 'Maria Santos');
    });
  });

  group('Contacts screens', () {
    Widget app(ContactBook b, Widget home) => MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: SoftphoneEngine()),
            ChangeNotifierProvider.value(value: b),
          ],
          child: MaterialApp(theme: Brand.light(), home: Scaffold(body: home)),
        );

    testWidgets('add a contact, find it, delete it', (t) async {
      final b = ContactBook()..seed([]);
      await t.pumpWidget(app(b, const ContactsView()));
      expect(find.text('No contacts yet'), findsOneWidget);

      await t.tap(find.text('Add contact'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('contact-save')));
      await t.pumpAndSettle();
      expect(find.text('Enter a name'), findsOneWidget);
      expect(find.byKey(const Key('contact-entry-error')), findsOneWidget);

      await t.enterText(find.byKey(const Key('contact-name')), 'David Sopuch');
      await t.enterText(find.byKey(const Key('contact-sip-0')), 'dsopuch2');
      await t.enterText(find.byKey(const Key('contact-phone-0')), '+1 647 555 0100');
      await t.tap(find.byKey(const Key('contact-save')));
      await t.pumpAndSettle();
      expect(find.text('David Sopuch'), findsOneWidget);
      expect(b.all.single.entries.length, 2);
      expect(b.all.single.entries.first.value, 'dsopuch2');

      await t.enterText(find.byKey(const Key('contacts-search')), 'zzz');
      await t.pump();
      expect(find.text('David Sopuch'), findsNothing);
      await t.enterText(find.byKey(const Key('contacts-search')), '0100');
      await t.pump();
      expect(find.text('David Sopuch'), findsOneWidget);

      await t.tap(find.text('David Sopuch'));
      await t.pumpAndSettle();
      expect(find.text('SIP · over the internet'), findsOneWidget);
      await t.tap(find.byKey(const Key('contact-delete')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(b.all, isEmpty);
    });

    for (final size in [const Size(390, 844), const Size(360, 640), const Size(1100, 720)]) {
      testWidgets('contact page lays out at ${size.width.toInt()}', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.reset);
        final b = ContactBook()..seed([jane()]);
        await t.pumpWidget(app(b, const ContactDetailScreen(contactId: 'j')));
        await t.pumpAndSettle();
        expect(find.text('Jane Doe'), findsOneWidget);
        expect(find.text('Mobile · phone call'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });
}
