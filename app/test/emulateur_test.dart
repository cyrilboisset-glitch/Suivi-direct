// Envoi de bout en bout vers l'émulateur Firebase, avec les vraies règles
// (database.rules.json) et un GPS simulé. Ignoré sans la variable EMULATEUR.
// Depuis la racine du dépôt :
//   npx firebase-tools@14 emulators:exec --project suivi-direct \
//     --only database,auth "cd app && EMULATEUR=1 flutter test test/emulateur_test.dart"
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:suivi_direct/activite.dart';
import 'package:suivi_direct/firebase_rest.dart';
import 'package:suivi_direct/suivi.dart';

const base = 'http://127.0.0.1:9000';
const ns = {'ns': 'suivi-direct-default-rtdb'};
const auth = 'http://127.0.0.1:9099';

class FauxGps extends GeolocatorPlatform {
  final flux = StreamController<Position>.broadcast();

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => flux.stream;
  @override
  double distanceBetween(double a, double b, double c, double d) => 80;

  void avancer(double la, double lo) => flux.add(Position(
        latitude: la,
        longitude: lo,
        timestamp: DateTime.now(),
        accuracy: 5,
        altitude: 300,
        altitudeAccuracy: 5,
        heading: 0,
        headingAccuracy: 0,
        speed: 1.2,
        speedAccuracy: 0,
      ));
}

Future<Object?> lire(String chemin) async {
  final r = await http.get(Uri.parse('$base/$chemin.json').replace(queryParameters: ns));
  expect(r.statusCode, 200, reason: chemin);
  return jsonDecode(r.body);
}

/// Attend qu'une condition devienne vraie (les envois sont asynchrones).
Future<void> attendre(bool Function() condition, String quoi) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('Toujours pas : $quoi');
}

void main() {
  final actif = Platform.environment['EMULATEUR'] == '1';

  test('une sortie complète', skip: !actif, () async {
    final gps = FauxGps();
    GeolocatorPlatform.instance = gps;
    SharedPreferences.setMockInitialValues({'activite': 'joline'});
    final prefs = await SharedPreferences.getInstance();
    final suivi = Suivi(prefs,
        firebase: FirebaseRest(prefs,
            base: base,
            identite: '$auth/identitytoolkit.googleapis.com',
            jetons: '$auth/securetoken.googleapis.com',
            parametres: ns));
    final canal = suivi.canal;

    await suivi.demarrer();
    expect(suivi.erreur, isNull);
    expect(suivi.etat, EtatSuivi.actif);
    expect(suivi.activite, Activite.joline);

    gps.avancer(46.0000, 4.5000);
    await attendre(() => suivi.dernierEnvoi != null, 'première position envoyée');
    gps.avancer(46.0010, 4.5012);
    await attendre(() => suivi.pointsEnAttente == 0, 'deuxième position envoyée');

    final jpeg = await File(Platform.environment['PHOTO']!).readAsBytes();
    final mp4 = Uint8List.fromList(List.filled(1500000, 7));
    expect(suivi.envoyerMessage('texte', texte: 'Pause goûter <b>au lac</b>'), isNull);
    expect(suivi.envoyerMessage('photo', texte: 'Le lac', octets: jpeg), isNull);
    expect(suivi.envoyerMessage('video', octets: mp4), isNull);
    expect(suivi.envoyerMessage('video', octets: Uint8List(8000000)), contains('trop lourd'));
    await attendre(() => suivi.messagesEnAttente == 0, 'messages envoyés');

    suivi.signalerAlerte('panne', automatique: false);
    await attendre(() => !suivi.alerteEnAttente, 'alerte envoyée');
    expect(suivi.erreur, isNull);

    final s = (await lire('suivis/$canal'))! as Map<String, dynamic>;
    expect(s['activite'], 'joline');
    expect((s['points'] as Map).length, 2);
    final messages = (s['messages'] as Map<String, dynamic>).entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    expect([for (final m in messages) m.value['type']], ['texte', 'photo', 'video']);
    expect(messages.first.value['la'], 46.001);
    expect((s['alerte'] as Map)['type'], 'panne');

    final photo = (await lire('medias/$canal/${messages[1].key}'))! as Map<String, dynamic>;
    expect(base64Decode(photo['d'] as String), jpeg);
    final video = (await lire('medias/$canal/${messages[2].key}'))! as Map<String, dynamic>;
    expect(video['mime'], 'video/mp4');
    expect(base64Decode(video['d'] as String), mp4);

    // Fin de sortie puis nouveau départ : les anciens médias disparaissent
    await suivi.arreter();
    expect((await lire('suivis/$canal/fin')), isA<int>());
    await suivi.demarrer();
    expect(suivi.erreur, isNull);
    final apres = await http.get(Uri.parse('$base/medias/$canal/${messages[1].key}.json').replace(queryParameters: ns));
    expect(apres.body, 'null');

    // Laisse une sortie avec photo et alerte pour l'essai de la page
    gps.avancer(46.0000, 4.5000);
    await attendre(() => suivi.dernierEnvoi != null, 'position envoyée');
    for (var i = 1; i < 6; i++) {
      gps.avancer(46.0000 + i * 0.002, 4.5000 + i * 0.003);
      await attendre(() => suivi.pointsEnAttente == 0, 'position $i');
    }
    suivi.envoyerMessage('photo', texte: 'Le lac', octets: jpeg);
    suivi.envoyerMessage('texte', texte: 'On rentre <b>bientôt</b>');
    await attendre(() => suivi.messagesEnAttente == 0, 'messages envoyés');
    suivi.signalerAlerte('chute', automatique: true);
    await attendre(() => !suivi.alerteEnAttente, 'alerte envoyée');
    final sortie = Platform.environment['CANAL_FICHIER'];
    if (sortie != null) await File(sortie).writeAsString(canal);
    suivi.dispose();
  });
}
