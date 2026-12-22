# CLAUDE.md — Suivi direct

Contexte pour reprendre le projet. Tout le projet est en français.

## Deux applis, une page (22 déc. 2026)

Le 6 nov. l'appli avait été reprise dans **Vélo Coach** (dépôt
`Velo-coach`), qui s'installe finalement À CÔTÉ de Suivi direct. Le 22 déc.
Cyril a choisi d'ajouter les nouveautés à **Suivi direct** : le dossier
`app/` d'ici est de nouveau vivant. Ce dépôt garde aussi la page de suivi
(`docs/`) et les règles de la base, **utilisées par les deux applis** : ne
pas casser ce que Vélo Coach écrit (testé dans `tests/test-regles.cjs`).

## Version 0.2.0 (22 déc. 2026)

Choix de Cyril (questions à choix) :
- trois activités : « Rando avec les filles », « Balade de Joline »,
  « Sortie vélo » ;
- messages, photos **et** vidéos, placés sur la trace ;
- alerte par les trois moyens : SMS automatique, SMS prérempli, page ;
- boutons d'aide **et** détection automatique de chute.

Choix de Claude `[CHOIX]` : vidéos de 10 s en 480p (sans nouveau compte ni
carte bancaire), détection de chute activée seulement pour le vélo, comptes
à rebours de 10 s (bouton) et 30 s (chute), seuils dans
`app/lib/config.dart` (**jamais essayés en vrai**).

Stockage : fichiers en base64 dans `medias/<canal>/<t>` (Firebase Storage
exige la formule Blaze ; limite de 10 Mo par chaîne, 1 Go en tout sur
Spark). La page ne les télécharge qu'à l'ouverture. Effacés au départ
suivant.

**La version 1 (`apk-1`) était signée avec une clé au hasard** (copier la
clé dans `~/.android` ne suffisait pas) : pour passer à la 0.2.0, il faut
désinstaller puis installer, et le lien change. Depuis, `preparer_android.py`
branche la clé fixe dans Gradle et la CI la vérifie.

**Mises à jour** (demande de Cyril : « facilement mise à jour ») : chaque
push sur `main` qui touche `app/` publie `apk-<n>`, n = numéro de
compilation, utilisé aussi comme version Android (`--build-number` et
`NUMERO_BUILD`). L'appli (`maj.dart`) compare avec la redirection de
`releases/latest` et propose de télécharger. **Ne pas renommer
`.github/workflows/apk.yml`** (la numérotation repartirait de 1, et Android
refuserait l'installation). APK en arm64 seulement (Xiaomi 14T).
La clé de signature est dans un dépôt public : maintenant que l'appli peut
envoyer des SMS, ne l'installer que depuis ces « Releases ».

Code : `alerte.dart`, `chute.dart`, `activite.dart`, `ecran_camera.dart`,
`maj.dart`, `natif.dart` + `ci/MainActivity.kt` (SMS, appel, sonnerie,
navigateur).

Tests (tous passés le 22 déc.) :
- `flutter test` dans `app/` (logique, écrans ; `CAPTURES=1 … --update-goldens`
  pour des captures) ;
- `node tests/test-page.cjs` ;
- règles et envoi de bout en bout avec l'émulateur Firebase (voir en tête de
  `tests/test-regles.cjs` et `app/test/emulateur_test.dart`).

Dans l'environnement de Claude, Flutter **et** le kit Android s'installent
(`storage.googleapis.com`, `dl.google.com`) : l'APK se compile sur place.
Maven Central répondait 429 (ici et sur GitHub) : `app/ci/miroir.gradle`,
copié dans `~/.gradle/init.d`, passe par le miroir de Google. La CI compile
aussi les branches `ccr-**` sans publier ; seule `main` publie.

## Projet

Suivi en direct (live tracking) des sorties vélo de Cyril, pour que sa
femme le suive sur une carte. Petite appli à part, décidée le 3 nov.
2026 ; à fusionner plus tard dans **Vélo Coach** (dépôt `Velo-coach`,
Flutter, qui prévoit GPS + fonctionnement écran éteint).
Téléphone **Xiaomi 14T (Android, HyperOS)**, PC Windows.

## Choix techniques

- **Pourquoi une appli Android et pas une page web** : une page web peut
  perdre le GPS écran éteint (Chrome). L'appli utilise `geolocator` avec
  un service de premier plan (notification), `enableWakeLock`.
- **Firebase Realtime Database**, formule gratuite Spark, projet
  `suivi-direct`, emplacement **europe-west1** (non modifiable).
  Choisie pour : gratuite sans carte bancaire, temps réel natif. Une
  sortie de 4 h ≈ 1 440 écritures (quotas Spark très au-dessus).
  Supabase écarté (projet gratuit mis en pause après 7 jours sans
  activité), Cloudflare KV écarté (1 000 écritures/jour).
- **Sans SDK Firebase** : l'appli parle à Firebase en REST (connexion
  anonyme Identity Toolkit + jeton renouvelé, écritures PUT/PATCH) ; la
  page lit le flux REST avec `EventSource`. Moins de dépendances, moins
  de risques de compilation.
- **Lien permanent** : un « canal » de 24 caractères aléatoires, gardé
  dans l'appli. Page : `https://cyrilboisset-glitch.github.io/Suivi-direct/?c=<canal>`.
  Chaque démarrage remplace le suivi précédent (PUT). Bouton « Changer
  de lien » : nouveau canal, l'ancien est effacé.
- **Compilation** : GitHub Actions (`.github/workflows/apk.yml`) fait
  `flutter create` (le dossier `android/` n'est pas versionné), complète
  le manifeste (`app/ci/preparer_android.py`), compile, publie l'APK
  dans une *Release* (`releases/latest/download/suivi-direct.apk`).
  En cas d'échec, la fin des journaux est publiée en annotation, lisible
  via l'API GitHub sans connexion (`/repos/.../check-runs/<id>/annotations`).
- **Clé de signature fixe** `app/ci/debug.keystore` (clé de type
  « debug », mots de passe `android`) : les nouvelles versions
  s'installent par-dessus l'ancienne. Publique, sans enjeu (appli
  installée à la main sur un seul téléphone).

## Données (Realtime Database)

```
suivis/<canal>/
  proprietaire   uid anonyme du téléphone (seul autorisé à écrire)
  debut, fin     ms depuis 1970 (fin absente = en cours)
  maj            ms, dernière écriture
  distanceM      distance cumulée (filtre anti-bruit à l'arrêt)
  activite       velo | rando | joline (absent : Vélo Coach)
  messages/<t>   { type: texte|photo|video, texte?, la?, lo? }
  alerte         { type: chute|panne, t, auto, la?, lo?, fin? }
  dernier        { la, lo, t, v (m/s), p (précision m), al (altitude m) }
  points/<t>     { la, lo }  (t = horodatage ms, 13 chiffres)
medias/<canal>/<t>  { mime, d (base64) }  (même t que le message)
```

Règles : `database.rules.json` (à coller à la main dans la console : pas
d'outil Firebase connecté depuis Claude). Lecture publique d'un canal
seulement si on connaît son identifiant ; liste des canaux impossible.

## Réglages [CHOIX] (app/lib/config.dart)

GPS toutes les 10 s ; positions > 50 m de précision ignorées ; arrêt auto
après 16 h ; page : « pas de signal » après 2 min.

## État au 3 nov. 2026 (fin de la première session)

- **Appli : version 1 compilée avec succès** par GitHub Actions (toutes
  les étapes vertes, y compris `flutter analyze`), publiée en *Release*
  `apk-1` (APK de 50,9 Mo). Lien de téléchargement stable :
  https://github.com/cyrilboisset-glitch/Suivi-direct/releases/latest/download/suivi-direct.apk
- **Pas encore essayée sur le téléphone.** Cyril était en train de
  l'installer. Étapes qu'on lui a données : télécharger l'APK dans Chrome,
  autoriser l'installation depuis Chrome, « Installer quand même » si
  Play Protect avertit ; dans les réglages de l'appli : batterie → Aucune
  restriction, démarrage automatique, notifications autorisées ; premier
  essai chez lui : Démarrer → autoriser la position exacte → Copier le
  lien → l'ouvrir sur son PC → la page doit afficher « En direct ».
- **À confirmer avec Cyril** (réglages qu'il devait faire, non vérifiés) :
  1. règles collées et publiées dans la console Firebase (onglet Règles) ;
  2. connexion **Anonyme** activée (Sécurité → Authentication → Mode de
     connexion) — sinon l'appli affiche « Connexion à Firebase refusée » ;
  3. GitHub Pages réglé sur `main` + dossier **`/docs`** — sinon la page
     ne s'affiche pas.
- Page de suivi : testée (`node tests/test-page.cjs`, flux simulé : en
  direct, signal perdu, terminé, vide, lien invalide, lien incomplet).
- Règles : non testées (pas d'émulateur Firebase joignable).
- Ni Flutter ni Firebase ne sont joignables depuis l'environnement de
  Claude (seuls npm, pip et GitHub le sont) : on compile via GitHub
  Actions et on suit le résultat par l'API GitHub publique
  (`/repos/cyrilboisset-glitch/Suivi-direct/actions/runs`, sans
  connexion, 60 requêtes/heure ; en cas d'échec, lire les annotations
  du check-run).

## Prochaines étapes

1. Publier les nouvelles règles dans la console Firebase.
2. Désinstaller la version 1, installer la 0.2.0, renvoyer le lien.
3. Essais sur le téléphone : SMS d'essai, photo, vidéo, bouton d'aide,
   alerte écran éteint (HyperOS peut bloquer le SMS ou les capteurs),
   détection de chute (poser le téléphone brusquement sur un coussin), et
   fausses alertes sur chemins cahoteux.

## Méthode de travail (demandée par Cyril)

Étape par étape, montrer chaque étape. Réponses directes et pratiques.
Vérifier les chiffres et termes techniques avant de les affirmer.

## Règles du code

Identifiants et commentaires en français (sans accents dans les
identifiants), textes affichés en français correct, unités dans les noms
(`distanceM`, `dureeMaxSuivi`). Valeurs choisies par Claude marquées
`[CHOIX]`.

Avant de dire que c'est fait : `node tests/test-page.cjs` (page) et une
compilation GitHub Actions verte (appli). Changer `version:` dans
`app/pubspec.yaml` à chaque nouvelle version de l'appli.

Projet voisin : **New-strava** (« Mes sorties », remplacement de Strava
à partir des sorties du compteur iGPSport BiNavi), dépôt séparé.
