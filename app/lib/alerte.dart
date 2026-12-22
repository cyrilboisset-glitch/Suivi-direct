// Appel à l'aide : compte à rebours annulable, puis page de suivi + SMS.
// Surveille aussi l'accéléromètre pour détecter une chute pendant la sortie.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activite.dart';
import 'chute.dart';
import 'config.dart';
import 'natif.dart';
import 'suivi.dart';

enum TypeAlerte { chute, panne }

enum PhaseAlerte { aucune, compteARebours, envoyee }

enum EtatSms { sansNumero, envoi, envoye, echec, aFaire }

/// Texte du SMS. Sans « ê », « ô » ni apostrophe courbe : ces caractères
/// obligent à couper le SMS en morceaux deux fois plus courts.
String texteSms({
  required TypeAlerte type,
  required bool automatique,
  required Activite activite,
  required DateTime heure,
  required String lienPage,
  double? la,
  double? lo,
}) {
  String deux(int n) => n.toString().padLeft(2, '0');
  final titre = type == TypeAlerte.chute
      ? (automatique ? 'ALERTE CHUTE (détection automatique)' : 'ALERTE CHUTE')
      : (activite == Activite.velo ? 'ALERTE : panne à vélo' : "ALERTE : besoin d'aide");
  final sortie = switch (activite) {
    Activite.velo => 'sortie vélo',
    Activite.rando => 'rando avec les filles',
    Activite.joline => 'balade de Joline',
  };
  return [
    '$titre - $sortie, ${deux(heure.hour)}:${deux(heure.minute)}.',
    if (la != null && lo != null)
      'Position : https://maps.google.com/?q=${la.toStringAsFixed(5)},${lo.toStringAsFixed(5)}',
    'Suivi : $lienPage',
  ].join('\n');
}

class Alerte extends ChangeNotifier {
  Alerte(
    this._prefs,
    this.suivi, {
    this.natif = const Natif(),
    Stream<AccelerometerEvent> Function()? accelerometre,
  }) : _accelerometre = accelerometre ??
            (() => accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)) {
    suivi.addListener(_surveiller);
  }

  final SharedPreferences _prefs;
  final Suivi suivi;
  final Natif natif;
  final Stream<AccelerometerEvent> Function() _accelerometre;

  PhaseAlerte phase = PhaseAlerte.aucune;
  TypeAlerte type = TypeAlerte.chute;
  bool automatique = false;
  int secondesRestantes = 0;
  EtatSms sms = EtatSms.sansNumero;
  String? erreur;

  final DetecteurChute _detecteur = DetecteurChute();
  StreamSubscription<AccelerometerEvent>? _capteur;
  Timer? _compte;
  Timer? _reessaiSms;
  int _essaisSms = 0;
  int _numeroAlerte = 0;
  bool _smsParti = false;
  DateTime _heure = DateTime.now();

  // ---- Réglages ---------------------------------------------------------------

  String get nom => _prefs.getString('contactNom') ?? '';
  String get numero => _prefs.getString('contactNumero') ?? '';
  bool get smsAutomatique => _prefs.getBool('smsAuto') ?? true;

  Future<void> enregistrerContact({required String nom, required String numero}) async {
    await _prefs.setString('contactNom', nom.trim());
    await _prefs.setString('contactNumero', numero.replaceAll(RegExp(r'[^0-9+]'), ''));
    notifyListeners();
  }

  /// Renvoie false si Android refuse l'autorisation d'envoyer des SMS.
  Future<bool> reglerSmsAutomatique(bool actif) async {
    await _prefs.setBool('smsAuto', actif);
    notifyListeners();
    return !actif || await autoriserSms();
  }

  /// null : pas encore vérifié.
  bool? smsAutorise;

  /// Demande l'autorisation si besoin (appli à l'écran seulement).
  Future<bool> autoriserSms() async {
    final oui = await natif.aPermissionSms() || await natif.demanderPermissionSms();
    smsAutorise = oui;
    notifyListeners();
    return oui;
  }

  /// Au départ : sans cette autorisation, le SMS ne partirait pas tout seul
  /// au moment d'une chute.
  Future<void> preparerDepart() async {
    if (numero.isEmpty || !smsAutomatique) return;
    await _essayer(autoriserSms);
  }

  bool detection(Activite a) => _prefs.getBool('chute_${a.code}') ?? a.detectionParDefaut;

  void reglerDetection(Activite a, bool actif) {
    _prefs.setBool('chute_${a.code}', actif);
    _surveiller();
    notifyListeners();
  }

  /// SMS d'essai, pour vérifier numéro et autorisation avant d'en avoir
  /// besoin. Renvoie le texte à afficher.
  Future<String> essayerSms() async {
    if (numero.isEmpty) return "Saisis d'abord un numéro.";
    if (!await autoriserSms()) return 'Android refuse les SMS : voir les explications ci-dessous.';
    try {
      await natif.envoyerSms(numero, "Essai de l'appli Suivi direct : ce SMS a été envoyé tout seul.");
      return 'SMS envoyé. Vérifie qu\'il est bien arrivé.';
    } catch (e) {
      return 'Le SMS n\'est pas parti : $e';
    }
  }

  // ---- Détection de chute ---------------------------------------------------------

  void _surveiller() {
    final utile = suivi.etat == EtatSuivi.actif && phase == PhaseAlerte.aucune && detection(suivi.activite);
    if (utile && _capteur == null) {
      _detecteur.reinitialiser();
      _capteur = _accelerometre().listen(
        (e) => _mesure(e.x, e.y, e.z),
        onError: (Object e) {
          erreur = 'Détection de chute indisponible : $e';
          notifyListeners();
        },
      );
    } else if (!utile && _capteur != null) {
      _capteur!.cancel();
      _capteur = null;
    }
  }

  bool get surveille => _capteur != null;

  void _mesure(double x, double y, double z) {
    final choc = _detecteur.choc;
    final p = suivi.derniere;
    // Seule une vitesse GPS mesurée après le choc compte
    final vitesse = choc != null && p != null && p.timestamp.isAfter(choc.add(attenteApresChoc))
        ? p.speed
        : null;
    if (_detecteur.ajouter(t: DateTime.now(), x: x, y: y, z: z, vitesseMs: vitesse)) {
      declencher(TypeAlerte.chute, automatique: true);
    }
  }

  // ---- Déroulement d'une alerte -----------------------------------------------------

  void declencher(TypeAlerte t, {bool automatique = false}) {
    if (phase != PhaseAlerte.aucune || suivi.etat != EtatSuivi.actif) return;
    type = t;
    this.automatique = automatique;
    erreur = null;
    phase = PhaseAlerte.compteARebours;
    secondesRestantes = automatique ? compteAReboursChuteS : compteAReboursBoutonS;
    _surveiller();
    if (automatique) unawaited(_essayer(natif.sonner));
    _compte = Timer.periodic(const Duration(seconds: 1), (_) {
      secondesRestantes--;
      if (secondesRestantes <= 0) {
        unawaited(envoyer());
      } else {
        notifyListeners();
      }
    });
    notifyListeners();
  }

  /// Annulation pendant le compte à rebours : rien n'est envoyé.
  void annuler() {
    if (phase != PhaseAlerte.compteARebours) return;
    _fermer();
  }

  Future<void> envoyer() async {
    if (phase != PhaseAlerte.compteARebours) return;
    _compte?.cancel();
    phase = PhaseAlerte.envoyee;
    _numeroAlerte++;
    _heure = DateTime.now();
    _smsParti = false;
    _essaisSms = 0;
    suivi.signalerAlerte(type.name, automatique: automatique);
    sms = numero.isEmpty ? EtatSms.sansNumero : EtatSms.aFaire;
    notifyListeners();
    await _essayer(natif.silence);
    if (numero.isEmpty) return;
    if (smsAutomatique && await _permission()) {
      await _envoyerSmsAuto(_numeroAlerte);
    } else {
      await ouvrirSms();
    }
  }

  Future<bool> _permission() async {
    try {
      return await natif.aPermissionSms();
    } catch (_) {
      return false;
    }
  }

  String get texte {
    final p = suivi.derniere;
    return texteSms(
      type: type,
      automatique: automatique,
      activite: suivi.activite,
      heure: _heure,
      lienPage: suivi.lienPage,
      la: p?.latitude,
      lo: p?.longitude,
    );
  }

  Future<void> _envoyerSmsAuto(int alerte) async {
    sms = EtatSms.envoi;
    notifyListeners();
    try {
      await natif.envoyerSms(numero, texte);
      if (alerte != _numeroAlerte || phase != PhaseAlerte.envoyee) return;
      sms = EtatSms.envoye;
      _smsParti = true;
      erreur = null;
    } catch (e) {
      if (alerte != _numeroAlerte || phase != PhaseAlerte.envoyee) return;
      sms = EtatSms.echec;
      erreur = 'SMS non parti : $e';
      if (++_essaisSms < essaisSmsMax) {
        _reessaiSms = Timer(delaiReessaiSms, () => _envoyerSmsAuto(alerte));
      }
    }
    notifyListeners();
  }

  /// SMS à envoyer soi-même (ou SMS automatique impossible).
  Future<void> ouvrirSms() async {
    if (numero.isEmpty) return;
    try {
      await natif.ouvrirSms(numero, texte);
      _smsParti = true; // probablement : la suite proposera de prévenir que tout va bien
    } catch (e) {
      erreur = "Impossible d'ouvrir l'appli SMS : $e";
    }
    notifyListeners();
  }

  Future<void> appeler() async {
    if (numero.isNotEmpty) await _essayer(() => natif.appeler(numero));
  }

  /// « Tout va bien » : la page l'affiche, et un SMS rassure le contact s'il
  /// a été prévenu par SMS.
  Future<void> terminer() async {
    if (phase != PhaseAlerte.envoyee) return;
    // Un SMS encore en route peut arriver : on rassure aussi dans ce cas
    final prevenir = (_smsParti || sms == EtatSms.envoi) && numero.isNotEmpty;
    suivi.terminerAlerte();
    _fermer();
    if (!prevenir) return;
    const message = 'Tout va bien maintenant, alerte terminée.';
    try {
      if (smsAutomatique && await natif.aPermissionSms()) {
        await natif.envoyerSms(numero, message);
      } else {
        await natif.ouvrirSms(numero, message);
      }
    } catch (e) {
      erreur = 'Le SMS « tout va bien » n\'est pas parti : préviens toi-même.';
      notifyListeners();
    }
  }

  void _fermer() {
    _compte?.cancel();
    _reessaiSms?.cancel();
    phase = PhaseAlerte.aucune;
    unawaited(_essayer(natif.silence));
    unawaited(_essayer(natif.finAlerte));
    _surveiller();
    notifyListeners();
  }

  /// La sonnerie ou le téléphone ne doivent jamais bloquer l'alerte.
  Future<void> _essayer(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      erreur = '$e';
    }
  }

  @override
  void dispose() {
    suivi.removeListener(_surveiller);
    _capteur?.cancel();
    _compte?.cancel();
    _reessaiSms?.cancel();
    super.dispose();
  }
}
