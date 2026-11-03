// Page de suivi en direct : lit en continu /suivis/<canal> dans la base
// Firebase (flux REST « EventSource », sans bibliothèque Firebase) et
// affiche la position, la trace et les chiffres de la sortie.

const BASE = 'https://suivi-direct-default-rtdb.europe-west1.firebasedatabase.app';
const SIGNAL_FAIBLE_MS = 2 * 60 * 1000; // au-delà : « dernier point il y a… »

const $ = (id) => document.getElementById(id);
const canal = new URLSearchParams(location.search).get('c');

let etat; // contenu du nœud /suivis/<canal> (undefined = pas encore reçu)
let carte;
let trace;
let marqueur;
let marqueurDepart;
let suivre = true;
let debutAffiche = null;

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
    majCarte();
    majTextes();
  });
  source.addEventListener('patch', (e) => {
    const { path, data } = JSON.parse(e.data);
    for (const [cle, valeur] of Object.entries(data ?? {})) {
      etat = poser(etat, `${path.replace(/\/$/, '')}/${cle}`, valeur);
    }
    majCarte();
    majTextes();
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

  if (pts.length) {
    if (!marqueurDepart) {
      marqueurDepart = L.marker(pts[0], { icon: L.divIcon({ className: '', html: '<div class="marqueur-depart"></div>', iconSize: [12, 12] }), interactive: false }).addTo(carte);
    } else marqueurDepart.setLatLng(pts[0]);
  } else if (marqueurDepart) { marqueurDepart.remove(); marqueurDepart = null; }

  if (d) {
    const pos = [d.la, d.lo];
    if (!marqueur) {
      marqueur = L.marker(pos, { icon: L.divIcon({ className: '', html: '<div class="marqueur-cycliste"></div>', iconSize: [22, 22] }), interactive: false, zIndexOffset: 1000 }).addTo(carte);
    } else marqueur.setLatLng(pos);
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
    carte.fitBounds(limites, { paddingTopLeft: [50, 115], paddingBottomRight: [50, 255], maxZoom: 15, animate: animer });
  } else if (d) {
    carte.setView([d.la, d.lo], 15, { animate: animer });
  }
}

// Partie de la carte non cachée par le bandeau du haut et le panneau du bas
function zoneVisible() {
  const taille = carte.getSize();
  const hautGauche = carte.containerPointToLatLng([40, 100]);
  const basDroite = carte.containerPointToLatLng([taille.x - 40, Math.max(120, taille.y - 240)]);
  return L.latLngBounds(hautGauche, basDroite);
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
  ecouter();
  setInterval(majTextes, 1000);
}

demarrer();
