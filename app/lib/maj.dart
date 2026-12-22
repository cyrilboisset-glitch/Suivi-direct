// Mise à jour : la CI publie chaque version dans les « Releases » du dépôt,
// sous le nom apk-<numéro>. L'adresse « dernière version » redirige vers
// ce nom : on le compare au numéro de l'appli installée. Le fichier est
// ensuite téléchargé par le navigateur, qui propose de l'installer.
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'natif.dart';

class MiseAJour extends ChangeNotifier {
  MiseAJour({http.Client? client, this.numeroInstalle = numeroBuild, this.natif = const Natif()})
      : _client = client ?? http.Client();

  final http.Client _client;
  final Natif natif;

  /// 0 : appli compilée à la main, on ne propose rien.
  final int numeroInstalle;

  int? numeroPublie;
  DateTime? _derniereVerification;

  bool get disponible => numeroInstalle > 0 && (numeroPublie ?? 0) > numeroInstalle;

  /// Au lancement et au retour dans l'appli, au plus une fois par heure ;
  /// [forcee] pour le bouton. Renvoie le texte à afficher après un appui.
  Future<String> verifier({bool forcee = false}) async {
    final avant = _derniereVerification;
    if (!forcee && avant != null && DateTime.now().difference(avant) < intervalleVerification) {
      return '';
    }
    try {
      final requete = http.Request('HEAD', Uri.parse(urlDerniereVersion))..followRedirects = false;
      final reponse = await _client.send(requete).timeout(delaiReseau);
      await reponse.stream.drain<void>();
      final numero = RegExp(r'/releases/tag/apk-(\d+)$').firstMatch(reponse.headers['location'] ?? '')?.group(1);
      if (numero == null) return 'Impossible de vérifier pour le moment.';
      numeroPublie = int.parse(numero);
      _derniereVerification = DateTime.now();
      notifyListeners();
      return disponible ? 'Nouvelle version disponible.' : 'Tu as la dernière version.';
    } catch (_) {
      return 'Impossible de vérifier (pas de réseau ?).';
    }
  }

  Future<void> telecharger() => natif.ouvrirLien(urlApk);
}
