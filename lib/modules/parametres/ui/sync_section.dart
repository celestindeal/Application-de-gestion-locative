import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/env.dart';
import '../../../core/ui/ui.dart';
import '../../../data/providers.dart';
import '../../../data/sync/sync_remote.dart';
import '../../../data/sync/sync_service.dart';

/// Paramètres › Synchronisation : relie cet appareil au serveur de la
/// Raspberry Pi (base prod ou test selon l'app ouverte).
class SyncSection extends ConsumerStatefulWidget {
  const SyncSection({super.key});

  @override
  ConsumerState<SyncSection> createState() => _SyncSectionState();
}

class _SyncSectionState extends ConsumerState<SyncSection> {
  final _url = TextEditingController();
  final _key = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    ref.read(syncConfigRepositoryProvider).get().then((c) {
      if (!mounted) return;
      setState(() {
        _url.text = c.serverUrl;
        _key.text = c.key;
        _loaded = true;
      });
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    try {
      await ref.read(syncServiceProvider).connect(_url.text, _key.text);
      if (mounted) showMessage(context, 'Synchronisation activée');
    } on SyncException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final ok = await confirmDialog(
      context,
      title: 'Déconnecter cet appareil ?',
      message:
          'Les données restent sur cet appareil et sur le serveur, mais ne '
          'seront plus partagées tant que vous ne reconnectez pas.',
      confirmLabel: 'Déconnecter',
    );
    if (!ok) return;
    await ref.read(syncServiceProvider).disconnect();
    _key.clear();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(syncConfigProvider).value;
    final status =
        ref.watch(syncStatusProvider).value ??
        const SyncStatus(SyncState.disabled);
    final pending = ref.watch(syncPendingCountProvider).value ?? 0;
    final connected = config?.isConfigured ?? false;

    final (IconData icon, AppTone tone, String label) = switch (status.state) {
      SyncState.disabled => (
        AppIcons.cloudOff,
        AppTone.neutral,
        'Non connecté : les données restent sur cet appareil.',
      ),
      SyncState.syncing => (
        AppIcons.sync,
        AppTone.neutral,
        'Synchronisation en cours…',
      ),
      SyncState.ok => (
        AppIcons.cloudDone,
        AppTone.ok,
        'À jour${status.lastSync == null ? '' : ' (${DateFormat('HH:mm').format(status.lastSync!)})'}',
      ),
      SyncState.offline => (
        AppIcons.cloud,
        AppTone.warn,
        'Serveur injoignable : les changements partiront plus tard.',
      ),
      SyncState.error => (
        AppIcons.warning,
        AppTone.bad,
        status.message ?? 'Erreur de synchronisation',
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppHint(
          'Partage des données entre vos appareils et utilisateurs, via le '
          'serveur de la Raspberry Pi. Cette app ${AppEnv.isTest ? 'de TEST' : 'de PROD'} '
          'utilise la base ${AppEnv.isTest ? 'TEST' : 'PROD'} du serveur, avec sa propre clé.',
        ),
        const SizedBox(height: AppSpace.s),
        Row(
          children: [
            Icon(icon, color: tone.color(context)),
            const SizedBox(width: AppSpace.s),
            Expanded(
              child: Text(
                '$label${pending > 0 && connected ? ' · $pending changement(s) en attente' : ''}',
                style: context.text.bodyMedium?.copyWith(
                  color: tone.color(context),
                ),
              ),
            ),
          ],
        ),
        if (status.state == SyncState.offline && status.message != null)
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.xl),
            child: AppHint(status.message!),
          ),
        const SizedBox(height: AppSpace.s),
        if (_loaded) ...[
          AppTextField(
            controller: _url,
            label: 'Adresse du serveur',
            keyboardType: TextInputType.url,
          ),
          AppTextField(
            controller: _key,
            label: 'Clé de la base ${AppEnv.isTest ? 'TEST' : 'PROD'}',
            obscure: !_showKey,
            helper:
                'Celle réglée dans le module Home Assistant '
                '(${AppEnv.isTest ? 'cle_test' : 'cle_prod'}). '
                'Gardée uniquement sur cet appareil.',
            suffixIcon: IconButton(
              tooltip: _showKey ? 'Masquer' : 'Afficher',
              icon: Icon(_showKey ? AppIcons.hide : AppIcons.view),
              onPressed: () => setState(() => _showKey = !_showKey),
            ),
          ),
        ],
        const SizedBox(height: AppSpace.s),
        Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          children: [
            OutlinedButton.icon(
              onPressed: _busy || !_loaded ? null : _connect,
              icon: const Icon(AppIcons.link),
              label: Text(
                _busy
                    ? 'Connexion…'
                    : connected
                    ? 'Reconnecter'
                    : 'Connecter',
              ),
            ),
            if (connected)
              OutlinedButton.icon(
                onPressed: () => ref.read(syncServiceProvider).syncNow(),
                icon: const Icon(AppIcons.sync),
                label: const Text('Synchroniser maintenant'),
              ),
            if (connected)
              TextButton(
                onPressed: _disconnect,
                child: const Text('Déconnecter'),
              ),
          ],
        ),
      ],
    );
  }
}
