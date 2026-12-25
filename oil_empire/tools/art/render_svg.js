// Renders SVG files to PNG with Chromium: node render_svg.js <in_dir> <out_dir> <w> [h] [transparent]
const { chromium } = require('playwright'); const fs = require('fs'), path = require('path');
(async () => {
  const [, , src, out, w, h, transparent] = process.argv; fs.mkdirSync(out, { recursive: true });
  const b = await chromium.launch(); const page = await b.newPage({ viewport: { width: +w, height: +(h || w) } });
  for (const f of fs.readdirSync(src).filter(f => f.endsWith('.svg'))) {
    const svg = fs.readFileSync(path.join(src, f), 'utf8').replace(/<svg ([^>]*?)width="\d+" height="\d+"/, '<svg $1width="100%" height="100%"');
    await page.setContent(`<style>*{margin:0}svg{display:block;width:100vw;height:100vh}</style>${svg}`);
    await page.screenshot({ path: path.join(out, f.replace('.svg', '.png')), omitBackground: !!transparent });
  }
  await b.close();
})();
