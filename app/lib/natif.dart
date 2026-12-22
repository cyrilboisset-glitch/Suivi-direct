// Ce que Flutter ne sait pas faire seul : SMS, appel, sonnerie d'alarme.
// Code Android correspondant : ci/MainActivity.kt.
import 'package:flutter/services.dart';

class Natif {
  const Natif();

  static const MethodChannel _canal = MethodChannel('suivi_direct/natif');

  Future<bool> aPermissionSms() async => await _canal.invokeMethod<bool>('aPermissionSms') ?? false;

  /// Affiche la demande d'autorisation d'Android (appli à l'écran).
  Future<bool> demanderPermissionSms() async =>
      await _canal.invokeMethod<bool>('demanderPermissionSms') ?? false;

  /// Envoie le SMS sans rien demander. Réussit seulement quand le réseau
  /// l'a pris en charge, sinon lève une [PlatformException].
  Future<void> envoyerSms(String numero, String texte) =>
      _canal.invokeMethod<void>('envoyerSms', {'numero': numero, 'texte': texte});

  /// Ouvre l'appli SMS avec le message prêt à envoyer.
  Future<void> ouvrirSms(String numero, String texte) =>
      _canal.invokeMethod<void>('ouvrirSms', {'numero': numero, 'texte': texte});

  /// Ouvre le téléphone avec le numéro composé.
  Future<void> appeler(String numero) => _canal.invokeMethod<void>('appeler', {'numero': numero});

  /// Ouvre une adresse dans le navigateur.
  Future<void> ouvrirLien(String url) => _canal.invokeMethod<void>('ouvrirLien', {'url': url});

  /// Sonnerie d'alarme et vibreur, jusqu'à [silence].
  Future<void> sonner() => _canal.invokeMethod<void>('sonner');

  Future<void> silence() => _canal.invokeMethod<void>('silence');

  /// L'appli ne s'affiche plus par-dessus l'écran verrouillé.
  Future<void> finAlerte() => _canal.invokeMethod<void>('finAlerte');
}
