// Réglages de l'appli. Les identifiants Firebase ne sont pas secrets :
// la protection vient des règles de la base (database.rules.json).

const String cleApiFirebase = 'AIzaSyAPDgdivR6nvrRCnaRWiLNGF3pj4IMrPSA';
const String urlBase = 'https://suivi-direct-default-rtdb.europe-west1.firebasedatabase.app';
const String urlPageSuivi = 'https://cyrilboisset-glitch.github.io/Suivi-direct/';

/// Une position demandée au GPS toutes les 10 s. [CHOIX]
const Duration intervalleGps = Duration(seconds: 10);

/// Arrêt automatique si on oublie d'arrêter le suivi. [CHOIX]
const Duration dureeMaxSuivi = Duration(hours: 16);

/// Positions moins précises que ça : ignorées. [CHOIX]
const double precisionMaxM = 50;

/// Délai maximum d'une requête réseau.
const Duration delaiReseau = Duration(seconds: 20);
