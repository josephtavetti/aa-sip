import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../widgets/reg_badge.dart';
import 'account_edit_screen.dart';

class AccountsView extends StatelessWidget {
  const AccountsView({super.key});

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();

    return Scaffold(
      body: engine.accounts.isEmpty
          ? const Center(child: Text('No accounts yet'))
          : ListView(
              children: [
                for (final a in engine.accounts)
                  ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(a.label),
                    subtitle: Text('${a.transport.name.toUpperCase()}'
                        '${a.enabled ? '' : ' · disabled'}'
                        '${engine.registrationOf(a)?.detail.isNotEmpty == true ? ' · ${engine.registrationOf(a)!.detail}' : ''}'),
                    trailing: a.enabled
                        ? RegBadge(status: engine.registrationOf(a))
                        : const Icon(Icons.block, color: Colors.grey),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => AccountEditScreen(existing: a))),
                    onLongPress: a.enabled ? () => engine.reRegister(a) : null,
                  ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_account',
        icon: const Icon(Icons.add),
        label: const Text('Add account'),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const AccountEditScreen())),
      ),
    );
  }
}
