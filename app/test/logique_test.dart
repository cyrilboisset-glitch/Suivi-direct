// Détection de chute, texte du SMS et déroulement d'une alerte, sans téléphone.
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:suivi_direct/activite.dart';
import 'package:suivi_direct/alerte.dart';
import 'package:suivi_direct/chute.dart';
import 'package:suivi_direct/maj.dart';

import 'faux.dart';

/// Rejoue des mesures à 10 par seconde pendant [secondes] ; renvoie true si
/// une chute a été présumée.
bool rejouer(DetecteurChute d, DateTime depuis, int secondes, double Function(int i) z, {double? vitesseMs}) {
  var chute = false;
  for (var i = 0; i < secondes * 10; i++) {
    final t = depuis.add(Duration(milliseconds: i * 100));
    chute = d.ajouter(t: t, x: 0, y: 0, z: z(i), vitesseMs: vitesseMs) || chute;
  }
  return chute;
}

void main() {
  final t0 = DateTime(2026, 5, 3, 14, 32);
  double immobile(int i) => 9.81;
  double enMouvement(int i) => i.isEven ? 6 : 15;

  group('détection de chute', () {
    test('choc puis immobilité', () {
      final d = DetecteurChute()..ajouter(t: t0, x: 0, y: 0, z: 60);
      expect(rejouer(d, t0.add(const Duration(milliseconds: 100)), 25, immobile, vitesseMs: 0), isTrue);
    });
    test('choc puis on continue (nid-de-poule)', () {
      final d = DetecteurChute()..ajouter(t: t0, x: 0, y: 0, z: 60);
      expect(rejouer(d, t0.add(const Duration(milliseconds: 100)), 25, enMouvement), isFalse);
    });
    test('choc, téléphone calme mais le GPS avance', () {
      final d = DetecteurChute()..ajouter(t: t0, x: 0, y: 0, z: 60);
      expect(rejouer(d, t0.add(const Duration(milliseconds: 100)), 25, immobile, vitesseMs: 6), isFalse);
    });
    test('pas de choc : rester immobile ne déclenche rien', () {
      expect(rejouer(DetecteurChute(), t0, 60, immobile, vitesseMs: 0), isFalse);
    });
    test('secousse trop faible', () {
      final d = DetecteurChute()..ajouter(t: t0, x: 0, y: 0, z: 30);
      expect(rejouer(d, t0.add(const Duration(milliseconds: 100)), 25, immobile), isFalse);
    });
  });

  group('mise à jour', () {
    Future<MiseAJour> verifiee(http.Client client, {int installe = 7}) async {
      final maj = MiseAJour(client: client, numeroInstalle: installe);
      await maj.verifier();
      return maj;
    }

    test('plus récente, identique, plus ancienne', () async {
      expect((await verifiee(fauxGitHub(8))).disponible, isTrue);
      expect((await verifiee(fauxGitHub(7))).disponible, isFalse);
      expect((await verifiee(fauxGitHub(6))).disponible, isFalse);
    });
    test('appli compilée à la main : rien n\'est proposé', () async {
      expect((await verifiee(fauxGitHub(8), installe: 0)).disponible, isFalse);
    });
    test('sans réseau ou réponse inattendue : rien, et on le dit', () async {
      final panne = MockClient((r) async => throw http.ClientException('pas de réseau'));
      final maj = MiseAJour(client: panne, numeroInstalle: 7);
      expect(await maj.verifier(forcee: true), contains('Impossible'));
      expect(maj.disponible, isFalse);
      final page = MockClient((r) async => http.Response('', 200));
      expect((await verifiee(page)).disponible, isFalse);
    });
  });

  group('SMS', () {
    String sms(TypeAlerte type, Activite a, {bool auto = false}) => texteSms(
        type: type,
        automatique: auto,
        activite: a,
        heure: t0,
        lienPage: 'https://cyrilboisset-glitch.github.io/Suivi-direct/?c=abcdefghijkmnopqrstuvwxy',
        la: 46.123456,
        lo: 4.5);

    test('contient la position et le lien', () {
      final s = sms(TypeAlerte.chute, Activite.velo, auto: true);
      expect(s, contains('ALERTE CHUTE (détection automatique) - sortie vélo, 14:32.'));
      expect(s, contains('https://maps.google.com/?q=46.12346,4.50000'));
      expect(s, contains('?c=abcdefghijkmnopqrstuvwxy'));
    });
    test('seulement des caractères des SMS courts (GSM 03.38)', () {
      const permis = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
          " \n.,:;!?'()-+=/&_%éèàùìò";
      for (final type in TypeAlerte.values) {
        for (final a in Activite.values) {
          final s = sms(type, a, auto: true);
          expect(s.split('').where((c) => !permis.contains(c)), isEmpty, reason: s);
          expect(s.length, lessThanOrEqualTo(2 * 153));
        }
      }
    });
  });

  group('alerte', () {
    late FauxNatif natif;
    late FauxSuivi suivi;
    late Alerte alerte;

    Future<void> preparer({bool smsAuto = true, bool permission = true, String numero = '+33600000000'}) async {
      SharedPreferences.setMockInitialValues({'contactNumero': numero, 'contactNom': 'Julie', 'smsAuto': smsAuto});
      final prefs = await SharedPreferences.getInstance();
      natif = FauxNatif()..permission = permission;
      suivi = FauxSuivi(prefs)..simulerActif();
      alerte = Alerte(prefs, suivi, natif: natif, accelerometre: () => const Stream<AccelerometerEvent>.empty());
    }

    test('SMS automatique après le compte à rebours, puis « tout va bien »', () async {
      await preparer();
      alerte.declencher(TypeAlerte.panne);
      expect(alerte.phase, PhaseAlerte.compteARebours);
      await alerte.envoyer();
      expect(suivi.alertes, ['panne']);
      expect(alerte.sms, EtatSms.envoye);
      expect(natif.envoyes.single, contains('panne'));
      await alerte.terminer();
      expect(suivi.terminees, 1);
      expect(natif.envoyes.last, contains('Tout va bien'));
      expect(alerte.phase, PhaseAlerte.aucune);
      alerte.dispose();
    });

    test('annulée à temps : rien ne part', () async {
      await preparer();
      alerte.declencher(TypeAlerte.chute, automatique: true);
      expect(natif.sonneries, 1);
      alerte.annuler();
      expect(suivi.alertes, isEmpty);
      expect(natif.envoyes, isEmpty);
      expect(natif.ouverts, isEmpty);
      alerte.dispose();
    });

    test('sans autorisation SMS : le SMS est préparé', () async {
      await preparer(permission: false);
      alerte.declencher(TypeAlerte.chute);
      await alerte.envoyer();
      expect(natif.envoyes, isEmpty);
      expect(natif.ouverts.single, contains('ALERTE CHUTE'));
      expect(alerte.sms, EtatSms.aFaire);
      alerte.dispose();
    });

    test('réseau absent : échec signalé', () async {
      await preparer();
      natif.echec = true;
      alerte.declencher(TypeAlerte.chute);
      await alerte.envoyer();
      expect(alerte.sms, EtatSms.echec);
      expect(alerte.erreur, contains('SMS non parti'));
      alerte.dispose();
    });

    test('sans numéro : seulement la page', () async {
      await preparer(numero: '');
      alerte.declencher(TypeAlerte.chute);
      await alerte.envoyer();
      expect(suivi.alertes, ['chute']);
      expect(alerte.sms, EtatSms.sansNumero);
      expect(natif.envoyes, isEmpty);
      alerte.dispose();
    });

  });
}
