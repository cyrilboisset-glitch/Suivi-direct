// Page de suivi en direct : lit en continu /suivis/<canal> dans la base
// Firebase (flux REST « EventSource », sans bibliothèque Firebase) et
// affiche la position, la trace et les chiffres de la sortie, les messages,
// photos et vidéos à l'endroit où ils ont été envoyés, et les alertes.

const BASE = 'https://suivi-direct-default-rtdb.europe-west1.firebasedatabase.app';
const SIGNAL_FAIBLE_MS = 2 * 60 * 1000; // au-delà : « dernier point il y a… »

// Mêmes codes que l'appli (app/lib/activite.dart)
const ACTIVITES = {
  rando: { nom: 'Rando avec les filles', emoji: '🥾' },
  joline: { nom: 'Balade de Joline', emoji: '🚶' },
  velo: { nom: 'Sortie vélo', emoji: '🚴' },
};
const MESSAGES = {
  texte: { nom: 'Message', emoji: '💬' },
  photo: { nom: 'Photo', emoji: '📷', mime: 'image/jpeg', extension: 'jpg' },
  video: { nom: 'Vidéo', emoji: '🎥', mime: 'video/mp4', extension: 'mp4' },
};

const $ = (id) => document.getElementById(id);
const canal = new URLSearchParams(location.search).get('c');

let etat; // contenu du nœud /suivis/<canal> (undefined = pas encore reçu)
let carte;
let trace;
let marqueur;
let marqueurDepart;
let suivre = true;
let debutAffiche = null;
let activiteMarqueur;
let marqueurAlerte;
const marqueursMessages = new Map(); // identifiant -> marqueur
const medias = new Map(); // identifiant -> adresse locale du fichier chargé
let messagesConnus = null; // null : pas encore de données reçues
let debutMessages;
let ficheOuverte = null;
let alerteVue = null; // heure de l'alerte dont le son a été coupé
let alerteFermee = null; // heure de l'alerte terminée dont le bandeau a été fermé
let son = null; // contexte audio, créé au premier appui
let sonnerie = null;

// ---- Formats ---------------------------------------------------------------

const fmtHeure = new Intl.DateTimeFormat('fr-FR', { hour: '2-digit', minute: '2-digit' });
const nombre = (v, dec = 0) => v.toLocaleString('fr-FR', { minimumFractionDigits: dec, maximumFractionDigits: dec });

function duree(ms) {
  const min = Math.max(0, Math.floor(ms / 60000));
  const h = Math.floor(min / 60);
  return h ? `${h} h ${String(min % 60).padStart(2, '0')}` : `${min} min`;
}

function ilYA(ms) {
  const s = Math.max(0, Math.round(ms / 1000));
  if (s < 60) return `il y a ${s} s`;
  const min = Math.round(s / 60);
  if (min < 60) return `il y a ${min} min`;
  return `il y a ${duree(ms)}`;
}

// ---- Flux Firebase -----------------------------------------------------------

// Pose `valeur` au chemin « a/b/c » dans l'objet `racine` (null = suppression).
function poser(racine, chemin, valeur) {
  const morceaux = chemin.split('/').filter(Boolean);
  if (!morceaux.length) return valeur ?? null;
  const r = racine && typeof racine === 'object' ? racine : {};
  let n = r;
  for (const m of morceaux.slice(0, -1)) {
    if (!n[m] || typeof n[m] !== 'object') n[m] = {};
    n = n[m];
  }
  const fin = morceaux[morceaux.length - 1];
  if (valeur === null || valeur === undefined) delete n[fin];
  else n[fin] = valeur;
  return r;
}

function ecouter() {
  const source = new EventSource(`${BASE}/suivis/${encodeURIComponent(canal)}.json`);
  source.addEventListener('put', (e) => {
    const { path, data } = JSON.parse(e.data);
    etat = poser(etat, path, data);
    afficher();
  });
  source.addEventListener('patch', (e) => {
    const { path, data } = JSON.parse(e.data);
    for (const [cle, valeur] of Object.entries(data ?? {})) {
      etat = poser(etat, `${path.replace(/\/$/, '')}/${cle}`, valeur);
    }
    afficher();
  });
  source.addEventListener('cancel', () => {
    source.close();
    afficherErreur("Ce lien de suivi n'est plus valide.");
  });
  source.addEventListener('auth_revoked', () => source.close());
  source.onerror = () => {
    if (etat === undefined) statut('erreur', 'Reconnexion…');
  };
}

function afficher() {
  majAlerte();
  majCarte();
  majMessages();
  majTextes();
}

// ---- Messages, photos, vidéos ----------------------------------------------------

function messagesTries() {
  return Object.entries(etat?.messages ?? {})
    .filter(([, m]) => m && Object.hasOwn(MESSAGES, m.type))
    .sort(([a], [b]) => Number(a) - Number(b));
}

function majMessages() {
  // Nouvelle sortie : on oublie les messages de la précédente
  const debut = etat?.debut ?? null;
  if (debut !== debutMessages) {
    if (debutMessages !== undefined) {
      messagesConnus = new Set();
      medias.forEach((adresse) => URL.revokeObjectURL(adresse));
      medias.clear();
      marqueursMessages.forEach((m) => m.remove());
      marqueursMessages.clear();
      $('fiche').close();
      $('nouveau').hidden = true;
    }
    debutMessages = debut;
  }

  const messages = messagesTries();
  $('btn-messages').hidden = messages.length === 0;
  $('nb-messages').textContent = messages.length;

  for (const [cle, m] of messages) {
    if (!carte || marqueursMessages.has(cle) || typeof m.la !== 'number' || typeof m.lo !== 'number') continue;
    const type = MESSAGES[m.type];
    const icone = L.divIcon({ className: '', html: `<div class="marqueur-message">${type.emoji}</div>`, iconSize: [36, 36], iconAnchor: [18, 44] });
    const marque = L.marker([m.la, m.lo], { icon: icone, title: `${type.nom} à ${fmtHeure.format(Number(cle))}`, zIndexOffset: 500 }).addTo(carte);
    marque.on('click', () => ouvrirMessage(cle));
    marqueursMessages.set(cle, marque);
  }

  // Signaler les messages arrivés depuis l'ouverture de la page
  if (messagesConnus === null) {
    messagesConnus = new Set(messages.map(([cle]) => cle));
    return;
  }
  for (const [cle, m] of messages) {
    if (messagesConnus.has(cle)) continue;
    messagesConnus.add(cle);
    const bouton = $('nouveau');
    bouton.textContent = `${MESSAGES[m.type].emoji} Nouveau : ${m.texte || MESSAGES[m.type].nom}`;
    bouton.hidden = false;
    bouton.onclick = () => { bouton.hidden = true; ouvrirMessage(cle); };
  }
}

function ouvrirListe() {
  const lignes = messagesTries().reverse().map(([cle, m]) => {
    const bouton = document.createElement('button');
    bouton.type = 'button';
    bouton.textContent = `${MESSAGES[m.type].emoji} ${fmtHeure.format(Number(cle))} — ${m.texte || MESSAGES[m.type].nom}`;
    bouton.addEventListener('click', () => { $('liste').close(); ouvrirMessage(cle); });
    const ligne = document.createElement('li');
    ligne.append(bouton);
    return ligne;
  });
  $('liste-messages').replaceChildren(...lignes);
  $('liste').showModal();
}

// Le fichier n'est téléchargé que si on l'ouvre.
async function chargerMedia(cle, type) {
  if (medias.has(cle)) return medias.get(cle);
  const reponse = await fetch(`${BASE}/medias/${encodeURIComponent(canal)}/${encodeURIComponent(cle)}.json`);
  if (!reponse.ok) throw new Error(`réponse ${reponse.status}`);
  const contenu = await reponse.json();
  const octets = Uint8Array.from(atob(contenu.d), (c) => c.charCodeAt(0));
  const adresse = URL.createObjectURL(new Blob([octets], { type: MESSAGES[type].mime }));
  medias.set(cle, adresse);
  return adresse;
}

async function ouvrirMessage(cle) {
  const m = etat?.messages?.[cle];
  if (!m) return;
  const type = MESSAGES[m.type];
  ficheOuverte = cle;
  $('fiche-titre').textContent = `${type.nom} à ${fmtHeure.format(Number(cle))}`;
  $('fiche-texte').textContent = m.texte ?? '';
  $('fiche-telecharger').hidden = true;
  $('fiche-media').replaceChildren();
  if (!$('fiche').open) $('fiche').showModal();
  if (m.type === 'texte') return;

  $('fiche-media').textContent = 'Chargement…';
  try {
    const adresse = await chargerMedia(cle, m.type);
    if (ficheOuverte !== cle) return;
    const element = document.createElement(m.type === 'photo' ? 'img' : 'video');
    element.src = adresse;
    if (m.type === 'photo') element.alt = m.texte || 'Photo';
    else { element.controls = true; element.playsInline = true; }
    $('fiche-media').replaceChildren(element);
    const lien = $('fiche-telecharger');
    lien.href = adresse;
    lien.download = `sortie-${cle}.${type.extension}`;
    lien.hidden = false;
  } catch {
    if (ficheOuverte === cle) $('fiche-media').textContent = 'Fichier indisponible pour le moment.';
  }
}

// ---- Alerte -----------------------------------------------------------------------

function positionAlerte() {
  const d = etat?.dernier ?? etat?.alerte;
  return d && typeof d.la === 'number' && typeof d.lo === 'number' ? [d.la, d.lo] : null;
}

function majAlerte() {
  const a = etat?.alerte;
  const active = Boolean(a) && typeof a.fin !== 'number';
  const masquee = !a || (!active && alerteFermee === a.t);
  $('alerte').hidden = masquee;
  document.title = active ? '🆘 ALERTE — Suivi en direct' : 'Suivi en direct';

  if (carte && active && typeof a.la === 'number') {
    if (!marqueurAlerte) {
      marqueurAlerte = L.marker([a.la, a.lo], { icon: L.divIcon({ className: '', html: '<div class="marqueur-alerte">!</div>', iconSize: [30, 30] }), interactive: false, zIndexOffset: 1200 }).addTo(carte);
    } else marqueurAlerte.setLatLng([a.la, a.lo]);
  } else if (marqueurAlerte) { marqueurAlerte.remove(); marqueurAlerte = null; }

  if (active && alerteVue !== a.t) demarrerSonnerie();
  else arreterSonnerie();
  if (masquee) return;

  $('alerte').classList.toggle('finie', !active);
  const panne = !etat.activite || etat.activite === 'velo' ? '🔧 Panne mécanique' : "✋ Besoin d'aide";
  $('alerte-titre').textContent = !active ? '✅ Tout va bien'
    : a.type === 'chute' ? (a.auto ? '🆘 Chute détectée' : '🆘 Chute / SOS') : panne;
  $('alerte-detail').textContent = active
    ? `Signalé à ${fmtHeure.format(a.t)} (${ilYA(Date.now() - a.t)}). Appelle ou rejoins.`
    : `Alerte de ${fmtHeure.format(a.t)} terminée à ${fmtHeure.format(a.fin)}.`;
  const pos = positionAlerte();
  $('alerte-voir').hidden = !active || !pos;
  $('alerte-itineraire').hidden = !active || !pos;
  if (pos) $('alerte-itineraire').href = `https://www.google.com/maps/dir/?api=1&destination=${pos[0]},${pos[1]}`;
  $('alerte-vu').hidden = active && alerteVue === a.t;
  $('alerte-vu').textContent = active ? "J'ai vu (couper le son)" : 'Fermer';
}

// Les navigateurs ne laissent sonner qu'après un appui sur la page.
function preparerSon() {
  const Contexte = window.AudioContext ?? window.webkitAudioContext;
  if (!Contexte) return;
  son ??= new Contexte();
  return son.state === 'suspended' ? son.resume() : Promise.resolve();
}

function bip() {
  if (son?.state === 'running') {
    const oscillateur = son.createOscillator();
    const volume = son.createGain();
    oscillateur.frequency.value = 880;
    volume.gain.value = 0.6;
    oscillateur.connect(volume).connect(son.destination);
    oscillateur.start();
    oscillateur.stop(son.currentTime + 0.4);
  }
  if (navigator.userActivation?.hasBeenActive) navigator.vibrate?.(400);
}

function demarrerSonnerie() {
  if (!sonnerie) sonnerie = setInterval(bip, 1000);
}

function arreterSonnerie() {
  clearInterval(sonnerie);
  sonnerie = null;
}

// ---- Carte -----------------------------------------------------------------------

function initCarte() {
  carte = L.map('carte', { zoomControl: false, attributionControl: true }).setView([46.6, 2.5], 6);
  L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
    maxZoom: 19,
    attribution: '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
  }).addTo(carte);
  trace = L.polyline([], { color: '#c8f031', weight: 5, opacity: 0.9, lineJoin: 'round' }).addTo(carte);
  carte.on('dragstart', () => { suivre = false; $('btn-centrer').hidden = false; });
  $('btn-centrer').addEventListener('click', () => {
    suivre = true;
    $('btn-centrer').hidden = true;
    cadrer(true);
  });
}

function pointsTries() {
  return Object.entries(etat?.points ?? {})
    .map(([t, p]) => [Number(t), p])
    .filter(([, p]) => typeof p?.la === 'number' && typeof p?.lo === 'number')
    .sort((a, b) => a[0] - b[0])
    .map(([, p]) => [p.la, p.lo]);
}

function majCarte() {
  if (!carte) return;
  const pts = pointsTries();
  trace.setLatLngs(pts);
  const d = etat?.dernier;
  const activite = ACTIVITES[etat?.activite];

  if (pts.length) {
    if (!marqueurDepart) {
      marqueurDepart = L.marker(pts[0], { icon: L.divIcon({ className: '', html: '<div class="marqueur-depart"></div>', iconSize: [12, 12] }), interactive: false }).addTo(carte);
    } else marqueurDepart.setLatLng(pts[0]);
  } else if (marqueurDepart) { marqueurDepart.remove(); marqueurDepart = null; }

  if (d) {
    const pos = [d.la, d.lo];
    const icone = activite
      ? L.divIcon({ className: '', html: `<div class="marqueur-cycliste avec-emoji">${activite.emoji}</div>`, iconSize: [34, 34] })
      : L.divIcon({ className: '', html: '<div class="marqueur-cycliste"></div>', iconSize: [22, 22] });
    if (!marqueur) {
      marqueur = L.marker(pos, { icon: icone, interactive: false, zIndexOffset: 1000 }).addTo(carte);
    } else {
      marqueur.setLatLng(pos);
      if (activiteMarqueur !== etat.activite) marqueur.setIcon(icone);
    }
    activiteMarqueur = etat.activite;
  } else if (marqueur) { marqueur.remove(); marqueur = null; }

  // Nouvelle sortie (ou premier affichage) : cadrer sur la trace
  const debut = etat?.debut ?? null;
  if (debut !== debutAffiche && (pts.length || d)) {
    debutAffiche = debut;
    cadrer(false);
    suivre = true;
    $('btn-centrer').hidden = true;
  } else if (suivre && d && !zoneVisible().contains([d.la, d.lo])) {
    // La position sort de la zone bien visible : on recadre toute la sortie
    cadrer(true);
  }
}

// Cadre toute la trace + la position actuelle, hors bandeau et panneau.
// Les marges sont plus larges que celles de zoneVisible(), pour qu'après
// un cadrage la position soit toujours considérée comme visible.
function cadrer(animer) {
  const d = etat?.dernier;
  const limites = trace.getLatLngs().length ? trace.getBounds() : null;
  if (limites && d) limites.extend([d.la, d.lo]);
  if (limites && limites.isValid() && !limites.getNorthEast().equals(limites.getSouthWest())) {
    carte.fitBounds(limites, { paddingTopLeft: [50, 115 + hauteurAlerte()], paddingBottomRight: [50, 275], maxZoom: 15, animate: animer });
  } else if (d) {
    carte.setView([d.la, d.lo], 15, { animate: animer });
  }
}

// Partie de la carte non cachée par le bandeau du haut et le panneau du bas
function zoneVisible() {
  const taille = carte.getSize();
  const haut = 100 + hauteurAlerte();
  const hautGauche = carte.containerPointToLatLng([40, haut]);
  const basDroite = carte.containerPointToLatLng([taille.x - 40, Math.max(haut + 20, taille.y - 260)]);
  return L.latLngBounds(hautGauche, basDroite);
}

function hauteurAlerte() {
  return $('alerte').hidden ? 0 : $('alerte').offsetHeight + 8;
}

// ---- Textes ----------------------------------------------------------------------

function statut(classe, texte) {
  $('statut').className = `statut ${classe}`;
  $('statut-texte').textContent = texte;
}

function afficherErreur(texte) {
  statut('erreur', 'Indisponible');
  $('message').hidden = false;
  $('message').textContent = texte;
  $('chiffres').hidden = true;
  $('maj').textContent = '';
}

function majTextes() {
  if (etat === undefined) return;
  const maintenant = Date.now();
  const activite = ACTIVITES[etat?.activite];
  $('activite').hidden = !activite;
  if (activite) $('activite').textContent = `${activite.emoji} ${activite.nom}`;
  $('btn-son').hidden = !etat?.debut || typeof etat.fin === 'number' || son?.state === 'running';

  if (!etat || !etat.debut) {
    statut('', 'En attente');
    $('message').hidden = false;
    $('message').textContent = "Pas de sortie en cours pour l'instant.";
    $('chiffres').hidden = true;
    $('maj').textContent = 'La page se met à jour toute seule dès le départ.';
    return;
  }
  const d = etat.dernier;
  const termine = typeof etat.fin === 'number';
  const ageMs = d ? maintenant - d.t : Infinity;

  if (termine) statut('', `Sortie terminée à ${fmtHeure.format(etat.fin)}`);
  else if (!d) statut('faible', 'Départ, en attente du GPS…');
  else if (ageMs > SIGNAL_FAIBLE_MS) statut('faible', `Pas de signal depuis ${ilYA(ageMs).replace('il y a ', '')}`);
  else statut('direct', 'En direct');

  if (marqueur) marqueur.getElement()?.firstChild?.classList.toggle('ancien', !termine && ageMs > SIGNAL_FAIBLE_MS);

  $('message').hidden = true;
  $('chiffres').hidden = false;
  const distM = etat.distanceM ?? 0;
  const finMs = termine ? etat.fin : maintenant;
  const ecouleMs = finMs - etat.debut;
  $('v-distance').textContent = nombre(distM / 1000, 1);
  $('v-duree').textContent = duree(ecouleMs);
  const vitesseOk = !termine && d && typeof d.v === 'number' && d.v >= 0 && ageMs <= SIGNAL_FAIBLE_MS;
  $('v-vitesse').textContent = vitesseOk ? nombre(d.v * 3.6) : '–';
  const tempsMoyenneMs = (termine ? etat.fin : (d?.t ?? maintenant)) - etat.debut;
  $('v-moyenne').textContent = tempsMoyenneMs > 60000 ? nombre(distM / (tempsMoyenneMs / 1000) * 3.6, 1) : '–';

  if (d) {
    const alt = typeof d.al === 'number' ? ` · altitude ${nombre(d.al)} m` : '';
    $('maj').textContent = `Dernière position à ${fmtHeure.format(d.t)} (${ilYA(ageMs)})${alt}`;
  } else {
    $('maj').textContent = `Départ à ${fmtHeure.format(etat.debut)}`;
  }
}

// ---- Démarrage ---------------------------------------------------------------------

function demarrer() {
  if (!canal || canal.length < 20) {
    afficherErreur("Lien incomplet : il manque l'identifiant du suivi.");
    return;
  }
  initCarte();
  $('btn-messages').addEventListener('click', ouvrirListe);
  $('fiche').addEventListener('close', () => {
    ficheOuverte = null;
    $('fiche-media').replaceChildren(); // arrête la vidéo
  });
  addEventListener('pointerdown', preparerSon);
  $('btn-son').addEventListener('click', () => { preparerSon()?.then(bip); });
  $('alerte-vu').addEventListener('click', () => {
    const a = etat?.alerte;
    if (!a) return;
    if (typeof a.fin === 'number') alerteFermee = a.t;
    else alerteVue = a.t;
    majAlerte();
  });
  $('alerte-voir').addEventListener('click', () => {
    const pos = positionAlerte();
    if (!pos) return;
    suivre = false;
    $('btn-centrer').hidden = false;
    carte.setView(pos, 16);
  });
  ecouter();
  setInterval(() => { majAlerte(); majTextes(); }, 1000);
}

demarrer();
