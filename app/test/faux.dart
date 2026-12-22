// Remplaçants du téléphone pour les tests.
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:suivi_direct/natif.dart';
import 'package:suivi_direct/suivi.dart';

class FauxNatif extends Natif {
  bool permission = true;
  bool echec = false;
  int sonneries = 0;
  final List<String> envoyes = [];
  final List<String> ouverts = [];
  final List<String> appels = [];
  final List<String> liens = [];

  @override
  Future<bool> aPermissionSms() async => permission;
  @override
  Future<bool> demanderPermissionSms() async => permission;
  @override
  Future<void> envoyerSms(String numero, String texte) async {
    if (echec) throw PlatformException(code: 'echec', message: 'pas de réseau');
    envoyes.add(texte);
  }

  @override
  Future<void> ouvrirSms(String numero, String texte) async => ouverts.add(texte);
  @override
  Future<void> appeler(String numero) async => appels.add(numero);
  @override
  Future<void> ouvrirLien(String url) async => liens.add(url);
  @override
  Future<void> sonner() async => sonneries++;
  @override
  Future<void> silence() async {}
  @override
  Future<void> finAlerte() async {}
}

/// Suivi sans GPS ni réseau.
class FauxSuivi extends Suivi {
  FauxSuivi(super.prefs);

  final List<String> alertes = [];
  int terminees = 0;

  void simulerActif() {
    etat = EtatSuivi.actif;
    debut = DateTime.now().subtract(const Duration(minutes: 42));
    distanceM = 7400;
    notifyListeners();
  }

  final List<(String, String?)> messages = [];

  @override
  String? envoyerMessage(String type, {String? texte, Uint8List? octets}) {
    messages.add((type, texte));
    return null;
  }

  @override
  void signalerAlerte(String type, {required bool automatique}) => alertes.add(type);
  @override
  void terminerAlerte() => terminees++;
}

/// Ce que répond GitHub à « dernière version » : une redirection.
http.Client fauxGitHub(int numero) => MockClient((requete) async => http.Response('', 302,
    headers: {'location': 'https://github.com/cyrilboisset-glitch/Suivi-direct/releases/tag/apk-$numero'}));
