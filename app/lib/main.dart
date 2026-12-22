// Avant la sortie : choix de l'activité, lien à envoyer, personne à
// prévenir. Pendant : état du suivi, messages / photos / vidéos, boutons
// d'aide. En cas d'alerte : compte à rebours puis suivi de l'alerte.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activite.dart';
import 'alerte.dart';
import 'config.dart';
import 'ecran_camera.dart';
import 'maj.dart';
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
  final suivi = Suivi(prefs);
  final maj = MiseAJour();
  unawaited(maj.verifier());
  runApp(AppliSuivi(suivi: suivi, alerte: Alerte(prefs, suivi), maj: maj));
}

ThemeData themeSuivi() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: _fond,
      colorScheme: ColorScheme.fromSeed(seedColor: _accent, brightness: Brightness.dark, surface: _surface),
    );

class AppliSuivi extends StatelessWidget {
  const AppliSuivi({super.key, required this.suivi, required this.alerte, required this.maj});

  final Suivi suivi;
  final Alerte alerte;
  final MiseAJour maj;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Suivi direct',
        debugShowCheckedModeBanner: false,
        theme: themeSuivi(),
        home: EcranSuivi(suivi: suivi, alerte: alerte, maj: maj),
      );
}

class EcranSuivi extends StatefulWidget {
  const EcranSuivi({super.key, required this.suivi, required this.alerte, required this.maj});

  final Suivi suivi;
  final Alerte alerte;
  final MiseAJour maj;

  @override
  State<EcranSuivi> createState() => _EcranSuiviState();
}

class _EcranSuiviState extends State<EcranSuivi> with WidgetsBindingObserver {
  Timer? _horloge;
  bool _enAlerte = false;

  Suivi get s => widget.suivi;
  Alerte get a => widget.alerte;

  @override
  void initState() {
    super.initState();
    s.addListener(_rafraichir);
    a.addListener(_rafraichir);
    widget.maj.addListener(_rafraichir);
    WidgetsBinding.instance.addObserver(this);
    _horloge = Timer.periodic(const Duration(seconds: 1), (_) => _rafraichir());
  }

  @override
  void dispose() {
    s.removeListener(_rafraichir);
    a.removeListener(_rafraichir);
    widget.maj.removeListener(_rafraichir);
    WidgetsBinding.instance.removeObserver(this);
    _horloge?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(widget.maj.verifier());
  }

  void _rafraichir() {
    if (!mounted) return;
    // Une alerte passe devant tout : appareil photo, message en cours…
    final enAlerte = a.phase != PhaseAlerte.aucune;
    if (enAlerte && !_enAlerte) Navigator.of(context).popUntil((r) => r.isFirst);
    _enAlerte = enAlerte;
    setState(() {});
  }

  void _message(String texte) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
  }

  Future<bool> _confirmer(String titre, String texte, String oui) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(titre),
          content: Text(texte),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(oui)),
          ],
        ),
      ) ??
      false;

  Future<void> _copierLien() async {
    await Clipboard.setData(ClipboardData(text: s.lienPage));
    if (mounted) _message('Lien copié : colle-le dans un SMS à ta femme.');
  }

  Future<void> _confirmerChangementDeLien() async {
    if (await _confirmer(
        'Changer de lien ?', "L'ancien lien ne marchera plus. Il faudra envoyer le nouveau.", 'Changer')) {
      await s.changerDeLien();
    }
  }

  Future<void> _confirmerArret() async {
    if (await _confirmer('Arrêter le suivi ?', 'La sortie sera marquée comme terminée.', 'Arrêter')) {
      await s.arreter();
    }
  }

  Future<void> _demarrer() async {
    await a.preparerDepart();
    await s.demarrer();
  }

  Future<void> _mettreAJour() async {
    try {
      await widget.maj.telecharger();
    } catch (e) {
      if (mounted) _message("Impossible d'ouvrir le navigateur : $e");
    }
  }

  Future<void> _verifierVersion() async {
    final resultat = await widget.maj.verifier(forcee: true);
    if (mounted) _message(resultat);
  }

  // ---- Messages, photos, vidéos -----------------------------------------------

  void _envoyer(String type, {String? texte, Uint8List? octets}) {
    final erreur = s.envoyerMessage(type, texte: texte, octets: octets);
    _message(erreur ?? (type == 'texte' ? 'Message envoyé.' : 'Envoi en cours…'));
  }

  Future<void> _ecrire() async {
    final texte = await showDialog<String>(context: context, builder: (_) => const _Redaction());
    if (mounted && texte != null && texte.trim().isNotEmpty) _envoyer('texte', texte: texte);
  }

  Future<void> _legender(String type, Uint8List octets) async {
    final legende = await showDialog<String>(
        context: context, builder: (_) => _Redaction(type: type, image: type == 'photo' ? octets : null));
    if (mounted && legende != null) _envoyer(type, texte: legende, octets: octets);
  }

  Future<Uint8List?> _camera({required bool video}) => Navigator.push<Uint8List>(
      context, MaterialPageRoute<Uint8List>(builder: (_) => EcranCamera(video: video)));

  Future<void> _photo() async {
    final galerie = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(ctx, false),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choisir dans la galerie'),
              onTap: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );
    if (galerie == null || !mounted) return;
    Uint8List? octets;
    try {
      if (galerie) {
        final f = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: largeurMaxPhotoPx,
          maxHeight: largeurMaxPhotoPx,
          imageQuality: qualitePhoto,
          requestFullMetadata: false,
        );
        octets = await f?.readAsBytes();
      } else {
        octets = await _camera(video: false);
      }
    } catch (e) {
      if (mounted) _message('Photo impossible : $e');
      return;
    }
    if (mounted && octets != null) await _legender('photo', octets);
  }

  Future<void> _video() async {
    final octets = await _camera(video: true);
    if (mounted && octets != null) await _legender('video', octets);
  }

  // ---- Écran -----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (a.phase != PhaseAlerte.aucune) return _EcranAlerte(alerte: a, suivi: s);
    final actif = s.etat == EtatSuivi.actif;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: actif ? _enSortie() : _avantSortie(),
        ),
      ),
    );
  }

  List<Widget> _messages() => [
        if (s.erreur != null) ...[
          const SizedBox(height: 12),
          Text(s.erreur!, style: const TextStyle(color: _orange)),
        ],
        if (a.erreur != null) ...[
          const SizedBox(height: 12),
          Text(a.erreur!, style: const TextStyle(color: _orange)),
        ],
        if (s.info != null) ...[
          const SizedBox(height: 12),
          Text(s.info!, style: const TextStyle(color: _accent)),
        ],
      ];

  List<Widget> _enSortie() {
    final activite = s.activite;
    return [
      Text('${activite.emoji}  ${activite.nom}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
      const SizedBox(height: 16),
      _CarteEtat(suivi: s),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(child: _GrosBouton(icone: Icons.chat_bubble, texte: 'Message', onTap: _ecrire)),
          const SizedBox(width: 10),
          Expanded(child: _GrosBouton(icone: Icons.photo_camera, texte: 'Photo', onTap: _photo)),
          const SizedBox(width: 10),
          Expanded(child: _GrosBouton(icone: Icons.videocam, texte: 'Vidéo', onTap: _video)),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        s.messagesEnAttente > 0
            ? '${s.messagesEnAttente} envoi(s) en attente'
            : (s.messagesEnvoyes > 0
                ? '${s.messagesEnvoyes} envoi(s) sur la carte'
                : 'Affichés sur la carte, là où tu es.'),
        style: const TextStyle(color: _texte2),
      ),
      ..._messages(),
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(
            child: _GrosBouton(
              icone: Icons.sos,
              texte: 'Chute / SOS',
              couleur: _rouge,
              onTap: () => a.declencher(TypeAlerte.chute),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _GrosBouton(
              icone: activite == Activite.velo ? Icons.build : Icons.pan_tool,
              texte: activite.nomPanne,
              couleur: _orange,
              onTap: () => a.declencher(TypeAlerte.panne),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        a.numero.isEmpty
            ? "Aucun numéro enregistré : une alerte ne s'affichera que sur la page de suivi."
            : 'Alerte : page de suivi + SMS à ${a.nom.isEmpty ? a.numero : a.nom}.',
        style: TextStyle(color: a.numero.isEmpty ? _orange : _texte2),
      ),
      if (a.numero.isNotEmpty && a.smsAutomatique && a.smsAutorise == false)
        const Text(
          "Android n'autorise pas les SMS : ils s'ouvriront prêts à envoyer, mais ne partiront pas tout seuls.",
          style: TextStyle(color: _orange),
        ),
      Text(
        a.surveille ? 'Détection de chute activée.' : 'Détection de chute coupée.',
        style: const TextStyle(color: _texte2),
      ),
      const SizedBox(height: 28),
      SizedBox(
        height: 56,
        child: OutlinedButton(
          onPressed: _confirmerArret,
          style: OutlinedButton.styleFrom(foregroundColor: _rouge, side: const BorderSide(color: _rouge)),
          child: const Text('Arrêter le suivi', style: TextStyle(fontSize: 18)),
        ),
      ),
      const SizedBox(height: 8),
      Center(child: TextButton(onPressed: _copierLien, child: const Text('Copier le lien'))),
    ];
  }

  List<Widget> _avantSortie() {
    final demarrage = s.etat == EtatSuivi.demarrage;
    return [
      const Text('Suivi en direct', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
      const SizedBox(height: 16),
      if (widget.maj.disponible) ...[
        _CarteMiseAJour(onTap: _mettreAJour),
        const SizedBox(height: 16),
      ],
      const _Titre('Que fais-tu ?'),
      for (final activite in Activite.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _ChoixActivite(
            activite: activite,
            choisie: s.activite == activite,
            onTap: () => s.activite = activite,
          ),
        ),
      const SizedBox(height: 8),
      SizedBox(
        height: 72,
        child: FilledButton(
          onPressed: demarrage ? null : _demarrer,
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: _fond,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          child: Text(demarrage ? 'Démarrage…' : 'Démarrer le suivi',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        ),
      ),
      ..._messages(),
      if (s.messagesEnAttente > 0) ...[
        const SizedBox(height: 12),
        Text("${s.messagesEnAttente} envoi(s) pas encore parti(s) : garde l'appli ouverte.",
            style: const TextStyle(color: _orange)),
      ],
      const SizedBox(height: 28),
      const _Titre('Lien à envoyer à ta femme'),
      SelectableText(s.lienPage, style: const TextStyle(color: _texte2)),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
            onPressed: _copierLien, icon: const Icon(Icons.copy), label: const Text('Copier le lien')),
      ),
      const Text(
        "Ce lien reste le même d'une sortie à l'autre : envoie-le une seule fois. "
        'Elle verra ta position dès que tu démarres le suivi. Les photos et vidéos restent '
        "jusqu'au départ suivant.",
        style: TextStyle(color: _texte2),
      ),
      const SizedBox(height: 28),
      _ReglagesAlerte(alerte: a, activite: s.activite),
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
          onPressed: demarrage ? null : _confirmerChangementDeLien,
          child: const Text("Changer de lien (l'ancien ne marchera plus)"),
        ),
      ),
      const SizedBox(height: 16),
      Center(
        child: Text(
          'Version $versionAppli${widget.maj.numeroInstalle > 0 ? ' (n° ${widget.maj.numeroInstalle})' : ''}',
          style: const TextStyle(color: _texte2, fontSize: 12),
        ),
      ),
      Center(child: TextButton(onPressed: _verifierVersion, child: const Text('Vérifier les mises à jour'))),
    ];
  }
}

// ==========================================================================
// Nouvelle version
// ==========================================================================

class _CarteMiseAJour extends StatelessWidget {
  const _CarteMiseAJour({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _accent, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Nouvelle version disponible', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text(
              'Le fichier se télécharge : touche « Ouvrir », puis « Mettre à jour ». '
              'Tes réglages et ton lien sont gardés.',
              style: TextStyle(color: _texte2),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onTap,
                icon: const Icon(Icons.system_update),
                label: const Text('Mettre à jour'),
              ),
            ),
          ],
        ),
      );
}

// ==========================================================================
// Personne à prévenir
// ==========================================================================

class _ReglagesAlerte extends StatefulWidget {
  const _ReglagesAlerte({required this.alerte, required this.activite});

  final Alerte alerte;
  final Activite activite;

  @override
  State<_ReglagesAlerte> createState() => _ReglagesAlerteState();
}

class _ReglagesAlerteState extends State<_ReglagesAlerte> {
  late final _nom = TextEditingController(text: widget.alerte.nom);
  late final _numero = TextEditingController(text: widget.alerte.numero);
  String? _resultat;

  Alerte get a => widget.alerte;

  Future<void> _garder() => a.enregistrerContact(nom: _nom.text, numero: _numero.text);

  Future<void> _essayer() async {
    FocusScope.of(context).unfocus();
    setState(() => _resultat = 'Envoi…');
    final resultat = await a.essayerSms();
    if (mounted) setState(() => _resultat = resultat);
  }

  @override
  void dispose() {
    _nom.dispose();
    _numero.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Titre('En cas de chute ou de panne'),
        const Text('Personne prévenue par SMS :', style: TextStyle(color: _texte2)),
        const SizedBox(height: 8),
        TextField(
          controller: _nom,
          onChanged: (_) => _garder(),
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Prénom', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _numero,
          onChanged: (_) => _garder(),
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Numéro de téléphone', border: OutlineInputBorder()),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: a.smsAutomatique,
          onChanged: (v) async {
            if (!await a.reglerSmsAutomatique(v) && mounted) {
              setState(() => _resultat = 'Android refuse les SMS : voir les explications ci-dessous.');
            }
          },
          title: const Text('Envoyer le SMS tout seul'),
          subtitle: const Text("Sinon, il s'ouvre prêt à envoyer.", style: TextStyle(color: _texte2)),
        ),
        OutlinedButton.icon(
          onPressed: _essayer,
          icon: const Icon(Icons.sms),
          label: const Text("Envoyer un SMS d'essai"),
        ),
        if (_resultat != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_resultat!, style: const TextStyle(color: _accent)),
          ),
        const SizedBox(height: 8),
        const Text(
          "Si Android refuse (appli installée hors Play Store) : réglages de l'appli → menu ⋮ en haut → "
          '« Autoriser les paramètres restreints », puis Autorisations → SMS → Autoriser.',
          style: TextStyle(color: _texte2, fontSize: 13),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: a.detection(widget.activite),
          onChanged: (v) => a.reglerDetection(widget.activite, v),
          title: Text('Détecter les chutes (${widget.activite.nom})'),
          subtitle: Text(
            'Choc puis immobilité : le téléphone sonne, tu as $compteAReboursChuteS s pour annuler.',
            style: const TextStyle(color: _texte2),
          ),
        ),
      ],
    );
  }
}

// ==========================================================================
// Alerte en cours
// ==========================================================================

class _EcranAlerte extends StatelessWidget {
  const _EcranAlerte({required this.alerte, required this.suivi});

  final Alerte alerte;
  final Suivi suivi;

  @override
  Widget build(BuildContext context) {
    final a = alerte;
    final compte = a.phase == PhaseAlerte.compteARebours;
    final qui = a.nom.isEmpty ? (a.numero.isEmpty ? 'ton contact' : a.numero) : a.nom;
    final titre = a.type == TypeAlerte.chute
        ? (a.automatique ? 'Chute détectée ?' : 'Chute / SOS')
        : suivi.activite.nomPanne;

    Widget bouton(String texte, VoidCallback onTap, {Color? fond, double hauteur = 56}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SizedBox(
            width: double.infinity,
            height: hauteur,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: fond ?? _surface,
                foregroundColor: fond == null ? Colors.white : _fond,
              ),
              child: Text(texte, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ),
        );

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF3A0D14),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(compte ? titre : 'Alerte envoyée',
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              if (compte) ...[
                Text('${a.secondesRestantes}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 110, fontWeight: FontWeight.w800)),
                Text(
                  a.numero.isEmpty
                      ? "Aucun numéro enregistré : seule la page de suivi sera prévenue."
                      : 'secondes avant de prévenir $qui.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                bouton('Annuler, tout va bien', a.annuler, fond: _accent, hauteur: 110),
                bouton('Prévenir maintenant', a.envoyer),
              ] else ...[
                const SizedBox(height: 20),
                _Ligne('Page de suivi', suivi.alerteEnAttente ? 'en attente du réseau…' : 'prévenue ✓'),
                _Ligne(
                  'SMS à $qui',
                  switch (a.sms) {
                    EtatSms.sansNumero => 'aucun numéro',
                    EtatSms.envoi => 'envoi…',
                    EtatSms.envoye => 'envoyé ✓',
                    EtatSms.echec => 'pas parti, nouvel essai dans 1 min',
                    EtatSms.aFaire => 'à envoyer toi-même',
                  },
                ),
                if (a.erreur != null) Text(a.erreur!, style: const TextStyle(color: _orange)),
                if (a.numero.isNotEmpty) ...[
                  bouton('Appeler $qui', a.appeler, fond: _accent, hauteur: 72),
                  bouton('Ouvrir le SMS', a.ouvrirSms),
                ],
                const SizedBox(height: 24),
                bouton('Tout va bien : terminer l\'alerte', a.terminer),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ==========================================================================
// Petits éléments
// ==========================================================================

/// Saisie d'un message, ou de la légende d'une photo / vidéo.
class _Redaction extends StatefulWidget {
  const _Redaction({this.type = 'texte', this.image});

  final String type;
  final Uint8List? image;

  @override
  State<_Redaction> createState() => _RedactionState();
}

class _RedactionState extends State<_Redaction> {
  final _texte = TextEditingController();

  @override
  void dispose() {
    _texte.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.type == 'texte';
    return AlertDialog(
      scrollable: true,
      title: Text(switch (widget.type) { 'photo' => 'Envoyer la photo', 'video' => 'Envoyer la vidéo', _ => 'Message' }),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.image != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Image.memory(widget.image!, height: 200, fit: BoxFit.contain),
            ),
          if (message)
            Wrap(
              spacing: 6,
              children: [
                for (final t in const ['Tout va bien 👍', 'Petite pause ☕', 'On rentre 🏠'])
                  ActionChip(label: Text(t), onPressed: () => Navigator.pop(context, t)),
              ],
            ),
          TextField(
            controller: _texte,
            autofocus: message,
            maxLength: longueurMaxMessage,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: message ? 'Ton message' : 'Légende (facultatif)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(context, _texte.text), child: const Text('Envoyer')),
      ],
    );
  }
}

class _GrosBouton extends StatelessWidget {
  const _GrosBouton({required this.icone, required this.texte, required this.onTap, this.couleur});

  final IconData icone;
  final String texte;
  final VoidCallback onTap;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 92,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: couleur ?? _surface,
            foregroundColor: couleur == null ? Colors.white : _fond,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            side: couleur == null ? const BorderSide(color: _ligne) : null,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icone, size: 30),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(texte, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
}

class _ChoixActivite extends StatelessWidget {
  const _ChoixActivite({required this.activite, required this.choisie, required this.onTap});

  final Activite activite;
  final bool choisie;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: choisie,
        button: true,
        child: Material(
          color: _surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: choisie ? _accent : _ligne, width: choisie ? 2 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Text(activite.emoji, style: const TextStyle(fontSize: 26)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(activite.nom, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
                  if (choisie) const Icon(Icons.check_circle, color: _accent),
                ],
              ),
            ),
          ),
        ),
      );
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.nom, this.valeur);

  final String nom;
  final String valeur;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(nom, style: const TextStyle(color: Colors.white70))),
            const SizedBox(width: 12),
            Flexible(
              child: Text(valeur,
                  textAlign: TextAlign.right, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);

  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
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
    final p = s.derniere;

    final lignes = <(String, String)>[
      if (s.debut != null) ('Depuis', _duree(DateTime.now().difference(s.debut!))),
      ('Distance', '${(s.distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',')} km'),
      if (p != null) ('Vitesse', '${(p.speed * 3.6).clamp(0, 199).round()} km/h'),
      if (p != null) ('Précision GPS', '${p.accuracy.round()} m'),
      ('Dernier envoi', s.dernierEnvoi == null ? 'en attente du GPS…' : _ilYA(s.dernierEnvoi!)),
      if (s.pointsEnAttente > 1) ('Positions en attente', '${s.pointsEnAttente}'),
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
            Container(width: 12, height: 12, decoration: const BoxDecoration(color: _accent, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            const Text('En direct', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _accent)),
          ]),
          for (final (nom, valeur) in lignes)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(child: Text(nom, style: const TextStyle(color: _texte2))),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(valeur,
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
