// Détection de chute à partir de l'accéléromètre : un choc, puis le
// téléphone qui reste immobile. Code sans Flutter, pour pouvoir le tester.
import 'dart:math';

import 'config.dart';

class DetecteurChute {
  DateTime? _choc;
  int _nombre = 0;
  double _somme = 0;
  double _sommeCarres = 0;

  void reinitialiser() {
    _choc = null;
    _nombre = 0;
    _somme = 0;
    _sommeCarres = 0;
  }

  /// Heure du dernier choc encore en cours d'examen.
  DateTime? get choc => _choc;

  /// Une mesure de l'accéléromètre (gravité comprise), en m/s².
  /// [vitesseMs] : vitesse d'un point GPS pris après le choc, ou null.
  /// Renvoie true quand une chute est présumée.
  bool ajouter({
    required DateTime t,
    required double x,
    required double y,
    required double z,
    double? vitesseMs,
  }) {
    final norme = sqrt(x * x + y * y + z * z);
    if (norme >= seuilChocMs2) {
      // Nouveau choc : on repart de celui-ci
      reinitialiser();
      _choc = t;
      return false;
    }
    final choc = _choc;
    if (choc == null) return false;
    final ecoule = t.difference(choc);
    if (ecoule < attenteApresChoc) return false;
    _nombre++;
    _somme += norme;
    _sommeCarres += norme * norme;
    if (ecoule < attenteApresChoc + dureeImmobilite) return false;

    final moyenne = _somme / _nombre;
    final ecart = sqrt(max(0, _sommeCarres / _nombre - moyenne * moyenne));
    final immobile = ecart <= ecartMaxImmobileMs2 &&
        (vitesseMs == null || vitesseMs <= vitesseMaxImmobileMs);
    reinitialiser();
    return immobile;
  }
}
