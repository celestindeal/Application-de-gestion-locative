import 'package:flutter/material.dart';

import '../services/mime_message.dart';

/// Version de test : avant tout envoi de mail à un tiers (locataire…),
/// propose de l'envoyer à sa propre adresse Gmail à la place, ou de ne
/// rien envoyer. En prod, ce garde-fou n'est jamais appelé.
Future<MimeMessage?> confirmTestMail(
  BuildContext context,
  MimeMessage message,
  String self,
) async {
  final redirect = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.science_outlined),
      title: const Text('Version de test'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ce mail est destiné à : ${message.to.join(', ')}.'),
            const SizedBox(height: 8),
            const Text(
              "En version de test, aucun mail n'est envoyé aux locataires.",
            ),
            if (self.isEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Renseignez votre adresse Gmail dans Paramètres pour '
                'recevoir ces mails à la place.',
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Ne pas envoyer'),
        ),
        if (self.isNotEmpty)
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Envoyer à $self'),
          ),
      ],
    ),
  );
  if (redirect != true) return null;
  return MimeMessage(
    to: [self],
    subject: '[TEST] ${message.subject}',
    body:
        'Mail de la version de test, destiné normalement à : '
        '${message.to.join(', ')}.\n\n${message.body}',
    attachments: message.attachments,
  );
}
