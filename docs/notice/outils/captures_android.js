// Captures de la notice Android : pilote l'aperçu web de l'appli
// (mobile/tool/apercu.dart, voir LISEZ-MOI.md) sur un écran de téléphone de
// 390 × 844 points, en haute définition (×2). Les repères numérotés sont
// calculés d'après l'arbre d'accessibilité de l'appli (position réelle des
// boutons et des textes) ou, pour la frise des voies qui est dessinée, d'après
// des cadres fixes ; ils sont écrits dans reperes.json pour annoter.py (échelle 2).
//
// Usage : node outils/captures_android.js <adresse de l'aperçu> <dossier de sortie>
//   ex. : node outils/captures_android.js http://127.0.0.1:8765/ tel/img
// NOEUDS=1 affiche les nœuds trouvés à chaque écran (pour régler les repères) ;
// SEUL=t03_saisie,t05_voies ne refait que ces écrans.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const [base, sortie] = process.argv.slice(2);
if (!base || !sortie) {
  console.error('Usage : node captures_android.js <adresse de l\'aperçu> <dossier de sortie>');
  process.exit(2);
}
fs.mkdirSync(sortie, { recursive: true });

// Même journée de démonstration que la notice PC : 839719 retardé de 10 min à la
// main (ligne 21), 2709 passé voie C (ligne 18), 839607 annulé (ligne 23).
const PROG = '?fichier=notice_demo.xlsx&ligne=21&voie=Programme:18:2709=C&annule=Programme:23:839607';
// L'écran Voies se place de lui-même sur « maintenant » : à 9 h 12, il montre
// le chevauchement de la voie E, le 2709 déplacé et la voie V.
const VOIES = '&heure=2026-12-02T09:12:00';
const ALARME = PROG + '&heure=2026-12-02T08:50:30&alarme=';
// Dévoiement : le 839714 (ligne 16) a 21 min de retard saisies et bloque le
// 839655 sur la voie G, en plus du chevauchement de la voie E.
const DEVOIEMENT = PROG + '&retard=Programme:16:839714=21';
const onglet = (nom) => ({ role: 'tab', t: nom });

// Repère : [numéro, cible, côté de la pastille]. Cible : texte (nœud le plus
// petit qui le contient), { t, exact }, { role, t }, { u: [cibles…] } (union),
// { r: [x, y, l, h] } (cadre fixe) ; « hmin » écarte les nœuds trop bas ;
// « plus » agrandit le cadre [g, h, d, b].
const ECRANS = [
  {
    nom: 't01_departs', q: PROG,
    reperes: [
      [1, { u: ['Charger le programme Excel', 'Quitter (garder actif'] }, 'gauche'],
      [2, { t: '08:30:', plus: [0, 0, 0, 0] }, 'haut'],
      [3, { u: [{ t: 'Carto Tchoo', exact: true }, { t: 'notice_demo.xlsx', exact: true }], plus: [12, 0, 0, 0] }, 'haut'],
      [4, { u: [{ role: 'checkbox', t: 'Toutes' }, { role: 'checkbox', t: 'Zone 2' }] }, 'haut'],
      [5, { u: [{ t: 'DÉPARTS', exact: true }, { t: 'ÉCARTS', exact: true }], plus: [4, 34, 30, 2] }, 'haut'],
      [6, 'Train 2716', 'haut'],
      [7, { role: 'tablist' }, 'haut'],
    ],
  },
  {
    nom: 't02_departs_zone1', q: PROG, gestes: [{ clic: { role: 'checkbox', t: 'Zone 1' } }],
    reperes: [
      [1, { role: 'checkbox', t: 'Zone 1' }, 'haut'],
      [2, 'Train 2709', 'haut'],
      [3, 'Train 839607', 'haut'],
      [4, 'Train 839719', 'haut'],
    ],
  },
  {
    nom: 't03_saisie', q: PROG, gestes: [{ clic: { role: 'checkbox', t: 'Zone 1' } }, { clic: { role: 'button', t: 'Train 839719' } }],
    reperes: [
      [1, { t: 'Le plus grand retard connu', hmin: 40 }, 'haut'],
      [2, { u: [{ t: 'Programme (voie' }, { t: 'G', exact: true }] }, 'haut'],
      [3, { t: 'Enregistrer', exact: true }, 'haut'],
      [4, 'Annuler le train', 'haut'],
      [5, 'Voir la gare sur Carto Tchoo', 'haut'],
    ],
  },
  {
    nom: 't04_convergences', q: PROG, gestes: [{ clic: onglet('Convergences') }],
    reperes: [
      [1, { u: ['Écart maximal', { role: 'button', t: 'Augmenter' }] }, 'haut'],
      [2, 'paire(s) à examiner', 'haut'],
      [3, 'Arrivée 839257', 'haut'],
    ],
  },
  {
    nom: 't05_voies', q: PROG + VOIES, gestes: ['195,805', 'pause:2500'],
    reperes: [
      [1, { u: ['50 trains', 'chevauchements'] }, 'haut'],
      [2, { u: ['Dézoomer', 'Maintenant'] }, 'haut'],
      [3, { r: [148, 163, 46, 22] }, 'gauche'],
      [4, { r: [179, 325, 82, 26] }, 'haut'],
      [5, { r: [255, 417, 58, 25] }, 'gauche'],
      [6, { r: [131, 456, 247, 54] }, 'haut'],
      [7, { r: [64, 527, 30, 40] }, 'haut'],
      [8, { r: [64, 656, 314, 42] }, 'haut'],
      [9, 'Légende', 'haut'],
    ],
  },
  { nom: 't06_voies_legende', q: PROG, gestes: [{ clic: onglet('Voies') }, { clic: 'Légende' }], reperes: [] },
  {
    nom: 't07_voies_fiche', q: PROG + VOIES + '&semantique=0', gestes: ['195,805', 'pause:2500', '250,470'],
    // Sans arbre d'accessibilité : cadres fixes, relevés sur la capture.
    reperes: [
      [1, { r: [20, 384, 270, 56] }, 'haut'],
      [2, { r: [20, 452, 350, 70] }, 'haut'],
      [3, { r: [20, 571, 278, 28] }, 'haut'],
      [4, { r: [20, 645, 350, 46] }, 'haut'],
      [5, { r: [20, 706, 350, 46] }, 'haut'],
    ],
  },
  {
    nom: 't08_comparaison', q: PROG, gestes: [{ clic: onglet('Comparaison') }],
    reperes: [
      [1, 'Écarts et retards uniquement', 'haut'],
      [2, { u: ['concordants', 'en retard'] }, 'haut'],
      [3, 'Carto Tchoo actualisé', 'haut'],
      [4, 'Départ 2716', 'haut'],
      [5, 'Départ 839262', 'haut'],
    ],
  },
  {
    nom: 't09_reglages', q: PROG, gestes: [{ clic: { role: 'button', t: 'Réglages et aide' } }],
    reperes: [
      [1, 'Alarmes départs, convergences', 'haut'],
      [2, 'Essai d\'alarme', 'haut'],
      [3, 'Retards automatiques Carto Tchoo', 'haut'],
      [4, 'Gare surveillée', 'haut'],
    ],
  },
  {
    nom: 't10_reglages_suite', q: PROG, gestes: [{ clic: { role: 'button', t: 'Réglages et aide' } }, 'defile:420'],
    reperes: [
      [1, 'Vérifier les mises à jour au démarrage', 'haut'],
      [2, 'Rechercher une mise à jour', 'haut'],
      [3, 'Voir toutes les versions publiées', 'haut'],
      [4, '1. Charger le programme', 'haut'],
    ],
  },
  {
    nom: 't18_devoiement', q: DEVOIEMENT, gestes: [{ clic: onglet('Dévoiement') }, { clic: { role: 'button', t: 'Proposer' } }],
    reperes: [
      [1, '09:22 · Voie G occupée', 'haut'],
      [2, { role: 'button', t: 'Proposer' }, 'haut'],
      [3, 'changements ·', 'haut'],
      [4, { role: 'button', t: 'Appliquer' }, 'haut'],
      [5, onglet('Dévoiement'), 'haut'],
    ],
  },
  {
    nom: 't19_devoiement_fiche', q: DEVOIEMENT,
    gestes: [{ clic: onglet('Dévoiement') }, { clic: { role: 'button', t: '09:22 · Voie G occupée' } }, 'pause:800', { clic: { role: 'button', t: 'B' } }],
    reperes: [
      [1, { u: ['Retard (minutes)', 'retard retenu'] }, 'haut'],
      [2, { u: [{ role: 'button', t: 'A', exact: true }, { role: 'button', t: 'Programme (voie' }] }, 'haut'],
      [3, 'Voie B :', 'haut'],
      [4, { role: 'button', t: 'Appliquer', exact: true }, 'haut'],
    ],
  },
  {
    nom: 't20_devoiement_applique', q: DEVOIEMENT,
    gestes: [{ clic: onglet('Dévoiement') }, { clic: { role: 'button', t: 'Proposer' } }, { clic: { role: 'button', t: 'Appliquer' } }],
    reperes: [
      [1, 'Aucune voie occupée à venir', 'haut'],
      [2, { t: 'Dévoiement appliqué', hmin: 30 }, 'haut'],
    ],
  },
  { nom: 't11_alarme_depart', q: ALARME + 'depart', reperes: [[1, { t: 'ACQUITTER', exact: true }, 'haut']] },
  { nom: 't12_alarme_voie_v', q: ALARME + 'voieV', reperes: [] },
  { nom: 't13_alarme_convergence', q: ALARME + 'convergence', reperes: [] },
  { nom: 't14_alarmes_groupees', q: ALARME + 'depart,voieV,convergence', reperes: [] },
  {
    nom: 't15_quitter', q: PROG, gestes: [{ clic: { role: 'button', t: 'Quitter (garder actif' } }],
    reperes: [
      [1, { t: 'Annuler', exact: true }, 'gauche'],
      [2, { t: 'Garder actif', exact: true }, 'gauche'],
      [3, { t: 'Fin de service', exact: true }, 'gauche'],
    ],
  },
  { nom: 't16_hors_service', q: PROG + '&horsservice=1', reperes: [[1, 'Hors service', 'haut']] },
  {
    nom: 't17_mise_a_jour', q: PROG + '&maj=1.6.0',
    reperes: [[1, { u: [{ t: 'Plus tard', exact: true }, { t: 'Télécharger', exact: true }] }, 'haut']],
  },
];

// Nœuds de l'arbre d'accessibilité visibles à l'écran : texte, rôle, cadre.
const lireNoeuds = (page) => page.evaluate(() => [...document.querySelectorAll('flt-semantics')]
  .map((e) => {
    const r = e.getBoundingClientRect();
    const t = ((e.getAttribute('aria-label') || '') + ' ' + (e.innerText || '')).replace(/\s+/g, ' ').trim();
    return { t, role: e.getAttribute('role') || '', b: [r.x, r.y, r.width, r.height] };
  })
  .filter((n) => n.b[2] > 0 && n.b[3] > 0 && n.b[1] < 844 && n.b[1] + n.b[3] > 0));

// Après un défilement, l'arbre d'accessibilité suit avec un temps de retard :
// on attend deux lectures identiques de suite.
async function noeudsStables(page) {
  let avant = await lireNoeuds(page);
  for (let i = 0; i < 20; i++) {
    await page.waitForTimeout(400);
    const apres = await lireNoeuds(page);
    if (JSON.stringify(apres) === JSON.stringify(avant)) return apres;
    avant = apres;
  }
  return avant;
}

function trouver(noeuds, cible) {
  const c = typeof cible === 'string' ? { t: cible } : cible;
  if (c.r) return c.r;
  if (c.u) {
    const bs = c.u.map((x) => trouver(noeuds, x));
    const x0 = Math.min(...bs.map((b) => b[0])), y0 = Math.min(...bs.map((b) => b[1]));
    const x1 = Math.max(...bs.map((b) => b[0] + b[2])), y1 = Math.max(...bs.map((b) => b[1] + b[3]));
    return [x0, y0, x1 - x0, y1 - y0];
  }
  const ok = noeuds.filter((n) => (!c.role || n.role === c.role)
    && (!c.t || (c.exact ? n.t === c.t : n.t.includes(c.t)))
    && (!c.hmin || n.b[3] >= c.hmin));
  if (!ok.length) throw new Error('Repère introuvable : ' + JSON.stringify(c));
  ok.sort((a, b) => a.b[2] * a.b[3] - b.b[2] * b.b[3]);
  return ok[0].b;
}

function cadre(noeuds, cible) {
  const b = trouver(noeuds, cible);
  const [g, h, d, bas] = (typeof cible === 'object' && cible.plus) || [0, 0, 0, 0];
  // Le cadre reste dans l'écran (la pastille et le trait doivent être visibles).
  const x0 = Math.max(3, b[0] - g), y0 = Math.max(3, b[1] - h);
  const x1 = Math.min(387, b[0] + b[2] + d), y1 = Math.min(841, b[1] + b[3] + bas);
  return [x0, y0, x1 - x0, y1 - y0].map(Math.round);
}

async function geste(page, g) {
  if (typeof g === 'object' && g.clic) {
    // « Toucher » par l'arbre d'accessibilité (comme un lecteur d'écran) : le
    // bon élément est touché même s'il est hors de l'écran.
    const c = typeof g.clic === 'string' ? { t: g.clic } : g.clic;
    const trouve = await page.evaluate((c) => {
      const ok = [...document.querySelectorAll('flt-semantics')].filter((e) => {
        const t = ((e.getAttribute('aria-label') || '') + ' ' + (e.innerText || '')).replace(/\s+/g, ' ').trim();
        return (!c.role || e.getAttribute('role') === c.role) && t.includes(c.t);
      });
      const aire = (e) => e.getBoundingClientRect().width * e.getBoundingClientRect().height;
      ok.sort((a, b) => aire(a) - aire(b));
      if (ok.length) ok[0].click();
      return ok.length > 0;
    }, c);
    if (!trouve) throw new Error('Élément à toucher introuvable : ' + JSON.stringify(c));
  } else if (g.startsWith('pause:')) {
    await page.waitForTimeout(+g.slice(6));
  } else if (g.startsWith('defile:')) {
    await page.mouse.move(195, 500);
    await page.mouse.wheel(0, +g.slice(7));
  } else if (g.startsWith('hdefile:')) {
    await page.mouse.move(220, 400);
    await page.mouse.wheel(+g.slice(8), 0);
  } else {
    const [x, y] = g.split(',').map(Number);
    await page.mouse.click(x, y);
  }
  // La souris se pose sur l'horloge (zone sans bulle d'aide ni survol).
  await page.mouse.move(80, 70);
  await page.waitForTimeout(1500);
}

(async () => {
  const navigateur = await chromium.launch();
  // SEUL=t05_voies,… : ne refait que ces écrans, les autres repères sont gardés.
  const fichierReperes = path.join(sortie, 'reperes.json');
  const reperes = process.env.SEUL && fs.existsSync(fichierReperes)
    ? JSON.parse(fs.readFileSync(fichierReperes, 'utf-8')) : {};
  for (const e of ECRANS.filter((x) => !process.env.SEUL || process.env.SEUL.split(',').includes(x.nom))) {
    const page = await navigateur.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
    await page.goto(base + e.q);
    await page.waitForTimeout(8000);
    for (const g of e.gestes || []) await geste(page, g);
    await page.waitForTimeout(600);
    const noeuds = await noeudsStables(page);
    if (process.env.NOEUDS) {
      console.log('== ' + e.nom);
      for (const n of noeuds) console.log('  ' + n.b.map(Math.round).join(' ') + ' ' + n.role + ' ' + n.t.slice(0, 70));
    }
    reperes[e.nom] = {
      region: [0, 0, 390, 844],
      marks: e.reperes.flatMap(([n, cible, cote]) => {
        try {
          return [[n, cadre(noeuds, cible), cote]];
        } catch (err) {
          if (!process.env.NOEUDS) throw err;
          console.log('  !! ' + err.message);
          return [];
        }
      }),
    };
    await page.screenshot({ path: path.join(sortie, e.nom + '.png') });
    await page.close();
    console.log(e.nom, e.reperes.length);
  }
  fs.writeFileSync(fichierReperes, JSON.stringify(reperes, null, 1));
  await navigateur.close();
})();
