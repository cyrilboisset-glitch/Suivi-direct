// Les trois sorties proposées. `code` est ce qui est enregistré dans la
// base et lu par la page de suivi (docs/suivi.js) : ne pas le changer
// sans changer aussi la page et database.rules.json.

enum Activite {
  rando('rando', 'Rando avec les filles', '🥾', "Besoin d'aide", false),
  joline('joline', 'Balade de Joline', '🚶', "Besoin d'aide", false),
  velo('velo', 'Sortie vélo', '🚴', 'Panne mécanique', true);

  const Activite(this.code, this.nom, this.emoji, this.nomPanne, this.detectionParDefaut);

  final String code;
  final String nom;
  final String emoji;

  /// Libellé du bouton d'aide qui n'est pas une chute.
  final String nomPanne;

  /// Détection de chute activée au départ : à vélo seulement. [CHOIX] À
  /// pied, une chute fait un choc plus faible, et le téléphone est plus
  /// souvent manipulé.
  final bool detectionParDefaut;

  static Activite depuisCode(String? code) =>
      values.firstWhere((a) => a.code == code, orElse: () => Activite.velo);
}
