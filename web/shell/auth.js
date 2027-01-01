// Sign-in for a standalone Passaround manager page. Gives the page
// window.authFetch(url, opts): fetch() that waits for a Google sign-in and
// sends it as a Bearer token. Kept dependency-free: Google Identity Services
// hands over an ID token (valid about an hour, kept for this tab). If the API
// runs with a session secret, its answers carry a 30-day session of its own
// in SESSION_HEADER, kept in localStorage so every tab and every reopen is
// signed in without asking Google. The API still checks access on every
// request, and Sign out here ends it in every tab.
(() => {
  const CLIENT_ID = '{{GOOGLE_CLIENT_ID}}';
  const HEADER = '{{SESSION_HEADER}}';
  const KEY = 'passaround_id_token';       // Google ID token, this tab only
  const SESSION = 'passaround_session';    // the API's session, every tab
  const SIGNED_OUT = 'passaround_signed_out';
  const waiting = [];
  let generation = 0;   // bumped on sign-out, so a late answer can't sign back in
  const $ = (id) => document.getElementById(id);

  function claims(token) {
    try {
      const p = JSON.parse(atob(token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')));
      return p.exp * 1000 > Date.now() + 60000 ? p : null;   // under a minute left counts as expired
    } catch { return null; }
  }
  const stored = (area, key) => { try { const t = area.getItem(key); return t && claims(t) ? t : null; } catch { return null; } };
  const load = () => stored(localStorage, SESSION) || stored(sessionStorage, KEY);
  const save = (t) => { try { t ? sessionStorage.setItem(KEY, t) : sessionStorage.removeItem(KEY); } catch {} };
  const saveSession = (t) => { try { t ? localStorage.setItem(SESSION, t) : localStorage.removeItem(SESSION); } catch {} };
  function forget(t) {
    try {
      if (localStorage.getItem(SESSION) === t) saveSession(null);
      if (sessionStorage.getItem(KEY) === t) save(null);
    } catch {}
  }
  document.documentElement.classList.toggle('signed-out', !load());

  function render(message) {
    const t = load(), c = t && claims(t);
    document.documentElement.classList.toggle('signed-out', !c);
    if (!$('auth-status')) return;
    $('auth-status').textContent = message || (c ? 'Signed in as ' + c.email : '');
    if (message) $('auth-gate-msg').textContent = message;
  }

  function endSession(message, fromOtherTab) {
    generation++;
    save(null);
    saveSession(null);
    if (!fromOtherTab) { try { localStorage.setItem(SIGNED_OUT, String(Date.now())); } catch {} }
    if (window.google && google.accounts && google.accounts.id) google.accounts.id.disableAutoSelect();
    render(message);
  }

  function signedIn(t) {
    render();
    waiting.splice(0).forEach((resolve) => resolve(t));
  }

  window.addEventListener('storage', (e) => {
    if (e.key === SIGNED_OUT && e.newValue) return endSession(undefined, true);
    if (e.key !== SESSION) return;
    const t = load();
    if (t && waiting.length) signedIn(t); else render();
  });

  function token() {
    const t = load();
    if (t) return Promise.resolve(t);
    render();
    if (window.google && google.accounts && google.accounts.id) google.accounts.id.prompt();
    return new Promise((resolve) => waiting.push(resolve));
  }

  // 429: API Gateway's shared limit. Back off 1, 2, 4 s; the request never
  // ran, so sending it again is safe.
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  window.authFetch = async (url, opts = {}) => {
    let res, retried = false;
    for (let attempt = 0; ; attempt++) {
      const t = await token(), gen = generation;
      res = await fetch(url, { ...opts, headers: { ...(opts.headers || {}), Authorization: 'Bearer ' + t } });
      const s = HEADER && res.headers.get(HEADER);
      if (s && gen === generation && claims(s)) saveSession(s);
      if (res.status === 401 && !retried) {
        const body = await res.clone().json().catch(() => ({}));
        if (!body.signed_out) { retried = true; forget(t); continue; }
      }
      if (res.status !== 429 || attempt >= 3) break;
      await sleep(2 ** attempt * 1000 + Math.random() * 300);
    }
    if (res.status === 401 || res.status === 403) {
      const body = await res.clone().json().catch(() => ({}));
      if (body.signed_out) endSession(body.error || 'You were signed out.');
      else if (res.status === 401) { save(null); saveSession(null); render('Your sign-in expired. Sign in again, then retry.'); }
      else render('That Google account can\'t host talks here.');
    }
    return res;
  };

  window.addEventListener('load', () => {
    $('auth-signout').addEventListener('click', () => endSession());
    if (!CLIENT_ID) { render('Sign-in is not set up: build the page with GOOGLE_CLIENT_ID.'); return; }
    if (!window.google) { render(load() ? undefined : 'Could not load Google sign-in. Check your connection or blockers.'); return; }
    google.accounts.id.initialize({
      client_id: CLIENT_ID, auto_select: true, use_fedcm_for_prompt: true,
      callback: (resp) => { save(resp.credential); signedIn(resp.credential); },
    });
    google.accounts.id.renderButton($('auth-button'), { theme: 'outline', size: 'medium', text: 'signin_with' });
    google.accounts.id.renderButton($('auth-gate-button'), { theme: 'filled_blue', size: 'large', text: 'signin_with' });
    if (!load()) google.accounts.id.prompt();
    render();
  });
})();
