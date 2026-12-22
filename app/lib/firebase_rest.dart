// Accès à Firebase par son interface web (REST), sans les bibliothèques
// Firebase : connexion anonyme + écriture dans la base temps réel.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

class ErreurSuivi implements Exception {
  const ErreurSuivi(this.message, {this.code});
  final String message;
  final int? code;

  @override
  String toString() => message;
}

class FirebaseRest {
  /// Les adresses ne sont changées que par les tests (émulateur Firebase).
  FirebaseRest(
    this._prefs, {
    this.base = urlBase,
    this.identite = 'https://identitytoolkit.googleapis.com',
    this.jetons = 'https://securetoken.googleapis.com',
    this.parametres = const {},
  });

  final SharedPreferences _prefs;
  final String base;
  final String identite;
  final String jetons;
  final Map<String, String> parametres;
  final http.Client _client = http.Client();

  String? _jeton;
  DateTime _expiration = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _connexion;

  /// Identifiant anonyme du téléphone (propriétaire du suivi).
  String? get uid => _prefs.getString('uid');

  /// Jeton d'accès valide (connexion anonyme la première fois, puis
  /// renouvellement : le téléphone garde toujours le même identifiant).
  Future<String> jeton() async {
    final actuel = _jeton;
    if (actuel != null && DateTime.now().isBefore(_expiration)) return actuel;
    // Positions et photos partent en même temps : une seule connexion à la fois
    await (_connexion ??= _connecter().whenComplete(() => _connexion = null));
    return _jeton!;
  }

  Future<void> _connecter() {
    final renouvellement = _prefs.getString('refreshToken');
    return renouvellement == null ? _inscrireAnonyme() : _renouveler(renouvellement);
  }

  Future<void> _inscrireAnonyme() async {
    final rep = await _client
        .post(
          Uri.parse('$identite/v1/accounts:signUp?key=$cleApiFirebase'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'returnSecureToken': true}),
        )
        .timeout(delaiReseau);
    if (rep.statusCode != 200) {
      throw ErreurSuivi('Connexion à Firebase refusée (${rep.statusCode}). La connexion anonyme est-elle activée ?',
          code: rep.statusCode);
    }
    final j = jsonDecode(rep.body) as Map<String, dynamic>;
    await _prefs.setString('uid', j['localId'] as String);
    await _prefs.setString('refreshToken', j['refreshToken'] as String);
    _memoriser(j['idToken'] as String, j['expiresIn']);
  }

  Future<void> _renouveler(String renouvellement) async {
    final rep = await _client
        .post(
          Uri.parse('$jetons/v1/token?key=$cleApiFirebase'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'grant_type': 'refresh_token', 'refresh_token': renouvellement},
        )
        .timeout(delaiReseau);
    if (rep.statusCode != 200) {
      throw ErreurSuivi('Renouvellement de la connexion refusé (${rep.statusCode}).', code: rep.statusCode);
    }
    final j = jsonDecode(rep.body) as Map<String, dynamic>;
    await _prefs.setString('refreshToken', j['refresh_token'] as String);
    await _prefs.setString('uid', j['user_id'] as String);
    _memoriser(j['id_token'] as String, j['expires_in']);
  }

  void _memoriser(String jeton, Object? expireDansS) {
    final secondes = int.tryParse('$expireDansS') ?? 3600;
    _jeton = jeton;
    // Marge de 5 min pour ne jamais envoyer un jeton tout juste expiré
    _expiration = DateTime.now().add(Duration(seconds: secondes - 300));
  }

  /// Requête sur la base : `methode` = PUT, PATCH ou DELETE ;
  /// `chemin` sans « .json », par exemple « suivis/abc ».
  Future<void> envoyer(String methode, String chemin, Object? corps, {Duration delai = delaiReseau}) async {
    for (var essai = 0; essai < 2; essai++) {
      final uri = Uri.parse('$base/$chemin.json').replace(queryParameters: {...parametres, 'auth': await jeton()});
      final requete = http.Request(methode, uri);
      if (corps != null) {
        requete.headers['Content-Type'] = 'application/json';
        requete.body = jsonEncode(corps);
      }
      final flux = await _client.send(requete).timeout(delai);
      final rep = await http.Response.fromStream(flux).timeout(delai);
      if (rep.statusCode == 200 || rep.statusCode == 204) return;
      if (rep.statusCode == 401 && essai == 0) {
        _jeton = null; // jeton peut-être expiré : on renouvelle et on réessaie
        continue;
      }
      throw ErreurSuivi('Envoi refusé par Firebase (${rep.statusCode}).', code: rep.statusCode);
    }
  }
}
