// Fabrique une notice PDF (A4) à partir de sa page HTML.
// Usage : node outils/pdf.js <page.html (chemin absolu)> <sortie.pdf> "<texte du pied de page>"
// Le pied de page reprend la police Barlow de l'appli : fonts_pdf.conf la rend
// visible au navigateur (les pieds de page n'ont pas accès aux @font-face de la page).
const path = require('path');
const { chromium } = require('playwright');

(async () => {
  const [src, out, titre = 'Logi Reims — notice d\'utilisation'] = process.argv.slice(2);
  if (!src || !out) {
    console.error('Usage : node pdf.js <page.html> <sortie.pdf> "<pied de page>"');
    process.exit(2);
  }
  const navigateur = await chromium.launch({
    env: { ...process.env, FONTCONFIG_FILE: path.join(__dirname, 'fonts_pdf.conf') },
  });
  const page = await navigateur.newPage();
  await page.goto('file://' + src, { waitUntil: 'networkidle' });
  await page.evaluate(() => document.fonts.ready);
  const echapper = (t) => t.replace(/&/g, '&amp;').replace(/</g, '&lt;');
  await page.pdf({
    path: out,
    format: 'A4',
    printBackground: true,
    displayHeaderFooter: true,
    headerTemplate: '<span></span>',
    footerTemplate:
      '<div style="width:100%;font-size:8px;color:#5F6672;padding:0 15mm;display:flex;' +
      'justify-content:space-between;align-items:center;font-family:Barlow,Arial,sans-serif;' +
      '-webkit-print-color-adjust:exact;print-color-adjust:exact">' +
      '<span><span style="display:inline-block;width:7px;height:7px;background:#FFC400;' +
      'border:1px solid #0B1F3A;border-radius:1px;margin-right:6px;vertical-align:-1px"></span>' +
      echapper(titre) + '</span>' +
      '<span><span class="pageNumber"></span> / <span class="totalPages"></span></span></div>',
    margin: { top: '15mm', bottom: '16mm', left: '15mm', right: '15mm' },
  });
  await navigateur.close();
})();
