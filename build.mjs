// Builds a standalone Passaround into dist/: the public form (talk.html) and
// the manager page (talks.html), ready for any static host.
//   PASSAROUND_API=https://abc.execute-api.us-east-1.amazonaws.com \
//   GOOGLE_CLIENT_ID=0000-xxxx.apps.googleusercontent.com node build.mjs
// Optional: SESSION_HEADER (the API's, default X-Passaround-Session),
// QRCODE_JS (path to qrcode-generator's dist/qrcode.js), OUT (default dist).
// A site that has its own header and sign-in uses the files in web/ instead;
// see the README.
import { createHash } from 'node:crypto';
import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = dirname(fileURLToPath(import.meta.url));
const web = (f) => readFileSync(join(root, 'web', f), 'utf8');
const env = (k, d) => (process.env[k] ?? d ?? '').trim();

const api = env('PASSAROUND_API').replace(/\/$/, '');
if (!/^https?:\/\//.test(api)) {
  console.error('Set PASSAROUND_API to the api_endpoint output of the Terraform module.');
  process.exit(1);
}
const clientId = env('GOOGLE_CLIENT_ID');
if (!clientId) console.warn('GOOGLE_CLIENT_ID is empty: the manager page will say sign-in is not set up.');
const header = env('SESSION_HEADER', 'X-Passaround-Session');
const qrPath = env('QRCODE_JS', join(root, 'node_modules/qrcode-generator/dist/qrcode.js'));
const out = resolve(root, env('OUT', 'dist'));

const fill = (html, values) => Object.entries(values).reduce((s, [k, v]) => s.replaceAll(`{{${k}}}`, v), html);
const values = { PASSAROUND_API: api, GOOGLE_CLIENT_ID: clientId, SESSION_HEADER: header, ASSETS: '', FORM_PATH: 'talk.html', TITLE_SUFFIX: '' };

// A content security policy that allows this page's own inline scripts by
// their hashes, Google's sign-in, and the API. Nothing else runs.
function withCsp(html, { google }) {
  const hashes = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
    .map((m) => `'sha256-${createHash('sha256').update(m[1]).digest('base64')}'`);
  const g = 'https://accounts.google.com/gsi/';
  const csp = [
    "default-src 'none'",
    `script-src ${hashes.join(' ')}${google ? ` ${g}client` : ''}`,
    `style-src 'self' 'unsafe-inline'${google ? ` ${g}style` : ''}`,
    `connect-src ${new URL(api).origin}${google ? ` ${g}` : ''}`,
    "img-src 'self' data:" + (google ? ' https://*.googleusercontent.com' : ''),
    ...(google ? [`frame-src ${g}`] : []),
    "manifest-src 'self'", "base-uri 'none'", "form-action 'none'",
  ].join('; ');
  return html.replace('<head>', `<head>\n    <meta http-equiv="Content-Security-Policy" content="${csp}">`);
}

mkdirSync(join(out, 'icons'), { recursive: true });

// Manager page: the tool, plus the standalone header and sign-in.
let qr = '';
try { qr = readFileSync(qrPath, 'utf8'); } catch {
  console.error(`No QR code library at ${qrPath}. Run npm install, or set QRCODE_JS.`);
  process.exit(1);
}
const talks = fill(web('talks.html'), values)
  .replace('<!--QRCODE-->', () => `<script>\n${qr}\n</script>`)
  .replace('<!--NAVBAR-->', () => web('shell/header.html'))
  .replace('</head>', () =>
    '    <link rel="stylesheet" href="passaround.css">\n' +
    '    <script src="https://accounts.google.com/gsi/client" async></script>\n' +
    `    <script>\n${fill(web('shell/auth.js'), values)}</script>\n</head>`);
writeFileSync(join(out, 'talks.html'), withCsp(talks, { google: true }));

// Public form.
const form = `<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <meta name="robots" content="noindex">
    <title>Talk materials</title>
    <meta name="description" content="Leave your email to get the materials from a talk.">
    <link rel="icon" type="image/svg+xml" href="icons/talks.svg">
    <link rel="stylesheet" href="talk.css">
</head>
<body>
<main class="talk">
<noscript><p class="talk-fine">This form needs JavaScript. Allow it for this site, then reload.</p></noscript>
${web('talk-form.html')}</main>
<script>
${fill(web('talk.js'), values)}</script>
</body>
</html>
`;
writeFileSync(join(out, 'talk.html'), withCsp(form, { google: false }));

writeFileSync(join(out, 'talk.css'), web('shell/talk-page.css') + '\n' + web('talk.css'));
copyFileSync(join(root, 'web/shell/passaround.css'), join(out, 'passaround.css'));
copyFileSync(join(root, 'web/talks-manifest.json'), join(out, 'talks-manifest.json'));
for (const f of readdirSync(join(root, 'web/icons'))) copyFileSync(join(root, 'web/icons', f), join(out, 'icons', f));
console.log(`built ${out}: talk.html (public form), talks.html (manager)`);
