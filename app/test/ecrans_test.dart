// Ouvre chaque écran à la taille d'un téléphone : attrape les débordements
// et les boutons cassés.
// Captures (non versionnées) : CAPTURES=1 flutter test test/ecrans_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:suivi_direct/alerte.dart';
import 'package:suivi_direct/main.dart';
import 'package:suivi_direct/maj.dart';

import 'faux.dart';

final bool captures = Platform.environment['CAPTURES'] == '1';

late FauxNatif natif;
late FauxSuivi suivi;
late Alerte alerte;

Future<void> ouvrir(WidgetTester tester, {bool actif = false, double hauteur = 2400, int publie = 7}) async {
  tester.view.physicalSize = Size(1080, hauteur);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'contactNom': 'Julie', 'contactNumero': '+33600000000'});
  final prefs = await SharedPreferences.getInstance();
  natif = FauxNatif();
  suivi = FauxSuivi(prefs);
  alerte = Alerte(prefs, suivi, natif: natif, accelerometre: () => const Stream<AccelerometerEvent>.empty());
  if (actif) suivi.simulerActif();
  final maj = MiseAJour(client: fauxGitHub(publie), numeroInstalle: 7, natif: natif);
  await maj.verifier();
  await tester.pumpWidget(AppliSuivi(suivi: suivi, alerte: alerte, maj: maj));
  await tester.pump();
}

Future<void> capture(WidgetTester tester, String nom) async {
  if (!captures) return;
  await expectLater(find.byType(AppliSuivi), matchesGoldenFile('captures/$nom.png'));
}

Future<void> fermer(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  alerte.dispose();
}

void main() {
  setUpAll(() async {
    if (!captures) return;
    // Sans vraie police, les textes des captures sont des rectangles
    final polices = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    Future<ByteData> lire(String n) async => ByteData.sublistView(await File('$polices/$n').readAsBytes());
    await (FontLoader('Roboto')
          ..addFont(lire('Roboto-Regular.ttf'))
          ..addFont(lire('Roboto-Bold.ttf')))
        .load();
    await (FontLoader('MaterialIcons')..addFont(lire('MaterialIcons-Regular.otf'))).load();
  });

  testWidgets('mise à jour proposée seulement si une version plus récente existe', (tester) async {
    await ouvrir(tester);
    expect(find.text('Mettre à jour'), findsNothing);
    await fermer(tester);

    await ouvrir(tester, publie: 8);
    await capture(tester, 'maj');
    await tester.tap(find.text('Mettre à jour'));
    expect(natif.liens.single, endsWith('/releases/latest/download/suivi-direct.apk'));
    await fermer(tester);
  });

  testWidgets('avant la sortie : les trois activités', (tester) async {
    await ouvrir(tester, hauteur: 4600);
    for (final nom in ['Rando avec les filles', 'Balade de Joline', 'Sortie vélo']) {
      expect(find.text(nom), findsOneWidget);
    }
    await tester.tap(find.text('Balade de Joline'));
    await tester.pump();
    expect(suivi.activite.code, 'joline');
    expect(find.text('Détecter les chutes (Balade de Joline)'), findsOneWidget);
    await capture(tester, 'avant');
    await tester.tap(find.text("Envoyer un SMS d'essai"));
    await tester.pumpAndSettle();
    expect(natif.envoyes, hasLength(1));
    await fermer(tester);
  });

  testWidgets('pendant la sortie : boutons et message', (tester) async {
    await ouvrir(tester, actif: true, hauteur: 2900);
    expect(find.text('Chute / SOS'), findsOneWidget);
    expect(find.text('Panne mécanique'), findsOneWidget);
    await capture(tester, 'sortie');
    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Pause au col');
    await tester.tap(find.text('Envoyer'));
    await tester.pump();
    expect(suivi.messages.single, ('texte', 'Pause au col'));
    await tester.pumpAndSettle();
    await fermer(tester);
  });

  testWidgets('alerte : compte à rebours, envoi tout seul, tout va bien', (tester) async {
    await ouvrir(tester, actif: true, hauteur: 2900);
    await tester.tap(find.text('Chute / SOS'));
    await tester.pump();
    expect(find.text('Annuler, tout va bien'), findsOneWidget);
    await capture(tester, 'compte');
    for (var i = 0; i < 11; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(suivi.alertes, ['chute']);
    expect(natif.envoyes.single, contains('ALERTE CHUTE'));
    expect(find.text('envoyé ✓'), findsOneWidget);
    await capture(tester, 'envoyee');
    await tester.tap(find.text('Appeler Julie'));
    expect(natif.appels, hasLength(1));
    await tester.tap(find.text("Tout va bien : terminer l'alerte"));
    await tester.pump();
    expect(suivi.terminees, 1);
    expect(find.text('Chute / SOS'), findsOneWidget);
    await fermer(tester);
  });
}
