import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/platform/file_io.dart';
import '../../../core/ui/ui.dart';
import '../listing_providers.dart';
import '../listing_service.dart';
import '../logic/listing_import.dart';
import '../logic/listing_text.dart';
import '../logic/mail_inbox.dart';
import '../logic/mail_reader.dart';
import '../models/listing.dart';
import '../models/received_mail.dart';
import 'listing_actions.dart';

const mailboxPath = '/prospection/annonces/courrier';

/// Mails d'alerte à lire et état du relevé, en tête des annonces. Rien si la
/// boîte n'est pas branchée ou qu'il n'y a rien à dire.
class MailboxNotice extends ConsumerWidget {
  const MailboxNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mails =
        ref.watch(receivedMailsProvider).value ?? const <ReceivedMail>[];
    final waiting = mails.where((m) => !m.handled).length;
    final problems = mailboxProblems(
      mails,
      ref.watch(mailboxStatusProvider).value,
      DateTime.now(),
    );
    if (waiting == 0 && problems.isEmpty) return const SizedBox.shrink();
    return AppNotice(
      [
        if (waiting > 0)
          '$waiting mail${waiting > 1 ? 's' : ''} d’alerte à lire.',
        ...problems,
      ].join('\n'),
      tone: problems.isEmpty ? AppTone.neutral : AppTone.warn,
      icon: problems.isEmpty ? AppIcons.mail : null,
      action: TextButton(
        onPressed: () => context.go(mailboxPath),
        child: const Text('Ouvrir'),
      ),
    );
  }
}

/// Ce qui cloche dans le relevé des mails.
List<String> mailboxProblems(
  List<ReceivedMail> mails,
  MailboxStatus? status,
  DateTime now,
) => [
  if (status != null && status.error.isNotEmpty) status.error,
  if (status != null && now.difference(status.checkedAt).inHours >= 24)
    'Boîte mail non relevée depuis le ${Dates.day(status.checkedAt)}.',
  for (final s in unreadableSites(mails))
    'Les 3 derniers mails de $s n’ont donné aucune annonce : le site a '
        'peut-être changé leur présentation.',
  for (final s in silentSites(mails, now))
    'Aucun mail reçu de ${s.site} depuis ${s.days} jours.',
];

/// Mails d'alerte reçus : à lire, puis déjà rangés.
class MailboxPage extends ConsumerWidget {
  const MailboxPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(mailboxStatusProvider).value;
    return PageScaffold(
      title: 'Mails d’alerte',
      breadcrumbs: const [('Prospection', '/prospection')],
      maxWidth: AppTokens.formWidth,
      body: AsyncView(
        value: ref.watch(receivedMailsProvider),
        builder: (mails) {
          final waiting = mails.where((m) => !m.handled).toList();
          final done = mails.where((m) => m.handled).toList();
          Widget rows(List<ReceivedMail> list) => Column(
            children: [
              for (final (i, m) in list.indexed)
                AppListRow(
                  first: i == 0,
                  icon: AppIcons.mail,
                  title: m.subject.isEmpty ? 'Sans objet' : m.subject,
                  subtitle: [
                    mailSite(m).isEmpty ? m.from : mailSite(m),
                    Dates.day(m.receivedAt),
                    if (mailOutcome(m).isNotEmpty) mailOutcome(m),
                  ].join(' · '),
                  onTap: () => context.go('$mailboxPath/${m.id}'),
                ),
            ],
          );
          return PageContent(
            top: AppSpace.s,
            maxWidth: AppTokens.formWidth,
            children: [
              for (final p in mailboxProblems(mails, status, DateTime.now()))
                AppIssue(p),
              AppHint(
                status == null
                    ? 'La boîte mail n’est pas encore branchée : elle se '
                          'règle dans le module de la Raspberry Pi.'
                    : 'Dernier relevé le ${Dates.day(status.checkedAt)}. Un '
                          'mail est effacé après 90 jours.',
              ),
              if (waiting.isEmpty)
                const EmptyState(icon: AppIcons.mail, title: 'Rien à lire')
              else
                AppSection(title: 'À lire', child: rows(waiting)),
              if (done.isNotEmpty)
                AppSection(title: 'Rangés', child: rows(done)),
            ],
          );
        },
      ),
    );
  }
}

/// Un mail : garder la partie utile, en faire une annonce, ranger.
class MailPage extends ConsumerStatefulWidget {
  const MailPage({super.key, required this.mailId});
  final String mailId;

  @override
  ConsumerState<MailPage> createState() => _MailPageState();
}

class _MailPageState extends ConsumerState<MailPage> {
  TextEditingController? _text;

  @override
  void dispose() {
    _text?.dispose();
    super.dispose();
  }

  Future<void> _create(ReceivedMail m) async {
    final text = withoutContacts(_text!.text.trim());
    if (text.isEmpty) return;
    final saved = await ref
        .read(listingStoreProvider)
        .save(
          Listing(
            id: const Uuid().v4(),
            sources: [
              ListingSource(
                site: mailSite(m),
                text: text,
                firstSeen: m.receivedAt,
                lastSeen: m.receivedAt,
              ),
            ],
          ),
        );
    if (mounted) context.go('${listingPath(saved.id)}/modifier');
  }

  @override
  Widget build(BuildContext context) {
    final m = (ref.watch(receivedMailsProvider).value ?? const <ReceivedMail>[])
        .where((x) => x.id == widget.mailId)
        .firstOrNull;
    const crumbs = [
      ('Prospection', '/prospection'),
      ('Mails d’alerte', mailboxPath),
    ];
    if (m == null) {
      return PageScaffold(
        title: 'Mail',
        breadcrumbs: crumbs,
        body: ref.watch(receivedMailsProvider).isLoading
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Mail introuvable',
                message: 'Il a peut-être été effacé après 90 jours.',
              ),
      );
    }
    _text ??= TextEditingController(text: readableMail(m));
    final read = [
      for (final id in m.listingIds) ?ref.watch(listingProvider(id)),
    ];
    final links = {
      for (final l in m.text.split('\n'))
        if (l.trimLeft().startsWith('→')) l.trimLeft().substring(1).trim(),
    }.where((l) => webLink(l) != null).take(12).toList();
    return PageScaffold(
      title: m.subject.isEmpty ? 'Sans objet' : m.subject,
      breadcrumbs: crumbs,
      maxWidth: AppTokens.formWidth,
      actions: [
        TextButton(
          onPressed: () async {
            await ref
                .read(receivedMailRepositoryProvider)
                .save(m.copyWith(handled: !m.handled));
            if (context.mounted) context.go(mailboxPath);
          },
          child: Text(m.handled ? 'Remettre à lire' : 'Ranger'),
        ),
      ],
      primary: PrimaryAction(
        label: 'Créer une annonce',
        icon: AppIcons.add,
        onPressed: () => _create(m),
      ),
      children: [
        AppHint('${m.from}, le ${Dates.day(m.receivedAt)}'),
        if (m.others > 0)
          AppNotice(
            m.others == 1
                ? 'Une autre annonce n’est pas dans la liste : elle se voit '
                      'sur le site.'
                : '${m.others} autres annonces ne sont pas dans la liste : '
                      'elles se voient sur le site.',
            action: webLink(m.moreUrl) == null
                ? null
                : TextButton(
                    onPressed: () => FileIO.openUrl(m.moreUrl),
                    child: const Text('Voir'),
                  ),
          ),
        if (read.isNotEmpty)
          AppSection(
            title: 'Annonces reprises',
            child: Column(
              children: [
                for (final (i, l) in read.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: listingIcon(l.type),
                    title: l.title,
                    subtitle: [
                      if (l.priceCents != null) moneyShort(l.priceCents!),
                      if (l.livingArea != null) areaText(l.livingArea!),
                      if (l.landArea != null)
                        'terrain ${areaText(l.landArea!)}',
                    ].join(' · '),
                    onTap: () => context.go(listingPath(l.id)),
                  ),
              ],
            ),
          ),
        AppTextField(
          controller: _text!,
          label: 'Texte du mail',
          maxLines: 14,
          helper:
              'S’il y a plusieurs annonces, gardez une seule à la fois, puis '
              'revenez pour la suivante.',
        ),
        if (links.isNotEmpty)
          AppSection(
            title: 'Liens du mail',
            child: Column(
              children: [
                for (final (i, l) in links.indexed)
                  AppListRow(
                    first: i == 0,
                    icon: AppIcons.external,
                    title: 'Lien ${i + 1}',
                    subtitle: Uri.parse(l).host,
                    onTap: () => FileIO.openUrl(l),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
