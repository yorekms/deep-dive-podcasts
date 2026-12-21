/*! Standalone Carrd App Bundle (clampflow) */
(function () {
  'use strict';
  if (window.__crpStandaloneAppLoaded_clampflow) return;
  window.__crpStandaloneAppLoaded_clampflow = true;
  try {
    if (!document.getElementById('crp-early-cloak')) {
      var _ec = document.createElement('style');
      _ec.id = 'crp-early-cloak';
      _ec.textContent = 'body.is-loading::after{display:none!important}#text01,#text02,#text03,#text04,#text05,#text06,#text07,#text08,#divider01,#divider02,#divider03,#divider04,#divider05,#divider06,#buttons01,#buttons02,#buttons03,#buttons04,#buttons05{display:none!important}.site-main>.inner,#main>.inner{width:min(96vw,1560px)!important;max-width:1560px!important;opacity:1!important}';
      (document.head || document.documentElement).appendChild(_ec);
    }
  } catch (e) {}

  var cfScriptEl = document.currentScript || document.querySelector('script[src*="clampflow-portal.js"]');
  var cfSiteRoot = (cfScriptEl && cfScriptEl.src) ? cfScriptEl.src.replace(/hub\/clampflow-portal\.js(\?.*)?$/, '') : 'https://yorekms.github.io/deep-dive-podcasts/';
  var clampflowAppUrl = cfSiteRoot + "clampflow/";
  var clampflowFullUrl = cfSiteRoot + "clampflow/?autostart=1";
  var clampflowCarrdUrl = (location.hostname === 'yorekms.github.io' || location.hostname === 'localhost' || location.hostname === '127.0.0.1') ? (cfSiteRoot + "clampflow/portal.html") : "https://my-clampflow.carrd.co";

  var SHELL_CSS = [
    "#text02, #text08, #divider04, #divider01, #text04, #buttons03, #divider02, #text06, #buttons04, #divider05, #text01, #text03, #text07, #buttons01, #buttons02, #buttons05, #divider03, #divider06 { display: none !important; }",
    "body { background-color: #070B14 !important; }",
    "body::before { background-image: radial-gradient(circle at 16% 10%, rgba(245, 158, 11, 0.16), transparent 42%), radial-gradient(circle at 85% 14%, rgba(16, 185, 129, 0.14), transparent 44%), linear-gradient(180deg, #070B14 0%, #0B1120 100%) !important; }",
    ".site-main > .inner, #main > .inner { width: min(96vw, 1560px) !important; max-width: 1560px !important; padding: 20px 18px 54px 18px !important; }",
    ".crp-hub-pill { transition: all 0.18s cubic-bezier(0.16, 1, 0.3, 1); }",
    ".crp-hub-pill:hover { transform: translateY(-1px); border-color: #F59E0B !important; background: rgba(30, 41, 59, 0.94) !important; box-shadow: 0 4px 14px rgba(0,0,0,0.4); }",
    ".crp-ctrl-btn { appearance: none; border: 1px solid #334155; background: #131C31; color: #E2E8F0; font-size: 11.5px; font-weight: 700; padding: 6px 10px; border-radius: 9px; cursor: pointer; display: inline-flex; align-items: center; gap: 4px; font-family: inherit; transition: all 0.15s ease; }",
    ".crp-ctrl-btn:hover { border-color: #F59E0B; color: #FFFFFF; background: #1E293B; }",
    ".cf-step-chip { display: inline-flex; align-items: center; gap: 7px; padding: 6px 12px; border-radius: 10px; background: rgba(9, 14, 26, 0.82); border: 1px solid rgba(255, 255, 255, 0.12); font-size: 11.5px; font-weight: 600; color: #E2E8F0; }",
    ".cf-btn-primary { display: inline-flex; align-items: center; justify-content: center; gap: 7px; padding: 10px 18px; border-radius: 11px; font-size: 12.5px; font-weight: 800; color: #090E1A !important; text-decoration: none !important; background: linear-gradient(135deg, #F59E0B 0%, #10B981 100%); box-shadow: 0 0 20px rgba(245, 158, 11, 0.35); border: none; cursor: pointer; transition: transform 0.16s ease, opacity 0.16s ease; }",
    ".cf-btn-primary:hover { transform: translateY(-1px); opacity: 0.95; }",
    ".cf-btn-sec { display: inline-flex; align-items: center; justify-content: center; gap: 6px; padding: 9px 14px; border-radius: 11px; font-size: 12px; font-weight: 700; color: #E2E8F0 !important; text-decoration: none !important; background: rgba(15, 23, 42, 0.88); border: 1px solid #475569; cursor: pointer; transition: border-color 0.16s ease, color 0.16s ease; }",
    ".cf-btn-sec:hover { border-color: #F59E0B; color: #FDE68A !important; }"
  ].join("\n");

  function mountModalAndStyles() {
    if (!document.getElementById('crp-clampflow-style')) {
      var st = document.createElement('style');
      st.id = 'crp-clampflow-style';
      st.textContent = SHELL_CSS;
      (document.head || document.documentElement).appendChild(st);
    }
    if (!document.getElementById('crp-rss-modal') && document.body) {
      var mHolder = document.createElement('div');
      mHolder.innerHTML =
        '<div id="crp-rss-modal" style="display:none;position:fixed;inset:0;background:rgba(3,7,18,0.84);backdrop-filter:blur(9px);z-index:1000001;align-items:center;justify-content:center;padding:16px;box-sizing:border-box;font-family:-apple-system,BlinkMacSystemFont,\'Segoe UI\',Roboto,sans-serif;text-align:left;">' +
          '<div style="width:100%;max-width:560px;background:#090E1A;border:1px solid #F59E0B88;border-radius:20px;padding:22px;box-shadow:0 25px 70px rgba(0,0,0,0.92);color:#F8FAFC;">' +
            '<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:12px;margin-bottom:12px;">' +
              '<div>' +
                '<div style="font-size:10.5px;font-weight:800;color:#F59E0B;text-transform:uppercase;letter-spacing:0.08em;margin-bottom:3px;">Subscribe in Any Podcast App</div>' +
                '<h3 style="margin:0;font-size:19px;font-weight:800;color:#FFFFFF;">Deep Dive Podcast RSS Feeds</h3>' +
              '</div>' +
              '<button id="crp-rss-modal-close" type="button" style="background:#1E293B;border:1px solid #334155;color:#CBD5E1;border-radius:8px;padding:3px 9px;font-size:16px;cursor:pointer;">&times;</button>' +
            '</div>' +
            '<p style="font-size:12.5px;color:#CBD5E1;line-height:1.5;margin:0 0 14px 0;">Listen offline with variable-speed playback in <strong>Apple Podcasts</strong>, <strong>Overcast</strong>, <strong>Pocket Casts</strong>, or any RSS podcast player.</p>' +
            '<div style="background:rgba(15,23,42,0.95);border:1px solid #F59E0B55;border-radius:12px;padding:12px;margin-bottom:10px;">' +
              '<div style="font-size:11px;font-weight:800;color:#F59E0B;margin-bottom:6px;">Atomic Biophysics, Ion Channels &amp; Patch-Clamp Feed</div>' +
              '<div style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:7px;">' +
                '<a href="podcast://yorekms.github.io/deep-dive-podcasts/feed-biophysics.xml" class="crp-ctrl-btn" style="background:#F59E0B;color:#090E1A;border-color:#F59E0B;text-decoration:none;font-weight:800;">Apple Podcasts</a>' +
                '<a href="overcast://x-callback-url/add?url=https://yorekms.github.io/deep-dive-podcasts/feed-biophysics.xml" class="crp-ctrl-btn" style="text-decoration:none;">Overcast</a>' +
                '<a href="pktc://subscribe/yorekms.github.io/deep-dive-podcasts/feed-biophysics.xml" class="crp-ctrl-btn" style="text-decoration:none;">Pocket Casts</a>' +
                '<button type="button" class="crp-ctrl-btn crp-copy-rss" data-rss="https://yorekms.github.io/deep-dive-podcasts/feed-biophysics.xml">Copy Feed URL</button>' +
              '</div>' +
              '<input type="text" readonly value="https://yorekms.github.io/deep-dive-podcasts/feed-biophysics.xml" onclick="this.select()" style="width:100%;padding:5px 8px;border-radius:6px;border:1px solid #334155;background:#050914;color:#94A3B8;font-family:monospace;font-size:11px;box-sizing:border-box;" />' +
            '</div>' +
            '<div style="background:rgba(15,23,42,0.95);border:1px solid rgba(255,255,255,0.14);border-radius:12px;padding:12px;">' +
              '<div style="font-size:11px;font-weight:800;color:#38BDF8;margin-bottom:6px;">Master Network Feed (All 556 Deep Dive Episodes)</div>' +
              '<div style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:7px;">' +
                '<a href="podcast://yorekms.github.io/deep-dive-podcasts/feed.xml" class="crp-ctrl-btn" style="background:#38BDF8;color:#090E1A;border-color:#38BDF8;text-decoration:none;font-weight:800;">Apple Podcasts (All 556)</a>' +
                '<button type="button" class="crp-ctrl-btn crp-copy-rss" data-rss="https://yorekms.github.io/deep-dive-podcasts/feed.xml">Copy Master RSS URL</button>' +
                '<a href="https://yorekms.github.io/deep-dive-podcasts/" target="_blank" rel="noopener" class="crp-ctrl-btn" style="text-decoration:none;">All 12 Feeds Directory &#8599;</a>' +
              '</div>' +
              '<input type="text" readonly value="https://yorekms.github.io/deep-dive-podcasts/feed.xml" onclick="this.select()" style="width:100%;padding:5px 8px;border-radius:6px;border:1px solid #334155;background:#050914;color:#94A3B8;font-family:monospace;font-size:11px;box-sizing:border-box;" />' +
            '</div>' +
          '</div>' +
        '</div>';
      document.body.appendChild(mHolder.firstElementChild);
    }
  }

  function injectClampFlowPortal() {
    mountModalAndStyles();
    if (document.getElementById('crp-standalone-clampflow-wrapper')) return;
    var target = document.querySelector('#main > .inner') || document.querySelector('.site-main > .inner') || document.querySelector('.inner') || document.body;
    if (!target) return;

    document.title = 'ClampFlow ABF Pipeline & Spreadsheet Compiler — Matthew S. Yorek';

    var wrap = document.createElement('div');
    wrap.id = 'crp-standalone-clampflow-wrapper';
    wrap.style.cssText = 'width:100%;max-width:1510px;margin:0 auto;box-sizing:border-box;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;color:#F1F5F9;text-align:left;';

    var html = '';

    /* 1. TOP NETWORK HUB NAVIGATION BAR (auto-populated with all 15 sites by portal-analytics.js) */
    html += '<div id="crp-top-hub-nav" style="width:100%;max-width:1510px;margin:0 auto 14px auto;padding:9px 12px;background:rgba(9,14,26,0.88);border:1px solid rgba(245,158,11,0.38);border-radius:15px;box-shadow:0 10px 28px rgba(0,0,0,0.45);backdrop-filter:blur(14px);box-sizing:border-box;">' +
      '<div style="display:flex;flex-wrap:wrap;gap:5px;justify-content:center;align-items:center;">' +
        '<a href="https://my-clampflow.carrd.co" class="crp-hub-pill" style="display:inline-flex;align-items:center;gap:4px;padding:5px 11px;border-radius:999px;font-size:11px;font-weight:800;text-decoration:none;color:#090E1A;background:#F59E0B;box-shadow:0 0 14px rgba(245,158,11,0.55);border:1px solid #F59E0B;white-space:nowrap;">&#128200; ClampFlow ABF</a>' +
        '<a href="https://yorekms.github.io/deep-dive-podcasts/statweave/portal.html" class="crp-hub-pill" style="display:inline-flex;align-items:center;gap:4px;padding:5px 11px;border-radius:999px;font-size:11px;font-weight:700;text-decoration:none;color:#A7F3D0;background:rgba(6,78,59,0.52);border:1px solid rgba(16,185,129,0.55);white-space:nowrap;">&#128202; StatWeave Stats</a>' +
      '</div>' +
      '<div style="margin-top:8px;padding-top:7px;border-top:1px solid rgba(255,255,255,0.10);display:flex;flex-wrap:wrap;gap:6px;justify-content:center;align-items:center;">' +
        '<span style="font-size:10px;font-weight:800;color:#94A3B8;text-transform:uppercase;letter-spacing:0.06em;margin-right:2px;">Research Portals &amp; Feeds:</span>' +
        '<button type="button" id="crp-open-rss-modal-btn" style="display:inline-flex;align-items:center;gap:4px;padding:4px 10px;border-radius:999px;font-size:10.8px;font-weight:800;color:#090E1A;background:#F59E0B;border:1px solid #F59E0B;cursor:pointer;font-family:inherit;white-space:nowrap;">&#128225; Podcast App RSS</button>' +
      '</div>' +
    '</div>';

    /* 2. COMPACT HERO HEADER + STUDENT WORKFLOW + ACTION BUTTONS */
    html += '<div style="background:linear-gradient(135deg, rgba(120,53,15,0.34) 0%, rgba(6,78,59,0.28) 52%, rgba(15,23,42,0.95) 100%);border:1px solid rgba(245,158,11,0.42);border-radius:20px;padding:20px 24px;margin-bottom:16px;box-shadow:0 18px 45px rgba(0,0,0,0.55);">' +
      '<div style="display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:18px;">' +
        '<div style="flex:1;min-width:290px;">' +
          '<div style="display:inline-flex;align-items:center;gap:6px;padding:4px 11px;background:rgba(245,158,11,0.16);border:1px solid rgba(245,158,11,0.45);border-radius:999px;font-size:10.5px;font-weight:800;color:#FDE68A;text-transform:uppercase;letter-spacing:0.06em;margin-bottom:8px;">' +
            '&#9889; Online Current-Clamp &amp; Voltage-Clamp Pipeline &bull; Zero Install &bull; Any Computer' +
          '</div>' +
          '<h1 style="margin:0 0 7px 0;font-size:27px;font-weight:900;color:#FFFFFF;letter-spacing:-0.02em;line-height:1.18;">' +
            'ClampFlow ABF Pipeline &amp; Spreadsheet Compiler' +
          '</h1>' +
          '<p style="margin:0 0 13px 0;font-size:13.5px;color:#CBD5E1;line-height:1.55;max-width:960px;">' +
            'Browser-native Axon Binary (<code style="color:#FDE68A;">.abf</code>) <strong>Current-Clamp</strong> (CCIV, Ramp, Gap-Free &amp; Pulse) and <strong>Voltage-Clamp</strong> (<code style="color:#38BDF8;">Binding/Unbinding Flexible ROI Groups</code>, <code style="color:#F472B6;">Persistent Na<sup>+</sup> TTX Subtraction</code> &amp; <code style="color:#6EE7B7;">Inward Current / NaV1.6 Boltzmann G/G<sub>max</sub> I-V</code>) workbench with 1:1 MATLAB parity. Download your compiled <strong>6-tab Excel (.xlsx)</strong> workbook and submit directly to the instructor cohort drop-box.' +
          '</p>' +
          '<div style="color:#B7F8E9;font-size:13px;line-height:1.5;margin:10px 0;"><strong>Pulse review</strong> &middot; Check automatic timing, adjust the window and export a study locally. No student ID or Drive submission required.</div>' +
          '<div style="font-size:11.5px;font-weight:800;letter-spacing:.06em;color:#CBD5E1;margin-bottom:6px;">FULL WORKBENCH &nbsp; / &nbsp; CLASS SUBMISSIONS</div>' +
          '<div style="display:flex;flex-wrap:wrap;gap:8px;margin-bottom:14px;">' +
            '<span class="cf-step-chip"><strong style="color:#F59E0B;">Step 1:</strong> Enter Student Name, ID &amp; Choose Current- or Voltage-Clamp</span>' +
            '<span class="cf-step-chip"><strong style="color:#38BDF8;">Step 2:</strong> Drop Single or Paired Pre/Post-Drug <code style="color:#E2E8F0;">.abf</code> Files &amp; Verify Traces</span>' +
            '<span class="cf-step-chip"><strong style="color:#34D399;">Step 3:</strong> Click <em>Submit &amp; Export Spreadsheets</em> (Instructor Copy + Your <code style="color:#6EE7B7;">6-Tab .xlsx</code>)</span>' +
          '</div>' +
          '<div style="display:flex;flex-wrap:wrap;gap:9px;align-items:center;">' +
            '<a id="cf-pulse-review" href="' + cfSiteRoot + 'clampflow/pulse-review.html" target="_blank" rel="noopener" class="cf-btn-primary" style="color:#071b23;background:#5eead4;">Open pulse review &#8599;</a>' +
            '<a href="' + clampflowFullUrl + '" target="_blank" rel="noopener" class="cf-btn-primary">' +
              '&#128640; Open Full-Screen Workbench &#8599;' +
            '</a>' +
            '<a href="https://yorekms.github.io/deep-dive-podcasts/statweave/portal.html" class="cf-btn-sec" style="border-color:rgba(16,185,129,0.65);color:#A7F3D0;">' +
              '&#128202; Analyze Compiled .xlsx in StatWeave &#8594;' +
            '</a>' +
            '<button id="cf-reload-frame-btn" type="button" class="cf-btn-sec">' +
              '&#8635; Reset / Reload Embedded App' +
            '</button>' +
            '<button id="cf-copy-link-btn" type="button" class="cf-btn-sec">' +
              '&#128203; Copy Student Portal Link' +
            '</button>' +
            '<a href="https://my-biophysics.carrd.co" class="cf-btn-sec">' +
              '&#9889; Patch-Clamp &amp; Biophysics Audio &#8594;' +
            '</a>' +
            '<a href="https://my-scientific-software.carrd.co" class="cf-btn-sec">' +
              '&#128187; All Scientific Software Suites &#8594;' +
            '</a>' +
          '</div>' +
        '</div>' +
        '<div style="background:rgba(9,14,26,0.92);border:1px solid rgba(245,158,11,0.42);border-radius:16px;padding:12px 14px;display:flex;align-items:center;gap:12px;box-shadow:0 10px 25px rgba(0,0,0,0.45);flex-shrink:0;">' +
          '<img src="https://api.qrserver.com/v1/create-qr-code/?size=200x200&margin=8&data=https%3A%2F%2Fmy-clampflow.carrd.co" alt="QR Code for my-clampflow.carrd.co" width="96" height="96" style="border-radius:10px;background:#FFFFFF;padding:4px;flex-shrink:0;" />' +
          '<div style="max-width:175px;">' +
            '<div style="font-size:10.5px;font-weight:800;color:#F59E0B;text-transform:uppercase;letter-spacing:0.06em;margin-bottom:3px;">Lab Bench Share QR</div>' +
            '<div style="font-size:11.5px;color:#CBD5E1;line-height:1.4;margin-bottom:5px;">Open <strong>my-clampflow.carrd.co</strong> on any lab rig or student laptop.</div>' +
            '<div style="font-size:10.5px;color:#34D399;font-weight:700;">&#128274; No Google Login Required</div>' +
          '</div>' +
        '</div>' +
      '</div>' +
    '</div>';

    /* 3. EMBEDDED LIVE CLAMPFLOW WORKBENCH IFRAME */
    html += '<div id="clampflow-frame-container" style="width:100%;margin:0 auto 18px auto;background:#0B0F17;border:1px solid rgba(245,158,11,0.45);border-radius:18px;overflow:hidden;box-shadow:0 24px 65px rgba(0,0,0,0.75);">' +
      '<div style="padding:9px 16px;background:rgba(15,23,42,0.95);border-bottom:1px solid rgba(255,255,255,0.10);display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px;">' +
        '<div style="display:flex;align-items:center;gap:7px;">' +
          '<span style="width:10px;height:10px;border-radius:50%;background:#EF4444;display:inline-block;"></span>' +
          '<span style="width:10px;height:10px;border-radius:50%;background:#F59E0B;display:inline-block;"></span>' +
          '<span style="width:10px;height:10px;border-radius:50%;background:#10B981;display:inline-block;"></span>' +
          '<span style="font-size:12px;color:#E2E8F0;font-weight:700;margin-left:6px;">Live ClampFlow ABF Workbench &mdash; MultiClamp 700B / Axon ABF1 &amp; ABF2</span>' +
        '</div>' +
        '<div style="display:flex;align-items:center;gap:12px;">' +
          '<span style="font-size:11px;color:#34D399;font-weight:700;">&#9679; Dual Output: Private Instructor Drive + Local Student .xlsx</span>' +
          '<a href="' + clampflowFullUrl + '" target="_blank" rel="noopener" style="font-size:11.5px;color:#FBBF24;text-decoration:none;font-weight:800;">Pop Out Full Screen &#8599;</a>' +
        '</div>' +
      '</div>' +
      '<iframe id="clampflow-live-iframe" src="' + clampflowAppUrl + '" title="ClampFlow ABF Pipeline & Spreadsheet Compiler" style="width:100%;height:960px;min-height:84vh;border:none;display:block;background:#0B0F17;" allow="clipboard-write; fullscreen"></iframe>' +
    '</div>';

    wrap.innerHTML = html;
    target.insertBefore(wrap, target.firstChild);

    var copyBtn = document.getElementById('cf-copy-link-btn');
    if (copyBtn) {
      copyBtn.addEventListener('click', function () {
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(clampflowCarrdUrl);
        }
        var orig = copyBtn.innerHTML;
        copyBtn.innerHTML = '&#9989; Copied my-clampflow.carrd.co!';
        setTimeout(function () { copyBtn.innerHTML = orig; }, 2500);
      });
    }

    var reloadBtn = document.getElementById('cf-reload-frame-btn');
    var iframeEl = document.getElementById('clampflow-live-iframe');
    if (reloadBtn && iframeEl) {
      reloadBtn.addEventListener('click', function () {
        iframeEl.src = clampflowAppUrl + '?t=' + Date.now();
      });
    }
  }

  function wireRssModal() {
    var modal = document.getElementById('crp-rss-modal');
    var openBtn = document.getElementById('crp-open-rss-modal-btn');
    var closeM = document.getElementById('crp-rss-modal-close');
    if (openBtn && modal && !openBtn.dataset.wired) {
      openBtn.dataset.wired = '1';
      openBtn.addEventListener('click', function () { modal.style.display = 'flex'; });
    }
    if (closeM && modal && !closeM.dataset.wired) {
      closeM.dataset.wired = '1';
      closeM.addEventListener('click', function () { modal.style.display = 'none'; });
      modal.addEventListener('click', function (e) { if (e.target === modal) modal.style.display = 'none'; });
    }
    if (modal) {
      modal.querySelectorAll('.crp-copy-rss').forEach(function (b) {
        if (b.dataset.wired) return;
        b.dataset.wired = '1';
        b.addEventListener('click', function () {
          var u = b.getAttribute('data-rss');
          if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(u);
          var orig = b.textContent;
          b.textContent = 'Copied!';
          setTimeout(function () { b.textContent = orig; }, 2000);
        });
      });
    }
  }

  function boot() {
    injectClampFlowPortal();
    wireRssModal();
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
  setInterval(wireRssModal, 1500);
})();
/*!
 * Shared GA4 / Google Tag + .chatgpt.site portal click tracker + Author Credentials Box
 * + 15-site Network Nav + Cross-URL Listened Sync Passthrough (#crp_s)
 * for non-podcast Carrd portfolio sites and external research portals.
 */
(function () {
  'use strict';
  if (window.__crpPortalAnalyticsLoaded) return;
  window.__crpPortalAnalyticsLoaded = true;

  var FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif";
  var B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  var incomingSyncToken = '';
  var cachedEpIds = [];

  try {
    if (location.hash && location.hash.indexOf('crp_s=') !== -1) {
      var rawHash = location.hash.replace(/^#/, '');
      var kept = [];
      rawHash.split('&').forEach(function (part) {
        if (part.indexOf('crp_s=') === 0) {
          incomingSyncToken = decodeURIComponent(part.slice(6));
        } else if (part) {
          kept.push(part);
        }
      });
      if (incomingSyncToken) {
        localStorage.setItem('crp_sync_token_pending', incomingSyncToken);
        if (!localStorage.getItem('crp_sync_token')) {
          localStorage.setItem('crp_sync_token', incomingSyncToken);
        }
      }
      var cleanUrl = location.pathname + location.search + (kept.length ? '#' + kept.join('&') : '');
      if (window.history && window.history.replaceState) {
        window.history.replaceState(null, '', cleanUrl);
      }
    }
  } catch (e) {}

  function decodeBitset(str, ids, cb) {
    if (!str || !ids || !ids.length) return;
    for (var g = 0; g < str.length; g++) {
      var v = B64.indexOf(str.charAt(g));
      if (v <= 0) continue;
      for (var b = 0; b < 6; b++) {
        if (v & (1 << b)) {
          var idx = g * 6 + b;
          if (idx < ids.length) cb(ids[idx]);
        }
      }
    }
  }
  function encodeBitset(ids, pred) {
    if (!ids || !ids.length) return '';
    var out = '';
    var groups = Math.ceil(ids.length / 6);
    for (var g = 0; g < groups; g++) {
      var v = 0;
      for (var b = 0; b < 6; b++) {
        var idx = g * 6 + b;
        if (idx < ids.length && pred(ids[idx])) v |= (1 << b);
      }
      out += B64.charAt(v);
    }
    return out.replace(/A+$/, '');
  }
  function applyTokenToLocal(tok, epIds) {
    if (!tok || !epIds || !epIds.length) return;
    try {
      var parts = String(tok).split('.');
      decodeBitset(parts[0] || '', epIds, function (id) {
        localStorage.setItem('crp_done_' + id, '1');
        localStorage.removeItem('crp_undone_' + id);
      });
      (parts[2] ? parts[2].split(',') : []).forEach(function (id) {
        if (/^[a-zA-Z0-9_-]{10,}$/.test(id)) {
          localStorage.setItem('crp_done_' + id, '1');
          localStorage.removeItem('crp_undone_' + id);
        }
      });
      decodeBitset(parts[1] || '', epIds, function (id) {
        localStorage.removeItem('crp_done_' + id);
        localStorage.setItem('crp_undone_' + id, '1');
      });
      (parts[3] ? parts[3].split(',') : []).forEach(function (id) {
        if (/^[a-zA-Z0-9_-]{10,}$/.test(id)) {
          localStorage.removeItem('crp_done_' + id);
          localStorage.setItem('crp_undone_' + id, '1');
        }
      });
    } catch (e) {}
  }
  function currentSyncToken() {
    try {
      if (cachedEpIds && cachedEpIds.length) {
        var idSet = {};
        cachedEpIds.forEach(function (id) { idSet[id] = true; });
        var doneBits = encodeBitset(cachedEpIds, function (id) { return localStorage.getItem('crp_done_' + id) === '1'; });
        var undoneBits = encodeBitset(cachedEpIds, function (id) {
          return localStorage.getItem('crp_done_' + id) !== '1' && localStorage.getItem('crp_undone_' + id) === '1';
        });
        var exD = [], exU = [];
        for (var i = 0; i < localStorage.length; i++) {
          var k = localStorage.key(i) || '';
          if (k.indexOf('crp_done_') === 0 && localStorage.getItem(k) === '1') {
            var dId = k.slice(9);
            if (dId && !idSet[dId]) exD.push(dId);
          } else if (k.indexOf('crp_undone_') === 0 && localStorage.getItem(k) === '1') {
            var uId = k.slice(11);
            if (uId && !idSet[uId] && localStorage.getItem('crp_done_' + uId) !== '1') exU.push(uId);
          }
        }
        var built = [doneBits, undoneBits, exD.join(','), exU.join(',')].join('.').replace(/\.+$/, '');
        if (built) localStorage.setItem('crp_sync_token', built);
        return built || localStorage.getItem('crp_sync_token') || '';
      }
      return localStorage.getItem('crp_sync_token_pending') || localStorage.getItem('crp_sync_token') || '';
    } catch (e) {
      return incomingSyncToken || '';
    }
  }
  function stampCarrdLink(a) {
    if (!a) return;
    var rawHref = a.getAttribute('href') || '';
    if (rawHref.indexOf('.carrd.co') === -1) return;
    if (!a.dataset.crpBaseHref) {
      a.dataset.crpBaseHref = rawHref.replace(/([#&])crp_s=[^&]*/g, '').replace(/[?#&]+$/, '');
    }
    var baseHref = a.dataset.crpBaseHref;
    var tok = currentSyncToken();
    if (tok) {
      a.setAttribute('href', baseHref + (baseHref.indexOf('#') === -1 ? '#' : '&') + 'crp_s=' + tok);
    } else {
      a.setAttribute('href', baseHref);
    }
  }
  ['mousedown', 'auxclick', 'touchstart', 'focusin'].forEach(function (evName) {
    document.addEventListener(evName, function (ev) {
      var t = ev.target && ev.target.closest ? ev.target.closest('a[href*=".carrd.co"]') : null;
      if (t) stampCarrdLink(t);
    }, true);
  });

  var sEl = document.currentScript || document.querySelector('script[data-standalone-bar="1"]') ||
    document.querySelector('script[src*="hub-nav.js"],script[src*="portal-analytics.js"],script[src*="study-apps.js"],script[src*="scientific-software.js"],script[src*="clampflow-portal.js"]');
  var STANDALONE_BAR = !!(sEl && sEl.getAttribute('data-standalone-bar') === '1');
  var HUB = (sEl && sEl.getAttribute('data-hub')) ||
    (document.getElementById('crp-hub-root') && document.getElementById('crp-hub-root').getAttribute('data-hub')) ||
    location.hostname.replace(/^my-|\.carrd\.co$/g, '');
  var HUB_BASE = (sEl && sEl.src) ? sEl.src.replace(/[^/]+(\?.*)?$/, '') : 'https://yorekms.github.io/deep-dive-podcasts/hub/';
  var SITE_ROOT = HUB_BASE.replace(/hub\/$/, '');
  var IS_GH_HOST = (location.hostname === 'yorekms.github.io' || location.hostname === 'localhost' || location.hostname === '127.0.0.1');
  var GH_HUB_PATHS = {
    'scientist': 'scientist/',
    'consciousness': 'consciousness/',
    'cell-death': 'cell-death/',
    'biophysics': 'biophysics/',
    'nutrition-metabolism': 'nutrition-metabolism/',
    'pharmacology': 'pharmacology/',
    'oncology': 'oncology/',
    'forensic-medicine': 'forensic-medicine/',
    'medical-testing': 'medical-testing/',
    'ancient-medicine': 'ancient-medicine/',
    'philosophy-science': 'philosophy-science/',
    'human-origins': 'human-origins/',
    'religion-cooperation': 'religion-cooperation/',
    'characters': 'characters/',
    'scientific-theories': 'scientific-theories/',
    'clinical-trials': 'clinical-trials/',
    'study-apps': 'study-apps/',
    'scientific-software': 'scientific-software/',
    'clampflow': 'clampflow/portal.html',
    'statweave': 'statweave/portal.html'
  };
  var CARRD_HOST_TO_SLUG = {
    'my-scientist.carrd.co': 'scientist',
    'my-consciousness.carrd.co': 'consciousness',
    'my-cell-death.carrd.co': 'cell-death',
    'my-biophysics.carrd.co': 'biophysics',
    'my-nutrition-metabolism.carrd.co': 'nutrition-metabolism',
    'my-pharmacology.carrd.co': 'pharmacology',
    'my-oncology.carrd.co': 'oncology',
    'my-forensic-medicine.carrd.co': 'forensic-medicine',
    'my-medical-testing.carrd.co': 'medical-testing',
    'my-ancient-medicine.carrd.co': 'ancient-medicine',
    'my-philosophy-science.carrd.co': 'philosophy-science',
    'my-human-origins.carrd.co': 'human-origins',
    'my-religion-cooperation.carrd.co': 'religion-cooperation',
    'my-notable-characters.carrd.co': 'characters',
    'my-characters.carrd.co': 'characters',
    'my-scientific-theories.carrd.co': 'scientific-theories',
    'my-study-apps.carrd.co': 'study-apps',
    'my-scientific-software.carrd.co': 'scientific-software',
    'my-clampflow.carrd.co': 'clampflow',
    'my-statweave.carrd.co': 'statweave'
  };
  function resolveSiteUrl(s) {
    if (!IS_GH_HOST) return s.url;
    if (s && s.slug && GH_HUB_PATHS[s.slug]) return SITE_ROOT + GH_HUB_PATHS[s.slug];
    if (s && s.gh_url) return s.gh_url;
    return s ? s.url : SITE_ROOT;
  }
  function resolvePortalUrlForGH(href) {
    if (!IS_GH_HOST || !href) return href;
    if (href.indexOf('https://yorekms.github.io/deep-dive-podcasts/') === 0) {
      return SITE_ROOT + href.slice('https://yorekms.github.io/deep-dive-podcasts/'.length);
    }
    try {
      var u = new URL(href, location.href);
      var host = u.hostname.toLowerCase();
      if (host === 'my-ordinary-tuesday.carrd.co') {
        return 'https://yorekms.github.io/my-ordinary-tuesday/' + (u.search || '') + (u.hash || '');
      }
      var sl = CARRD_HOST_TO_SLUG[host];
      if (sl && GH_HUB_PATHS[sl]) {
        return SITE_ROOT + GH_HUB_PATHS[sl] + (u.search || '') + (u.hash || '');
      }
    } catch (e) {}
    return href;
  }

  try {
    if (!STANDALONE_BAR && !document.getElementById('crp-homogeneous-layout')) {
      var st = document.createElement('style');
      st.id = 'crp-homogeneous-layout';
      st.textContent = 'html{font-size:16px !important} .site-main>.inner,#main>.inner{width:min(96vw,1560px) !important;max-width:1560px !important;padding:24px 22px 145px 22px !important} #crp-standalone-estudia-wrapper,#crp-standalone-phys-wrapper,#crp-standalone-clampflow-wrapper,#crp-standalone-statweave-wrapper,#crp-top-hub-nav,#crp-author-cred-box{width:100% !important;max-width:1510px !important} .crp-grid,.crp-ep-grid{grid-template-columns:repeat(2,minmax(0,1fr)) !important;gap:10px 14px !important} .crp-ep-lbl{white-space:normal !important;overflow:visible !important;display:block !important;-webkit-line-clamp:unset !important;line-height:1.35 !important;word-break:break-word !important} .crp-ep-chk{width:16px;height:16px;border-radius:50%;border:1px solid rgba(148,163,184,0.38);background:rgba(15,23,42,0.55);color:transparent;display:inline-flex;align-items:center;justify-content:center;font-size:9.5px;font-weight:900;flex-shrink:0;cursor:pointer;transition:all 0.15s ease} .crp-ep-chk:hover{border-color:#34D399;color:#6EE7B7;background:rgba(16,185,129,0.20);transform:scale(1.14)} .crp-done-card{background:rgba(6,78,59,0.38) !important;border:1px solid rgba(16,185,129,0.50) !important;border-left:3px solid #10B981 !important} .crp-done-card .crp-ep-ico{background:rgba(16,185,129,0.22) !important;border-color:#10B981 !important;color:#34D399 !important;font-weight:900} .crp-done-card .crp-ep-chk{background:#10B981;border-color:#34D399;color:#052E16;box-shadow:0 0 8px rgba(16,185,129,0.45)} #crp-title{white-space:normal !important;overflow:visible !important;text-overflow:clip !important;line-height:1.3 !important} @media (max-width:780px){.crp-grid,.crp-ep-grid{grid-template-columns:1fr !important} .site-main>.inner,#main>.inner{padding:20px 14px 145px 14px !important}}';
      (document.head || document.documentElement).appendChild(st);
    }
  } catch (e) {}
  var GA_ID = "G-EJ2SRH8M0G";
  var GTM_ID = "GTM-PSHWV3TC";
  if (GA_ID || GTM_ID) {
    try {
      window.dataLayer = window.dataLayer || [];
      if (typeof window.gtag !== 'function') {
        window.gtag = function () { window.dataLayer.push(arguments); };
        var gs = document.createElement('script');
        gs.async = true;
        gs.src = GTM_ID
          ? ('https://www.googletagmanager.com/gtm.js?id=' + encodeURIComponent(GTM_ID))
          : ('https://www.googletagmanager.com/gtag/js?id=' + encodeURIComponent(GA_ID));
        document.head.appendChild(gs);
        window.gtag('js', new Date());
        if (GA_ID) window.gtag('config', GA_ID, { hub: HUB });
      }
    } catch (e) {}
  }
  function track(name, params) {
    if (typeof window.gtag !== 'function') return;
    try {
      var p = { hub: HUB };
      if (params) for (var k in params) if (Object.prototype.hasOwnProperty.call(params, k)) p[k] = params[k];
      window.gtag('event', name, p);
    } catch (e) {}
  }
  function portalName(url) {
    var u = String(url || '').toLowerCase();
    if (u.indexOf('yorek-cancer-ai-primer') !== -1) return 'Seizure Transcriptomics Workbench';
    if (u.indexOf('public-evidence-library') !== -1) return 'Public Evidence Library';
    if (u.indexOf('historical-documents-atlas') !== -1) return 'Historical Documents Atlas';
    return url;
  }
  function esc(s) {
    return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  function defaultAccent() {
    if (HUB === 'scientific-software') return '#C084FC';
    if (HUB === 'clampflow') return '#F59E0B';
    if (HUB === 'statweave') return '#10B981';
    return '#38BDF8';
  }

  var latestNet = null;
  function buildAuthorBoxHTML(au, accent, netObj) {
    au = au || (latestNet && latestNet.author) || {};
    var pat = (netObj && netObj.patronage) || (latestNet && latestNet.patronage) || {};
    var name = au.name || 'Matthew S. Yorek, M.S.';
    var role = au.role || 'Scientist & Biomedical Researcher';
    var email = pat.email || au.email || 'yorekms@gmail.com';
    var orcid = au.orcid || '0000-0002-4737-9367';
    var orcidUrl = au.orcid_url || ('https://orcid.org/' + orcid);
    var pubmedUrl = au.pubmed_url || 'https://www.ncbi.nlm.nih.gov/myncbi/1XAQAfuLLOMkz/bibliography/public/';
    var cvUrl = IS_GH_HOST ? (SITE_ROOT + 'scientist/') : (pat.scientist_cv_url || 'https://my-scientist.carrd.co');
    var totalEps = (netObj && netObj.master_total) || (latestNet && latestNet.master_total) || 2389;
    var wordsLbl = pat.transcribed_words || '15.19M';
    var pillBase = 'display:inline-flex;align-items:center;gap:5px;padding:4px 10px;border-radius:999px;font-size:11px;font-weight:700;text-decoration:none;white-space:nowrap;';
    return '<div id="crp-author-cred-box" style="width:100%;max-width:1510px;margin:0 auto 10px auto;padding:8px 14px;background:rgba(9,14,26,0.92);border:1px solid rgba(255,255,255,0.16);border-left:3px solid ' + (accent || defaultAccent()) + ';border-radius:13px;box-shadow:0 8px 24px rgba(0,0,0,0.36);backdrop-filter:blur(14px);box-sizing:border-box;font-family:' + FONT + ';display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px 14px;text-align:left;">' +
      '<div style="display:flex;flex-wrap:wrap;align-items:center;gap:6px 10px;">' +
        '<span style="font-size:13px;font-weight:800;color:#FFFFFF;letter-spacing:-0.01em;">' + esc(name) + '</span>' +
        '<span style="font-size:11.5px;font-weight:600;color:#94A3B8;">&bull; ' + esc(role) + '</span>' +
        '<span style="font-size:10.5px;font-weight:800;color:#6EE7B7;background:rgba(6,78,59,0.48);border:1px solid rgba(52,211,153,0.45);padding:2px 8px;border-radius:999px;">100% Ad-Free Open Science &middot; ' + esc(totalEps.toLocaleString ? totalEps.toLocaleString() : totalEps) + ' Treatises &middot; ' + esc(wordsLbl) + ' Words</span>' +
      '</div>' +
      '<div style="display:flex;flex-wrap:wrap;align-items:center;gap:6px;">' +
        (IS_GH_HOST ? ('<a href="' + esc(SITE_ROOT) + '" class="crp-hub-pill" style="' + pillBase + 'color:#E0F2FE;background:rgba(14,116,144,0.42);border:1px solid rgba(56,189,248,0.58);">&#127968; Network Home</a>') : '') +
        ((HUB !== 'scientist' && location.hostname.toLowerCase() !== 'my-scientist.carrd.co') ? (
          '<button type="button" id="crp-open-lab-btn" class="crp-hub-pill" style="' + pillBase + 'color:#FEF3C7;background:linear-gradient(135deg,rgba(146,64,14,0.72),rgba(120,53,15,0.58));border:1px solid rgba(251,191,36,0.72);cursor:pointer;font-family:inherit;box-shadow:0 3px 10px rgba(245,158,11,0.22);">&#128300; Open-Science Lab &amp; Support</button>' +
          '<a href="' + esc(pat.github_sponsors_url || 'https://github.com/sponsors/yorekms') + '" target="_blank" rel="noopener" class="crp-hub-pill" style="' + pillBase + 'color:#FBCFE8;background:rgba(131,24,67,0.42);border:1px solid rgba(244,114,182,0.58);">&#9825; Sponsor on GitHub &#8599;</a>' +
          '<a href="' + esc(pat.kofi_url || 'https://ko-fi.com/yorekms') + '" target="_blank" rel="noopener" class="crp-hub-pill" style="' + pillBase + 'color:#FFEDD5;background:rgba(154,52,18,0.46);border:1px solid rgba(251,146,60,0.62);">&#9749; Support on Ko-fi &#8599;</a>'
        ) : '') +
        '<a href="' + esc(cvUrl) + '"' + (IS_GH_HOST ? '' : ' target="_blank" rel="noopener"') + ' class="crp-hub-pill" style="' + pillBase + 'color:#E9D5FF;background:rgba(88,28,135,0.42);border:1px solid rgba(192,132,252,0.52);">&#129516; Scientist CV' + (IS_GH_HOST ? '' : ' &#8599;') + '</a>' +
        '<a href="' + esc(pubmedUrl) + '" target="_blank" rel="noopener" class="crp-hub-pill" style="' + pillBase + 'color:#BAE6FD;background:rgba(14,116,144,0.36);border:1px solid rgba(56,189,248,0.52);">&#128218; PubMed &#8599;</a>' +
        '<a href="' + esc(orcidUrl) + '" target="_blank" rel="noopener" class="crp-hub-pill" style="' + pillBase + 'color:#D9F99D;background:rgba(63,98,18,0.42);border:1px solid rgba(163,230,53,0.55);"><span style="display:inline-flex;align-items:center;justify-content:center;width:15px;height:15px;border-radius:50%;background:#A6CE39;color:#090E1A;font-size:9.5px;font-weight:900;line-height:1;">iD</span> ORCID ' + esc(orcid) + ' &#8599;</a>' +
        '<a href="mailto:' + esc(email) + '" class="crp-hub-pill" style="' + pillBase + 'color:#E2E8F0;background:rgba(30,41,59,0.85);border:1px solid rgba(148,163,184,0.42);">&#9993;&#65039; ' + esc(email) + '</a>' +
      '</div>' +
    '</div>';
  }

  function buildLabModalInnerHTML() {
    var netObj = latestNet || {};
    var au = netObj.author || {};
    var pat = netObj.patronage || {};
    var email = pat.email || au.email || 'yorekms@gmail.com';
    var orcid = au.orcid || '0000-0002-4737-9367';
    var orcidUrl = au.orcid_url || ('https://orcid.org/' + orcid);
    var pubmedUrl = au.pubmed_url || 'https://www.ncbi.nlm.nih.gov/myncbi/1XAQAfuLLOMkz/bibliography/public/';
    var totalEps = netObj.master_total || 1951;
    var wordsLbl = pat.transcribed_words || '15.19M';
    var otCount = pat.ordinary_tuesday_chapters || 295;
    var otUrl = pat.ordinary_tuesday_url || 'https://my-ordinary-tuesday.carrd.co';
    var pdfUrl = pat.book_pdf_url || 'https://github.com/yorekms/my-ordinary-tuesday/releases/download/latest-book/Ordinary_Tuesday_Book_Draft_Latest.pdf';
    var cvUrl = pat.scientist_cv_url || 'https://my-scientist.carrd.co';
    var payBtns = '';
    var mkPay = function (url, lbl, bg, col, bd) {
      if (!url) return '';
      return '<a href="' + esc(url) + '" target="_blank" rel="noopener" style="display:inline-flex;align-items:center;gap:6px;padding:8px 14px;border-radius:9px;font-size:12px;font-weight:800;text-decoration:none;background:' + bg + ';color:' + col + ';border:1px solid ' + bd + ';">' + lbl + ' &#8599;</a>';
    };
    if (HUB !== 'scientist' && location.hostname.toLowerCase() !== 'my-scientist.carrd.co') {
      payBtns += mkPay(pat.github_sponsors_url || 'https://github.com/sponsors/yorekms', '&#128154; GitHub Sponsors', '#16A34A', '#FFFFFF', '#4ADE80');
      payBtns += mkPay(pat.kofi_url || 'https://ko-fi.com/yorekms', '&#9749; Buy Lab Compute / Coffee (Ko-fi)', '#F59E0B', '#090E1A', '#FDE68A');
    }
    payBtns += mkPay(pat.stripe_once_url, '&#9889; One-Time Contribution', '#38BDF8', '#090E1A', '#7DD3FC');
    payBtns += mkPay(pat.stripe_monthly_url, '&#128257; Monthly Lab Patron', '#818CF8', '#090E1A', '#C7D2FE');
    payBtns += mkPay(pat.fiscal_sponsor_url, '&#127963;&#65039; 501(c)(3) Research Grant', '#10B981', '#090E1A', '#6EE7B7');
    var portals = [
      { t: '&#128293; How Not to Die on an Ordinary Tuesday', d: otCount + ' forensic & ER survival chapters, 60-sec Daily Triage & 24 Lying Lab fakeouts.', u: otUrl },
      { t: '&#128214; Free ' + otCount + '-Chapter Illustrated Book (PDF)', d: '1,300+ page print-ready illustrated survival reference — 100% free download.', u: pdfUrl },
      { t: '&#129516; MY·Scientist CV & Peer-Reviewed Papers', d: '18+ peer-reviewed electrophysiology, lipidomics, neurovascular & imaging studies.', u: cvUrl },
      { t: '&#129514; Condensate Pharmacology Preprints', d: 'Biomolecular condensates, IDR partitioning & small-molecule phase behavior.', u: 'https://yorekms.github.io/condensate-pharmacology/' },
      { t: '&#9889; Seizure Transcriptomics Workbench', d: 'Interactive neuroinflammation & seizure multi-omics exploration suite.', u: 'https://yorekms.github.io/seizure-transcriptomics-workbench/' },
      { t: '&#10052;&#65039; TRPM8 Osmo-Cold Oscillator & Zenodo Atlas', d: 'Biophysical cold/osmotic channel dynamics + Zenodo IDR dataset (10.5281/zenodo.24509495).', u: 'https://yorekms.github.io/trpm8-osmo-cold/' }
    ];
    return '<div style="width:100%;max-width:760px;max-height:90vh;overflow-y:auto;background:#0B1222;border:1px solid rgba(56,189,248,0.45);border-top:4px solid #F59E0B;border-radius:18px;padding:22px 24px;box-shadow:0 24px 64px rgba(0,0,0,0.75);color:#F8FAFC;font-family:' + FONT + ';text-align:left;box-sizing:border-box;">' +
      '<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:12px;border-bottom:1px solid rgba(255,255,255,0.12);padding-bottom:12px;margin-bottom:14px;">' +
        '<div>' +
          '<div style="font-size:10.5px;font-weight:800;letter-spacing:0.09em;text-transform:uppercase;color:#FBBF24;margin-bottom:3px;">INDEPENDENT OPEN-SCIENCE LAB &middot; ZERO ADS &middot; ZERO PAYWALLS</div>' +
          '<div style="font-size:20px;font-weight:900;color:#FFFFFF;letter-spacing:-0.02em;">Matthew S. Yorek, M.S.</div>' +
          '<div style="font-size:12.5px;color:#CBD5E1;margin-top:2px;">Scientist &amp; Biomedical Researcher</div>' +
        '</div>' +
        '<button type="button" id="crp-lab-modal-close" style="background:rgba(30,41,59,0.9);border:1px solid rgba(148,163,184,0.4);color:#E2E8F0;border-radius:8px;padding:6px 11px;font-size:12px;font-weight:700;cursor:pointer;font-family:inherit;">&#10005; Close</button>' +
      '</div>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:8px;margin-bottom:14px;">' +
        '<div style="background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.11);border-radius:10px;padding:9px 11px;"><div style="font-size:17px;font-weight:900;color:#38BDF8;">' + esc(totalEps.toLocaleString ? totalEps.toLocaleString() : totalEps) + '</div><div style="font-size:10.5px;color:#94A3B8;font-weight:700;">Long-Form Audio Treatises</div></div>' +
        '<div style="background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.11);border-radius:10px;padding:9px 11px;"><div style="font-size:17px;font-weight:900;color:#6EE7B7;">' + esc(wordsLbl) + '</div><div style="font-size:10.5px;color:#94A3B8;font-weight:700;">Whisper-Indexed Words</div></div>' +
        '<div style="background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.11);border-radius:10px;padding:9px 11px;"><div style="font-size:17px;font-weight:900;color:#FCA5A5;">' + esc(otCount) + ' Chapters</div><div style="font-size:10.5px;color:#94A3B8;font-weight:700;">Illustrated Survival Book</div></div>' +
        '<div style="background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.11);border-radius:10px;padding:9px 11px;"><div style="font-size:17px;font-weight:900;color:#FDE68A;">19 Hubs &middot; 15 RSS</div><div style="font-size:10.5px;color:#94A3B8;font-weight:700;">Open Research Portals</div></div>' +
      '</div>' +
      '<div style="font-size:11px;font-weight:800;letter-spacing:0.07em;text-transform:uppercase;color:#94A3B8;margin-bottom:7px;">Explore Free Research Portals, Tools &amp; Book Downloads</div>' +
      '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:8px;margin-bottom:15px;">' +
        portals.map(function (p) {
          return '<a href="' + esc(p.u) + '" target="_blank" rel="noopener" style="display:block;padding:10px 12px;border-radius:10px;background:rgba(15,23,42,0.82);border:1px solid rgba(255,255,255,0.12);text-decoration:none;color:#F8FAFC;">' +
            '<div style="font-size:12.2px;font-weight:800;color:#E0F2FE;margin-bottom:3px;">' + p.t + ' &#8599;</div>' +
            '<div style="font-size:11px;color:#94A3B8;line-height:1.38;">' + esc(p.d) + '</div></a>';
        }).join('') +
      '</div>' +
      '<div style="background:linear-gradient(135deg,rgba(120,53,15,0.34),rgba(15,23,42,0.94));border:1px solid rgba(251,191,36,0.48);border-radius:12px;padding:13px 15px;">' +
        '<div style="font-size:12.5px;font-weight:800;color:#FEF3C7;margin-bottom:4px;">&#9889; Support Independent Open Science &amp; Research Compute</div>' +
        '<div style="font-size:11.6px;color:#E2E8F0;line-height:1.48;margin-bottom:10px;">' + esc(pat.grant_note || 'Every audio treatise, word-level Whisper transcript, interactive simulator, and 295-chapter illustrated survival book is published 100% free without ads or paywalls. Support directly funds GPU transcription, cloud hosting, and open-source biomedical research.') + '</div>' +
        '<div style="display:flex;flex-wrap:wrap;gap:7px;align-items:center;">' +
          payBtns +
          '<a href="mailto:' + esc(email) + '?subject=Open-Science%20Research%20Grant%20%2F%20Sponsorship%20Inquiry" style="display:inline-flex;align-items:center;gap:6px;padding:7px 13px;border-radius:9px;font-size:11.8px;font-weight:800;text-decoration:none;background:#F59E0B;color:#090E1A;border:1px solid #FDE68A;">&#9993;&#65039; Research Grant / Sponsorship Inquiry</a>' +
          '<button type="button" id="crp-lab-copy-email" data-email="' + esc(email) + '" style="display:inline-flex;align-items:center;gap:5px;padding:7px 11px;border-radius:9px;font-size:11.5px;font-weight:700;background:#1E293B;color:#E2E8F0;border:1px solid #475569;cursor:pointer;font-family:inherit;">&#128203; Copy Email</button>' +
          '<a href="' + esc(pubmedUrl) + '" target="_blank" rel="noopener" style="display:inline-flex;align-items:center;gap:5px;padding:7px 11px;border-radius:9px;font-size:11.5px;font-weight:700;text-decoration:none;background:rgba(14,116,144,0.35);color:#BAE6FD;border:1px solid rgba(56,189,248,0.48);">&#128218; PubMed &#8599;</a>' +
          '<a href="' + esc(orcidUrl) + '" target="_blank" rel="noopener" style="display:inline-flex;align-items:center;gap:5px;padding:7px 11px;border-radius:9px;font-size:11.5px;font-weight:700;text-decoration:none;background:rgba(63,98,18,0.4);color:#D9F99D;border:1px solid rgba(163,230,53,0.5);">iD ORCID &#8599;</a>' +
          '<button type="button" id="crp-lab-share-net" style="display:inline-flex;align-items:center;gap:5px;padding:7px 11px;border-radius:9px;font-size:11.5px;font-weight:700;background:#1E293B;color:#E2E8F0;border:1px solid #475569;cursor:pointer;font-family:inherit;">&#128227; Share Network</button>' +
        '</div>' +
      '</div>' +
    '</div>';
  }

  function wireLabModalInner(modal) {
    var cl = modal.querySelector('#crp-lab-modal-close');
    if (cl && !cl.dataset.wired) {
      cl.dataset.wired = '1';
      cl.addEventListener('click', function () { modal.style.display = 'none'; });
    }
    var cp = modal.querySelector('#crp-lab-copy-email');
    if (cp && !cp.dataset.wired) {
      cp.dataset.wired = '1';
      cp.addEventListener('click', function () {
        var em = cp.getAttribute('data-email') || 'yorekms@gmail.com';
        if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(em);
        cp.textContent = '✓ Copied ' + em;
        setTimeout(function () { cp.innerHTML = '&#128203; Copy Email'; }, 2200);
      });
    }
    var sh = modal.querySelector('#crp-lab-share-net');
    if (sh && !sh.dataset.wired) {
      sh.dataset.wired = '1';
      sh.addEventListener('click', function () {
        var txt = 'Deep Dive Open-Science Audio Network & How Not to Die on an Ordinary Tuesday (1,951 free audio treatises + 295 survival chapters by Matthew S. Yorek): ' + location.origin + location.pathname;
        if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(txt);
        sh.textContent = '✓ Link Copied!';
        setTimeout(function () { sh.innerHTML = '&#128227; Share Network'; }, 2200);
      });
    }
  }

  function wireLabModal() {
    if (document.getElementById('crp-curated-audio-hub')) return; // player.js handles audio hubs
    var modal = document.getElementById('crp-lab-modal');
    if (!modal) {
      modal = document.createElement('div');
      modal.id = 'crp-lab-modal';
      modal.style.cssText = 'display:none;position:fixed;inset:0;z-index:2147483646;background:rgba(3,7,18,0.82);backdrop-filter:blur(8px);align-items:center;justify-content:center;padding:16px;box-sizing:border-box;';
      modal.innerHTML = buildLabModalInnerHTML();
      document.body.appendChild(modal);
      modal.addEventListener('click', function (e) { if (e.target === modal) modal.style.display = 'none'; });
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && modal.style.display === 'flex') modal.style.display = 'none'; });
    }
    var openBtn = document.getElementById('crp-open-lab-btn');
    if (openBtn && !openBtn.dataset.wired) {
      openBtn.dataset.wired = '1';
      openBtn.addEventListener('click', function () {
        modal.innerHTML = buildLabModalInnerHTML();
        wireLabModalInner(modal);
        modal.style.display = 'flex';
        track('open_science_lab_modal', { hub: HUB });
      });
    }
    wireLabModalInner(modal);
    if (!window.__crpSupportAutoOpened) {
      try {
        var sp = new URLSearchParams(location.search);
        if (sp.get('support') === '1' || location.hash === '#support') {
          window.__crpSupportAutoOpened = true;
          modal.style.display = 'flex';
        }
      } catch (e) {}
    }
  }

  function ensureAuthorBox(au, accent) {
    if (document.getElementById('crp-author-cred-box')) return;
    var nav = document.getElementById('crp-top-hub-nav');
    if (nav && nav.parentNode) {
      var holder = document.createElement('div');
      holder.innerHTML = buildAuthorBoxHTML(au, accent);
      if (holder.firstElementChild) {
        nav.parentNode.insertBefore(holder.firstElementChild, nav);
      }
      return;
    }
    if (STANDALONE_BAR && document.body) {
      var host = document.querySelector('.wrap') || document.querySelector('main') || document.body;
      var h2 = document.createElement('div');
      h2.innerHTML = buildAuthorBoxHTML(au, accent);
      if (h2.firstElementChild) {
        host.insertBefore(h2.firstElementChild, host.firstChild);
      }
    }
  }

  var netSynced = false;
  function syncNavFromNetwork() {
    if (netSynced) return;
    var nav = document.getElementById('crp-top-hub-nav');
    if (!nav && !STANDALONE_BAR) return;
    netSynced = true;
    ensureAuthorBox(null, defaultAccent());
    var bust = 'v=' + Math.floor(Date.now() / 300000);
    fetch(HUB_BASE + 'network.json?' + bust, { cache: 'no-cache' })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (net) {
        if (!net) return;
        latestNet = net;
        if (Array.isArray(net.ep_ids) && net.ep_ids.length) {
          cachedEpIds = net.ep_ids;
          try {
            var existingTok = localStorage.getItem('crp_sync_token') || '';
            var pendTok = incomingSyncToken || localStorage.getItem('crp_sync_token_pending') || '';
            if (existingTok && existingTok !== pendTok) applyTokenToLocal(existingTok, cachedEpIds);
            if (pendTok) {
              applyTokenToLocal(pendTok, cachedEpIds);
              localStorage.removeItem('crp_sync_token_pending');
            }
            currentSyncToken();
          } catch (e) {}
        }
        var curNav = document.getElementById('crp-top-hub-nav');
        if (!curNav) {
          if (STANDALONE_BAR) {
            var oldBox = document.getElementById('crp-author-cred-box');
            if (oldBox && oldBox.parentNode) oldBox.parentNode.removeChild(oldBox);
            ensureAuthorBox(net.author, defaultAccent(), net);
            wireLabModal();
          }
          return;
        }
        if (!net.sites || !net.sites.length) return;
        var accent = defaultAccent();
        var activePill = curNav.querySelector('a[style*="font-weight:800"], a[style*="font-weight: 800"]');
        if (activePill) {
          var mBg = (activePill.getAttribute('style') || '').match(/background\s*:\s*(#[0-9a-fA-F]{6})/);
          if (mBg && mBg[1]) accent = mBg[1];
        }
        var existingBox = document.getElementById('crp-author-cred-box');
        if (existingBox && existingBox.parentNode) existingBox.parentNode.removeChild(existingBox);
        ensureAuthorBox(net.author, accent);
        wireLabModal();

        var rows = curNav.children;
        if (rows && rows[0]) {
          var base = 'display:inline-flex;align-items:center;gap:4px;padding:5px 10px;border-radius:999px;font-size:11px;text-decoration:none;white-space:nowrap;';
          var html = '';
          if (IS_GH_HOST) {
            html += '<a href="' + esc(SITE_ROOT) + '" class="crp-hub-pill" style="' + base + 'font-weight:800;color:#E0F2FE;background:rgba(14,116,144,0.46);border:1px solid rgba(56,189,248,0.62);">&#127968; All Hubs</a>';
          }
          net.sites.forEach(function (s) {
            var isAct = (s.slug === HUB) || (!IS_GH_HOST && location.hostname && location.hostname.indexOf('github.io') === -1 && s.url && s.url.indexOf(location.hostname) !== -1);
            var href = resolveSiteUrl(s);
            var st = isAct
              ? ('font-weight:800;color:#090E1A;background:' + accent + ';box-shadow:0 0 14px ' + accent + '66;border:1px solid ' + accent + ';')
              : (s.slug === 'clampflow'
                ? 'font-weight:700;color:#FDE68A;background:rgba(120,53,15,0.48);border:1px solid rgba(245,158,11,0.55);'
                : (s.slug === 'statweave'
                  ? 'font-weight:700;color:#A7F3D0;background:rgba(6,78,59,0.52);border:1px solid rgba(16,185,129,0.55);'
                  : 'font-weight:600;color:#E2E8F0;background:rgba(15,23,42,0.72);border:1px solid rgba(255,255,255,0.14);'));
            html += '<a href="' + esc(href) + '" class="crp-hub-pill" style="' + base + st + '">' + esc(s.label) + '</a>';
          });
          rows[0].innerHTML = html;
        }
        if (rows && rows[1] && net.portals && net.portals.length) {
          var phtml = '<span style="font-size:10px;font-weight:800;color:#94A3B8;text-transform:uppercase;letter-spacing:0.06em;margin-right:2px;">Research Portals &amp; Feeds:</span>';
          net.portals.forEach(function (pt) {
            var purl = resolvePortalUrlForGH(pt.url);
            phtml += '<a href="' + esc(purl) + '" target="_blank" rel="noopener" class="crp-hub-pill" style="display:inline-flex;align-items:center;gap:4px;padding:4px 10px;border-radius:999px;font-size:10.8px;font-weight:700;text-decoration:none;white-space:nowrap;color:' +
              esc(pt.color || '#E2E8F0') + ';background:' + esc(pt.bg || 'rgba(15,23,42,0.72)') + ';border:1px solid ' + esc(pt.border || 'rgba(255,255,255,0.14)') + ';">' + esc(pt.label) + ' \u2197</a>';
          });
          phtml += '<button type="button" id="crp-open-rss-modal-btn" data-series-rss="https://yorekms.github.io/deep-dive-podcasts/feed.xml" style="display:inline-flex;align-items:center;gap:4px;padding:4px 10px;border-radius:999px;font-size:10.8px;font-weight:800;color:#090E1A;background:' +
            accent + ';border:1px solid ' + accent + ';cursor:pointer;font-family:inherit;white-space:nowrap;">\ud83d\udce1 Podcast App RSS</button>';
          rows[1].innerHTML = phtml;
        }
        if (net.master_total) {
          var rssModal = document.getElementById('crp-rss-modal');
          if (rssModal) {
            rssModal.innerHTML = rssModal.innerHTML
              .replace(/All \d+ Deep Dive Episodes/g, 'All ' + net.master_total + ' Deep Dive Episodes')
              .replace(/Apple Podcasts \(All \d+\)/g, 'Apple Podcasts (All ' + net.master_total + ')')
              .replace(/All \d+ Feeds Directory/g, 'All ' + (net.feed_count || 12) + ' Feeds Directory');
          }
        }
        wire();
      }).catch(function () {});
  }

  function refreshStandaloneEpCards() {
    document.querySelectorAll('.crp-ep-btn').forEach(function (a) {
      var href = a.getAttribute('href') || '';
      var m = href.match(/\/file\/d\/([a-zA-Z0-9_-]+)/) || href.match(/[?&]id=([a-zA-Z0-9_-]+)/);
      if (!m || !m[1]) return;
      var id = m[1];
      var chk = a.querySelector('.crp-ep-chk');
      if (!chk) {
        chk = document.createElement('span');
        chk.className = 'crp-ep-chk';
        chk.setAttribute('role', 'checkbox');
        chk.innerHTML = '&#10003;';
        chk.addEventListener('click', function (ev) {
          ev.preventDefault();
          ev.stopPropagation();
          try {
            var next = localStorage.getItem('crp_done_' + id) !== '1';
            if (next) {
              localStorage.setItem('crp_done_' + id, '1');
              localStorage.removeItem('crp_undone_' + id);
            } else {
              localStorage.removeItem('crp_done_' + id);
              localStorage.setItem('crp_undone_' + id, '1');
            }
            currentSyncToken();
          } catch (e) {}
          refreshStandaloneEpCards();
        });
        a.appendChild(chk);
      }
      var done = false;
      try { done = localStorage.getItem('crp_done_' + id) === '1'; } catch (e) {}
      a.classList.toggle('crp-done-card', done);
      var ico = a.querySelector('.crp-ep-ico');
      if (ico) ico.innerHTML = done ? '&#10003;' : '&#9654;';
      chk.setAttribute('aria-checked', done ? 'true' : 'false');
      chk.title = done ? 'Listened \u2022 Click check to mark unplayed' : 'Mark as Listened';
    });
  }

  function wire() {
    var nav = document.getElementById('crp-top-hub-nav');
    if (nav || STANDALONE_BAR) {
      ensureAuthorBox(null, defaultAccent());
      syncNavFromNetwork();
    }
    wireLabModal();
    refreshStandaloneEpCards();
    document.querySelectorAll('a[href*="chatgpt.site"]').forEach(function (link) {
      if (link.dataset.crpPortalHooked) return;
      link.dataset.crpPortalHooked = 'true';
      link.addEventListener('click', function () {
        var href = link.getAttribute('href') || '';
        track('chatgpt_site_click', {
          portal_name: portalName(href),
          portal_url: href,
          placement: link.closest('#crp-top-hub-nav') ? 'top_nav' : 'showcase_banner'
        });
      });
    });
    if (IS_GH_HOST) {
      document.querySelectorAll('a[href*=".carrd.co"]').forEach(function (link) {
        if (link.hasAttribute('data-carrd-mirror')) return;
        var up = resolvePortalUrlForGH(link.getAttribute('href') || '');
        if (up && up !== link.getAttribute('href')) {
          link.setAttribute('href', up);
          if (up.indexOf(SITE_ROOT) === 0 && link.getAttribute('target') === '_blank') {
            link.removeAttribute('target');
          }
        }
      });
    }
    document.querySelectorAll('a[href*=".carrd.co"]').forEach(function (link) {
      if (link.dataset.crpNavHooked) return;
      link.dataset.crpNavHooked = 'true';
      link.addEventListener('click', function () {
        stampCarrdLink(link);
        track('hub_nav_click', { target: link.dataset.crpBaseHref || link.getAttribute('href') || '' });
      });
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', wire);
  else wire();
  setInterval(wire, 1500);
})();
