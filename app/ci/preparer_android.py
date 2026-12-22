"""Complète le projet Android généré par `flutter create` (dans la CI).

- autorisations : internet, localisation, service de premier plan de type
  localisation (Android 14+), maintien éveillé, notifications, SMS, caméra,
  micro, vibreur ;
- nom affiché de l'appli ;
- code Android propre à l'appli (MainActivity.kt) ;
- signature avec la clé fixe du dépôt.
"""
from pathlib import Path
import re
import sys

CI = Path(__file__).resolve().parent
APP = CI.parent / 'android/app'
MANIFESTE = APP / 'src/main/AndroidManifest.xml'
GRADLE = APP / 'build.gradle.kts'
ACTIVITE = APP / 'src/main/kotlin/fr/cyril/suivi_direct/MainActivity.kt'

AUTORISATIONS = [
    'android.permission.INTERNET',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_LOCATION',
    'android.permission.WAKE_LOCK',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.SEND_SMS',
    'android.permission.CAMERA',
    'android.permission.RECORD_AUDIO',
    'android.permission.VIBRATE',
]
# Déclarés « facultatifs » : sinon Android les croit indispensables
MATERIELS = ['android.hardware.telephony', 'android.hardware.camera']

texte = MANIFESTE.read_text(encoding='utf-8')

ajout = ''.join(
    f'    <uses-permission android:name="{a}"/>\n'
    for a in AUTORISATIONS
    if f'android:name="{a}"' not in texte
) + ''.join(
    f'    <uses-feature android:name="{m}" android:required="false"/>\n'
    for m in MATERIELS
    if f'android:name="{m}"' not in texte
)
nouveau, n = re.subn(r'(<manifest\b[^>]*>\s*\n)', lambda m: m.group(1) + ajout, texte, count=1)
if n != 1:
    sys.exit('Balise <manifest> introuvable dans ' + str(MANIFESTE))

nouveau, n = re.subn(r'android:label="[^"]*"', 'android:label="Suivi direct"', nouveau, count=1)
if n != 1:
    sys.exit('android:label introuvable dans ' + str(MANIFESTE))

MANIFESTE.write_text(nouveau, encoding='utf-8')
print(nouveau)

# ---- Code Android ---------------------------------------------------------------
if not ACTIVITE.exists():
    sys.exit(f'{ACTIVITE} introuvable')
ACTIVITE.write_text((CI / 'MainActivity.kt').read_text(encoding='utf-8'), encoding='utf-8')

# ---- Signature ------------------------------------------------------------------
# Avec la clé fixe du dépôt (ci/debug.keystore). La copier dans ~/.android ne
# suffit pas : la version 1 a été signée avec une clé créée au hasard, et
# Android refuse alors d'installer la suivante par-dessus.


def remplacer(texte, motif, remplacement, quoi):
    nouveau, n = re.subn(motif, remplacement, texte, count=1)
    if n != 1:
        sys.exit(f'{quoi} introuvable dans {GRADLE}')
    return nouveau


g = GRADLE.read_text(encoding='utf-8')
if 'create("fixe")' not in g:
    g = remplacer(g, r'(\n\s*buildTypes\s*\{)', lambda m: '''
    signingConfigs {
        create("fixe") {
            storeFile = file("../../ci/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }''' + m.group(1), 'buildTypes')
    g = remplacer(g, r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
                  'signingConfig = signingConfigs.getByName("fixe")', 'signingConfig release')
    GRADLE.write_text(g, encoding='utf-8')
