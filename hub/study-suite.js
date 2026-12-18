/*!
 * Deep Dive Podcast Network — Interactive Study Suite (v1.0.0)
 * Lazily loaded companion to hub/player.js across all 15 subject hubs (Carrd & GitHub Pages):
 *   1. Guided "Start Here" Learning Tracks (45 curated 5-episode mini-courses) + "Build My Path" Wizard
 *   2. Interactive "Pause & Predict" Worked Math (5,868 timestamped cards) + 6-Equation Live Sandbox
 *   3. 1-Page Printable Study Sheets (Episode + Track Syllabus), Anki .tsv Exporter & Educator Cite/Assign Kit
 */
(function () {
  'use strict';
  if (window.__crpStudySuiteLoaded) return;
  window.__crpStudySuiteLoaded = true;

  var B = window.__crpBridge;
  if (!B || !B.HUB) return;

  var HUB = B.HUB;
  var BASE = B.BASE;
  var A = B.accent || '#38BDF8';
  var FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif";
  var esc = B.esc;
  var fmtTime = B.fmtTime;

  var tracksCache = null;
  var wcHubCache = null;
  var wcHubLoading = false;
  var estudiaCache = null;
  var predictModeOn = true;
  var revealStepByKey = {};
  var masteryByKey = {};
  var customTrack = null;
  var shelfOpen = false;
  var wizardOpen = false;
  var activeEqKey = 'nernst';

  try {
    var savedM = JSON.parse(localStorage.getItem('crp_wc_mastery_v1') || '{}');
    if (savedM && typeof savedM === 'object') masteryByKey = savedM;
    var savedShelf = localStorage.getItem('crp_tracks_open_' + HUB);
    shelfOpen = (savedShelf === null) ? true : (savedShelf === '1');
  } catch (e) { shelfOpen = true; }

  function saveMastery() {
    try { localStorage.setItem('crp_wc_mastery_v1', JSON.stringify(masteryByKey)); } catch (e) {}
  }

  // ---------- Inject Modular Styles (Dark + Clinical Journal Light Paper) ----------
  function injectStyles() {
    if (document.getElementById('crp-study-suite-css')) return;
    var st = document.createElement('style');
    st.id = 'crp-study-suite-css';
    st.textContent = [
      '#crp-tracks-shelf{width:100%;margin:0 auto 12px auto;border-radius:14px;background:rgba(9,14,26,0.82);border:1px solid ' + A + '48;backdrop-filter:blur(12px);box-sizing:border-box;overflow:hidden;font-family:' + FONT + ';color:#F1F5F9;text-align:left}',
      '.crp-ts-head{display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;padding:10px 14px;cursor:pointer;user-select:none;background:linear-gradient(135deg,' + A + '1C,rgba(15,23,42,0.86))}',
      '.crp-ts-head:hover{background:linear-gradient(135deg,' + A + '2A,rgba(30,41,59,0.92))}',
      '.crp-ts-body{padding:12px 14px 14px 14px;border-top:1px solid rgba(255,255,255,0.09)}',
      '.crp-ts-grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:11px}',
      '@media(max-width:1060px){.crp-ts-grid{grid-template-columns:1fr}}',
      '.crp-track-card{background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.13);border-radius:13px;padding:12px 13px;display:flex;flex-direction:column;gap:8px;box-sizing:border-box}',
      '.crp-track-card:hover{border-color:' + A + '88}',
      '.crp-track-badge{display:inline-flex;align-items:center;gap:4px;font-size:9.8px;font-weight:900;text-transform:uppercase;letter-spacing:0.06em;padding:2px 8px;border-radius:999px}',
      '.crp-track-prog{height:5px;border-radius:999px;background:rgba(255,255,255,0.11);overflow:hidden;width:100%}',
      '.crp-track-prog-fill{height:100%;border-radius:999px;background:linear-gradient(90deg,' + A + ',#10B981);transition:width 0.25s ease}',
      '.crp-track-ep{display:flex;align-items:flex-start;gap:7px;padding:6px 8px;border-radius:8px;background:rgba(5,9,20,0.68);border:1px solid rgba(255,255,255,0.07);cursor:pointer;transition:all 0.14s;width:100%;text-align:left;font-family:inherit;color:#E2E8F0}',
      '.crp-track-ep:hover{border-color:' + A + ';background:rgba(30,41,59,0.92);color:#FFFFFF}',
      '.crp-track-ep.done{border-color:rgba(16,185,129,0.42);background:rgba(6,78,59,0.22)}',
      '.crp-track-num{min-width:19px;height:19px;border-radius:999px;font-size:10px;font-weight:900;display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;margin-top:1px;background:' + A + '24;color:' + A + ';border:1px solid ' + A + '55}',
      '.crp-track-ep.done .crp-track-num{background:#10B981;color:#052E16;border-color:#34D399}',
      '.crp-ts-btn{appearance:none;border:1px solid rgba(255,255,255,0.18);background:rgba(15,23,42,0.9);color:#E2E8F0;font-size:10.8px;font-weight:800;padding:5px 10px;border-radius:8px;cursor:pointer;font-family:inherit;display:inline-flex;align-items:center;gap:4px;transition:all 0.14s;text-decoration:none;white-space:nowrap}',
      '.crp-ts-btn:hover{border-color:' + A + ';color:#FFFFFF;background:#1E293B}',
      '.crp-ts-btn.primary{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      '.crp-ts-btn.primary:hover{filter:brightness(1.08);color:#090E1A}',
      '.crp-wiz-box{margin-top:11px;padding:12px 14px;border-radius:12px;background:linear-gradient(135deg,rgba(49,46,129,0.28),rgba(14,116,144,0.22));border:1px solid rgba(129,140,248,0.48)}',
      '.crp-wiz-chip{appearance:none;border:1px solid rgba(255,255,255,0.18);background:rgba(15,23,42,0.88);color:#CBD5E1;font-size:11px;font-weight:700;padding:4px 10px;border-radius:999px;cursor:pointer;font-family:inherit;transition:all 0.13s}',
      '.crp-wiz-chip.active{background:#818CF8;color:#090E1A;border-color:#C7D2FE;font-weight:800}',
      /* Worked Math Pause & Predict */
      '.crp-wc-card{padding:10px 12px;margin-bottom:9px;border-radius:11px;background:rgba(15,23,42,0.9);border:1px solid rgba(56,189,248,0.28)}',
      '.crp-wc-setup{padding:8px 10px;border-radius:8px;background:rgba(5,9,20,0.72);border-left:3px solid ' + A + ';color:#F1F5F9;font-size:11.8px;line-height:1.5;margin:6px 0}',
      '.crp-wc-step{padding:7px 10px;border-radius:8px;background:rgba(15,23,42,0.72);border:1px solid rgba(255,255,255,0.09);margin-top:6px;font-size:11.6px;line-height:1.5;color:#E2E8F0}',
      '.crp-wc-step.final{border-color:rgba(16,185,129,0.52);background:rgba(6,78,59,0.22);color:#ECFDF5}',
      '.crp-wc-input{width:100%;padding:6px 9px;border-radius:8px;border:1px solid rgba(251,191,36,0.42);background:rgba(5,9,20,0.86);color:#FEF3C7;font-size:11.5px;font-family:inherit;outline:none;box-sizing:border-box;margin:6px 0}',
      '.crp-wc-input:focus{border-color:#FBBF24}',
      /* Shared Modals (Equation Lab + Cite/Assign) */
      '.crp-ss-modal{display:none;position:fixed;inset:0;z-index:1000008;background:rgba(3,7,18,0.86);backdrop-filter:blur(10px);align-items:center;justify-content:center;padding:14px;box-sizing:border-box;font-family:' + FONT + ';text-align:left}',
      '.crp-ss-modal.open{display:flex}',
      '.crp-ss-box{width:100%;max-width:760px;max-height:88vh;overflow-y:auto;background:#090E1A;border:1px solid ' + A + '77;border-radius:18px;padding:18px 20px;color:#F8FAFC;box-shadow:0 26px 75px rgba(0,0,0,0.92)}',
      '.crp-eq-slider-row{display:grid;grid-template-columns:165px 1fr 78px;gap:10px;align-items:center;margin:7px 0;font-size:12px}',
      '@media(max-width:560px){.crp-eq-slider-row{grid-template-columns:1fr;gap:3px}}',
      '.crp-eq-readout{padding:11px 14px;border-radius:12px;background:rgba(15,23,42,0.94);border:1px solid rgba(56,189,248,0.42);margin-top:10px}',
      /* Clinical Journal Light Paper Overrides */
      'html.crp-theme-journal #crp-tracks-shelf{background:#FFFFFF !important;border:1px solid #D8E0EA !important;color:#1F2937 !important;box-shadow:0 1px 3px rgba(19,38,66,0.06)}',
      'html.crp-theme-journal .crp-ts-head{background:#F8FAFC !important;color:#132642 !important}',
      'html.crp-theme-journal .crp-ts-body{border-top-color:#E7EDF4 !important}',
      'html.crp-theme-journal .crp-track-card{background:#FAFBFD !important;border-color:#D8E0EA !important;color:#1F2937 !important}',
      'html.crp-theme-journal .crp-track-ep{background:#FFFFFF !important;border-color:#E2E8F0 !important;color:#1F2937 !important}',
      'html.crp-theme-journal .crp-track-ep:hover{border-color:#1D4E89 !important;background:#EDF2F8 !important;color:#132642 !important}',
      'html.crp-theme-journal .crp-track-prog{background:#E2E8F0 !important}',
      'html.crp-theme-journal .crp-ts-btn{background:#FFFFFF !important;color:#132642 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-ts-btn.primary{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}',
      'html.crp-theme-journal .crp-wiz-box{background:#F1F5F9 !important;border-color:#CBD5E1 !important;color:#132642 !important}',
      /* Focus Mode & Collapsible 44px Network Mega-Menu */
      'html.crp-focus-on #crp-author-cred-box, html.crp-focus-on #crp-top-hub-nav{display:none !important}',
      '#crp-focus-bar{position:sticky;top:8px;z-index:220;width:100%;max-width:1510px;margin:0 auto 14px auto;min-height:44px;padding:6px 12px;border-radius:13px;background:rgba(9,14,26,0.92);border:1px solid ' + A + '55;box-shadow:0 10px 28px rgba(0,0,0,0.44);backdrop-filter:blur(16px);display:none;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;box-sizing:border-box;font-family:' + FONT + ';color:#F1F5F9;text-align:left}',
      'html.crp-focus-on #crp-focus-bar{display:flex}',
      '.crp-fb-btn{appearance:none;border:1px solid rgba(255,255,255,0.16);background:rgba(15,23,42,0.88);color:#E2E8F0;font-size:11.5px;font-weight:800;padding:5px 10px;border-radius:9px;cursor:pointer;font-family:inherit;display:inline-flex;align-items:center;gap:5px;text-decoration:none;white-space:nowrap;transition:all 0.14s}',
      '.crp-fb-btn:hover{border-color:' + A + ';color:#FFFFFF;background:#1E293B}',
      '.crp-fb-btn.accent{background:' + A + '24;border-color:' + A + '77;color:#FFFFFF}',
      '#crp-mega-menu{display:none;position:fixed;top:62px;left:50%;transform:translateX(-50%);width:min(95vw,1040px);max-height:80vh;overflow-y:auto;z-index:1000004;background:rgba(9,14,26,0.98);border:1px solid ' + A + '77;border-radius:18px;padding:16px 18px;box-shadow:0 26px 74px rgba(0,0,0,0.92);backdrop-filter:blur(20px);color:#F8FAFC;font-family:' + FONT + ';text-align:left;box-sizing:border-box}',
      '#crp-mega-menu.open{display:block}',
      '.crp-mm-cols{display:grid;grid-template-columns:1.35fr 1fr;gap:16px}',
      '@media(max-width:780px){.crp-mm-cols{grid-template-columns:1fr}}',
      '.crp-mm-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(175px,1fr));gap:6px}',
      '.crp-mm-link{display:flex;align-items:center;gap:6px;padding:7px 10px;border-radius:9px;background:rgba(15,23,42,0.86);border:1px solid rgba(255,255,255,0.12);color:#E2E8F0;font-size:11.5px;font-weight:700;text-decoration:none;transition:all 0.14s}',
      '.crp-mm-link:hover{border-color:' + A + ';color:#FFFFFF;background:#1E293B;transform:translateY(-1px)}',
      '.crp-mm-link.active{background:' + A + '28;border-color:' + A + ';color:#FFFFFF;font-weight:900}',
      '.crp-turn-qc-btn,.crp-turn-bm-btn{appearance:none;border:1px solid rgba(255,255,255,0.14);background:rgba(15,23,42,0.82);color:#94A3B8;font-size:10px;font-weight:800;padding:1px 6px;border-radius:6px;cursor:pointer;font-family:inherit;transition:all 0.13s}',
      '.crp-turn-qc-btn:hover{border-color:' + A + ';color:#FFFFFF;background:#1E293B}',
      '.crp-turn-bm-btn:hover{border-color:#FBBF24;color:#FEF3C7;background:#1E293B}',
      '.crp-bm-pin{position:absolute;top:1px;width:8px;height:14px;margin-left:-4px;border-radius:3px;background:#FBBF24;border:1.5px solid #090E1A;box-shadow:0 0 8px rgba(251,191,36,0.85);cursor:pointer;pointer-events:auto;transition:transform 0.12s ease;padding:0}',
      '.crp-bm-pin:hover{transform:scale(1.35);background:#FEF08A}',
      'html.crp-theme-journal #crp-focus-bar{background:rgba(255,255,255,0.96) !important;border:1px solid #D8E0EA !important;border-left:3px solid #132642 !important;color:#132642 !important;box-shadow:0 4px 16px rgba(19,38,66,0.08) !important}',
      'html.crp-theme-journal .crp-fb-btn{background:#F8FAFC !important;border-color:#CBD5E1 !important;color:#132642 !important}',
      'html.crp-theme-journal .crp-fb-btn:hover{background:#EDF2F8 !important;border-color:#1D4E89 !important;color:#1D4E89 !important}',
      'html.crp-theme-journal .crp-fb-btn.accent{background:#132642 !important;border-color:#132642 !important;color:#FFFFFF !important}',
      'html.crp-theme-journal #crp-mega-menu{background:#FFFFFF !important;border-color:#CBD5E1 !important;color:#132642 !important;box-shadow:0 22px 60px rgba(19,38,66,0.22) !important}',
      'html.crp-theme-journal .crp-mm-link{background:#F8FAFC !important;border-color:#D8E0EA !important;color:#1F2937 !important}',
      'html.crp-theme-journal .crp-mm-link:hover{background:#EDF2F8 !important;border-color:#1D4E89 !important;color:#132642 !important}',
      'html.crp-theme-journal .crp-mm-link.active{background:#132642 !important;border-color:#132642 !important;color:#FFFFFF !important}'
    ].join('\n');
    document.head.appendChild(st);
  }

  // ---------- Lazy Loaders ----------
  function ensureTracks() {
    if (tracksCache) return Promise.resolve(tracksCache);
    return B.fetchJSON(BASE + 'learning-tracks.json')
      .then(function (d) { tracksCache = d || { hubs: {} }; return tracksCache; })
      .catch(function () { tracksCache = { hubs: {} }; return tracksCache; });
  }

  function ensureWorkedCalcs() {
    if (wcHubCache) return Promise.resolve(wcHubCache);
    if (wcHubLoading) return new Promise(function (res) { setTimeout(function () { res(wcHubCache || { episodes: {} }); }, 400); });
    wcHubLoading = true;
    return B.fetchJSON(BASE + 'worked-calculations/' + encodeURIComponent(HUB) + '.json')
      .then(function (d) {
        wcHubLoading = false;
        wcHubCache = d || { episodes: {} };
        syncMathTabBadge();
        return wcHubCache;
      })
      .catch(function () {
        wcHubLoading = false;
        wcHubCache = { episodes: {} };
        return wcHubCache;
      });
  }

  function ensureEstudiaDeck() {
    if (estudiaCache) return Promise.resolve(estudiaCache);
    return B.fetchJSON(BASE + 'estudia-decks/' + encodeURIComponent(HUB) + '.json')
      .then(function (d) { estudiaCache = d || { episodes: {} }; return estudiaCache; })
      .catch(function () { estudiaCache = { episodes: {} }; return estudiaCache; });
  }

  function syncMathTabBadge() {
    var btn = document.getElementById('crp-tr-math-tab');
    if (!btn) return;
    var ctx = B.getCurrentEpisodeContext();
    var did = ctx && ctx.driveId;
    var cards = (wcHubCache && wcHubCache.episodes && did) ? (wcHubCache.episodes[did] || []) : [];
    btn.innerHTML = cards.length ? ('&#129518; Worked Math (' + cards.length + ')') : '&#129518; Worked Math';
  }

  // ========================================================================
  // 1. GUIDED "START HERE" LEARNING TRACKS + "BUILD MY PATH" WIZARD
  // ========================================================================
  function buildCustomTrackFromWizard(role, style, kw) {
    var allEps = [];
    var seen = {};
    (B.cfg.sections || []).forEach(function (sec) {
      var sName = sec.pill || sec.heading || '';
      (sec.episodes || []).forEach(function (ep) {
        if (!ep || !ep.id || seen[ep.id] || !ep.gh) return;
        if (ep.id.indexOf('trial-') === 0 || ep.id.indexOf('atlas-') === 0) return;
        seen[ep.id] = 1;
        allEps.push({ ep: ep, sec: sName });
      });
    });

    var kwLow = String(kw || '').trim().toLowerCase();
    var wcMap = (wcHubCache && wcHubCache.episodes) ? wcHubCache.episodes : {};
    var scored = allEps.map(function (item) {
      var ep = item.ep;
      var hay = ((ep.label || '') + ' ' + (ep.notes || '') + ' ' + item.sec + ' ' + (ep.tag || '')).toLowerCase();
      var sc = 0;
      if (!ep.homeHub || ep.homeHub === HUB) sc += 8;
      if (!B.isEpisodeDone(ep.id)) sc += 6; // prefer unheard episodes!
      var wcN = (wcMap[ep.id] || []).length;
      var pdbN = Array.isArray(ep.pdbs) ? ep.pdbs.length : 0;

      if (style === 'math3d') {
        if (wcN > 0) sc += 18 + Math.min(wcN, 3) * 3;
        if (pdbN > 0) sc += 14 + Math.min(pdbN, 4) * 2;
      } else if (style === 'warts') {
        if (ep.trial && ep.trial.forensic_warts && (ep.trial.forensic_warts.alert_level === 'retracted-withdrawn' || ep.trial.forensic_warts.alert_level === 'major-wart')) sc += 24;
        if (/(wart|fail|retract|trap|myth|mimic|false|bias|crisis|death|poison|error|debate)/i.test(hay)) sc += 14;
      } else {
        // story-first foundations
        if (/(101|why|how|evolution|origin|mystery|classic|shoulders|giants|double jeopardy)/i.test(hay)) sc += 11;
        if ((ep.label || '').length >= 25 && (ep.label || '').length <= 115) sc += 5;
      }

      if (role === 'researcher' && (wcN > 0 || pdbN > 0)) sc += 9;
      if (role === 'clinical' && /(clinical|patient|bedside|trial|drug|lab|icu|diagnosis|safety|dose)/i.test(hay)) sc += 10;
      if (role === 'student' && /(foundation|mechanism|pathway|receptor|channel|bayes|cell|enzyme)/i.test(hay)) sc += 8;

      if (kwLow) {
        var toks = kwLow.split(/\s+/).filter(Boolean);
        toks.forEach(function (t) {
          if ((ep.label || '').toLowerCase().indexOf(t) !== -1) sc += 28;
          else if (hay.indexOf(t) !== -1) sc += 15;
        });
      }
      return { item: item, sc: sc, wcN: wcN, pdbN: pdbN };
    });

    scored.sort(function (a, b) { return b.sc - a.sc; });
    var picked = scored.slice(0, 5).map(function (x) {
      return {
        id: x.item.ep.id,
        title: x.item.ep.label || x.item.ep.title || 'Episode',
        sec: x.item.sec,
        gh: x.item.ep.gh || '',
        durMin: 48,
        wcCount: x.wcN,
        pdbCount: x.pdbN,
        has3d: false,
        tldr: ''
      };
    });

    var roleLbl = { curious: 'Curious Listener', student: 'Student', clinical: 'Pre-Med / Clinical', researcher: 'Researcher' }[role] || 'Custom';
    var styleLbl = { story: 'Story-First', math3d: 'Worked Math & 3D', warts: 'Clinical & Warts-and-All' }[style] || 'Tailored';
    customTrack = {
      id: HUB + '-custom',
      level: 'Personalized',
      badge: 'Your Path',
      title: roleLbl + ' · ' + styleLbl + (kwLow ? (' (“' + kw.trim() + '”)') : ' 5-Episode Track'),
      goal: 'Custom-assembled from live unheard episodes in this hub tailored to your background and learning style.',
      totalMin: picked.length * 48,
      episodes: picked
    };
    renderTracksShelf();
  }

  function renderTrackCardHTML(tr, isCustom) {
    var eps = tr.episodes || [];
    var doneCnt = 0;
    eps.forEach(function (e) { if (B.isEpisodeDone(e.id)) doneCnt++; });
    var pct = eps.length ? Math.round((doneCnt / eps.length) * 100) : 0;
    var badgeColors = {
      'Start Here': 'background:rgba(16,185,129,0.20);color:#6EE7B7;border:1px solid rgba(52,211,153,0.48);',
      'Your Path': 'background:rgba(129,140,248,0.22);color:#C7D2FE;border:1px solid rgba(165,180,252,0.55);'
    };
    var bStyle = badgeColors[tr.badge] || ('background:' + A + '22;color:' + A + ';border:1px solid ' + A + '55;');
    var hrs = (tr.totalMin / 60).toFixed(1);

    var epRows = eps.map(function (e, idx) {
      var done = B.isEpisodeDone(e.id);
      var metaChips = [];
      if (e.durMin) metaChips.push(e.durMin + 'm');
      if (e.wcCount > 0) metaChips.push('&#129518; ' + e.wcCount + ' math');
      if (e.pdbCount > 0) metaChips.push('&#129516; ' + e.pdbCount + ' PDB');
      return '<button type="button" class="crp-track-ep' + (done ? ' done' : '') + '" data-track-play="' + esc(e.id) + '" data-track-sec="' + esc(e.sec || '') + '" data-track-gh="' + esc(e.gh || '') + '" data-track-title="' + esc(e.title) + '">' +
        '<span class="crp-track-num">' + (done ? '&#10003;' : (idx + 1)) + '</span>' +
        '<span style="flex:1;min-width:0;">' +
          '<span style="display:block;font-size:11.6px;font-weight:700;line-height:1.3;">' + esc(e.title.length > 86 ? (e.title.slice(0, 83) + '…') : e.title) + '</span>' +
          (metaChips.length ? '<span style="display:block;font-size:10px;opacity:0.74;margin-top:2px;">' + metaChips.join(' &bull; ') + '</span>' : '') +
        '</span>' +
      '</button>';
    }).join('');

    return '<div class="crp-track-card"' + (isCustom ? ' style="border-color:rgba(129,140,248,0.65);grid-column:1/-1;"' : '') + '>' +
      '<div style="display:flex;align-items:center;justify-content:space-between;gap:6px;flex-wrap:wrap;">' +
        '<span class="crp-track-badge" style="' + bStyle + '">' + esc(tr.badge || tr.level) + '</span>' +
        '<span style="font-size:10.5px;font-weight:700;opacity:0.78;">' + eps.length + ' eps &bull; ~' + hrs + 'h &bull; ' + doneCnt + '/' + eps.length + ' done</span>' +
      '</div>' +
      '<div style="font-size:14px;font-weight:900;line-height:1.28;">' + esc(tr.title) + '</div>' +
      '<div style="font-size:11.3px;opacity:0.84;line-height:1.42;">' + esc(tr.goal) + '</div>' +
      '<div class="crp-track-prog" title="' + pct + '% completed"><div class="crp-track-prog-fill" style="width:' + pct + '%;"></div></div>' +
      '<div style="display:flex;flex-direction:column;gap:5px;margin-top:2px;">' + epRows + '</div>' +
      '<div style="display:flex;flex-wrap:wrap;gap:5px;margin-top:auto;padding-top:6px;border-top:1px solid rgba(255,255,255,0.08);">' +
        '<button type="button" class="crp-ts-btn primary" data-track-next="' + esc(tr.id) + '">&#9654; ' + (doneCnt > 0 && doneCnt < eps.length ? 'Resume Track' : 'Start Track') + '</button>' +
        '<button type="button" class="crp-ts-btn" data-track-syllabus="' + esc(tr.id) + '" title="Open crisp 1-Page Printable Track Syllabus">&#128196; Syllabus</button>' +
        '<button type="button" class="crp-ts-btn" data-track-anki="' + esc(tr.id) + '" title="Export all flashcards for this 5-episode track as Anki .tsv">&#127183; Track Anki</button>' +
      '</div>' +
    '</div>';
  }

  function findTrackById(tid) {
    if (customTrack && customTrack.id === tid) return customTrack;
    var list = (tracksCache && tracksCache.hubs && tracksCache.hubs[HUB]) || [];
    for (var i = 0; i < list.length; i++) if (list[i].id === tid) return list[i];
    return null;
  }

  function renderTracksShelf() {
    var mount = document.getElementById('crp-tracks-mount');
    if (!mount) return;
    var list = (tracksCache && tracksCache.hubs && tracksCache.hubs[HUB]) || [];
    if (!list.length) return;

    var html = '<div id="crp-tracks-shelf">' +
      '<div class="crp-ts-head" id="crp-ts-toggle">' +
        '<div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">' +
          '<span style="font-size:15px;">&#129517;</span>' +
          '<div>' +
            '<div style="font-size:13px;font-weight:900;line-height:1.2;">New Here? Start With a Guided 5-Episode Learning Track</div>' +
            '<div style="font-size:11px;opacity:0.80;">Curated Foundations &rarr; Mechanistic &rarr; Frontier mini-courses with progress tracking, printable syllabi &amp; Anki decks</div>' +
          '</div>' +
        '</div>' +
        '<div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap;">' +
          '<button type="button" class="crp-ts-btn" id="crp-open-eq-lab-top" style="border-color:rgba(56,189,248,0.55);color:#7DD3FC;">&#129514; Equation Sandbox</button>' +
          '<button type="button" class="crp-ts-btn" id="crp-open-wiz-btn" style="border-color:rgba(167,139,250,0.60);color:#DDD6FE;">&#10024; Build My Path</button>' +
          '<span style="font-size:11.5px;font-weight:800;opacity:0.82;padding:0 4px;">' + (shelfOpen ? '&#9650; Hide' : '&#9660; Show ' + list.length + ' Tracks') + '</span>' +
        '</div>' +
      '</div>';

    if (shelfOpen) {
      html += '<div class="crp-ts-body">';
      if (wizardOpen) {
        html += '<div class="crp-wiz-box">' +
          '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-bottom:8px;">' +
            '<div style="font-size:12.5px;font-weight:900;">&#10024; 3-Click Personalized Study Path Builder</div>' +
            '<button type="button" class="crp-ts-btn" id="crp-wiz-close">&times; Close</button>' +
          '</div>' +
          '<div style="display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin-bottom:7px;">' +
            '<span style="font-size:11px;font-weight:800;opacity:0.8;">1. Background:</span>' +
            '<button type="button" class="crp-wiz-chip active" data-w-role="curious">Curious Listener</button>' +
            '<button type="button" class="crp-wiz-chip" data-w-role="student">Student</button>' +
            '<button type="button" class="crp-wiz-chip" data-w-role="clinical">Pre-Med / Clinical</button>' +
            '<button type="button" class="crp-wiz-chip" data-w-role="researcher">Researcher</button>' +
          '</div>' +
          '<div style="display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin-bottom:8px;">' +
            '<span style="font-size:11px;font-weight:800;opacity:0.8;">2. Focus Style:</span>' +
            '<button type="button" class="crp-wiz-chip active" data-w-style="story">Story-First Foundations</button>' +
            '<button type="button" class="crp-wiz-chip" data-w-style="math3d">Worked Math &amp; 3D Structures</button>' +
            '<button type="button" class="crp-wiz-chip" data-w-style="warts">Clinical Audits &amp; Warts-and-All</button>' +
          '</div>' +
          '<div style="display:flex;flex-wrap:wrap;gap:7px;align-items:center;">' +
            '<input id="crp-wiz-kw" type="text" placeholder="3. Optional keyword (e.g. sodium, ferroptosis, bayes, troponin)..." style="flex:1;min-width:210px;padding:6px 10px;border-radius:8px;border:1px solid rgba(255,255,255,0.22);background:rgba(5,9,20,0.88);color:#F8FAFC;font-size:12px;font-family:inherit;outline:none;" />' +
            '<button type="button" id="crp-wiz-go" class="crp-ts-btn primary">Generate My 5-Episode Track &rarr;</button>' +
          '</div>' +
        '</div>';
      }
      html += '<div class="crp-ts-grid" style="margin-top:' + (wizardOpen ? '11px' : '0') + ';">';
      if (customTrack) html += renderTrackCardHTML(customTrack, true);
      list.forEach(function (tr) { html += renderTrackCardHTML(tr, false); });
      html += '</div></div>';
    }
    html += '</div>';
    mount.innerHTML = html;

    var toggleEl = document.getElementById('crp-ts-toggle');
    if (toggleEl) {
      toggleEl.addEventListener('click', function (ev) {
        if (ev.target.closest('#crp-open-wiz-btn, #crp-open-eq-lab-top')) return;
        shelfOpen = !shelfOpen;
        try { localStorage.setItem('crp_tracks_open_' + HUB, shelfOpen ? '1' : '0'); } catch (e) {}
        renderTracksShelf();
      });
    }
    var eqTop = document.getElementById('crp-open-eq-lab-top');
    if (eqTop) eqTop.addEventListener('click', function (ev) { ev.stopPropagation(); openEquationSandboxModal(); });
    var wizBtn = document.getElementById('crp-open-wiz-btn');
    if (wizBtn) wizBtn.addEventListener('click', function (ev) {
      ev.stopPropagation();
      shelfOpen = true;
      wizardOpen = !wizardOpen;
      ensureWorkedCalcs();
      renderTracksShelf();
    });
    var wizClose = document.getElementById('crp-wiz-close');
    if (wizClose) wizClose.addEventListener('click', function () { wizardOpen = false; renderTracksShelf(); });

    if (wizardOpen) {
      var selRole = 'curious', selStyle = 'story';
      mount.querySelectorAll('[data-w-role]').forEach(function (b) {
        b.addEventListener('click', function () {
          selRole = b.getAttribute('data-w-role');
          mount.querySelectorAll('[data-w-role]').forEach(function (x) { x.classList.toggle('active', x === b); });
        });
      });
      mount.querySelectorAll('[data-w-style]').forEach(function (b) {
        b.addEventListener('click', function () {
          selStyle = b.getAttribute('data-w-style');
          mount.querySelectorAll('[data-w-style]').forEach(function (x) { x.classList.toggle('active', x === b); });
        });
      });
      var wizGo = document.getElementById('crp-wiz-go');
      if (wizGo) wizGo.addEventListener('click', function () {
        var kw = (document.getElementById('crp-wiz-kw') || {}).value || '';
        ensureWorkedCalcs().then(function () { buildCustomTrackFromWizard(selRole, selStyle, kw); });
      });
    }

    mount.querySelectorAll('[data-track-play]').forEach(function (b) {
      b.addEventListener('click', function () {
        B.playEpisode(b.getAttribute('data-track-play'), b.getAttribute('data-track-title'), b.getAttribute('data-track-gh'), b.getAttribute('data-track-sec'), 0);
      });
    });
    mount.querySelectorAll('[data-track-next]').forEach(function (b) {
      b.addEventListener('click', function () {
        var tr = findTrackById(b.getAttribute('data-track-next'));
        if (!tr || !tr.episodes.length) return;
        var nextEp = tr.episodes.find(function (e) { return !B.isEpisodeDone(e.id); }) || tr.episodes[0];
        B.playEpisode(nextEp.id, nextEp.title, nextEp.gh, nextEp.sec, 0);
      });
    });
    mount.querySelectorAll('[data-track-syllabus]').forEach(function (b) {
      b.addEventListener('click', function () {
        var tr = findTrackById(b.getAttribute('data-track-syllabus'));
        if (tr) openPrintableTrackSyllabus(tr);
      });
    });
    mount.querySelectorAll('[data-track-anki]').forEach(function (b) {
      b.addEventListener('click', function () {
        var tr = findTrackById(b.getAttribute('data-track-anki'));
        if (tr) exportTrackAnkiTSV(tr, b);
      });
    });
  }

  // ========================================================================
  // 2. INTERACTIVE "PAUSE & PREDICT" WORKED MATH + 6-EQUATION SANDBOX
  // ========================================================================
  function renderWorkedMathTab(container) {
    if (!container) return;
    var ctx = B.getCurrentEpisodeContext();
    var did = ctx && ctx.driveId;
    var hdr = '<div style="display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px;padding:8px 11px;margin-bottom:9px;background:linear-gradient(135deg,rgba(14,116,144,0.34),rgba(49,46,129,0.28));border:1px solid rgba(56,189,248,0.48);border-radius:10px;">' +
      '<div style="flex:1;min-width:190px;">' +
        '<div style="font-size:10px;font-weight:900;color:#7DD3FC;text-transform:uppercase;letter-spacing:0.06em;">&#129518; Quantitative Worked Calculations &bull; Active Recall</div>' +
        '<div style="font-size:11.3px;color:#E2E8F0;">Pause the audio, predict the order-of-magnitude answer, then step through each derivation line by line.</div>' +
      '</div>' +
      '<div style="display:flex;gap:5px;flex-wrap:wrap;">' +
        '<button type="button" id="crp-wc-mode-toggle" class="crp-ts-btn' + (predictModeOn ? ' primary' : '') + '">' + (predictModeOn ? '&#129504; Pause &amp; Predict: ON' : '&#128220; Full Derivation View') + '</button>' +
        '<button type="button" id="crp-wc-open-sandbox" class="crp-ts-btn" style="border-color:rgba(251,191,36,0.58);color:#FDE68A;">&#129514; 6-Equation Sandbox</button>' +
      '</div>' +
    '</div>';

    if (!wcHubCache) {
      container.innerHTML = hdr + '<div style="color:#94A3B8;padding:8px 2px;">Loading Worked Calculations for this hub&hellip;</div>';
      ensureWorkedCalcs().then(function () { renderWorkedMathTab(container); });
      return;
    }

    var cards = (wcHubCache.episodes && did) ? (wcHubCache.episodes[did] || []) : [];
    var body = '';
    if (!cards.length) {
      var epCount = Object.keys(wcHubCache.episodes || {}).length;
      body = '<div style="padding:10px 12px;border-radius:10px;background:rgba(15,23,42,0.82);border:1px solid rgba(255,255,255,0.09);color:#CBD5E1;font-size:12px;line-height:1.5;">' +
        'This episode focuses on conceptual &amp; narrative evidence rather than a formal Worked Calculation Pause. ' +
        '<strong>' + epCount + ' episodes</strong> in this hub include step-by-step Worked Math — or click <strong>&#129514; 6-Equation Sandbox</strong> above to experiment live with Nernst, Woodhull Mg<sup>2+</sup> block, Bayesian diagnostic odds, Henderson-Hasselbalch ionization, Michaelis-Menten, and NNT sliders.' +
      '</div>';
    } else {
      cards.forEach(function (card, ci) {
        var cKey = did + ':' + ci;
        var steps = Array.isArray(card.steps) ? card.steps : [];
        var setup = steps.length ? steps[0] : '';
        var rest = steps.length > 1 ? steps.slice(1) : [];
        var rev = predictModeOn ? (revealStepByKey[cKey] || 0) : rest.length;
        var mState = masteryByKey[cKey] || '';

        body += '<div class="crp-wc-card">';
        body += '<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:8px;flex-wrap:wrap;margin-bottom:5px;">' +
          '<div style="font-size:12.6px;font-weight:800;color:#FFFFFF;flex:1;min-width:200px;line-height:1.34;">' + esc(card.title || ('Worked Calculation #' + (ci + 1))) + '</div>' +
          '<div style="display:flex;gap:5px;flex-wrap:wrap;">' +
            (card.timestampSec != null ? '<button type="button" class="crp-mini-chip crp-wc-jump" data-seek-sec="' + Number(card.timestampSec) + '">&#9654; Hear @ ' + esc(card.timestampLabel || fmtTime(card.timestampSec)) + '</button>' : '') +
            (mState === 'got' ? '<span style="font-size:10px;font-weight:800;color:#6EE7B7;background:rgba(16,185,129,0.18);border:1px solid rgba(52,211,153,0.48);padding:2px 7px;border-radius:999px;">&#10003; Mastered</span>' : '') +
          '</div>' +
        '</div>';

        if (setup) {
          body += '<div class="crp-wc-setup"><strong style="color:' + A + ';font-size:10.5px;text-transform:uppercase;letter-spacing:0.05em;display:block;margin-bottom:2px;">Setup &amp; Quantitative Challenge</strong>' + B.linkifyScientificText(setup) + '</div>';
        }

        if (predictModeOn && rest.length > 0) {
          body += '<input type="text" class="crp-wc-input" data-wc-key="' + esc(cKey) + '" placeholder="Pause &amp; predict: jot your expected value, direction, or bottleneck before revealing Step ' + Math.min(rev + 1, rest.length) + '..." />';
        }

        for (var si = 0; si < rev && si < rest.length; si++) {
          var isFinal = (si === rest.length - 1);
          body += '<div class="crp-wc-step' + (isFinal ? ' final' : '') + '">' +
            '<span style="font-size:10px;font-weight:900;color:' + (isFinal ? '#6EE7B7' : '#7DD3FC') + ';text-transform:uppercase;letter-spacing:0.05em;margin-right:6px;">' + (isFinal ? 'Final Result (Step ' + (si + 1) + '/' + rest.length + ')' : 'Step ' + (si + 1) + '/' + rest.length) + ':</span>' +
            B.linkifyScientificText(rest[si]) +
          '</div>';
        }

        if (predictModeOn && rest.length > 0) {
          body += '<div style="display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin-top:8px;">';
          if (rev < rest.length) {
            body += '<button type="button" class="crp-ts-btn primary crp-wc-reveal-next" data-wc-key="' + esc(cKey) + '" data-wc-max="' + rest.length + '">&#128269; Reveal Step ' + (rev + 1) + ' of ' + rest.length + '</button>';
            body += '<button type="button" class="crp-ts-btn crp-wc-reveal-all" data-wc-key="' + esc(cKey) + '" data-wc-max="' + rest.length + '">Reveal All</button>';
          } else {
            body += '<button type="button" class="crp-ts-btn crp-wc-reset" data-wc-key="' + esc(cKey) + '">&#8634; Hide &amp; Try Again</button>';
            body += '<button type="button" class="crp-ts-btn crp-wc-grade" data-wc-key="' + esc(cKey) + '" data-wc-val="got" style="' + (mState === 'got' ? 'background:#10B981;color:#052E16;border-color:#34D399;' : 'border-color:rgba(16,185,129,0.55);color:#6EE7B7;') + '">&#10003; Nailed It</button>';
            body += '<button type="button" class="crp-ts-btn crp-wc-grade" data-wc-key="' + esc(cKey) + '" data-wc-val="review" style="' + (mState === 'review' ? 'background:#F59E0B;color:#1C1003;border-color:#FDE68A;' : 'border-color:rgba(251,191,36,0.52);color:#FDE68A;') + '">&#128257; Review Later</button>';
          }
          body += '</div>';
        }
        body += '</div>';
      });
    }

    container.innerHTML = hdr + body;

    var mBtn = document.getElementById('crp-wc-mode-toggle');
    if (mBtn) mBtn.addEventListener('click', function () { predictModeOn = !predictModeOn; renderWorkedMathTab(container); });
    var sbBtn = document.getElementById('crp-wc-open-sandbox');
    if (sbBtn) sbBtn.addEventListener('click', openEquationSandboxModal);

    container.querySelectorAll('.crp-wc-jump').forEach(function (b) {
      b.addEventListener('click', function () { B.seekTo(parseFloat(b.getAttribute('data-seek-sec') || '0') || 0); });
    });
    container.querySelectorAll('.crp-wc-reveal-next').forEach(function (b) {
      b.addEventListener('click', function () {
        var k = b.getAttribute('data-wc-key');
        var mx = parseInt(b.getAttribute('data-wc-max') || '1', 10);
        revealStepByKey[k] = Math.min(mx, (revealStepByKey[k] || 0) + 1);
        renderWorkedMathTab(container);
      });
    });
    container.querySelectorAll('.crp-wc-reveal-all').forEach(function (b) {
      b.addEventListener('click', function () {
        revealStepByKey[b.getAttribute('data-wc-key')] = parseInt(b.getAttribute('data-wc-max') || '1', 10);
        renderWorkedMathTab(container);
      });
    });
    container.querySelectorAll('.crp-wc-reset').forEach(function (b) {
      b.addEventListener('click', function () {
        revealStepByKey[b.getAttribute('data-wc-key')] = 0;
        renderWorkedMathTab(container);
      });
    });
    container.querySelectorAll('.crp-wc-grade').forEach(function (b) {
      b.addEventListener('click', function () {
        masteryByKey[b.getAttribute('data-wc-key')] = b.getAttribute('data-wc-val');
        saveMastery();
        renderWorkedMathTab(container);
      });
    });
  }

  // ---------- Interactive 6-Equation Biomedical Sandbox Modal ----------
  var eqState = {
    nernst: { ion: 'K+', z: 1, tempC: 37, co: 4.0, ci: 140 },
    woodhull: { vm: -65, mg: 1.0 },
    bayes: { prev: 2.0, sens: 92.0, spec: 95.0 },
    hh: { kind: 'base', pka: 7.9, ph: 7.4 },
    mm: { conc: 50, km: 25, hill: 1.0 },
    nnt: { cer: 20.0, eer: 14.0 }
  };

  function ensureSandboxModal() {
    var el = document.getElementById('crp-eq-sandbox-modal');
    if (el) return el;
    el = document.createElement('div');
    el.id = 'crp-eq-sandbox-modal';
    el.className = 'crp-ss-modal';
    el.setAttribute('role', 'dialog');
    el.setAttribute('aria-modal', 'true');
    el.setAttribute('aria-label', 'Interactive Biomedical Equation Sandbox');
    el.innerHTML = '<div class="crp-ss-box" id="crp-eq-sandbox-box"></div>';
    document.body.appendChild(el);
    el.addEventListener('click', function (ev) { if (ev.target === el) el.classList.remove('open'); });
    return el;
  }

  function openEquationSandboxModal(presetKey) {
    if (presetKey && eqState[presetKey]) activeEqKey = presetKey;
    var modal = ensureSandboxModal();
    renderEquationSandbox();
    modal.classList.add('open');
  }

  function renderEquationSandbox() {
    var box = document.getElementById('crp-eq-sandbox-box');
    if (!box) return;
    var tabs = [
      ['nernst', '⚡ Nernst Potential'],
      ['woodhull', '🧲 Woodhull Mg²⁺ Block'],
      ['bayes', '📊 Bayesian Post-Test'],
      ['hh', '🧪 Henderson-Hasselbalch'],
      ['mm', '💊 Michaelis-Menten / IC50'],
      ['nnt', '🏥 Clinical Trial NNT']
    ];
    var tabHtml = tabs.map(function (t) {
      return '<button type="button" class="crp-ts-btn' + (activeEqKey === t[0] ? ' primary' : '') + '" data-eq-tab="' + t[0] + '">' + t[1] + '</button>';
    }).join('');

    var body = '';
    if (activeEqKey === 'nernst') {
      var s = eqState.nernst;
      var T = s.tempC + 273.15;
      var eMv = (8.31446 * T / (s.z * 96485.33)) * Math.log(Math.max(0.0001, s.co) / Math.max(0.0001, s.ci)) * 1000;
      body =
        '<div style="display:flex;gap:5px;flex-wrap:wrap;margin-bottom:8px;">' +
          '<button type="button" class="crp-ts-btn" data-n-pre="K">K⁺ (4 / 140 mM)</button>' +
          '<button type="button" class="crp-ts-btn" data-n-pre="Na">Na⁺ (145 / 12 mM)</button>' +
          '<button type="button" class="crp-ts-btn" data-n-pre="Ca">Ca²⁺ (1.5 / 0.0001 mM)</button>' +
          '<button type="button" class="crp-ts-btn" data-n-pre="Cl">Cl⁻ (110 / 10 mM)</button>' +
        '</div>' +
        '<div class="crp-eq-slider-row"><span>Extracellular [C]ₒ (mM)</span><input type="range" id="eq-co" min="0.5" max="160" step="0.5" value="' + s.co + '" /><strong>' + s.co + ' mM</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Intracellular [C]ᵢ (mM)</span><input type="range" id="eq-ci" min="0.1" max="160" step="0.5" value="' + s.ci + '" /><strong>' + s.ci + ' mM</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Temperature (°C)</span><input type="range" id="eq-temp" min="20" max="42" step="0.5" value="' + s.tempC + '" /><strong>' + s.tempC + ' °C</strong></div>' +
        '<div class="crp-eq-readout">' +
          '<div style="font-size:11px;color:#94A3B8;font-weight:800;">NERNST EQUILIBRIUM POTENTIAL (z = ' + (s.z > 0 ? '+' + s.z : s.z) + ')</div>' +
          '<div style="font-size:28px;font-weight:900;color:#38BDF8;margin:3px 0;">E = ' + eMv.toFixed(1) + ' mV</div>' +
          '<div style="font-size:12px;color:#CBD5E1;">Notice how raising extracellular K⁺ from 4.0 to 8.0 mM depolarizes E<sub>K</sub> by +18.5 mV — pushing cardiac myocytes toward fatal sodium-channel inactivation!</div>' +
        '</div>';
    } else if (activeEqKey === 'woodhull') {
      var w = eqState.woodhull;
      // Jahr & Stevens (1990): I_rel = 1 / (1 + ([Mg]/3.57) * exp(-0.062 * Vm))
      var openFrac = 1 / (1 + (w.mg / 3.57) * Math.exp(-0.062 * w.vm));
      var pctOpen = openFrac * 100;
      var zone = w.mg < 0.7 ? 'Hypomagnesemic — weak NMDA pore shield' : (w.mg <= 1.2 ? 'Physiologic baseline CSF/serum ionized Mg²⁺' : (w.mg <= 2.4 ? 'Antenatal neuroprotection range (strong hyperpolarized block)' : 'Toxicity cliff — risk of areflexia & respiratory depression!'));
      body =
        '<div class="crp-eq-slider-row"><span>Membrane Voltage Vₘ</span><input type="range" id="eq-vm" min="-90" max="40" step="1" value="' + w.vm + '" /><strong>' + w.vm + ' mV</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Free [Mg²⁺]ₒ (mM)</span><input type="range" id="eq-mg" min="0.1" max="4.0" step="0.05" value="' + w.mg + '" /><strong>' + w.mg.toFixed(2) + ' mM</strong></div>' +
        '<div class="crp-eq-readout">' +
          '<div style="font-size:11px;color:#94A3B8;font-weight:800;">JAHR-STEVENS / WOODHULL NMDA UNBLOCKED FRACTION</div>' +
          '<div style="font-size:28px;font-weight:900;color:' + (pctOpen > 40 ? '#FB7185' : '#34D399') + ';margin:3px 0;">' + pctOpen.toFixed(1) + '% Open (' + (100 - pctOpen).toFixed(1) + '% Blocked)</div>' +
          '<div style="height:10px;border-radius:999px;background:#1E293B;overflow:hidden;margin:6px 0;"><div style="height:100%;width:' + pctOpen.toFixed(1) + '%;background:linear-gradient(90deg,#38BDF8,#FB7185);"></div></div>' +
          '<div style="font-size:12px;color:#FDE68A;font-weight:700;">' + zone + '</div>' +
        '</div>';
    } else if (activeEqKey === 'bayes') {
      var b = eqState.bayes;
      var p = b.prev / 100, se = b.sens / 100, sp = b.spec / 100;
      var tp = p * se, fp = (1 - p) * (1 - sp), fn = p * (1 - se), tn = (1 - p) * sp;
      var ppv = (tp / Math.max(1e-9, tp + fp)) * 100;
      var npv = (tn / Math.max(1e-9, tn + fn)) * 100;
      var lrPos = se / Math.max(1e-6, 1 - sp);
      body =
        '<div class="crp-eq-slider-row"><span>Pre-Test Prevalence</span><input type="range" id="eq-prev" min="0.1" max="50" step="0.1" value="' + b.prev + '" /><strong>' + b.prev.toFixed(1) + '%</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Test Sensitivity</span><input type="range" id="eq-sens" min="50" max="99.9" step="0.1" value="' + b.sens + '" /><strong>' + b.sens.toFixed(1) + '%</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Test Specificity</span><input type="range" id="eq-spec" min="50" max="99.9" step="0.1" value="' + b.spec + '" /><strong>' + b.spec.toFixed(1) + '%</strong></div>' +
        '<div class="crp-eq-readout">' +
          '<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:10px;">' +
            '<div><div style="font-size:10px;color:#94A3B8;font-weight:800;">POST-TEST PROB (PPV)</div><div style="font-size:24px;font-weight:900;color:' + (ppv < 50 ? '#FBBF24' : '#34D399') + ';">' + ppv.toFixed(1) + '%</div></div>' +
            '<div><div style="font-size:10px;color:#94A3B8;font-weight:800;">NEGATIVE PV (NPV)</div><div style="font-size:24px;font-weight:900;color:#38BDF8;">' + npv.toFixed(2) + '%</div></div>' +
            '<div><div style="font-size:10px;color:#94A3B8;font-weight:800;">LR+</div><div style="font-size:24px;font-weight:900;color:#C084FC;">' + lrPos.toFixed(1) + '&times;</div></div>' +
          '</div>' +
          '<div style="font-size:12px;color:#CBD5E1;margin-top:6px;">Out of <strong>1,000</strong> tested patients: <strong>' + (tp * 1000).toFixed(1) + '</strong> True Positives vs <strong>' + (fp * 1000).toFixed(1) + '</strong> False Positives.</div>' +
        '</div>';
    } else if (activeEqKey === 'hh') {
      var h = eqState.hh;
      var ratio = Math.pow(10, h.ph - h.pka); // [A-]/[HA] for acid, [B]/[BH+] for base
      var neutralPct = (h.kind === 'base') ? (ratio / (1 + ratio)) * 100 : (1 / (1 + ratio)) * 100;
      body =
        '<div style="display:flex;gap:5px;flex-wrap:wrap;margin-bottom:8px;">' +
          '<button type="button" class="crp-ts-btn" data-hh-pre="lido">Lidocaine (Base, pKₐ 7.9)</button>' +
          '<button type="button" class="crp-ts-btn" data-hh-pre="bupi">Bupivacaine (Base, pKₐ 8.1)</button>' +
          '<button type="button" class="crp-ts-btn" data-hh-pre="asa">Aspirin (Acid, pKₐ 3.5)</button>' +
          '<button type="button" class="crp-ts-btn" data-hh-pre="hco3">Bicarbonate (Acid, pKₐ 6.1)</button>' +
        '</div>' +
        '<div class="crp-eq-slider-row"><span>Tissue / Fluid pH</span><input type="range" id="eq-ph" min="1.5" max="8.5" step="0.05" value="' + h.ph + '" /><strong>pH ' + h.ph.toFixed(2) + '</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Drug pKₐ (' + h.kind + ')</span><input type="range" id="eq-pka" min="2.0" max="10.0" step="0.05" value="' + h.pka + '" /><strong>' + h.pka.toFixed(2) + '</strong></div>' +
        '<div class="crp-eq-readout">' +
          '<div style="font-size:11px;color:#94A3B8;font-weight:800;">MEMBRANE-PERMEABLE UNCHARGED FRACTION</div>' +
          '<div style="font-size:28px;font-weight:900;color:#5EEAD4;margin:3px 0;">' + neutralPct.toFixed(1) + '% Uncharged &bull; ' + (100 - neutralPct).toFixed(1) + '% Ionized</div>' +
          '<div style="font-size:12px;color:#CBD5E1;">Slide tissue pH from <strong>7.40 → 6.40</strong> with Lidocaine: uncharged drug plunges from <strong>24% → 3%</strong>, explaining why local anesthetics fail in acidic infected abscesses!</div>' +
        '</div>';
    } else if (activeEqKey === 'mm') {
      var m = eqState.mm;
      var cn = Math.pow(m.conc, m.hill), kn = Math.pow(m.km, m.hill);
      var occ = (cn / (kn + cn)) * 100;
      body =
        '<div class="crp-eq-slider-row"><span>Ligand / Drug [L] (nM)</span><input type="range" id="eq-conc" min="1" max="500" step="1" value="' + m.conc + '" /><strong>' + m.conc + ' nM</strong></div>' +
        '<div class="crp-eq-slider-row"><span>K_d or IC₅₀ (nM)</span><input type="range" id="eq-km" min="1" max="250" step="1" value="' + m.km + '" /><strong>' + m.km + ' nM</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Hill Coefficient (n_H)</span><input type="range" id="eq-hill" min="0.5" max="4.0" step="0.1" value="' + m.hill + '" /><strong>' + m.hill.toFixed(1) + '</strong></div>' +
        '<div class="crp-eq-readout">' +
          '<div style="font-size:11px;color:#94A3B8;font-weight:800;">FRACTIONAL RECEPTOR OCCUPANCY / VELOCITY</div>' +
          '<div style="font-size:28px;font-weight:900;color:#FBBF24;margin:3px 0;">' + occ.toFixed(1) + '% Bound</div>' +
          '<div style="font-size:12px;color:#CBD5E1;">Ratio [L]/K_d = <strong>' + (m.conc / m.km).toFixed(2) + '&times;</strong>. At 10&times; K_d (n_H = 1), occupancy hits 90.9%; moving to 99% requires a 100-fold dose jump!</div>' +
        '</div>';
    } else {
      var n = eqState.nnt;
      var arr = n.cer - n.eer;
      var rrr = n.cer > 0 ? ((arr / n.cer) * 100) : 0;
      var nntVal = Math.abs(arr) > 0.05 ? Math.ceil(100 / Math.abs(arr)) : Infinity;
      body =
        '<div class="crp-eq-slider-row"><span>Control Event Rate (CER)</span><input type="range" id="eq-cer" min="0.5" max="80" step="0.5" value="' + n.cer + '" /><strong>' + n.cer.toFixed(1) + '%</strong></div>' +
        '<div class="crp-eq-slider-row"><span>Treatment Event Rate (EER)</span><input type="range" id="eq-eer" min="0.5" max="80" step="0.5" value="' + n.eer + '" /><strong>' + n.eer.toFixed(1) + '%</strong></div>' +
        '<div class="crp-eq-readout">' +
          '<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:10px;">' +
            '<div><div style="font-size:10px;color:#94A3B8;font-weight:800;">ABSOLUTE DIFF (ARR)</div><div style="font-size:24px;font-weight:900;color:' + (arr >= 0 ? '#34D399' : '#FB7185') + ';">' + (arr >= 0 ? '+' : '') + arr.toFixed(1) + '%</div></div>' +
            '<div><div style="font-size:10px;color:#94A3B8;font-weight:800;">RELATIVE (RRR)</div><div style="font-size:24px;font-weight:900;color:#38BDF8;">' + rrr.toFixed(1) + '%</div></div>' +
            '<div><div style="font-size:10px;color:#94A3B8;font-weight:800;">' + (arr >= 0 ? 'NNT (TO BENEFIT)' : 'NNH (TO HARM)') + '</div><div style="font-size:24px;font-weight:900;color:#FBBF24;">' + (isFinite(nntVal) ? nntVal : '∞') + '</div></div>' +
          '</div>' +
          '<div style="font-size:12px;color:#CBD5E1;margin-top:6px;">Headline press releases often trumpet a <strong>' + Math.abs(rrr).toFixed(0) + '% relative</strong> change — always check whether the absolute change is ' + Math.abs(arr).toFixed(1) + ' percentage points!</div>' +
        '</div>';
    }

    box.innerHTML =
      '<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:10px;margin-bottom:10px;">' +
        '<div><div style="font-size:10px;font-weight:900;color:#FBBF24;text-transform:uppercase;letter-spacing:0.08em;">Deep Dive Quantitative Lab</div>' +
        '<h3 style="margin:2px 0 0 0;font-size:19px;font-weight:900;color:#FFFFFF;">Interactive 6-Equation Biomedical Sandbox</h3></div>' +
        '<button type="button" id="crp-eq-close" class="crp-ts-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
      '</div>' +
      '<div style="display:flex;flex-wrap:wrap;gap:5px;margin-bottom:12px;">' + tabHtml + '</div>' +
      body;

    document.getElementById('crp-eq-close').addEventListener('click', function () {
      document.getElementById('crp-eq-sandbox-modal').classList.remove('open');
    });
    box.querySelectorAll('[data-eq-tab]').forEach(function (b) {
      b.addEventListener('click', function () { activeEqKey = b.getAttribute('data-eq-tab'); renderEquationSandbox(); });
    });

    function bind(id, fn) {
      var inp = document.getElementById(id);
      if (inp) inp.addEventListener('input', function () { fn(parseFloat(inp.value)); renderEquationSandbox(); });
    }
    bind('eq-co', function (v) { eqState.nernst.co = v; });
    bind('eq-ci', function (v) { eqState.nernst.ci = v; });
    bind('eq-temp', function (v) { eqState.nernst.tempC = v; });
    bind('eq-vm', function (v) { eqState.woodhull.vm = v; });
    bind('eq-mg', function (v) { eqState.woodhull.mg = v; });
    bind('eq-prev', function (v) { eqState.bayes.prev = v; });
    bind('eq-sens', function (v) { eqState.bayes.sens = v; });
    bind('eq-spec', function (v) { eqState.bayes.spec = v; });
    bind('eq-ph', function (v) { eqState.hh.ph = v; });
    bind('eq-pka', function (v) { eqState.hh.pka = v; });
    bind('eq-conc', function (v) { eqState.mm.conc = v; });
    bind('eq-km', function (v) { eqState.mm.km = v; });
    bind('eq-hill', function (v) { eqState.mm.hill = v; });
    bind('eq-cer', function (v) { eqState.nnt.cer = v; });
    bind('eq-eer', function (v) { eqState.nnt.eer = v; });

    box.querySelectorAll('[data-n-pre]').forEach(function (b) {
      b.addEventListener('click', function () {
        var p = b.getAttribute('data-n-pre');
        var presets = { K: [1, 4, 140], Na: [1, 145, 12], Ca: [2, 1.5, 0.1], Cl: [-1, 110, 10] }[p];
        if (presets) { eqState.nernst.z = presets[0]; eqState.nernst.co = presets[1]; eqState.nernst.ci = presets[2]; renderEquationSandbox(); }
      });
    });
    box.querySelectorAll('[data-hh-pre]').forEach(function (b) {
      b.addEventListener('click', function () {
        var p = b.getAttribute('data-hh-pre');
        var presets = { lido: ['base', 7.9, 7.4], bupi: ['base', 8.1, 7.4], asa: ['acid', 3.5, 2.0], hco3: ['acid', 6.1, 7.4] }[p];
        if (presets) { eqState.hh.kind = presets[0]; eqState.hh.pka = presets[1]; eqState.hh.ph = presets[2]; renderEquationSandbox(); }
      });
    });
  }

  // ========================================================================
  // 3. 1-PAGE PRINTABLE STUDY SHEETS, ANKI .TSV EXPORT & EDUCATOR CITE KIT
  // ========================================================================
  function epUrlFor(driveId, sec) {
    var base = (B.cfg.url || (location.origin + location.pathname)).replace(/\/+$/, '') + '/';
    return base + '?ep=' + encodeURIComponent(driveId) + (sec ? ('&t=' + Math.floor(sec)) : '');
  }

  function downloadFile(filename, text, mime) {
    var blob = new Blob([text], { type: mime || 'text/tab-separated-values;charset=utf-8' });
    var a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 1000);
  }

  function cleanTsvField(s) {
    return String(s == null ? '' : s).replace(/\t/g, ' ').replace(/\r?\n/g, '<br>').trim();
  }

  function openPrintWindow(title, bodyHtml) {
    var w = window.open('', '_blank', 'width=900,height=980');
    if (!w) { alert('Please allow pop-ups to view/print the 1-Page Study Sheet.'); return; }
    w.document.open();
    w.document.write(
      '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8" /><title>' + esc(title) + ' — Study Sheet</title>' +
      '<style>' +
        '*{box-sizing:border-box} body{margin:0;padding:24px 32px;font-family:Georgia,"Source Serif 4",serif;color:#111827;background:#FFFFFF;line-height:1.45;font-size:11.5pt}' +
        'h1{font-size:18pt;margin:0 0 4px 0;color:#0F172A;line-height:1.18} h2{font-size:11pt;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;text-transform:uppercase;letter-spacing:0.06em;color:#1D4E89;border-bottom:1.5px solid #CBD5E1;padding-bottom:3px;margin:14px 0 6px 0}' +
        '.meta{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;font-size:9.5pt;color:#475569;margin-bottom:10px}' +
        '.box{background:#F8FAFC;border:1px solid #CBD5E1;border-left:3.5px solid #1D4E89;padding:8px 12px;border-radius:4px;margin-bottom:8px}' +
        '.grid2{display:grid;grid-template-columns:1fr 1fr;gap:8px} .vocab-card{border:1px solid #E2E8F0;padding:6px 9px;border-radius:4px;font-size:10pt}' +
        '.no-print{display:flex;gap:8px;justify-content:flex-end;margin-bottom:14px;padding-bottom:10px;border-bottom:1px solid #E2E8F0;font-family:-apple-system,sans-serif}' +
        '.no-print button{padding:7px 14px;border-radius:7px;border:1px solid #132642;background:#132642;color:#FFFFFF;font-weight:700;cursor:pointer}' +
        'ol,ul{margin:4px 0 8px 18px;padding:0} li{margin-bottom:4px} .ans-key{font-size:9pt;color:#475569;border-top:1px dashed #94A3B8;margin-top:12px;padding-top:6px}' +
        '@media print{.no-print{display:none!important} body{padding:0.35in 0.45in;font-size:10pt}}' +
      '</style></head><body>' +
      '<div class="no-print"><button onclick="window.print()">&#128424; Print / Save as PDF</button><button onclick="window.close()" style="background:#F1F5F9;color:#0F172A;border-color:#CBD5E1;">Close</button></div>' +
      bodyHtml + '</body></html>'
    );
    w.document.close();
  }

  function ensureFullTrDoc(ctx) {
    if (!ctx || !ctx.driveId) return Promise.resolve({});
    if (ctx.trDoc && ctx.trDoc.teenKit && (ctx.trDoc.teenKit.vocab || []).length && ctx.trDoc.duration > 60) {
      return Promise.resolve(ctx.trDoc);
    }
    return fetch(BASE + 'transcripts/' + encodeURIComponent(ctx.driveId) + '.json')
      .then(function (r) { return r.ok ? r.json() : (ctx.trDoc || {}); })
      .catch(function () { return ctx.trDoc || {}; });
  }

  function openEpisodeStudySheet() {
    var ctx = B.getCurrentEpisodeContext();
    if (!ctx || !ctx.driveId) { alert('Select an episode first to generate its 1-Page Study Sheet.'); return; }
    var epMeta = (B.epMetaById && B.epMetaById[ctx.driveId]) ? B.epMetaById[ctx.driveId].ep : {};
    var url = epUrlFor(ctx.driveId, 0);

    Promise.all([ensureWorkedCalcs(), ensureFullTrDoc(ctx)]).then(function (res) {
      var doc = res[1] || {};
      var tk = doc.teenKit || {};
      var wcCards = (wcHubCache && wcHubCache.episodes && wcHubCache.episodes[ctx.driveId]) || [];
      var h = '<div class="meta"><strong>Deep Dive Science Podcast Network</strong> &bull; ' + esc(B.cfg.title || HUB) + ' &bull; Matthew S. Yorek, M.S. &bull; ' + (doc.duration ? Math.round(doc.duration / 60) + ' min' : '') + '</div>' +
        '<h1>' + esc(ctx.title || epMeta.label || 'Deep Dive Episode') + '</h1>' +
        '<div class="meta">Audio &amp; Synced Transcript: <a href="' + esc(url) + '">' + esc(url) + '</a></div>';

      if (tk.tldr || tk.whyItMatters) {
        h += '<div class="box"><strong>15-Second Summary:</strong> ' + esc(tk.tldr || '') +
          (tk.whyItMatters ? ('<div style="margin-top:4px;"><strong>Why It Matters:</strong> ' + esc(tk.whyItMatters) + '</div>') : '') + '</div>';
      }
      if (Array.isArray(tk.keyTakeaways) && tk.keyTakeaways.length) {
        h += '<h2>Key Takeaways</h2><ol>' + tk.keyTakeaways.map(function (pt) { return '<li>' + esc(pt) + '</li>'; }).join('') + '</ol>';
      }
      if (Array.isArray(tk.vocab) && tk.vocab.length) {
        h += '<h2>Key Scientific Vocabulary</h2><div class="grid2">' + tk.vocab.map(function (v) {
          return '<div class="vocab-card"><strong>' + esc(v.term) + '</strong><br/>' + esc(v.meaning) + '</div>';
        }).join('') + '</div>';
      }
      if (wcCards.length) {
        h += '<h2>Worked Calculation Checkpoints (' + wcCards.length + ')</h2><ul>' + wcCards.map(function (c) {
          var finalStep = (c.steps && c.steps.length > 1) ? c.steps[c.steps.length - 1] : '';
          return '<li><strong>' + esc(c.title) + '</strong>' + (c.timestampLabel ? ' <em>[' + esc(c.timestampLabel) + ']</em>' : '') +
            (finalStep ? '<br/><span style="font-size:9.5pt;color:#334155;">' + esc(finalStep.slice(0, 260)) + (finalStep.length > 260 ? '…' : '') + '</span>' : '') + '</li>';
        }).join('') + '</ul>';
      }
      var pdbs = Array.isArray(epMeta.pdbs) ? epMeta.pdbs : [];
      var srcs = Array.isArray(epMeta.sources) ? epMeta.sources.slice(0, 6) : [];
      if (pdbs.length || srcs.length) {
        h += '<h2>3D Molecular Structures &amp; Primary Literature</h2>';
        if (pdbs.length) {
          h += '<div style="font-size:10pt;margin-bottom:5px;"><strong>RCSB PDB:</strong> ' + pdbs.map(function (p) { return esc((p && p.id) || p); }).join(', ') + '</div>';
        }
        if (srcs.length) {
          h += '<ul style="font-size:9.5pt;">' + srcs.map(function (s) {
            var st = (typeof s === 'string') ? s : (s.title || s.url || '');
            var su = (typeof s === 'object' && s.url) ? (' — ' + s.url) : '';
            return '<li>' + esc(st) + esc(su) + '</li>';
          }).join('') + '</ul>';
        }
      }
      var qs = Array.isArray(tk.quiz) ? tk.quiz : [];
      if (qs.length) {
        h += '<h2>Self-Check Quiz</h2><ol>' + qs.map(function (q) {
          var opts = (q.options || []).map(function (o, oi) { return String.fromCharCode(65 + oi) + ') ' + esc(o); }).join(' &nbsp;&middot;&nbsp; ');
          return '<li><strong>' + esc(q.question) + '</strong><br/><span style="font-size:9.5pt;">' + opts + '</span></li>';
        }).join('') + '</ol>';
        h += '<div class="ans-key"><strong>Answer Key:</strong> ' + qs.map(function (q, qi) {
          return 'Q' + (qi + 1) + ': <strong>' + String.fromCharCode(65 + (q.correctIndex || 0)) + '</strong>' + (q.explanation ? ' (' + esc(q.explanation.slice(0, 120)) + ')' : '');
        }).join(' &bull; ') + '</div>';
      }
      openPrintWindow(ctx.title || 'Deep Dive Study Sheet', h);
    });
  }

  function openPrintableTrackSyllabus(tr) {
    var h = '<div class="meta"><strong>Deep Dive Science Podcast Network — Guided Self-Study Syllabus</strong> &bull; ' + esc(B.cfg.title || HUB) + ' &bull; Matthew S. Yorek, M.S.</div>' +
      '<h1>' + esc(tr.title) + '</h1>' +
      '<div class="box"><strong>Track Level:</strong> ' + esc(tr.level) + ' &bull; <strong>Estimated Time:</strong> ~' + (tr.totalMin / 60).toFixed(1) + ' hours (' + tr.episodes.length + ' episodes)<br/><strong>Learning Objective:</strong> ' + esc(tr.goal) + '</div>' +
      '<h2>Ordered Listening Schedule</h2><ol>' +
      tr.episodes.map(function (e) {
        var u = epUrlFor(e.id, 0);
        return '<li style="margin-bottom:9px;"><strong>' + esc(e.title) + '</strong> (' + (e.durMin || 45) + ' min' +
          (e.wcCount ? ', ' + e.wcCount + ' Worked Calculations' : '') + (e.pdbCount ? ', ' + e.pdbCount + ' 3D PDBs' : '') + ')' +
          (e.tldr ? '<br/><span style="font-size:10pt;color:#334155;">' + esc(e.tldr) + '</span>' : '') +
          '<br/><span style="font-size:9pt;color:#1D4E89;">' + esc(u) + '</span></li>';
      }).join('') + '</ol>' +
      '<div class="ans-key">Companion Tools: Synced Whisper Transcripts, Pause-and-Predict Worked Math, 3D Molecular Cinema &amp; Estudia! Flashcards at <strong>https://yorekms.github.io/deep-dive-podcasts/</strong></div>';
    openPrintWindow(tr.title + ' Syllabus', h);
  }

  function exportEpisodeAnkiTSV(triggerBtn) {
    var ctx = B.getCurrentEpisodeContext();
    if (!ctx || !ctx.driveId) { alert('Select an episode first to export its Anki deck.'); return; }
    var orig = triggerBtn ? triggerBtn.innerHTML : '';
    if (triggerBtn) triggerBtn.textContent = 'Exporting…';
    Promise.all([ensureEstudiaDeck(), ensureWorkedCalcs(), ensureFullTrDoc(ctx)]).then(function (res) {
      var rows = [
        '#separator:tab',
        '#html:true',
        '#tags column:3'
      ];
      var seenFront = {};
      var tagBase = 'deep-dive ' + HUB.replace(/[^a-z0-9_-]/gi, '_');
      var doc = res[2] || {};
      var tk = doc.teenKit || {};
      var addCard = function (front, back, extraTag) {
        var fk = String(front || '').trim().toLowerCase().slice(0, 80);
        if (!fk || seenFront[fk]) return;
        seenFront[fk] = 1;
        rows.push(cleanTsvField(front) + '\t' + cleanTsvField(back) + '\t' + tagBase + (extraTag ? (' ' + extraTag) : ''));
      };
      (tk.vocab || []).forEach(function (v) {
        addCard('<b>Define:</b> ' + esc(v.term), esc(v.meaning) + '<br><small>Source: ' + esc(ctx.title) + '</small>', 'vocab');
      });
      (tk.quiz || []).forEach(function (q) {
        var ans = (q.options && q.options[q.correctIndex]) ? q.options[q.correctIndex] : '';
        addCard(esc(q.question), '<b>' + esc(ans) + '</b>' + (q.explanation ? ('<br>' + esc(q.explanation)) : ''), 'quiz');
      });
      var epDeck = (estudiaCache && estudiaCache.episodes) ? estudiaCache.episodes[ctx.driveId] : null;
      ((epDeck && epDeck.cards) || []).forEach(function (c) {
        var tsLink = (c.timestampSec != null) ? ('<br><small><a href="' + esc(epUrlFor(ctx.driveId, c.timestampSec)) + '">Hear @ ' + esc(c.timestampLabel || fmtTime(c.timestampSec)) + '</a></small>') : '';
        addCard(esc(c.front), esc(c.back) + tsLink, 'estudia');
      });
      var wcCards = (wcHubCache && wcHubCache.episodes && wcHubCache.episodes[ctx.driveId]) || [];
      wcCards.forEach(function (c) {
        if (!c.steps || c.steps.length < 2) return;
        addCard('<b>Worked Calculation:</b> ' + esc(c.title) + '<br>' + esc(c.steps[0]), esc(c.steps.slice(1).join(' | ')), 'worked-math');
      });
      var slug = String(ctx.title || ctx.driveId).toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 48);
      downloadFile(slug + '-anki.tsv', rows.join('\n') + '\n');
      if (triggerBtn) {
        triggerBtn.innerHTML = '&#10003; ' + (rows.length - 3) + ' Cards';
        setTimeout(function () { triggerBtn.innerHTML = orig; }, 2200);
      }
    });
  }

  function exportTrackAnkiTSV(tr, triggerBtn) {
    var orig = triggerBtn ? triggerBtn.innerHTML : '';
    if (triggerBtn) triggerBtn.textContent = 'Building…';
    Promise.all([ensureEstudiaDeck(), ensureWorkedCalcs()]).then(function () {
      var rows = ['#separator:tab', '#html:true', '#tags column:3'];
      var seen = {};
      var tagBase = 'deep-dive ' + tr.id.replace(/[^a-z0-9_-]/gi, '_');
      tr.episodes.forEach(function (ep, idx) {
        var epDeck = (estudiaCache && estudiaCache.episodes) ? estudiaCache.episodes[ep.id] : null;
        ((epDeck && epDeck.cards) || []).forEach(function (c) {
          var fk = String(c.front || '').trim().toLowerCase().slice(0, 80);
          if (!fk || seen[fk]) return;
          seen[fk] = 1;
          var tsLink = (c.timestampSec != null) ? ('<br><small>Ep ' + (idx + 1) + ' &bull; <a href="' + esc(epUrlFor(ep.id, c.timestampSec)) + '">Hear @ ' + esc(c.timestampLabel || fmtTime(c.timestampSec)) + '</a></small>') : '';
          rows.push(cleanTsvField(esc(c.front)) + '\t' + cleanTsvField(esc(c.back) + tsLink) + '\t' + tagBase);
        });
      });
      downloadFile(tr.id + '-track-anki.tsv', rows.join('\n') + '\n');
      if (triggerBtn) {
        triggerBtn.innerHTML = '&#10003; ' + (rows.length - 3) + ' Cards';
        setTimeout(function () { triggerBtn.innerHTML = orig; }, 2400);
      }
    });
  }

  function openCiteAssignModal() {
    var ctx = B.getCurrentEpisodeContext();
    if (!ctx || !ctx.driveId) { alert('Select an episode first to cite or assign it.'); return; }
    var el = document.getElementById('crp-cite-modal');
    if (!el) {
      el = document.createElement('div');
      el.id = 'crp-cite-modal';
      el.className = 'crp-ss-modal';
      el.setAttribute('role', 'dialog');
      el.setAttribute('aria-modal', 'true');
      el.innerHTML = '<div class="crp-ss-box" id="crp-cite-box" style="max-width:640px;"></div>';
      document.body.appendChild(el);
      el.addEventListener('click', function (ev) { if (ev.target === el) el.classList.remove('open'); });
    }
    var url = epUrlFor(ctx.driveId, 0);
    var title = ctx.title || 'Deep Dive Audio Treatise';
    var hubTitle = B.cfg.title || 'Deep Dive Podcast Network';
    var doc = ctx.trDoc || {};
    var tk = doc.teenKit || {};
    var durM = doc.duration ? Math.round(doc.duration / 60) : 45;
    var apa = 'Yorek, M. S. (2026). ' + title + ' [Audio podcast episode]. In ' + hubTitle + '. Deep Dive Podcast Network. ' + url;
    var bibKey = 'yorek2026_' + HUB.replace(/[^a-z0-9]/gi, '') + '_' + ctx.driveId.slice(-6).replace(/[^a-z0-9]/gi, '');
    var bibtex = '@misc{' + bibKey + ',\n  author = {Yorek, Matthew S.},\n  title = {{' + title + '}},\n  howpublished = {Deep Dive Podcast Network (' + hubTitle + ')},\n  year = {2026},\n  url = {' + url + '}\n}';
    var assign = 'ASSIGNMENT: Listen & Mechanism Audit (~' + durM + ' min)\n' +
      'Episode: ' + title + '\nLink (with synced transcript, sources & Worked Math): ' + url + '\n\n' +
      (tk.tldr ? ('Overview: ' + tk.tldr + '\n\n') : '') +
      'Discussion Prompts:\n' +
      '1. Summarize the core biophysical or clinical mechanism in 3 sentences using at least two primary vocabulary terms from the episode.\n' +
      '2. Identify one experimental limitation, assay artifact, or falsification criterion highlighted by the hosts.\n' +
      '3. Complete the episode\'s Brain Check quiz or Worked Calculation Pause and bring one follow-up question to class.';

    var box = document.getElementById('crp-cite-box');
    box.innerHTML =
      '<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:10px;">' +
        '<div><div style="font-size:10px;font-weight:900;color:#7DD3FC;text-transform:uppercase;letter-spacing:0.07em;">Scholarly Citation &amp; Educator Kit</div>' +
        '<h3 style="margin:2px 0 0 0;font-size:17px;font-weight:900;">Cite or Assign This Episode</h3></div>' +
        '<button type="button" id="crp-cite-close" class="crp-ts-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
      '</div>' +
      '<div style="font-size:11px;font-weight:800;color:#FDE68A;margin-bottom:4px;">APA 7th Citation</div>' +
      '<textarea readonly rows="2" style="width:100%;padding:7px 9px;border-radius:8px;border:1px solid #334155;background:#050914;color:#E2E8F0;font-size:11.5px;font-family:monospace;box-sizing:border-box;">' + esc(apa) + '</textarea>' +
      '<button type="button" class="crp-ts-btn" data-copy-txt="' + esc(apa) + '" style="margin:5px 0 11px 0;">&#128203; Copy APA</button>' +
      '<div style="font-size:11px;font-weight:800;color:#6EE7B7;margin-bottom:4px;">BibTeX Entry</div>' +
      '<textarea readonly rows="5" style="width:100%;padding:7px 9px;border-radius:8px;border:1px solid #334155;background:#050914;color:#E2E8F0;font-size:11.2px;font-family:monospace;box-sizing:border-box;">' + esc(bibtex) + '</textarea>' +
      '<button type="button" class="crp-ts-btn" data-copy-txt="' + esc(bibtex) + '" style="margin:5px 0 11px 0;">&#128203; Copy BibTeX</button>' +
      '<div style="font-size:11px;font-weight:800;color:#C4B5FD;margin-bottom:4px;">Classroom / Syllabus Assignment Prompt</div>' +
      '<textarea readonly rows="6" style="width:100%;padding:7px 9px;border-radius:8px;border:1px solid #334155;background:#050914;color:#E2E8F0;font-size:11.5px;font-family:inherit;box-sizing:border-box;">' + esc(assign) + '</textarea>' +
      '<button type="button" class="crp-ts-btn primary" data-copy-txt="' + esc(assign) + '" style="margin-top:5px;">&#128203; Copy Classroom Assignment</button>';

    document.getElementById('crp-cite-close').addEventListener('click', function () { el.classList.remove('open'); });
    box.querySelectorAll('[data-copy-txt]').forEach(function (b) {
      b.addEventListener('click', function () {
        var txt = b.getAttribute('data-copy-txt');
        if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(txt).catch(function () {});
        var o = b.innerHTML;
        b.innerHTML = '&#10003; Copied!';
        setTimeout(function () { b.innerHTML = o; }, 1600);
      });
    });
    el.classList.add('open');
  }

  // ========================================================================
  // 4. SHAREABLE QUOTE CARD PNG LAUNCHER (LAZILY LOADS hub/quote-card.js)
  // ========================================================================
  function ensureQuoteCardScript(cb) {
    if (window.CRPQuoteCard) { cb(); return; }
    var existing = document.getElementById('crp-quote-card-js');
    if (existing) {
      existing.addEventListener('load', cb, { once: true });
      return;
    }
    var s = document.createElement('script');
    s.id = 'crp-quote-card-js';
    s.src = BASE + 'quote-card.js?v=1.0.0';
    s.onload = cb;
    (document.body || document.head || document.documentElement).appendChild(s);
  }

  function openQuoteCard(opts) {
    ensureQuoteCardScript(function () {
      if (window.CRPQuoteCard) window.CRPQuoteCard.open(opts);
    });
  }

  function openCurrentEpisodeQuoteCard() {
    var ctx = B.getCurrentEpisodeContext();
    if (!ctx || !ctx.driveId) { alert('Select an episode first to generate a shareable Quote Card PNG.'); return; }
    ensureFullTrDoc(ctx).then(function (doc) {
      var epMeta = (B.epMetaById && B.epMetaById[ctx.driveId]) ? B.epMetaById[ctx.driveId].ep : {};
      var audioEl = document.getElementById('crp-audio-el');
      var curT = (audioEl && audioEl.currentTime) || 0;
      var turns = Array.isArray(doc.transcript) ? doc.transcript : [];
      var chosen = null;
      if (curT > 2 && turns.length) {
        for (var i = 0; i < turns.length; i++) {
          if (curT >= (turns[i].startTime || 0) && curT < (turns[i].endTime || 999999)) { chosen = turns[i]; break; }
        }
      }
      var quoteTxt = chosen
        ? String(chosen.text || '').replace(/<[^>]+>|\|[^|]+\|/g, ' ').replace(/\s+/g, ' ').trim()
        : ((doc.teenKit && (doc.teenKit.tldr || (doc.teenKit.keyTakeaways && doc.teenKit.keyTakeaways[0]))) || ctx.title);
      var sec = chosen ? Math.floor(chosen.startTime || 0) : 0;
      var pdbs = Array.isArray(epMeta.pdbs) ? epMeta.pdbs.map(function (p) { return (p && p.id) || p; }).filter(Boolean) : [];
      openQuoteCard({
        kind: 'quote',
        quote: quoteTxt,
        title: ctx.title || epMeta.label || 'Deep Dive Audio Treatise',
        hubLabel: B.cfg.title || HUB,
        accent: A,
        speaker: chosen ? (chosen.speaker || 'Host') : 'Episode Key Insight',
        timeLabel: chosen ? fmtTime(sec) : '',
        pdbs: pdbs,
        url: epUrlFor(ctx.driveId, sec)
      });
    });
  }

  // ========================================================================
  // 5. FOCUS MODE & COLLAPSIBLE 44PX NETWORK MEGA-MENU
  // ========================================================================
  var focusModeOn = true;
  try {
    var savedF = localStorage.getItem('crp_focus_mode_v1');
    focusModeOn = (savedF === null) ? true : (savedF === '1');
  } catch (e) { focusModeOn = true; }

  function setFocusMode(on) {
    focusModeOn = !!on;
    document.documentElement.classList.toggle('crp-focus-on', focusModeOn);
    try { localStorage.setItem('crp_focus_mode_v1', focusModeOn ? '1' : '0'); } catch (e) {}
    var mm = document.getElementById('crp-mega-menu');
    if (mm) mm.classList.remove('open');
  }

  function mountFocusBarAndMegaMenu() {
    var navEl = document.getElementById('crp-top-hub-nav');
    var auEl = document.getElementById('crp-author-cred-box');
    if (!navEl || document.getElementById('crp-focus-bar')) return;

    // Harvest already-resolved links from the existing Carrd/GH nav so URLs stay 100% synced
    var hubLinks = [];
    var portalLinks = [];
    var row1 = navEl.children[0];
    var row2 = navEl.children[1];
    if (row1) {
      row1.querySelectorAll('a[href]').forEach(function (a) {
        hubLinks.push({
          href: a.getAttribute('href'),
          text: a.textContent.trim(),
          target: a.getAttribute('target') || '',
          active: a.getAttribute('data-nav-target') === HUB
        });
      });
    }
    if (row2) {
      row2.querySelectorAll('a[href]').forEach(function (a) {
        portalLinks.push({
          href: a.getAttribute('href'),
          text: a.textContent.trim(),
          target: a.getAttribute('target') || '_blank'
        });
      });
    }

    var isGh = (location.hostname === 'yorekms.github.io' || location.hostname === 'localhost' || location.hostname === '127.0.0.1');
    var siteRoot = BASE.replace(/hub\/$/, '');
    var lexHref = isGh ? (siteRoot + 'lexicon/?hub=' + encodeURIComponent(HUB)) : ('https://yorekms.github.io/deep-dive-podcasts/lexicon/?hub=' + encodeURIComponent(HUB));
    var topHref = isGh ? (siteRoot + 'topics/?hub=' + encodeURIComponent(HUB)) : ('https://yorekms.github.io/deep-dive-podcasts/topics/?hub=' + encodeURIComponent(HUB));
    var cinHref = BASE + 'cinema/studio/';
    var curHubLabel = (hubLinks.find(function (l) { return l.active; }) || { text: B.cfg.title || HUB }).text;

    var bar = document.createElement('div');
    bar.id = 'crp-focus-bar';
    bar.innerHTML =
      '<div style="display:flex;align-items:center;gap:8px;min-width:0;">' +
        '<button type="button" id="crp-mm-toggle" class="crp-fb-btn accent" aria-expanded="false" aria-controls="crp-mega-menu">&#9776; All 15 Hubs &amp; Studios &#9662;</button>' +
        '<span style="font-size:12px;font-weight:800;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:340px;opacity:0.92;">' + esc(curHubLabel) + '</span>' +
      '</div>' +
      '<div style="display:flex;align-items:center;gap:5px;flex-wrap:wrap;">' +
        '<a href="' + esc(lexHref) + '" target="_blank" rel="noopener" data-no-player="true" class="crp-fb-btn">&#128214; Lexicon &amp; 21M</a>' +
        '<a href="' + esc(topHref) + '" target="_blank" rel="noopener" data-no-player="true" class="crp-fb-btn">&#128450;&#65039; Topics</a>' +
        '<a href="' + esc(cinHref) + '" target="_blank" rel="noopener" data-no-player="true" class="crp-fb-btn">&#10024; 3D Studio</a>' +
        '<button type="button" id="crp-fb-passport" class="crp-fb-btn" title="Open your Personal Learning Passport &amp; Timestamped Bookmarks">&#128706; Passport</button>' +
        '<button type="button" id="crp-fb-phone" class="crp-fb-btn" title="Listen on Phone: scan instant QR code">&#128241; Phone</button>' +
        '<button type="button" id="crp-fb-rss" class="crp-fb-btn">&#128225; RSS</button>' +
        '<button type="button" id="crp-fb-classic" class="crp-fb-btn" title="Expand full classic pill navigation bars">&#9638; Full Bar</button>' +
      '</div>';

    var parent = navEl.parentNode;
    if (parent) parent.insertBefore(bar, auEl || navEl);

    // Also add compact "Passport" + "Focus Mode" toggle pills inside the classic author box!
    if (auEl && !document.getElementById('crp-classic-focus-btn')) {
      var rightRow = auEl.children[1] || auEl;
      var ppPill = document.createElement('button');
      ppPill.id = 'crp-classic-passport-btn';
      ppPill.type = 'button';
      ppPill.className = 'crp-fb-btn';
      ppPill.style.padding = '3px 9px';
      ppPill.style.borderRadius = '999px';
      ppPill.innerHTML = '&#128706; Passport';
      ppPill.title = 'Open your Personal Learning Passport & Timestamped Bookmarks';
      ppPill.addEventListener('click', function () { openPassportModal('overview'); });
      rightRow.appendChild(ppPill);

      var fPill = document.createElement('button');
      fPill.id = 'crp-classic-focus-btn';
      fPill.type = 'button';
      fPill.className = 'crp-fb-btn accent';
      fPill.style.padding = '3px 9px';
      fPill.style.borderRadius = '999px';
      fPill.innerHTML = '&#127919; Focus Mode';
      fPill.title = 'Collapse top network bars into a sleek 44px sticky Focus Header';
      fPill.addEventListener('click', function () { setFocusMode(true); });
      rightRow.appendChild(fPill);
    }

    // Build 2-column Mega-Menu Popover
    var mm = document.createElement('div');
    mm.id = 'crp-mega-menu';
    mm.setAttribute('role', 'dialog');
    mm.setAttribute('aria-label', 'Deep Dive Network Hubs & Studios');
    mm.innerHTML =
      '<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:12px;padding-bottom:9px;border-bottom:1px solid rgba(148,163,184,0.22);">' +
        '<div>' +
          '<div style="font-size:10px;font-weight:900;color:' + A + ';text-transform:uppercase;letter-spacing:0.08em;">Matthew S. Yorek, M.S. &bull; Scientist &amp; Biomedical Researcher</div>' +
          '<div style="font-size:15.5px;font-weight:900;">Deep Dive Audio Treatise Network &amp; Research Studios</div>' +
        '</div>' +
        '<div style="display:flex;gap:6px;align-items:center;">' +
          '<button type="button" id="crp-mm-classic-btn" class="crp-fb-btn">&#9638; Switch to Classic Pill Bar</button>' +
          '<button type="button" id="crp-mm-close" class="crp-fb-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
        '</div>' +
      '</div>' +
      '<div class="crp-mm-cols">' +
        '<div>' +
          '<div style="font-size:10.5px;font-weight:900;opacity:0.72;text-transform:uppercase;letter-spacing:0.07em;margin-bottom:7px;">Subject Podcast Hubs &amp; Core Portals</div>' +
          '<div class="crp-mm-grid">' +
            hubLinks.map(function (l) {
              return '<a class="crp-mm-link' + (l.active ? ' active' : '') + '" href="' + esc(l.href) + '"' + (l.target ? ' target="' + esc(l.target) + '" rel="noopener"' : '') + ' data-no-player="true">' + esc(l.text) + '</a>';
            }).join('') +
          '</div>' +
        '</div>' +
        '<div>' +
          '<div style="font-size:10.5px;font-weight:900;opacity:0.72;text-transform:uppercase;letter-spacing:0.07em;margin-bottom:7px;">Interactive Studios, 3D Cinema &amp; Preprints</div>' +
          '<div style="display:flex;flex-direction:column;gap:6px;">' +
            portalLinks.map(function (l) {
              return '<a class="crp-mm-link" href="' + esc(l.href) + '" target="_blank" rel="noopener" data-no-player="true">' + esc(l.text) + ' &#8599;</a>';
            }).join('') +
          '</div>' +
        '</div>' +
      '</div>';
    document.body.appendChild(mm);

    var mmToggle = document.getElementById('crp-mm-toggle');
    function toggleMM(force) {
      var next = (typeof force === 'boolean') ? force : !mm.classList.contains('open');
      mm.classList.toggle('open', next);
      if (mmToggle) mmToggle.setAttribute('aria-expanded', next ? 'true' : 'false');
    }
    if (mmToggle) mmToggle.addEventListener('click', function (ev) { ev.stopPropagation(); toggleMM(); });
    document.getElementById('crp-mm-close').addEventListener('click', function () { toggleMM(false); });
    document.getElementById('crp-mm-classic-btn').addEventListener('click', function () { setFocusMode(false); });
    document.getElementById('crp-fb-classic').addEventListener('click', function () { setFocusMode(false); });
    document.getElementById('crp-fb-rss').addEventListener('click', function () {
      var origRss = document.getElementById('crp-open-rss-modal-btn');
      if (origRss) origRss.click();
    });
    var fbPass = document.getElementById('crp-fb-passport');
    if (fbPass) fbPass.addEventListener('click', function () { openPassportModal('overview'); });
    var fbPhone = document.getElementById('crp-fb-phone');
    if (fbPhone) fbPhone.addEventListener('click', function () { openCurrentPhoneQR(); });
    syncBookmarkUI();
    document.addEventListener('click', function (ev) {
      if (mm.classList.contains('open') && !mm.contains(ev.target) && ev.target !== mmToggle) toggleMM(false);
    });
    document.addEventListener('keydown', function (ev) {
      if (ev.key === 'Escape' && mm.classList.contains('open')) toggleMM(false);
    });

    setFocusMode(focusModeOn);
  }

  // ========================================================================
  // 6. PERSONAL LEARNING PASSPORT, BOOKMARKS & INSTANT PHONE QR (LAZY-LOADED)
  // ========================================================================
  function ensurePassportQR(cb) {
    if (window.CRPPassportQR) { cb(); return; }
    var existing = document.getElementById('crp-passport-qr-js');
    if (existing) {
      existing.addEventListener('load', cb, { once: true });
      return;
    }
    var s = document.createElement('script');
    s.id = 'crp-passport-qr-js';
    s.src = BASE + 'passport-qr.js?v=1.0.0';
    s.onload = function () {
      if (window.CRPPassportQR && typeof window.CRPPassportQR.onChange === 'function') {
        window.CRPPassportQR.onChange(syncBookmarkUI);
      }
      cb();
    };
    (document.body || document.head || document.documentElement).appendChild(s);
  }

  function readLocalBookmarks() {
    try {
      var raw = JSON.parse(localStorage.getItem('crp_bookmarks_v1') || '[]');
      return Array.isArray(raw) ? raw : [];
    } catch (e) { return []; }
  }

  function recordQuickStudyActivity() {
    try {
      var d = new Date();
      var k = d.getFullYear() + '-' + (d.getMonth() + 1 < 10 ? '0' : '') + (d.getMonth() + 1) + '-' + (d.getDate() < 10 ? '0' : '') + d.getDate();
      var days = JSON.parse(localStorage.getItem('crp_study_days_v1') || '{}') || {};
      days[k] = (days[k] || 0) + 1;
      localStorage.setItem('crp_study_days_v1', JSON.stringify(days));
      var meta = JSON.parse(localStorage.getItem('crp_passport_meta_v1') || '{}') || {};
      if (!Array.isArray(meta.hubsVisited)) meta.hubsVisited = [];
      if (meta.hubsVisited.indexOf(HUB) === -1) meta.hubsVisited.push(HUB);
      meta.lastHub = HUB;
      localStorage.setItem('crp_passport_meta_v1', JSON.stringify(meta));
    } catch (e) {}
  }

  function syncBookmarkUI() {
    var allBm = readLocalBookmarks();
    var fbPass = document.getElementById('crp-fb-passport');
    if (fbPass) {
      fbPass.innerHTML = allBm.length ? ('&#128706; Passport (' + allBm.length + ')') : '&#128706; Passport';
    }
    var ctx = B.getCurrentEpisodeContext();
    var did = ctx && ctx.driveId;
    var epBms = did ? allBm.filter(function (b) { return b.driveId === did && b.kind !== 'glossary'; }) : [];
    var bmBtn = document.getElementById('crp-bm-btn');
    if (bmBtn) {
      bmBtn.innerHTML = epBms.length ? ('&#128278; ' + epBms.length) : '&#128278;';
    }
    var markersEl = document.getElementById('crp-bm-markers');
    if (!markersEl) return;
    var dur = (typeof B.getDuration === 'function') ? B.getDuration() : 0;
    if (!did || !epBms.length || !isFinite(dur) || dur <= 0) {
      markersEl.innerHTML = '';
      return;
    }
    markersEl.innerHTML = epBms.map(function (b) {
      var pct = Math.max(1, Math.min(99, ((b.sec || 0) / dur) * 100));
      var tip = fmtTime(b.sec || 0) + ' • ' + (b.note || b.text || b.tag || 'Bookmark').slice(0, 80);
      return '<button type="button" class="crp-bm-pin" style="left:' + pct.toFixed(2) + '%;" data-pin-sec="' + (b.sec || 0) + '" title="' + esc(tip) + '" aria-label="Jump to bookmark at ' + esc(fmtTime(b.sec || 0)) + '"></button>';
    }).join('');
    markersEl.querySelectorAll('.crp-bm-pin').forEach(function (pin) {
      pin.addEventListener('click', function (ev) {
        ev.stopPropagation();
        var sVal = parseFloat(pin.getAttribute('data-pin-sec') || '0') || 0;
        if (typeof B.seekTo === 'function') B.seekTo(sVal);
      });
    });
  }

  function findActiveTurnExcerpt(trDoc, sec) {
    var turns = (trDoc && Array.isArray(trDoc.transcript)) ? trDoc.transcript : [];
    for (var i = 0; i < turns.length; i++) {
      if (sec >= (turns[i].startTime || 0) && sec < (turns[i].endTime || 999999)) {
        return {
          speaker: turns[i].speaker || ('Host ' + ((i % 2) + 1)),
          text: String(turns[i].text || '').replace(/<[^>]+>|\|[^|]+\|/g, ' ').replace(/\s+/g, ' ').trim()
        };
      }
    }
    return { speaker: '', text: '' };
  }

  function openCurrentBookmark(instant) {
    var ctx = B.getCurrentEpisodeContext();
    if (!ctx || !ctx.driveId) { openPassportModal('bookmarks'); return; }
    var curSec = Math.floor((typeof B.getCurrentTime === 'function') ? B.getCurrentTime() : 0);
    var ex = findActiveTurnExcerpt(ctx.trDoc, curSec);
    var opts = {
      kind: 'moment',
      driveId: ctx.driveId,
      hub: HUB,
      hubTitle: B.cfg.title || HUB,
      epTitle: ctx.title || 'Deep Dive Episode',
      sec: curSec,
      speaker: ex.speaker,
      text: ex.text,
      url: epUrlFor(ctx.driveId, curSec),
      accent: A,
      onSaved: syncBookmarkUI
    };
    ensurePassportQR(function () {
      if (!window.CRPPassportQR) return;
      if (instant) {
        window.CRPPassportQR.saveInstantBookmark(opts);
        syncBookmarkUI();
      } else {
        window.CRPPassportQR.openQuickBookmark(opts);
      }
    });
  }

  function bookmarkTurn(bmOpts, openModal) {
    ensurePassportQR(function () {
      if (!window.CRPPassportQR) return;
      bmOpts.accent = A;
      bmOpts.onSaved = syncBookmarkUI;
      if (openModal) window.CRPPassportQR.openQuickBookmark(bmOpts);
      else {
        window.CRPPassportQR.saveInstantBookmark(bmOpts);
        syncBookmarkUI();
      }
    });
  }

  function openCurrentPhoneQR() {
    var ctx = B.getCurrentEpisodeContext();
    var audioEl = (typeof B.getAudioEl === 'function') ? B.getAudioEl() : document.getElementById('crp-audio-el');
    var curSec = Math.floor((audioEl && audioEl.currentTime) || 0);
    ensurePassportQR(function () {
      if (!window.CRPPassportQR) return;
      window.CRPPassportQR.openPhoneQR({
        tab: 'resume',
        driveId: (ctx && ctx.driveId) || '',
        title: (ctx && ctx.title) || (B.cfg.title || HUB),
        hubTitle: B.cfg.title || HUB,
        sec: curSec,
        audioEl: audioEl,
        rss: B.cfg.rss || '',
        accent: A
      });
    });
  }

  function openPassportModal(tab) {
    ensurePassportQR(function () {
      if (window.CRPPassportQR) window.CRPPassportQR.openPassport({ tab: tab || 'overview', accent: A });
    });
  }

  // Auto-load passport-qr.js immediately ONLY if user arrived via a Phone QR transfer hash (#crp_pb=...)
  if (location.hash && location.hash.indexOf('crp_pb=') !== -1) {
    ensurePassportQR(function () { syncBookmarkUI(); });
  }

  // ---------- Wire Everything into player.js Bridge ----------
  injectStyles();

  // Wire Study Drawer & Player Bar action buttons
  var shBtn = document.getElementById('crp-tr-sheet-btn');
  if (shBtn) shBtn.addEventListener('click', openEpisodeStudySheet);
  var akBtn = document.getElementById('crp-tr-anki-btn');
  if (akBtn) akBtn.addEventListener('click', function () { exportEpisodeAnkiTSV(akBtn); });
  var qcBtn = document.getElementById('crp-tr-card-btn');
  if (qcBtn) qcBtn.addEventListener('click', openCurrentEpisodeQuoteCard);
  var ctBtn = document.getElementById('crp-tr-cite-btn');
  if (ctBtn) ctBtn.addEventListener('click', openCiteAssignModal);
  var bmBtnEl = document.getElementById('crp-bm-btn');
  if (bmBtnEl) bmBtnEl.addEventListener('click', function (ev) { openCurrentBookmark(!!(ev && ev.shiftKey)); });
  var qrBtnEl = document.getElementById('crp-phone-qr-btn');
  if (qrBtnEl) qrBtnEl.addEventListener('click', openCurrentPhoneQR);
  var audElHook = (typeof B.getAudioEl === 'function') ? B.getAudioEl() : document.getElementById('crp-audio-el');
  if (audElHook) {
    audElHook.addEventListener('loadedmetadata', syncBookmarkUI);
    audElHook.addEventListener('durationchange', syncBookmarkUI);
  }

  // Register callbacks on bridge
  B.registerStudySuite({
    renderWorkedMathTab: renderWorkedMathTab,
    openEquationSandbox: openEquationSandboxModal,
    openEpisodeStudySheet: openEpisodeStudySheet,
    exportEpisodeAnkiTSV: exportEpisodeAnkiTSV,
    openCiteAssignModal: openCiteAssignModal,
    openQuoteCard: openQuoteCard,
    openCurrentBookmark: openCurrentBookmark,
    bookmarkTurn: bookmarkTurn,
    openPhoneQR: openCurrentPhoneQR,
    openPassport: openPassportModal,
    onEpisodeChanged: function () {
      recordQuickStudyActivity();
      syncBookmarkUI();
      ensureWorkedCalcs().then(syncMathTabBadge);
    },
    onDoneStateChanged: function () {
      recordQuickStudyActivity();
      renderTracksShelf();
    }
  });

  // Boot Guided Tracks shelf & Focus Mode Mega-Menu safely once player UI has mounted
  function mountWhenReady(attempt) {
    var readyTracks = !!document.getElementById('crp-tracks-mount');
    var readyNav = !!document.getElementById('crp-top-hub-nav');
    if (readyTracks) renderTracksShelf();
    if (readyNav) mountFocusBarAndMegaMenu();
    if ((!readyTracks || !readyNav) && (attempt || 0) < 25) {
      setTimeout(function () { mountWhenReady((attempt || 0) + 1); }, 150);
    }
  }
  ensureTracks().then(function () { mountWhenReady(0); });
  setTimeout(function () { mountFocusBarAndMegaMenu(); }, 80);
})();
