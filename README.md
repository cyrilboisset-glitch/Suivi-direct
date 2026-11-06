# Suivi direct

Partager sa position en direct pendant une sortie vélo, pour être suivi
sur une carte depuis un autre téléphone.

> **L'appli Android a rejoint Vélo Coach** (dépôt Velo-coach, qui
> s'installe par-dessus et garde le même lien) :
> https://github.com/cyrilboisset-glitch/Velo-coach/releases/latest/download/velo-coach.apk
> Ce dépôt garde la page de suivi et les règles de la base.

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
   *Règles* → coller le contenu de [`database.rules.json`](database.rules.json)
   → *Publier*.
2. **Connexion anonyme** activée : Authentication → Mode de connexion →
   Anonyme.
3. **Page de suivi** : GitHub → Settings → Pages → *Deploy from a branch* →
   `main`, dossier **`/docs`**.
4. **Appli** : télécharger
   [suivi-direct.apk](https://github.com/cyrilboisset-glitch/Suivi-direct/releases/latest/download/suivi-direct.apk)
   sur le téléphone et l'installer (autoriser l'installation depuis le
   navigateur). Dans les réglages de l'appli : batterie → *Aucune
   restriction*, démarrage automatique activé.
5. Dans l'appli : **Copier le lien** et l'envoyer. Le lien ne change pas
   d'une sortie à l'autre.

## Pendant une sortie

*Démarrer le suivi* au départ, *Arrêter le suivi* à l'arrivée (arrêt
automatique après 16 h sinon). Sans réseau, les positions attendent et
partent dès que le réseau revient. La page affiche « Pas de signal
depuis… » au-delà de 2 minutes sans nouvelle position.

## Contenu

| Dossier | Rôle |
|---|---|
| `app/` | Appli Flutter (Android). Le dossier `android/` est généré à la compilation. |
| `docs/` | Page de suivi (GitHub Pages), Leaflet + OpenStreetMap |
| `database.rules.json` | Règles de sécurité de la base Firebase |
| `.github/workflows/apk.yml` | Compilation de l'APK et publication dans *Releases* |
