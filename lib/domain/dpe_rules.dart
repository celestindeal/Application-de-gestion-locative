/// Date à partir de laquelle un logement de cette classe énergie n'est plus
/// décent, donc plus louable (loi du 22 août 2021, article 160). Une seule
/// table pour le bail et la prospection.
final dpeRentalEnd = <String, DateTime>{
  'G': DateTime(2025),
  'F': DateTime(2028),
  'E': DateTime(2034),
};
