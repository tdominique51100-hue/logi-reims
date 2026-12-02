const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1320, height: 820 }, deviceScaleFactor: 1, timezoneId: 'Europe/Paris', locale: 'fr-FR' });
  await p.goto('https://carto.tchoo.net/station/Reims', { waitUntil: 'networkidle', timeout: 60000 }).catch(e => console.log('goto', e.message));
  await p.waitForTimeout(6000);
  await p.screenshot({ path: process.argv[2] });
  console.log(await p.title());
  await b.close();
})();
