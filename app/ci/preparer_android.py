"""Complète le projet Android généré par `flutter create` (dans la CI).

- autorisations : internet, localisation, service de premier plan de type
  localisation (Android 14+), maintien éveillé, notifications ;
- nom affiché de l'appli.
"""
from pathlib import Path
import re
import sys

MANIFESTE = Path(__file__).resolve().parent.parent / 'android/app/src/main/AndroidManifest.xml'

AUTORISATIONS = [
    'android.permission.INTERNET',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
    'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_LOCATION',
    'android.permission.WAKE_LOCK',
    'android.permission.POST_NOTIFICATIONS',
]

texte = MANIFESTE.read_text(encoding='utf-8')

ajout = ''.join(
    f'    <uses-permission android:name="{a}"/>\n'
    for a in AUTORISATIONS
    if f'android:name="{a}"' not in texte
)
nouveau, n = re.subn(r'(<manifest\b[^>]*>\s*\n)', lambda m: m.group(1) + ajout, texte, count=1)
if n != 1:
    sys.exit('Balise <manifest> introuvable dans ' + str(MANIFESTE))

nouveau, n = re.subn(r'android:label="[^"]*"', 'android:label="Suivi direct"', nouveau, count=1)
if n != 1:
    sys.exit('android:label introuvable dans ' + str(MANIFESTE))

MANIFESTE.write_text(nouveau, encoding='utf-8')
print(nouveau)
