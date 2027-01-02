/*!
 * Deep Dive Podcast Network — Standalone 2-Line Carrd.co Embed Loader
 * Mounts the Interactive Haptic Pocket Force, Blood pH & Viscosity Lab
 * (with 25.7M-Word Audio-to-Atom Spoken Hotspots) on any Carrd site with 0 truncation risk.
 *
 * Usage in Carrd (Embed -> Type: Code, Style: Inline):
 *   <div id="dd-pocket-lab-mount" data-pdb="8EF5" data-ph="7.4" data-visc="3.8"></div>
 *   <script src="https://yorekms.github.io/deep-dive-podcasts/hub/pocket-lab-embed.js"></script>
 */
(function () {
  'use strict';
  if (window.__ddPocketLabEmbedLoaded) return;
  window.__ddPocketLabEmbedLoaded = true;

  var sEl = document.currentScript || document.querySelector('script[src*="pocket-lab-embed.js"]');
  var mount = document.getElementById('dd-pocket-lab-mount') ||
    (sEl && sEl.parentNode) ||
    document.querySelector('.site-main > .inner') ||
    document.body;
  if (!mount) return;

  var base = (sEl && sEl.src)
    ? sEl.src.replace(/pocket-lab-embed\.js(\?.*)?$/, 'cinema/pocket-lab/')
    : 'https://yorekms.github.io/deep-dive-podcasts/hub/cinema/pocket-lab/';

  var pdb = (mount.getAttribute('data-pdb') || (sEl && sEl.getAttribute('data-pdb')) || '8EF5').toUpperCase();
  var ph = mount.getAttribute('data-ph') || (sEl && sEl.getAttribute('data-ph')) || '7.4';
  var visc = mount.getAttribute('data-visc') || (sEl && sEl.getAttribute('data-visc')) || '3.8';
  var height = mount.getAttribute('data-height') || '780px';

  // Widen Carrd's default narrow container so the 3D force room & telemetry rail breathe cleanly
  if (!document.getElementById('dd-pocket-carrd-css')) {
    var st = document.createElement('style');
    st.id = 'dd-pocket-carrd-css';
    st.textContent = '.site-main>.inner,#main>.inner{width:min(96vw,1560px) !important;max-width:1560px !important;}';
    (document.head || document.documentElement).appendChild(st);
  }

  var q = 'embed=1&pdb=' + encodeURIComponent(pdb) + '&ph=' + encodeURIComponent(ph) + '&visc=' + encodeURIComponent(visc);
  var wrap = document.createElement('div');
  wrap.style.cssText = 'width:100%;border-radius:18px;overflow:hidden;border:1px solid rgba(56,189,248,0.42);background:#040814;box-shadow:0 20px 60px rgba(0,0,0,0.65);';

  var iframe = document.createElement('iframe');
  iframe.src = base + '?' + q;
  iframe.title = 'Deep Dive Haptic Pocket Force, Blood pH & Viscosity Lab';
  iframe.allow = 'fullscreen; autoplay';
  iframe.loading = 'lazy';
  iframe.style.cssText = 'width:100%;height:' + height + ';min-height:640px;border:none;display:block;background:#040814;';

  wrap.appendChild(iframe);
  mount.appendChild(wrap);
})();
