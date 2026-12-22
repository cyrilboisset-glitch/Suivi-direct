# Suivi direct

Partager une sortie en direct (rando avec les filles, balade de Joline,
sortie vélo) avec la personne qui suit sur une carte : position et trace,
messages, photos et vidéos courtes à l'endroit où ils sont pris, et appel
à l'aide en cas de chute ou de panne.

> Il existe aussi **Vélo Coach** (dépôt Velo-coach), une appli d'entraînement
> séparée qui utilise la même page de suivi.

```
Appli Android (GPS en arrière-plan, écran éteint)
        │  une position toutes les 10 s
        ▼
Firebase, base temps réel (formule gratuite Spark, Belgique)
        │  flux en continu
        ▼
Page de suivi : https://cyrilboisset-glitch.github.io/Suivi-direct/?c=<lien>
```

## Mise en route (une seule fois)

1. **Règles de la base** : console Firebase → Realtime Database → onglet
   *Règles* → coller tout le contenu de [`database.rules.json`](database.rules.json)
   → *Publier*. **À refaire quand ce fichier change**, avant d'installer la
   nouvelle appli.
2. **Connexion anonyme** activée : Authentication → Mode de connexion →
   Anonyme.
3. **Page de suivi** : GitHub → Settings → Pages → *Deploy from a branch* →
   `main`, dossier **`/docs`**.
4. **Appli** : télécharger
   [suivi-direct.apk](https://github.com/cyrilboisset-glitch/Suivi-direct/releases/latest/download/suivi-direct.apk)
   sur le téléphone et l'installer (autoriser l'installation depuis le
   navigateur). Venant de la version 1 : **désinstaller d'abord** l'ancienne
   (elle était signée autrement), puis renvoyer le nouveau lien.
   Dans les réglages de l'appli : batterie → *Aucune restriction*, démarrage
   automatique activé.
5. Dans l'appli : saisir la **personne à prévenir**, toucher *Envoyer un SMS
   d'essai*. Si Android refuse : réglages de l'appli → menu ⋮ → *Autoriser les
   paramètres restreints*, puis Autorisations → SMS.
6. **Copier le lien** et l'envoyer. Le lien ne change pas d'une sortie à l'autre.

## Mettre à jour

L'appli vérifie au lancement s'il existe une version plus récente et affiche
**Mettre à jour** (bouton « Vérifier les mises à jour » en bas de l'écran).
Toucher ce bouton, puis *Ouvrir* le fichier téléchargé, puis *Mettre à jour*.
Le lien de suivi et les réglages sont gardés. Si les règles de la base ont
changé, les publier d'abord (étape 1).

## Pendant une sortie

Choisir l'activité, *Démarrer le suivi* au départ, *Arrêter le suivi* à
l'arrivée (arrêt automatique après 16 h sinon).

- **Message / Photo / Vidéo (10 s)** : apparaissent sur la trace, à l'endroit
  où l'on est. Ils restent jusqu'au départ suivant.
- **Chute / SOS** et **Panne / Besoin d'aide** : 10 s pour annuler, puis bandeau
  rouge sur la page et SMS avec la position.
- **Détection de chute** (activée pour le vélo) : choc puis immobilité → le
  téléphone sonne, 30 s pour annuler. Elle peut se tromper ou manquer une
  chute : ce n'est pas un appareil de secours.
- Sans réseau, tout attend et part dès que le réseau revient. La page affiche
  « Pas de signal depuis… » au-delà de 2 minutes sans nouvelle position.
- La page ne sonne que si elle est ouverte (et touchée une fois pour autoriser
  le son) : c'est le SMS qui prévient vraiment.

## Contenu

| Dossier | Rôle |
|---|---|
| `app/` | Appli Flutter (Android). Le dossier `android/` est généré à la compilation. |
| `docs/` | Page de suivi (GitHub Pages), Leaflet + OpenStreetMap |
| `database.rules.json` | Règles de sécurité de la base Firebase |
| `tests/` | Page (`node tests/test-page.cjs`) et règles (voir en tête de `test-regles.cjs`) |
| `.github/workflows/apk.yml` | Compilation de l'APK et publication dans *Releases* |
