import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/account.dart';
import '../theme/brand.dart';
import '../widgets/avatar.dart';
import '../widgets/reg_badge.dart';
import 'account_edit_screen.dart';

class AccountsView extends StatelessWidget {
  const AccountsView({super.key});

  void _add(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const AccountEditScreen()));

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();

    if (engine.accounts.isEmpty) return _Empty(onAdd: () => _add(context));

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text('SIP accounts', style: Theme.of(context).textTheme.titleLarge),
              ),
              for (final a in engine.accounts) ...[
                _AccountTile(account: a, status: engine.registrationOf(a), engine: engine),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_account',
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add account'),
        onPressed: () => _add(context),
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account, required this.status, required this.engine});

  final SipAccount account;
  final RegStatus? status;
  final SoftphoneEngine engine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = account;
    final name = a.displayName.isNotEmpty ? a.displayName : a.username;
    final encrypted = a.mediaEncryption != MediaEncryption.none;
    final failed = status?.state == RegState.failed && (status?.detail.isNotEmpty ?? false);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => AccountEditScreen(existing: a))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Opacity(opacity: a.enabled ? 1 : 0.45, child: Avatar(name: name, size: 46)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('${a.username}@${a.domain}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                ]),
              ),
              if (a.enabled)
                RegBadge(status: status)
              else
                const _Chip(icon: Icons.block_rounded, label: 'Disabled'),
              PopupMenuButton<String>(
                tooltip: 'Account options',
                icon: Icon(Icons.more_vert_rounded, color: scheme.onSurfaceVariant),
                onSelected: (v) {
                  if (v == 'edit') {
                    Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => AccountEditScreen(existing: a)));
                  }
                  if (v == 'reconnect') engine.reRegister(a);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (a.enabled) const PopupMenuItem(value: 'reconnect', child: Text('Reconnect')),
                ],
              ),
            ]),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 60),
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                _Chip(icon: Icons.swap_vert_rounded, label: a.transport.name.toUpperCase()),
                if (encrypted) const _Chip(icon: Icons.lock_rounded, label: 'Encrypted'),
                if (a.dialCountryCode.isNotEmpty)
                  _Chip(icon: Icons.public_rounded, label: '+${a.dialCountryCode}'),
              ]),
            ),
            if (failed) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 60, right: 8),
                child: Text(status!.detail,
                    style: const TextStyle(color: Brand.red, fontSize: 12.5)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: scheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
      ]),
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
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(Icons.account_circle_outlined, size: 44, color: scheme.primary),
            ),
            const SizedBox(height: 20),
            Text('No SIP accounts yet',
                style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text('Add the SIP account from your provider (for example Twilio) to start calling.',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add account'),
            ),
          ]),
        ),
      ),
    );
  }
}
