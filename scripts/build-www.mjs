// Copies the game (the same files GitHub Pages serves) into www/ for the native apps.
// The service worker is left out: the app already has its files on the phone.
import { cpSync, mkdirSync, rmSync } from 'node:fs';
rmSync('www', { recursive: true, force: true });
mkdirSync('www');
for (const f of ['index.html', 'manifest.webmanifest', 'privacy.html']) cpSync(f, 'www/' + f);
cpSync('icons', 'www/icons', { recursive: true });
console.log('www ready');
