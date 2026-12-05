// Copies the game (the same files GitHub Pages serves) into www/ for the native apps.
// The service worker is left out: the app already has its files on the phone.
import { cpSync, mkdirSync, rmSync, readFileSync, writeFileSync } from 'node:fs';
rmSync('www', { recursive: true, force: true });
mkdirSync('www');
for (const f of ['index.html', 'manifest.webmanifest', 'privacy.html']) cpSync(f, 'www/' + f);
cpSync('icons', 'www/icons', { recursive: true });
// store builds: HD_ADS=real switches Google's test ads off. Leave it unset for TestFlight / your own testing,
// because AdMob can suspend accounts whose owner sees real ads.
if (process.env.HD_ADS === 'real') {
  const f = 'www/index.html', h = readFileSync(f, 'utf8');
  if (!h.includes('const ADCFG={test:true')) throw new Error('ADCFG test flag not found');
  writeFileSync(f, h.replace('const ADCFG={test:true', 'const ADCFG={test:false'));
  console.log('real ads ON');
} else console.log('test ads (set HD_ADS=real for a store release)');
console.log('www ready');
