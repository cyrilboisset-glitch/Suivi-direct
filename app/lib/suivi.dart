// Le suivi en direct : lit le GPS en arrière-plan (service de premier plan
// Android, avec notification) et envoie chaque position à Firebase.
// Les positions non envoyées (pas de réseau) restent en attente et partent
// toutes ensemble au prochain envoi réussi.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'firebase_rest.dart';

enum EtatSuivi { arrete, demarrage, actif }

class Suivi extends ChangeNotifier {
  Suivi(this._prefs) : _firebase = FirebaseRest(_prefs);

  final SharedPreferences _prefs;
  final FirebaseRest _firebase;

  EtatSuivi etat = EtatSuivi.arrete;
  String? erreur;
  String? info;
  DateTime? debut;
  double distanceM = 0;
  Position? derniere;
  DateTime? dernierEnvoi;

  int get pointsEnAttente => _attente.keys.where((k) => k.startsWith('points/')).length;

  StreamSubscription<Position>? _abonnement;
  Timer? _minuterieFin;
  final Map<String, Object> _attente = {}; // chemin -> valeur, envoyés en un seul PATCH
  bool _envoiEnCours = false;
  Position? _repereDistance;

  // ---- Lien permanent ------------------------------------------------------

  /// Identifiant du suivi : le même à chaque sortie, donc un seul lien à
  /// envoyer. 24 caractères aléatoires : impossible à deviner.
  String get canal {
    var c = _prefs.getString('canal');
    if (c == null) {
      c = _nouveauCanal();
      _prefs.setString('canal', c);
    }
    return c;
  }

  String get lienPage => '$urlPageSuivi?c=$canal';

  static String _nouveauCanal() {
    const alphabet = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(24, (_) => alphabet[r.nextInt(alphabet.length)]).join();
  }

  /// Nouveau lien ; l'ancien est effacé de la base et ne marche plus.
  Future<void> changerDeLien() async {
    if (etat != EtatSuivi.arrete) return;
    final ancien = _prefs.getString('canal');
    await _prefs.setString('canal', _nouveauCanal());
    info = 'Nouveau lien créé : pense à le renvoyer.';
    notifyListeners();
    if (ancien != null) {
      try {
        await _firebase.envoyer('DELETE', 'suivis/$ancien', null);
      } catch (_) {
        // Pas grave : l'ancien suivi restera simplement figé
      }
    }
  }

  // ---- Démarrer / arrêter -------------------------------------------------------

  Future<void> demarrer() async {
    if (etat != EtatSuivi.arrete) return;
    erreur = null;
    info = null;
    etat = EtatSuivi.demarrage;
    notifyListeners();
    try {
      await _verifierAutorisations();
      final maintenant = DateTime.now();
      try {
        await _ouvrirSuivi(maintenant);
      } on ErreurSuivi catch (e) {
        // 401 : ce lien appartient à un autre identifiant (appli
        // réinstallée…). On en crée un nouveau.
        if (e.code != 401) rethrow;
        await _prefs.setString('canal', _nouveauCanal());
        await _ouvrirSuivi(maintenant);
        info = 'Le lien a changé : renvoie le nouveau lien.';
      }
      debut = maintenant;
      distanceM = 0;
      derniere = null;
      dernierEnvoi = null;
      _repereDistance = null;
      _attente.clear();
      _abonnement = Geolocator.getPositionStream(locationSettings: _reglagesGps()).listen(
        _surPosition,
        onError: (Object e) {
          erreur = 'GPS : $e';
          notifyListeners();
        },
      );
      _minuterieFin = Timer(dureeMaxSuivi, () => arreter(automatique: true));
      etat = EtatSuivi.actif;
    } catch (e) {
      etat = EtatSuivi.arrete;
      erreur = e is ErreurSuivi ? e.message : 'Démarrage impossible : $e';
    }
    notifyListeners();
  }

  Future<void> _ouvrirSuivi(DateTime maintenant) async {
    await _firebase.jeton();
    // PUT : remplace entièrement le suivi précédent (trace effacée)
    await _firebase.envoyer('PUT', 'suivis/$canal', {
      'proprietaire': _firebase.uid,
      'debut': maintenant.millisecondsSinceEpoch,
      'maj': maintenant.millisecondsSinceEpoch,
      'distanceM': 0,
    });
  }

  Future<void> arreter({bool automatique = false}) async {
    if (etat != EtatSuivi.actif) return;
    await _abonnement?.cancel();
    _abonnement = null;
    _minuterieFin?.cancel();
    _minuterieFin = null;
    etat = EtatSuivi.arrete;
    final fin = DateTime.now().millisecondsSinceEpoch;
    _attente['fin'] = fin;
    _attente['maj'] = fin;
    if (automatique) info = 'Suivi arrêté automatiquement après ${dureeMaxSuivi.inHours} h.';
    notifyListeners();
    // On insiste un peu pour que la fin de sortie parte bien
    for (var essai = 0; essai < 5 && _attente.containsKey('fin'); essai++) {
      if (essai > 0) await Future<void>.delayed(const Duration(seconds: 3));
      await _vider();
    }
    if (_attente.containsKey('fin')) {
      erreur = "La fin de sortie n'a pas pu être envoyée (pas de réseau ?).";
      notifyListeners();
    }
  }

  // ---- GPS --------------------------------------------------------------------------

  Future<void> _verifierAutorisations() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const ErreurSuivi('La localisation du téléphone est coupée : active-la puis réessaie.');
    }
    var autorisation = await Geolocator.checkPermission();
    if (autorisation == LocationPermission.denied) {
      autorisation = await Geolocator.requestPermission();
    }
    if (autorisation == LocationPermission.denied) {
      throw const ErreurSuivi("L'appli a besoin de la localisation pour partager ta position.");
    }
    if (autorisation == LocationPermission.deniedForever) {
      throw const ErreurSuivi(
          "Localisation refusée : autorise-la dans les réglages de l'appli (bouton plus bas).");
    }
  }

  LocationSettings _reglagesGps() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: intervalleGps,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: 'Suivi en direct actif',
          notificationText: "Ta position est partagée. Ouvre l'appli pour arrêter.",
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    return LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 0);
  }

  void _surPosition(Position p) {
    if (p.accuracy > precisionMaxM) return;

    // Distance : on n'avance le repère que si on a vraiment bougé, pour ne
    // pas additionner le bruit du GPS à l'arrêt
    final repere = _repereDistance;
    if (repere == null) {
      _repereDistance = p;
    } else {
      final d = Geolocator.distanceBetween(repere.latitude, repere.longitude, p.latitude, p.longitude);
      if (d >= max(3.0, p.accuracy / 2)) {
        distanceM += d;
        _repereDistance = p;
      }
    }
    derniere = p;

    final t = p.timestamp.millisecondsSinceEpoch;
    final la = _arrondi(p.latitude, 6);
    final lo = _arrondi(p.longitude, 6);
    _attente['points/$t'] = {'la': la, 'lo': lo};
    _attente['dernier'] = {
      'la': la,
      'lo': lo,
      't': t,
      'v': _arrondi(p.speed < 0 ? 0 : p.speed, 1),
      'p': p.accuracy.round(),
      'al': p.altitude.round(),
    };
    _attente['distanceM'] = distanceM.round();
    _attente['maj'] = t;
    notifyListeners();
    _vider();
  }

  static double _arrondi(double v, int decimales) {
    final f = pow(10, decimales);
    return (v * f).roundToDouble() / f;
  }

  // ---- Envoi ------------------------------------------------------------------------

  Future<void> _vider() async {
    if (_envoiEnCours || _attente.isEmpty) return;
    _envoiEnCours = true;
    final lot = Map<String, Object>.from(_attente);
    var reussi = false;
    try {
      await _firebase.envoyer('PATCH', 'suivis/$canal', lot);
      // On ne retire que ce qui est parti (une valeur plus récente reste)
      lot.forEach((cle, valeur) {
        if (identical(_attente[cle], valeur)) _attente.remove(cle);
      });
      dernierEnvoi = DateTime.now();
      erreur = null;
      reussi = true;
    } catch (e) {
      erreur = 'Envoi en attente (réseau ?) : ${e is ErreurSuivi ? e.message : e}';
    } finally {
      _envoiEnCours = false;
      notifyListeners();
    }
    // Des positions sont arrivées pendant l'envoi : on les envoie aussi
    if (reussi && _attente.isNotEmpty) unawaited(_vider());
  }

  @override
  void dispose() {
    _abonnement?.cancel();
    _minuterieFin?.cancel();
    super.dispose();
  }
}
