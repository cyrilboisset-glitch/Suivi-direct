// Prise de photo ou de vidéo courte, sans quitter l'appli (le suivi ne
// risque pas d'être coupé). Renvoie le contenu du fichier, ou null.
import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import 'config.dart';

class EcranCamera extends StatefulWidget {
  const EcranCamera({super.key, required this.video});

  final bool video;

  @override
  State<EcranCamera> createState() => _EcranCameraState();
}

class _EcranCameraState extends State<EcranCamera> {
  CameraController? _camera;
  String? _erreur;
  Timer? _chrono;
  int _secondes = 0;
  bool _occupe = false;
  bool _enregistre = false;

  @override
  void initState() {
    super.initState();
    _ouvrir();
  }

  Future<void> _ouvrir() async {
    try {
      final cameras = await availableCameras();
      final dos = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final camera = CameraController(
        dos,
        // Vidéo en 480p pour rester légère ; photo en 1080p
        widget.video ? ResolutionPreset.medium : ResolutionPreset.veryHigh,
        enableAudio: widget.video,
        fps: widget.video ? 24 : null,
        videoBitrate: widget.video ? debitVideoBitsParS : null,
      );
      await camera.initialize();
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
    } catch (e) {
      if (mounted) setState(() => _erreur = 'Caméra indisponible : $e');
    }
  }

  Future<void> _rendre(XFile fichier) async {
    final octets = await fichier.readAsBytes();
    try {
      await File(fichier.path).delete();
    } catch (_) {
      // Fichier temporaire : Android l'effacera
    }
    if (mounted) Navigator.pop(context, octets);
  }

  Future<void> _declencher() async {
    final camera = _camera;
    if (camera == null || _occupe) return;
    _occupe = true;
    try {
      if (!widget.video) {
        await _rendre(await camera.takePicture());
      } else if (!_enregistre) {
        await camera.startVideoRecording();
        setState(() {
          _enregistre = true;
          _secondes = 0;
        });
        _chrono = Timer.periodic(const Duration(seconds: 1), (_) {
          setState(() => _secondes++);
          if (_secondes >= dureeMaxVideo.inSeconds) _declencher();
        });
      } else {
        _chrono?.cancel();
        _enregistre = false;
        await _rendre(await camera.stopVideoRecording());
      }
    } catch (e) {
      if (mounted) setState(() => _erreur = 'Échec : $e');
    } finally {
      _occupe = false;
    }
  }

  @override
  void dispose() {
    _chrono?.cancel();
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(widget.video ? 'Vidéo (${dureeMaxVideo.inSeconds} s au plus)' : 'Photo'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _erreur != null
                    ? Padding(padding: const EdgeInsets.all(24), child: Text(_erreur!))
                    : camera == null
                        ? const CircularProgressIndicator()
                        : CameraPreview(camera),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  if (_enregistre)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('● $_secondes s', style: const TextStyle(color: Colors.redAccent, fontSize: 18)),
                    ),
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: FilledButton(
                      onPressed: camera == null ? null : _declencher,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                        backgroundColor: widget.video ? Colors.redAccent : Colors.white,
                        foregroundColor: widget.video ? Colors.white : Colors.black,
                      ),
                      child: Icon(
                        !widget.video ? Icons.photo_camera : (_enregistre ? Icons.stop : Icons.videocam),
                        size: 36,
                        semanticLabel: !widget.video
                            ? 'Prendre la photo'
                            : (_enregistre ? "Arrêter l'enregistrement" : 'Enregistrer'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
