// Test des règles de la base (database.rules.json) avec l'émulateur
// Firebase (Java 21 et firebase-tools 14). Depuis la racine du dépôt :
//   npx firebase-tools@14 emulators:exec --project suivi-direct \
//     --only database,auth "node tests/test-regles.cjs"
const BASE = 'http://127.0.0.1:9000';
const NS = 'ns=suivi-direct-default-rtdb';
const AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=essai';

const CANAL = 'Ab3dEf6hIj9kLm2nOp5qRs8t';
let echecs = 0;

async function inscrire() {
  const r = await fetch(AUTH, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"returnSecureToken":true}' });
  const j = await r.json();
  return { uid: j.localId, jeton: j.idToken };
}

async function requete(methode, chemin, corps, qui) {
  const auth = qui ? `&auth=${qui.jeton}` : '';
  const r = await fetch(`${BASE}/${chemin}.json?${NS}${auth}`, {
    method: methode,
    body: corps === undefined ? undefined : JSON.stringify(corps),
  });
  await r.text();
  return r.status;
}

async function verif(nom, attendu, methode, chemin, corps, qui) {
  const statut = await requete(methode, chemin, corps, qui);
  const ok = attendu === 'ok' ? statut === 200 : statut === 401 || statut === 400 || statut === 403;
  console.log(`${ok ? '✓' : '✗'} ${attendu === 'ok' ? 'autorisé' : 'refusé  '} : ${nom} (${statut})`);
  if (!ok) echecs++;
}

(async () => {
  const moi = await inscrire();
  const autre = await inscrire();
  const s = `suivis/${CANAL}`;
  const t = Date.now();
  const depart = { proprietaire: moi.uid, debut: t, maj: t, distanceM: 0 };
  const pos = { la: 46.0, lo: 4.5 };

  // Ancienne appli (Vélo Coach) : sans le champ « activite »
  await verif('départ sans activité (Vélo Coach)', 'ok', 'PUT', s, depart, moi);
  await verif('départ avec activité', 'ok', 'PUT', s, { ...depart, activite: 'joline' }, moi);
  await verif('activité inconnue', 'non', 'PUT', s, { ...depart, activite: 'ski' }, moi);
  await verif('position (multi-chemins)', 'ok', 'PATCH', s, { [`points/${t}`]: pos, dernier: { ...pos, t }, distanceM: 10, maj: t }, moi);
  await verif('message texte', 'ok', 'PATCH', s, { [`messages/${t + 1}`]: { type: 'texte', texte: 'Pause', ...pos } }, moi);
  await verif('message photo sans position', 'ok', 'PATCH', s, { [`messages/${t + 2}`]: { type: 'photo' } }, moi);
  await verif('message de type inconnu', 'non', 'PATCH', s, { [`messages/${t + 3}`]: { type: 'son' } }, moi);
  await verif('message trop long', 'non', 'PATCH', s, { [`messages/${t + 4}`]: { type: 'texte', texte: 'a'.repeat(501) } }, moi);
  await verif('alerte chute', 'ok', 'PATCH', s, { alerte: { type: 'chute', t, auto: true, ...pos } }, moi);
  await verif('alerte résolue', 'ok', 'PATCH', s, { alerte: { type: 'chute', t, auto: true, ...pos, fin: t + 60000 } }, moi);
  await verif('alerte sans heure', 'non', 'PATCH', s, { alerte: { type: 'panne' } }, moi);
  await verif("écriture par quelqu'un d'autre", 'non', 'PATCH', s, { maj: t }, autre);
  await verif('écriture sans connexion', 'non', 'PATCH', s, { maj: t }, null);
  await verif('lecture du suivi avec le lien', 'ok', 'GET', s, undefined, null);
  await verif('liste de tous les suivis', 'non', 'GET', 'suivis', undefined, null);

  const media = `medias/${CANAL}/${t + 2}`;
  const photo = { mime: 'image/jpeg', d: 'aGVsbG8=' };
  await verif('photo par le propriétaire', 'ok', 'PUT', media, photo, moi);
  await verif('vidéo de 3 Mo', 'ok', 'PUT', `medias/${CANAL}/${t + 5}`, { mime: 'video/mp4', d: 'A'.repeat(3_000_000) }, moi);
  await verif('média de plus de 10 millions de caractères', 'non', 'PUT', `medias/${CANAL}/${t + 6}`, { mime: 'video/mp4', d: 'A'.repeat(10_000_001) }, moi);
  await verif('média de type interdit', 'non', 'PUT', media, { mime: 'text/html', d: 'eA==' }, moi);
  await verif("photo par quelqu'un d'autre", 'non', 'PUT', media, photo, autre);
  await verif('média sur un canal sans suivi', 'non', 'PUT', `medias/${'z'.repeat(24)}/${t}`, photo, moi);
  await verif('lecture d’une photo avec le lien', 'ok', 'GET', media, undefined, null);
  await verif('liste des médias d’un canal', 'non', 'GET', `medias/${CANAL}`, undefined, null);
  await verif('liste de tous les médias', 'non', 'GET', 'medias', undefined, null);
  await verif("effacement des médias par quelqu'un d'autre", 'non', 'DELETE', `medias/${CANAL}`, undefined, autre);
  await verif('effacement des médias', 'ok', 'DELETE', `medias/${CANAL}`, undefined, moi);
  await verif('effacement du suivi', 'ok', 'DELETE', s, undefined, moi);

  console.log(`\n${echecs} échec(s)`);
  process.exit(echecs ? 1 : 0);
})();
