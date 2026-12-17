/// Dossier de présentation (société, immeuble, projet) décrit une fois, en
/// Dart pur, puis rendu en PDF par `report_pdf.dart`. Le contenu est produit
/// par `report_text.dart` et testé sans navigateur.
sealed class ReportBlock {
  const ReportBlock();
}

/// Partie numérotée, reprise dans le sommaire. Commence une nouvelle page
/// si [newPage].
class RSection extends ReportBlock {
  const RSection(this.title, {this.newPage = false});
  final String title;
  final bool newPage;
}

/// Sous-partie (non reprise dans le sommaire).
class RSub extends ReportBlock {
  const RSub(this.title);
  final String title;
}

/// Tonalité d'un chiffre : neutre, favorable ou défavorable.
enum RTone { neutral, positive, negative }

/// Un chiffre clé : « Loyers / 1 250 € par mois ».
class RKpi {
  const RKpi(this.label, this.value, {this.caption = '', this.tone});
  final String label;
  final String value;
  final String caption;
  final RTone? tone;
}

/// Rangée de chiffres clés (tuiles).
class RKpis extends ReportBlock {
  const RKpis(this.items);
  final List<RKpi> items;
}

/// Liste « libellé : valeur » sur deux colonnes.
class RFacts extends ReportBlock {
  const RFacts(this.items);
  final List<(String, String)> items;
}

/// Tableau. Les colonnes de [numeric] sont alignées à droite ; [total] est
/// une dernière ligne mise en gras.
class RTable extends ReportBlock {
  const RTable({
    required this.headers,
    required this.rows,
    this.flex,
    this.numeric = const {},
    this.total,
  });
  final List<String> headers;
  final List<List<String>> rows;
  final List<int>? flex;
  final Set<int> numeric;
  final List<String>? total;
}

class RPara extends ReportBlock {
  const RPara(this.text, {this.muted = false});
  final String text;

  /// Texte secondaire (méthode de calcul, avertissement).
  final bool muted;
}

class RBullets extends ReportBlock {
  const RBullets(this.items);
  final List<String> items;
}

/// Encadré mis en valeur (conclusion, point d'attention).
class RCallout extends ReportBlock {
  const RCallout(this.text, {this.tone = RTone.neutral});
  final String text;
  final RTone tone;
}

/// Un dossier complet : couverture (titre, chiffres clés, sommaire), puis
/// les parties.
class Report {
  const Report({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.coverLines,
    required this.coverKpis,
    required this.blocks,
    required this.editedOn,
    required this.author,
    required this.fileStem,
  });

  /// « Présentation de société », « Dossier immeuble », « Dossier de
  /// financement ».
  final String kind;
  final String title;
  final String subtitle;

  /// Lignes sous le titre (adresse, forme juridique…).
  final List<String> coverLines;
  final List<RKpi> coverKpis;
  final List<ReportBlock> blocks;

  /// Date d'édition, affichée en couverture et en pied de page.
  final DateTime editedOn;
  final String author;

  /// Nom du fichier, sans extension.
  final String fileStem;

  /// Titres des parties, dans l'ordre (le sommaire).
  List<String> get sections => [
    for (final b in blocks)
      if (b is RSection) b.title,
  ];
}
