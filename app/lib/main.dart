// Écran unique : gros bouton Démarrer / Arrêter, état du suivi, lien à
// envoyer, réglages utiles.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'suivi.dart';

const Color _fond = Color(0xFF0E1014);
const Color _surface = Color(0xFF171A20);
const Color _ligne = Color(0xFF2A2F39);
const Color _accent = Color(0xFFC8F031);
const Color _rouge = Color(0xFFFF6B7A);
const Color _orange = Color(0xFFF0A630);
const Color _texte2 = Color(0xFFA7AFBC);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(AppliSuivi(suivi: Suivi(prefs)));
}

class AppliSuivi extends StatelessWidget {
  const AppliSuivi({super.key, required this.suivi});

  final Suivi suivi;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Suivi direct',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _fond,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _accent,
          brightness: Brightness.dark,
          surface: _surface,
        ),
      ),
      home: EcranSuivi(suivi: suivi),
    );
  }
}

class EcranSuivi extends StatefulWidget {
  const EcranSuivi({super.key, required this.suivi});

  final Suivi suivi;

  @override
  State<EcranSuivi> createState() => _EcranSuiviState();
}

class _EcranSuiviState extends State<EcranSuivi> {
  Timer? _horloge;

  @override
  void initState() {
    super.initState();
    widget.suivi.addListener(_rafraichir);
    _horloge = Timer.periodic(const Duration(seconds: 1), (_) => _rafraichir());
  }

  @override
  void dispose() {
    widget.suivi.removeListener(_rafraichir);
    _horloge?.cancel();
    super.dispose();
  }

  void _rafraichir() {
    if (mounted) setState(() {});
  }

  Future<void> _copierLien() async {
    await Clipboard.setData(ClipboardData(text: widget.suivi.lienPage));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Lien copié : colle-le dans un SMS à ta femme.')),
    );
  }

  Future<void> _confirmerChangementDeLien() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Changer de lien ?'),
        content: const Text("L'ancien lien ne marchera plus. Il faudra envoyer le nouveau."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Changer')),
        ],
      ),
    );
    if (ok == true) await widget.suivi.changerDeLien();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.suivi;
    final actif = s.etat == EtatSuivi.actif;
    final demarrage = s.etat == EtatSuivi.demarrage;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            const Text('Suivi en direct', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            _CarteEtat(suivi: s),
            const SizedBox(height: 20),
            SizedBox(
              height: 72,
              child: FilledButton(
                onPressed: demarrage ? null : (actif ? () => s.arreter() : () => s.demarrer()),
                style: FilledButton.styleFrom(
                  backgroundColor: actif ? _rouge : _accent,
                  foregroundColor: _fond,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                child: Text(
                  demarrage ? 'Démarrage…' : (actif ? 'Arrêter le suivi' : 'Démarrer le suivi'),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            if (s.erreur != null) ...[
              const SizedBox(height: 12),
              Text(s.erreur!, style: const TextStyle(color: _orange)),
            ],
            if (s.info != null) ...[
              const SizedBox(height: 12),
              Text(s.info!, style: const TextStyle(color: _accent)),
            ],
            const SizedBox(height: 28),
            const _Titre('Lien à envoyer à ta femme'),
            SelectableText(s.lienPage, style: const TextStyle(color: _texte2)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _copierLien,
                icon: const Icon(Icons.copy),
                label: const Text('Copier le lien'),
              ),
            ),
            const Text(
              "Ce lien reste le même d'une sortie à l'autre : envoie-le une seule fois. "
              "Elle verra ta position dès que tu démarres le suivi.",
              style: TextStyle(color: _texte2),
            ),
            const SizedBox(height: 28),
            const _Titre('Pour que le suivi tienne écran éteint'),
            const Text(
              "Dans les réglages de l'appli : Économiseur de batterie → Aucune restriction, "
              "et active le démarrage automatique. Ne ferme pas l'appli depuis les applis récentes "
              'pendant une sortie.',
              style: TextStyle(color: _texte2),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => Geolocator.openAppSettings(),
                icon: const Icon(Icons.settings),
                label: const Text("Ouvrir les réglages de l'appli"),
              ),
            ),
            const SizedBox(height: 28),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: actif || demarrage ? null : _confirmerChangementDeLien,
                child: const Text("Changer de lien (l'ancien ne marchera plus)"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);

  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(texte, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      );
}

class _CarteEtat extends StatelessWidget {
  const _CarteEtat({required this.suivi});

  final Suivi suivi;

  String _duree(Duration d) {
    final min = d.inMinutes;
    return min < 60 ? '$min min' : '${min ~/ 60} h ${(min % 60).toString().padLeft(2, '0')}';
  }

  String _ilYA(DateTime t) {
    final s = DateTime.now().difference(t).inSeconds;
    if (s < 60) return 'il y a $s s';
    return 'il y a ${s ~/ 60} min';
  }

  @override
  Widget build(BuildContext context) {
    final s = suivi;
    final actif = s.etat == EtatSuivi.actif;
    final p = s.derniere;
    final couleur = actif ? _accent : _texte2;
    final titre = switch (s.etat) {
      EtatSuivi.actif => 'En direct',
      EtatSuivi.demarrage => 'Démarrage…',
      EtatSuivi.arrete => 'Arrêté',
    };

    final lignes = <(String, String)>[
      if (actif && s.debut != null) ('Depuis', _duree(DateTime.now().difference(s.debut!))),
      if (actif) ('Distance', '${(s.distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',')} km'),
      if (actif && p != null) ('Vitesse', '${(p.speed * 3.6).clamp(0, 199).round()} km/h'),
      if (actif && p != null) ('Précision GPS', '${p.accuracy.round()} m'),
      if (actif) ('Dernier envoi', s.dernierEnvoi == null ? 'en attente du GPS…' : _ilYA(s.dernierEnvoi!)),
      if (actif && s.pointsEnAttente > 1) ('Positions en attente', '${s.pointsEnAttente}'),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _ligne),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: couleur, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Text(titre, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: couleur)),
          ]),
          if (!actif)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Démarre le suivi au départ de ta sortie.', style: TextStyle(color: _texte2)),
            ),
          for (final (nom, valeur) in lignes)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(nom, style: const TextStyle(color: _texte2)),
                  Text(valeur, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
