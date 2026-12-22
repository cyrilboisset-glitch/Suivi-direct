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

/// Numéro affiché dans l'appli : le même que `version:` dans pubspec.yaml.
const String versionAppli = '0.2.0';

// ---- Mise à jour -------------------------------------------------------------

/// Numéro de compilation, donné par la CI (0 si compilée à la main).
const int numeroBuild = int.fromEnvironment('NUMERO_BUILD');

const String urlDerniereVersion = 'https://github.com/cyrilboisset-glitch/Suivi-direct/releases/latest';
const String urlApk = '$urlDerniereVersion/download/suivi-direct.apk';

const Duration intervalleVerification = Duration(hours: 1);

// ---- Messages, photos, vidéos -----------------------------------------------

/// Photos de la galerie : réduites à cette largeur et cette qualité. [CHOIX]
const double largeurMaxPhotoPx = 1600;
const int qualitePhoto = 70;

/// Vidéos : durée et débit (environ 1,5 Mo pour 10 s). [CHOIX]
const Duration dureeMaxVideo = Duration(seconds: 10);
const int debitVideoBitsParS = 1200000;

/// La base refuse plus de 10 millions de caractères par fichier, et le
/// codage en texte (base64) prend 4 caractères pour 3 octets.
const int tailleMaxMediaOctets = 7000000;

/// Envoyer une vidéo avec un réseau faible peut être long. [CHOIX]
const Duration delaiEnvoiMedia = Duration(minutes: 3);

const int longueurMaxMessage = 300;

/// Nouvel essai tant que quelque chose reste à envoyer. [CHOIX]
const Duration intervalleReessai = Duration(seconds: 15);

// ---- Alertes ----------------------------------------------------------------

/// Temps pour annuler après avoir appuyé sur un bouton d'aide. [CHOIX]
const int compteAReboursBoutonS = 10;

/// Temps pour annuler après une chute détectée (le téléphone sonne). [CHOIX]
const int compteAReboursChuteS = 30;

/// SMS automatique pas parti (pas de réseau) : nouveaux essais. [CHOIX]
const Duration delaiReessaiSms = Duration(minutes: 1);
const int essaisSmsMax = 30;

// ---- Détection de chute (valeurs à ajuster après essais) [CHOIX] ------------

/// Choc : accélération au-delà d'environ 4 g.
const double seuilChocMs2 = 39;

/// Temps laissé après le choc (rebonds, glissade) avant de regarder.
const Duration attenteApresChoc = Duration(seconds: 5);

/// Ensuite, durée pendant laquelle le téléphone doit rester immobile.
const Duration dureeImmobilite = Duration(seconds: 15);

/// Immobile : l'accélération varie peu et le GPS n'avance pas.
const double ecartMaxImmobileMs2 = 1.5;
const double vitesseMaxImmobileMs = 1.5;
