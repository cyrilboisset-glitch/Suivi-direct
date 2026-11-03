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
  // « patch » multi-chemins, comme celui qu'envoie l'appli
  const t2 = dernierT + 10000;
  const suivant = { la: der.la - 0.001, lo: der.lo - 0.001 };
  const patch = { dernier: { ...suivant, t: t2, v: 8.0, p: 5, al: 415 }, [`points/${t2}`]: suivant, distanceM: 12080, maj: t2 };
  let flux = `event: put\ndata: ${JSON.stringify({ path: '/', data: mode === 'vide' ? null : noeud })}\n\n`;
  if (mode === 'direct') flux += `event: patch\ndata: ${JSON.stringify({ path: '/', data: patch })}\n\n`;
  if (mode === 'annule') flux = 'event: cancel\ndata: null\n\n';
  return flux;
}

(async () => {
  const srv = await serveur();
  const base = `http://127.0.0.1:${srv.address().port}/`;
  const browser = await chromium.launch();
  for (const mode of ['direct', 'faible', 'termine', 'vide', 'annule', 'sans-canal']) {
    const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, timezoneId: 'Europe/Paris', locale: 'fr-FR' });
    const erreurs = [];
    page.on('pageerror', (e) => erreurs.push(e.message));
    page.on('console', (m) => { if (m.type() === 'error' && !/Failed to load resource|ERR_/.test(m.text())) erreurs.push(m.text()); });
    const flux = scenario(mode);
    let urlDemandee = '';
    await page.route('**/*firebasedatabase.app/**', (route) => {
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
