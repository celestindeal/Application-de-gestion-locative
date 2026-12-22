import 'package:go_router/go_router.dart';

import '../../app/modules.dart';
import '../../core/ui/app_icons.dart';
import 'ui/contact_form_page.dart';
import 'ui/contacts_page.dart';

final annuaireModule = AppModule(
  id: 'annuaire',
  label: 'Annuaire',
  icon: AppIcons.contacts,
  path: '/annuaire',
  section: NavSection.societe,
  routes: [
    GoRoute(
      path: '/annuaire',
      builder: (_, _) => const ContactsPage(),
      routes: [
        GoRoute(path: 'nouveau', builder: (_, _) => const ContactFormPage()),
        GoRoute(
          path: ':id',
          builder: (_, s) => ContactFormPage(contactId: s.pathParameters['id']),
        ),
      ],
    ),
  ],
);
