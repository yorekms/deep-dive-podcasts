/* Unified Molecular Cinema Suite Chrome — Shared Top Navigation, Live Counts & GA4
 * Single source of truth across Studio, Action Cinema, Powers-of-Ten, Mechanism Lab & 3D Atlas.
 * Skips injecting nav chrome when ?embed=1 so Carrd.co & Studio iframe embeds stay uncluttered.
 */
(function () {
  if (window.__mcSuiteChromeLoaded) return;
  window.__mcSuiteChromeLoaded = true;

  function isNativeEmbed() {
    try {
      var q = new URLSearchParams(location.search);
      if (q.get('native') === '1' || q.get('no_ga') === '1' || q.get('analytics') === '0') return true;
    } catch (e) {}
    try {
      if (window.__ddDisableAnalytics === true) return true;
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.resonanceBridge) return true;
    } catch (e) {}
    try {
      if (window.parent && window.parent !== window) {
        if (window.parent.__ddDisableAnalytics === true) return true;
        if (window.parent.webkit && window.parent.webkit.messageHandlers && window.parent.webkit.messageHandlers.resonanceBridge) return true;
      }
    } catch (e) {}
    try {
      if (window.top && window.top !== window) {
        if (window.top.__ddDisableAnalytics === true) return true;
        if (window.top.webkit && window.top.webkit.messageHandlers && window.top.webkit.messageHandlers.resonanceBridge) return true;
      }
    } catch (e) {}
    return false;
  }

  var nativeEmbed = isNativeEmbed();
  if (nativeEmbed) {
    window.__ddDisableAnalytics = true;
    window['ga-disable-G-EJ2SRH8M0G'] = true;
  }

  // 1. Ensure canonical GA4 / GTM telemetry on non-local web hosts (skip native app embeds)
  try {
    if (!nativeEmbed && location.hostname !== '127.0.0.1' && location.hostname !== 'localhost' && typeof window.gtag !== 'function') {
      window.dataLayer = window.dataLayer || [];
      window.gtag = function () { window.dataLayer.push(arguments); };
      var gs = document.createElement('script');
      gs.async = true;
      gs.src = 'https://www.googletagmanager.com/gtm.js?id=GTM-PSHWV3TC';
      (document.head || document.documentElement).appendChild(gs);
      window.gtag('js', new Date());
      window.gtag('config', 'G-EJ2SRH8M0G');
    }
  } catch (e) {}

  // 2. Inside native app embeds, hide outbound links that escape /hub/cinema/ into GA-enabled hub pages and skip suite topbar
  if (nativeEmbed) {
    try {
      var nativeStyle = document.createElement('style');
      nativeStyle.id = 'mc-native-embed-css';
      nativeStyle.textContent = 'a[href="../../../"], a[href^="../?hub="] { display: none !important; }';
      (document.head || document.documentElement).appendChild(nativeStyle);
    } catch (e) {}
    return;
  }

  // 3. Skip suite topbar inside ?embed=1 iframes (Carrd online player / Studio embedded views)
  var params = new URLSearchParams(location.search);
  if (params.get('embed') === '1') return;

  // 3. Detect active portal and compute relative roots
  var scriptEl = document.currentScript;
  var path = location.pathname.replace(/\/index\.html$/i, '/');
  var portal = (scriptEl && scriptEl.getAttribute('data-mc-portal')) || '';
  if (!portal) {
    if (/\/studio\/?$/i.test(path)) portal = 'studio';
    else if (/\/action-cinema\/?$/i.test(path)) portal = 'action';
    else if (/\/powers-of-ten\/?$/i.test(path)) portal = 'powers';
    else if (/\/mechanism-lab\/?$/i.test(path)) portal = 'mechanism';
    else if (/\/pocket-lab\/?$/i.test(path)) portal = 'pocket';
    else portal = '3d';
  }

  var isSubdir = portal !== '3d';
  var cinemaRoot = isSubdir ? '../' : './';
  var hubRoot = isSubdir ? '../../../' : '../../';

  // 4. Inject unified styling
  var css = [
    ':root { --mc-nav-h: 48px; }',
    '#mc-suite-nav {',
    '  position: sticky; top: 0; z-index: 95;',
    '  display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px 12px;',
    '  min-height: var(--mc-nav-h); padding: 7px 16px;',
    '  background: rgba(4, 8, 18, 0.96);',
    '  border-bottom: 1px solid rgba(56, 189, 248, 0.28);',
    '  backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px);',
    '  box-shadow: 0 6px 24px rgba(0, 0, 0, 0.48);',
    '  font-family: Inter, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;',
    '}',
    '#mc-suite-nav * { box-sizing: border-box; }',
    '.mc-suite-brand {',
    '  display: inline-flex; align-items: center; gap: 8px;',
    '  text-decoration: none !important; color: #f8fafc !important;',
    '  font-weight: 800; font-size: 0.9rem; letter-spacing: -0.015em; white-space: nowrap;',
    '}',
    '.mc-suite-logo {',
    '  width: 24px; height: 24px; border-radius: 7px;',
    '  display: inline-flex; align-items: center; justify-content: center; font-size: 0.88rem;',
    '  background: linear-gradient(135deg, #38bdf8, #e879f9); color: #050914;',
    '  box-shadow: 0 0 14px rgba(56, 189, 248, 0.35);',
    '}',
    '.mc-suite-sub {',
    '  font-size: 0.66rem; font-weight: 700; color: #7dd3fc;',
    '  background: rgba(56, 189, 248, 0.12); border: 1px solid rgba(56, 189, 248, 0.32);',
    '  padding: 2px 7px; border-radius: 999px; letter-spacing: 0.02em;',
    '}',
    '.mc-suite-links { display: flex; align-items: center; gap: 5px; flex-wrap: wrap; }',
    '.mc-suite-tab {',
    '  display: inline-flex; align-items: center; gap: 5px;',
    '  padding: 5px 10px; border-radius: 9px;',
    '  border: 1px solid rgba(148, 163, 184, 0.24);',
    '  background: rgba(15, 23, 42, 0.78);',
    '  color: #cbd5e1 !important; text-decoration: none !important;',
    '  font-size: 0.75rem; font-weight: 700; line-height: 1.1; white-space: nowrap;',
    '  transition: all 0.15s ease;',
    '}',
    '.mc-suite-tab:hover {',
    '  border-color: rgba(56, 189, 248, 0.72); color: #ffffff !important;',
    '  background: rgba(30, 41, 59, 0.94); transform: translateY(-0.5px);',
    '}',
    '.mc-suite-tab.active {',
    '  background: linear-gradient(135deg, rgba(56, 189, 248, 0.28), rgba(232, 121, 249, 0.24));',
    '  border-color: rgba(56, 189, 248, 0.85); color: #ffffff !important;',
    '  box-shadow: 0 0 14px rgba(56, 189, 248, 0.25);',
    '}',
    '.mc-suite-tab.studio-tab:not(.active) {',
    '  border-color: rgba(232, 121, 249, 0.45); color: #f5d0fe !important;',
    '  background: rgba(88, 28, 135, 0.28);',
    '}',
    '.mc-suite-tab.hub-tab {',
    '  border-color: rgba(148, 163, 184, 0.2); color: #94a3b8 !important;',
    '  background: rgba(15, 23, 42, 0.55);',
    '}',
    '.mc-suite-cnt {',
    '  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;',
    '  font-size: 0.65rem; font-weight: 800;',
    '  padding: 1px 5px; border-radius: 999px;',
    '  background: rgba(2, 6, 23, 0.65); color: #7dd3fc;',
    '  border: 1px solid rgba(56, 189, 248, 0.28);',
    '}',
    '.mc-suite-tab.active .mc-suite-cnt { background: rgba(5, 9, 20, 0.78); color: #fde68a; border-color: rgba(250, 204, 21, 0.45); }',
    /* Harmonize legacy portal headers cleanly without breaking local controls */
    'body.mc-portal-action header.topbar, body.mc-portal-powers header.topbar, body.mc-portal-mechanism header.topbar {',
    '  position: static !important; padding: 7px 20px !important; background: rgba(8, 15, 30, 0.72) !important;',
    '}',
    'body.mc-portal-action header.topbar .nav-links, body.mc-portal-powers header.topbar .nav-links, body.mc-portal-mechanism header.topbar .nav-links { display: none !important; }',
    'body.mc-portal-action aside.playlist-rail, body.mc-portal-powers aside.playlist-rail, body.mc-portal-mechanism aside.playlist-rail {',
    '  top: calc(var(--mc-nav-h) + 12px) !important; height: calc(100vh - var(--mc-nav-h) - 24px) !important;',
    '}',
    'body.mc-portal-mechanism > header {',
    '  position: static !important; padding: 7px 20px !important; background: rgba(8, 15, 30, 0.72) !important;',
    '}',
    'body.mc-portal-mechanism > header a.back { display: none !important; }',
    'body.mc-portal-3d .topbar { top: var(--mc-nav-h) !important; }',
    'body.mc-portal-3d .topbar a.brand-pill { display: none !important; }',
    'body.mc-portal-3d .model-sidebar { top: calc(var(--mc-nav-h) + 52px) !important; height: calc(100vh - var(--mc-nav-h) - 52px) !important; }',
    '@media (max-width: 820px) {',
    '  .mc-suite-sub { display: none; }',
    '  #mc-suite-nav { padding: 6px 10px; gap: 6px; }',
    '  .mc-suite-tab { padding: 4px 8px; font-size: 0.7rem; }',
    '}'
  ].join('\n');

  var styleEl = document.createElement('style');
  styleEl.id = 'mc-suite-chrome-css';
  styleEl.textContent = css;
  (document.head || document.documentElement).appendChild(styleEl);

  function mount() {
    if (document.getElementById('mc-suite-nav')) return;
    document.body.classList.add('mc-has-suite-nav', 'mc-portal-' + portal);

    var nav = document.createElement('nav');
    nav.id = 'mc-suite-nav';
    nav.setAttribute('aria-label', 'Molecular Cinema Unified Suite Navigation');

    var tabs = [
      { key: 'studio', href: cinemaRoot + 'studio/', icon: '&#10024;', label: 'Studio Atlas', cls: 'studio-tab', cntKey: '' },
      { key: 'action', href: cinemaRoot + 'action-cinema/', icon: '&#127916;', label: 'Action Cinema', cls: '', cntKey: 'action' },
      { key: 'powers', href: cinemaRoot + 'powers-of-ten/', icon: '&#128301;', label: 'Powers of Ten', cls: '', cntKey: 'powers' },
      { key: 'mechanism', href: cinemaRoot + 'mechanism-lab/', icon: '&#9889;', label: 'Mechanism Lab', cls: '', cntKey: 'mech' },
      { key: 'pocket', href: cinemaRoot + 'pocket-lab/', icon: '&#129522;', label: 'Pocket Force Lab', cls: '', cntKey: 'pocket' },
      { key: '3d', href: cinemaRoot, icon: '&#127756;', label: '3D Atlas', cls: '', cntKey: '3d' },
      { key: 'graph', href: hubRoot + 'lexicon/?tab=graph', icon: '&#128376;&#65039;', label: '25.7M Graph', cls: 'hub-tab', cntKey: '' },
      { key: 'hub', href: hubRoot, icon: '&#127968;', label: 'Hub', cls: 'hub-tab', cntKey: '' }
    ];

    var tabsHtml = tabs.map(function (t) {
      var isAct = t.key === portal;
      var cntHtml = t.cntKey
        ? '<span class="mc-suite-cnt" data-mc-cnt="' + t.cntKey + '">&middot;</span>'
        : '';
      return '<a class="mc-suite-tab ' + t.cls + (isAct ? ' active' : '') + '" href="' + t.href + '"' +
        (isAct ? ' aria-current="page"' : '') + '>' + t.icon + ' ' + t.label + cntHtml + '</a>';
    }).join('');

    nav.innerHTML =
      '<a class="mc-suite-brand" href="' + cinemaRoot + 'studio/" title="Open the Molecule-First Unified Molecular Cinema Studio">' +
        '<span class="mc-suite-logo">&#9883;</span>' +
        '<span>Molecular Cinema</span>' +
        '<span class="mc-suite-sub">100 &mu;m &rarr; 1 &Aring;</span>' +
      '</a>' +
      '<div class="mc-suite-links">' + tabsHtml + '</div>';

    document.body.insertBefore(nav, document.body.firstChild);

    // Measure actual sticky height (handles wrapping on narrower viewports)
    function syncNavHeight() {
      var h = nav.getBoundingClientRect().height;
      if (h > 30) document.documentElement.style.setProperty('--mc-nav-h', Math.round(h) + 'px');
    }
    syncNavHeight();
    window.addEventListener('resize', syncNavHeight);

    // Load live counts dynamically from all 3 JSON feeds (cached 2 min in sessionStorage)
    function applyCounts(counts) {
      if (!counts) return;
      ['action', 'powers', '3d', 'mech', 'pocket'].forEach(function (k) {
        var el = nav.querySelector('[data-mc-cnt="' + k + '"]');
        if (el && counts[k]) el.textContent = String(counts[k]);
      });
    }

    var cacheKey = 'mc_suite_counts_v5';
    try {
      var raw = sessionStorage.getItem(cacheKey);
      if (raw) {
        var parsed = JSON.parse(raw);
        if (parsed && (Date.now() - parsed.ts) < 120000) {
          applyCounts(parsed.counts);
          return;
        }
      }
    } catch (e) {}

    var bust = '?v=' + Math.floor(Date.now() / 60000);
    Promise.all([
      fetch(cinemaRoot + 'action-cinema/films.json' + bust).then(function (r) { return r.ok ? r.json() : null; }).catch(function () { return null; }),
      fetch(cinemaRoot + 'powers-of-ten/episodes.json' + bust).then(function (r) { return r.ok ? r.json() : null; }).catch(function () { return null; }),
      fetch(cinemaRoot + 'cinema.json' + bust).then(function (r) { return r.ok ? r.json() : null; }).catch(function () { return null; }),
      fetch(cinemaRoot + 'mechanism-lab/mechanisms.json' + bust).then(function (r) { return r.ok ? r.json() : null; }).catch(function () { return null; })
    ]).then(function (res) {
      var films = (res[0] && Array.isArray(res[0].films)) ? res[0].films : [];
      var eps = (res[1] && Array.isArray(res[1].episodes)) ? res[1].episodes : [];
      var heroes = (res[2] && Array.isArray(res[2].heroes)) ? res[2].heroes : [];
      var mechs = (res[3] && Array.isArray(res[3].mechanisms)) ? res[3].mechanisms : [];
      var counts = {
        action: films.filter(function (f) { return f.status === 'live'; }).length || films.length || '',
        powers: eps.filter(function (e) { return e.status === 'live'; }).length || eps.length || '',
        mech: mechs.length || 100,
        pocket: 'pH·η',
        '3d': heroes.length || ''
      };
      applyCounts(counts);
      try { sessionStorage.setItem(cacheKey, JSON.stringify({ ts: Date.now(), counts: counts })); } catch (e) {}
    });
  }

  if (document.body) mount();
  else document.addEventListener('DOMContentLoaded', mount);
})();
