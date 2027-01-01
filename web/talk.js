// Passaround's public form: people at a talk leave their email to get its
// materials. Built for a phone in one hand at the end of a talk. The link
// carries the talk (?t=<slug>), so one page serves every talk and a new talk
// needs no deploy. The API is api/passaround.py (/signup).
(() => {
  // The host page fills these in (build.mjs does for a standalone copy).
  const endpoint = '{{PASSAROUND_API}}'.replace(/\/$/, '');
  const titleSuffix = '{{TITLE_SUFFIX}}';
  const $ = (id) => document.getElementById(id);
  const slug = new URLSearchParams(location.search).get('t') || '';
  const form = $('talk-form'), msg = $('talk-msg'), btn = $('talk-submit');
  let ticket = '', ticketAt = 0;

  const say = (text, kind) => { msg.textContent = text; msg.dataset.kind = kind || ''; };
  const showForm = (on) => { form.hidden = !on; $('talk-fine').hidden = !on; };
  const emailBad = (bad) => {
    if (bad) $('talk-email').setAttribute('aria-invalid', 'true');
    else $('talk-email').removeAttribute('aria-invalid');
  };

  async function load() {
    if (!slug) { $('talk-title').textContent = 'No talk selected'; say('Scan the code on the slide, or check the link you were given.', 'error'); return; }
    try {
      const res = await fetch(endpoint + '/signup?t=' + encodeURIComponent(slug));
      const data = await res.json();
      if (!res.ok) { $('talk-title').textContent = 'Talk not found'; say(data.error || 'Something went wrong.', 'error'); return; }
      $('talk-title').textContent = data.title;
      document.title = data.title + titleSuffix;
      // The speaker's own logo; the server only ever sends a small PNG, JPEG or WebP.
      if (/^data:image\/(png|jpeg|webp);base64,/.test(data.logo || '')) { $('talk-logo').src = data.logo; $('talk-logo').hidden = false; }
      if (!data.open) { say('Sign-ups for this talk are closed.', 'error'); return; }
      ticket = data.ticket; ticketAt = Date.now();
      showForm(true);
    } catch {
      $('talk-title').textContent = 'Talk materials';
      say('Could not reach the server. Check your connection and reload.', 'error');
    }
  }

  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    const email = $('talk-email').value.trim();
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]{2,}$/.test(email)) { emailBad(true); say('That email address doesn\'t look right.', 'error'); $('talk-email').focus(); return; }
    emailBad(false);
    btn.disabled = true; say('Sending…');
    // The server refuses forms sent within 3s of loading (bot check); with
    // autofill a person can be that quick, so just wait out the rest.
    const wait = ticketAt + 3500 - Date.now();
    if (wait > 0) await new Promise((r) => setTimeout(r, wait));
    const body = JSON.stringify({ t: slug, ticket, email, name: $('talk-name').value, website: $('talk-website').value });
    // A whole room submits at once; ride out API Gateway throttling (429).
    for (let attempt = 0; attempt < 4; attempt++) {
      try {
        const res = await fetch(endpoint + '/signup', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body });
        if (res.status === 429 || res.status >= 500) { await new Promise((r) => setTimeout(r, 800 * 2 ** attempt + Math.random() * 500)); continue; }
        const data = await res.json();
        if (res.ok) { showForm(false); say(''); $('talk-sent-to').textContent = email; $('talk-done').hidden = false; $('talk-done').focus(); return; }
        say(data.error || 'Something went wrong.', 'error'); btn.disabled = false; return;
      } catch {
        await new Promise((r) => setTimeout(r, 800 * 2 ** attempt));
      }
    }
    say('The server is busy. Wait a moment and press the button again.', 'error');
    btn.disabled = false;
  });

  $('talk-email').addEventListener('input', () => { if ($('talk-email').hasAttribute('aria-invalid')) { emailBad(false); say(''); } });
  // A typo in the address, or a second person on the same phone.
  $('talk-again').addEventListener('click', () => {
    $('talk-done').hidden = true; btn.disabled = false; $('talk-email').value = ''; showForm(true); $('talk-email').focus();
  });

  load();
})();
