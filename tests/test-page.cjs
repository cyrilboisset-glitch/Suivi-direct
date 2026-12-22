// Test de la page de suivi (docs/) avec un flux Firebase simulé, dans
// Chromium à la taille d'un téléphone (Playwright).
// Lancer depuis la racine du dépôt : node tests/test-page.cjs
// Données inventées (trace en forme de boucle, quelque part en France).
// Captures d'écran dans tests/captures/ (non versionné).
const { chromium } = require('playwright');
const fs = require('fs');
const http = require('http');
const path = require('path');

const DOCS = path.resolve(__dirname, '../docs');
const CAPTURES = path.join(__dirname, 'captures');
fs.mkdirSync(CAPTURES, { recursive: true });
const CANAL = 'Ab3dEf6hIj9kLm2nOp5qRs8t';

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png' };
function serveur() {
  return new Promise((resoudre) => {
    const s = http.createServer((req, res) => {
      const chemin = decodeURIComponent(new URL(req.url, 'http://x').pathname);
      const fichier = path.join(DOCS, chemin.endsWith('/') ? chemin + 'index.html' : chemin);
      if (!fichier.startsWith(DOCS) || !fs.existsSync(fichier)) { res.writeHead(404); res.end(); return; }
      res.writeHead(200, { 'Content-Type': TYPES[path.extname(fichier)] ?? 'application/octet-stream' });
      fs.createReadStream(fichier).pipe(res);
    });
    s.listen(0, '127.0.0.1', () => resoudre(s));
  });
}

let echecs = 0;
const verif = (nom, ok, info = '') => { console.log(`${ok ? '✓' : '✗'} ${nom}${info ? ' — ' + info : ''}`); if (!ok) echecs++; };

// Boucle de 400 points, un toutes les 10 s, autour de (46,0 ; 4,5)
function scenario(mode) {
  const maintenant = Date.now();
  const n = 400;
  const dernierT = maintenant - (mode === 'faible' ? 5 * 60000 : 8000);
  const points = {};
  for (let i = 0; i < n; i++) {
    const a = (i / n) * 1.6 * Math.PI;
    points[String(dernierT - (n - 1 - i) * 10000)] = { la: 46 + 0.03 * Math.sin(a), lo: 4.5 + 0.045 * (1 - Math.cos(a)) };
  }
  const cles = Object.keys(points);
  const der = points[cles[cles.length - 1]];
  const noeud = {
    proprietaire: 'uid-test', debut: Number(cles[0]), distanceM: 12000, maj: dernierT,
    dernier: { la: der.la, lo: der.lo, t: dernierT, v: 7.5, p: 4, al: 412 },
    points,
  };
  if (mode === 'termine') noeud.fin = dernierT + 30000;
  const lieu = (i) => ({ ...points[cles[i]] });
  if (mode === 'messages') {
    noeud.activite = 'joline';
    noeud.messages = {
      [cles[100]]: { type: 'texte', texte: 'Pause <b>goûter</b>', ...lieu(100) },
      [cles[200]]: { type: 'photo', texte: 'Le lac', ...lieu(200) },
      [cles[300]]: { type: 'video', ...lieu(300) },
    };
  }
  if (mode === 'alerte' || mode === 'alerte-finie') {
    noeud.activite = 'velo';
    noeud.alerte = { type: 'chute', auto: true, t: dernierT - 60000, ...lieu(390) };
    if (mode === 'alerte-finie') noeud.alerte.fin = dernierT;
  }
  // « patch » multi-chemins, comme celui qu'envoie l'appli
  const t2 = dernierT + 10000;
  const suivant = { la: der.la - 0.001, lo: der.lo - 0.001 };
  const patch = { dernier: { ...suivant, t: t2, v: 8.0, p: 5, al: 415 }, [`points/${t2}`]: suivant, distanceM: 12080, maj: t2 };
  let flux = `event: put\ndata: ${JSON.stringify({ path: '/', data: mode === 'vide' ? null : noeud })}\n\n`;
  if (mode === 'direct') flux += `event: patch\ndata: ${JSON.stringify({ path: '/', data: patch })}\n\n`;
  if (mode === 'messages') {
    // Un message qui arrive pendant que la page est ouverte
    const nouveau = { [`messages/${t2}`]: { type: 'texte', texte: 'On rentre', ...suivant } };
    flux += `event: patch\ndata: ${JSON.stringify({ path: '/', data: nouveau })}\n\n`;
  }
  if (mode === 'annule') flux = 'event: cancel\ndata: null\n\n';
  return flux;
}

(async () => {
  const srv = await serveur();
  const base = `http://127.0.0.1:${srv.address().port}/`;
  const browser = await chromium.launch();
  // Image d'essai fabriquée par le navigateur
  const atelier = await browser.newPage();
  const jpeg = await atelier.evaluate(() => {
    const c = document.createElement('canvas');
    c.width = 640; c.height = 420;
    const g = c.getContext('2d');
    g.fillStyle = '#8ec5ea'; g.fillRect(0, 0, 640, 420);
    g.fillStyle = '#3f7d4a'; g.fillRect(0, 260, 640, 160);
    return c.toDataURL('image/jpeg', 0.8).split(',')[1];
  });
  await atelier.close();

  for (const mode of ['direct', 'faible', 'termine', 'vide', 'annule', 'sans-canal', 'messages', 'alerte', 'alerte-finie']) {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, timezoneId: 'Europe/Paris', locale: 'fr-FR' });
    const erreurs = [];
    page.on('pageerror', (e) => erreurs.push(e.message));
    page.on('console', (m) => { if (m.type() === 'error' && !/Failed to load resource|ERR_/.test(m.text())) erreurs.push(m.text()); });
    const flux = scenario(mode);
    let urlDemandee = '';
    const mediasDemandes = [];
    await page.route('**/*firebasedatabase.app/**', (route) => {
      if (route.request().url().includes('/medias/')) {
        mediasDemandes.push(route.request().url());
        return route.fulfill({ status: 200, headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' }, body: JSON.stringify({ mime: 'image/jpeg', d: jpeg }) });
      }
      urlDemandee = route.request().url();
      route.fulfill({ status: 200, headers: { 'Content-Type': 'text/event-stream', 'Access-Control-Allow-Origin': '*' }, body: flux });
    });
    await page.route('**/tile.openstreetmap.org/**', (route) => route.abort());
    await page.goto(`${base}${mode === 'sans-canal' ? '' : '?c=' + CANAL}`);
    await page.waitForTimeout(1500);
    const statut = await page.textContent('#statut-texte');
    const msg = (await page.isVisible('#message')) ? await page.textContent('#message') : '';
    const maj = await page.textContent('#maj');
    console.log(`\n[${mode}] statut="${statut}" message="${msg}" maj="${maj}"`);
    if (mode === 'direct') {
      verif('URL de la base', urlDemandee.endsWith(`/suivis/${CANAL}.json`), urlDemandee);
      verif('statut En direct', statut === 'En direct');
      verif('distance après patch', (await page.textContent('#v-distance')) === '12,1', await page.textContent('#v-distance'));
      verif('vitesse 8 m/s = 29 km/h', (await page.textContent('#v-vitesse')) === '29', await page.textContent('#v-vitesse'));
      const sommets = await page.evaluate(() => document.querySelector('.leaflet-overlay-pane path')?.getAttribute('d')?.split('L').length ?? 0);
      verif('trace dessinée', sommets > 10, `${sommets} sommets affichés (simplifiés par la carte)`);
      verif('altitude affichée', maj.includes('altitude 415 m'));
      // La position actuelle doit être visible, hors bandeau et panneau
      const pos = await page.evaluate(() => {
        const r = document.querySelector('.marqueur-cycliste').getBoundingClientRect();
        return { x: r.x + r.width / 2, y: r.y + r.height / 2 };
      });
      verif('position visible à l\'écran', pos.x > 20 && pos.x < 370 && pos.y > 80 && pos.y < 844 - 200, JSON.stringify(pos));
      await page.screenshot({ path: path.join(CAPTURES, 'page-direct.png') });
    }
    if (mode === 'faible') {
      verif('statut pas de signal', statut.startsWith('Pas de signal depuis 5 min'), statut);
      verif('vitesse masquée', (await page.textContent('#v-vitesse')) === '–');
    }
    if (mode === 'termine') {
      verif('statut terminé', statut.startsWith('Sortie terminée à'), statut);
      await page.screenshot({ path: path.join(CAPTURES, 'page-termine.png') });
    }
    if (mode === 'messages') {
      verif('activité affichée', (await page.textContent('#activite')) === '🚶 Balade de Joline');
      verif('marqueur avec activité', (await page.textContent('.marqueur-cycliste')) === '🚶');
      verif('4 messages sur la carte', (await page.locator('.marqueur-message').count()) === 4);
      verif('compteur de messages', (await page.textContent('#nb-messages')) === '4');
      verif('aucun fichier chargé avant ouverture', mediasDemandes.length === 0);
      verif('nouveau message signalé', (await page.textContent('#nouveau')).includes('On rentre'));
      await page.screenshot({ path: path.join(CAPTURES, 'page-messages.png') });
      await page.click('#btn-messages');
      verif('liste des messages', (await page.locator('#liste-messages li').count()) === 4);
      await page.click('#liste-messages >> text=Le lac');
      await page.waitForSelector('#fiche-media img');
      await page.waitForFunction(() => document.querySelector('#fiche-media img').naturalWidth === 640);
      verif('photo affichée', true);
      verif('bonne adresse du fichier', mediasDemandes[0].includes(`/medias/${CANAL}/`), mediasDemandes[0]);
      verif('enregistrement proposé', (await page.getAttribute('#fiche-telecharger', 'download')).endsWith('.jpg'));
      await page.screenshot({ path: path.join(CAPTURES, 'page-photo.png') });
      await page.click('#fiche header button');
      await page.click('#btn-messages');
      await page.click('#liste-messages >> text=Pause');
      verif('texte jamais interprété comme du HTML', (await page.textContent('#fiche-texte')) === 'Pause <b>goûter</b>' && (await page.locator('#fiche-texte b').count()) === 0);
      await page.click('#fiche header button');
    }
    if (mode === 'alerte') {
      verif('bandeau d\'alerte', await page.isVisible('#alerte'));
      verif('titre chute', (await page.textContent('#alerte-titre')) === '🆘 Chute détectée');
      verif('titre de l\'onglet', (await page.title()).includes('ALERTE'));
      const lien = await page.getAttribute('#alerte-itineraire', 'href');
      verif('itinéraire', /destination=4[56]\.\d+,4\.\d+/.test(lien), lien);
      verif('repère de l\'alerte', (await page.locator('.marqueur-alerte').count()) === 1);
      await page.screenshot({ path: path.join(CAPTURES, 'page-alerte.png') });
      await page.click('#alerte-vu');
      verif('son coupé, alerte toujours affichée', (await page.isVisible('#alerte')) && !(await page.isVisible('#alerte-vu')));
      await page.click('#alerte-voir');
    }
    if (mode === 'alerte-finie') {
      verif('tout va bien', (await page.textContent('#alerte-titre')) === '✅ Tout va bien');
      verif('plus de repère rouge', (await page.locator('.marqueur-alerte').count()) === 0);
      await page.click('#alerte-vu');
      verif('bandeau fermé', !(await page.isVisible('#alerte')));
    }
    if (mode === 'vide') verif('en attente', statut === 'En attente' && msg.includes('Pas de sortie en cours'));
    if (mode === 'annule') verif('lien invalide', msg.includes("n'est plus valide"));
    if (mode === 'sans-canal') verif('lien incomplet', msg.includes('Lien incomplet'));
    verif(`[${mode}] pas d'erreur JS`, erreurs.length === 0, erreurs.join(' | '));
    verif(`[${mode}] pas de défilement horizontal`, !(await page.evaluate(() => document.documentElement.scrollWidth > innerWidth)));
    await page.close();
  }
  await browser.close();
  srv.close();
  console.log(`\n${echecs} échec(s)`);
  process.exit(echecs ? 1 : 0);
})();
