# CLAUDE.md — Suivi direct

Contexte pour reprendre le projet. Tout le projet est en français.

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
  dernier        { la, lo, t, v (m/s), p (précision m), al (altitude m) }
  points/<t>     { la, lo }  (t = horodatage ms, 13 chiffres)
```

Règles : `database.rules.json` (à coller à la main dans la console : pas
d'outil Firebase connecté depuis Claude). Lecture publique d'un canal
seulement si on connaît son identifiant ; liste des canaux impossible.

## Réglages [CHOIX] (app/lib/config.dart)

GPS toutes les 10 s ; positions > 50 m de précision ignorées ; arrêt auto
après 16 h ; page : « pas de signal » après 2 min.

## État

- Page de suivi : testée (navigateur à la taille d'un téléphone, flux
  simulé : en direct, signal perdu, terminé, vide, lien invalide, lien
  incomplet).
- Appli : écrite, **non testée sur téléphone**. Ni Flutter ni Firebase ne
  sont joignables depuis l'environnement de Claude : compilation et
  essais se font via GitHub et le téléphone de Cyril.
- Règles : non testées (pas d'émulateur Firebase disponible).

## Méthode de travail (demandée par Cyril)

Étape par étape, montrer chaque étape. Réponses directes et pratiques.
Vérifier les chiffres et termes techniques avant de les affirmer.

## Règles du code

Identifiants et commentaires en français (sans accents dans les
identifiants), textes affichés en français correct, unités dans les noms
(`distanceM`, `dureeMaxSuivi`). Valeurs choisies par Claude marquées
`[CHOIX]`.
