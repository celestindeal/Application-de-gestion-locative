import 'package:uuid/uuid.dart';

import '../../data/repository.dart';
import '../annuaire/models/contact.dart';
import 'models/opportunity.dart';

/// Identifiant de la fiche annuaire créée pour le contact d'une piste :
/// le même sur tous les appareils (pas de doublon à la synchronisation).
String contactIdForOpportunity(String opportunityId) => const Uuid().v5(
  Namespace.url.value,
  'gestion-locative:contact-piste:$opportunityId',
);

bool _sameName(String a, String b) =>
    a.trim().toLowerCase() == b.trim().toLowerCase();

/// Rattache le contact (agent, vendeur) saisi sur une piste à l'annuaire :
/// la fiche déjà liée (son téléphone est mis à jour), sinon une fiche du
/// même nom (téléphone complété s'il manquait), sinon une nouvelle fiche.
/// Renvoie l'identifiant de la fiche, ou null sans nom.
Future<String?> linkOpportunityContact({
  required Repository<Contact> contacts,
  required Opportunity opportunity,
  required String name,
  required String phone,
  String? contactId,
  ContactRole role = ContactRole.agent,
}) async {
  final n = name.trim();
  final tel = phone.trim();
  if (n.isEmpty) return null;

  final linked = contactId == null ? null : await contacts.getById(contactId);
  if (linked != null) {
    if (tel.isNotEmpty && linked.phone.trim() != tel) {
      await contacts.save(linked.copyWith(phone: tel));
    }
    return linked.id;
  }

  final homonym = (await contacts.getAll())
      .where((c) => _sameName(c.name, n) || _sameName(c.displayName, n))
      .firstOrNull;
  if (homonym != null) {
    if (tel.isNotEmpty && homonym.phone.trim().isEmpty) {
      await contacts.save(homonym.copyWith(phone: tel));
    }
    return homonym.id;
  }

  // Identifiant stable pour le premier contact de la piste ; s'il est déjà
  // pris (contact remplacé par une autre personne), un nouvel identifiant.
  final stable = contactIdForOpportunity(opportunity.id);
  final id = await contacts.getById(stable) == null
      ? stable
      : const Uuid().v4();
  final label = opportunity.title.trim();
  await contacts.save(
    Contact(
      id: id,
      name: n,
      role: role,
      phone: tel,
      notes: label.isEmpty ? '' : 'Ajouté depuis la piste « $label ».',
    ),
  );
  return id;
}

/// Pistes enregistrées avant le lien avec l'annuaire : ajoute leur contact
/// à l'annuaire. Idempotent. Renvoie le nombre de pistes reliées.
Future<int> linkAllOpportunityContacts({
  required Repository<Opportunity> opportunities,
  required Repository<Contact> contacts,
}) async {
  var count = 0;
  for (final o in await opportunities.getAll()) {
    if (o.contactId != null || o.contactName.trim().isEmpty) continue;
    final id = await linkOpportunityContact(
      contacts: contacts,
      opportunity: o,
      name: o.contactName,
      phone: o.contactPhone,
    );
    if (id == null) continue;
    await opportunities.save(o.copyWith(contactId: id));
    count++;
  }
  return count;
}
