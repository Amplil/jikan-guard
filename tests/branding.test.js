import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
const read = name => fs.readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const brand = 'ドパガキガード';
test('manifest and every visible page use the confirmed Katakana name', () => {
 const manifest = JSON.parse(read('extension/manifest.json'));
 assert.equal(manifest.name, brand);
 assert.equal(manifest.action.default_title, brand);
 for (const [size,path] of Object.entries(manifest.icons)) {
  const png=fs.readFileSync(new URL('../extension/'+path, import.meta.url));
  assert.equal(png.subarray(0,8).toString("hex"),"89504e470d0a1a0a");
  assert.equal(png.readUInt32BE(16),Number(size));
  assert.equal(png.readUInt32BE(20),Number(size));
 }
 assert.equal(manifest.action.default_icon["16"],manifest.icons["16"]);
 assert.equal(manifest.action.default_icon["32"],manifest.icons["32"]);
 for (const page of ['popup', 'options', 'blocked']) {
  const html = read(`extension/${page}.html`);
  assert.match(html, new RegExp(`<title>[^<]*${brand}</title>`));
  assert.match(html, /<img class="brand-mark" src="icons\/128\.png" alt="">/);
  assert.ok(html.includes(brand));
 }
 assert.ok(read('README.md').startsWith(`# ${brand} v${manifest.version}`));
});
test('legacy display name is absent from runtime text', () => {
 for (const name of fs.readdirSync(new URL('../extension/', import.meta.url))) {
  if (/\.(?:js|html|json|css)$/.test(name)) assert.ok(!read(`extension/${name}`).includes('じかんガード'), name);
 }
 const background = read('extension/background.js');
 assert.ok(background.includes(`${brand}: 今日の上限です`));
 assert.ok(background.includes(`${brand}: あと`));
 assert.ok(background.includes(`${brand}:`));
});
