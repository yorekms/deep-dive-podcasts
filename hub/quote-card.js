/*!
 * Deep Dive Podcast Network — Client-Side 1200x675 HD Quote & Definition Card Studio (v1.0.0)
 * Pure HTML5 <canvas> renderer (zero external APIs, zero CORS taint, instant PNG download + clipboard copy).
 * Themes: 'dark' (Cosmic Dark), 'paper' (Clinical Journal / NEJM Paper), 'slide' (High-Contrast Auditorium Slide).
 */
(function () {
  'use strict';
  if (window.CRPQuoteCard) return;

  var W = 1200;
  var H = 675;
  var DPR = 2; // 2400x1350 retina backing store for razor-sharp text in slides & LinkedIn/X
  var FONT_SANS = '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, Helvetica, Arial, sans-serif';
  var FONT_SERIF = 'Georgia, "Source Serif 4", "Iowan Old Style", "Times New Roman", serif';

  var modalEl = null;
  var activeData = null;
  var activeTheme = 'dark';

  function esc(s) {
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#x27;');
  }

  function hexToRgba(hex, alpha) {
    var h = String(hex || '#38BDF8').replace('#', '').trim();
    if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2];
    if (h.length !== 6) return 'rgba(56,189,248,' + alpha + ')';
    var r = parseInt(h.slice(0, 2), 16) || 56;
    var g = parseInt(h.slice(2, 4), 16) || 189;
    var b = parseInt(h.slice(4, 6), 16) || 248;
    return 'rgba(' + r + ',' + g + ',' + b + ',' + alpha + ')';
  }

  function roundRect(ctx, x, y, w, h, r) {
    r = Math.min(r, w / 2, h / 2);
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }

  function wrapLines(ctx, text, maxW, maxLines) {
    var words = String(text || '').replace(/\s+/g, ' ').trim().split(' ');
    var lines = [];
    var cur = '';
    for (var i = 0; i < words.length; i++) {
      var test = cur ? (cur + ' ' + words[i]) : words[i];
      if (ctx.measureText(test).width <= maxW) {
        cur = test;
      } else {
        if (cur) lines.push(cur);
        cur = words[i];
        if (lines.length >= maxLines) break;
      }
    }
    if (cur && lines.length < maxLines) lines.push(cur);
    if (lines.length === maxLines && i < words.length) {
      var last = lines[maxLines - 1];
      while (last.length > 8 && ctx.measureText(last + '…').width > maxW) {
        last = last.replace(/\s+\S*$/, '') || last.slice(0, -1);
      }
      lines[maxLines - 1] = last.replace(/[.,;:\s]+$/, '') + '…';
    }
    return lines;
  }

  function drawCard(canvas, opts, theme) {
    canvas.width = W * DPR;
    canvas.height = H * DPR;
    var ctx = canvas.getContext('2d');
    ctx.save();
    ctx.scale(DPR, DPR);

    var accent = opts.accent || '#38BDF8';
    var isPaper = (theme === 'paper');
    var isSlide = (theme === 'slide');
    var isDef = (opts.kind === 'definition');

    // 1. Background
    if (isPaper) {
      ctx.fillStyle = '#F6F8FA';
      ctx.fillRect(0, 0, W, H);
      // Inner pure white editorial card
      ctx.fillStyle = '#FFFFFF';
      roundRect(ctx, 32, 32, W - 64, H - 64, 18);
      ctx.fill();
      ctx.strokeStyle = '#D8E0EA';
      ctx.lineWidth = 2;
      ctx.stroke();
      // Top editorial navy rule
      ctx.fillStyle = '#132642';
      ctx.fillRect(32, 32, W - 64, 8);
    } else if (isSlide) {
      ctx.fillStyle = '#000000';
      ctx.fillRect(0, 0, W, H);
      ctx.strokeStyle = '#FFFFFF';
      ctx.lineWidth = 3;
      roundRect(ctx, 28, 28, W - 56, H - 56, 16);
      ctx.stroke();
      ctx.fillStyle = accent;
      ctx.fillRect(28, 28, 12, H - 56);
    } else {
      // Cosmic Dark
      ctx.fillStyle = '#060B16';
      ctx.fillRect(0, 0, W, H);
      var g1 = ctx.createRadialGradient(170, 90, 20, 170, 90, 560);
      g1.addColorStop(0, hexToRgba(accent, 0.28));
      g1.addColorStop(1, 'rgba(6,11,22,0)');
      ctx.fillStyle = g1;
      ctx.fillRect(0, 0, W, H);

      var g2 = ctx.createRadialGradient(1040, 590, 20, 1040, 590, 520);
      g2.addColorStop(0, 'rgba(168,85,247,0.20)');
      g2.addColorStop(1, 'rgba(6,11,22,0)');
      ctx.fillStyle = g2;
      ctx.fillRect(0, 0, W, H);

      // Glass outer frame
      ctx.fillStyle = 'rgba(15,23,42,0.82)';
      roundRect(ctx, 34, 34, W - 68, H - 68, 24);
      ctx.fill();
      ctx.strokeStyle = hexToRgba(accent, 0.48);
      ctx.lineWidth = 2;
      ctx.stroke();
    }

    var padX = 76;
    var contentW = W - padX * 2;

    // 2. Top Kicker / Hub Badge + Timestamp Pill
    var topY = 74;
    var badgeTxt = (opts.hubLabel || (isDef ? 'Deep Dive Science Lexicon' : 'Deep Dive Podcast Network')).replace(/^[^\w\s]+\s*/, '');
    ctx.font = '800 15px ' + FONT_SANS;
    var bw = Math.min(contentW - 220, ctx.measureText(badgeTxt.toUpperCase()).width + 32);
    roundRect(ctx, padX, topY, bw, 32, 16);
    ctx.fillStyle = isPaper ? '#EAF2FA' : (isSlide ? '#1A1A1A' : hexToRgba(accent, 0.20));
    ctx.fill();
    ctx.strokeStyle = isPaper ? '#1D4E89' : (isSlide ? accent : hexToRgba(accent, 0.65));
    ctx.lineWidth = 1.5;
    ctx.stroke();

    ctx.fillStyle = isPaper ? '#132642' : (isSlide ? '#FFFFFF' : accent);
    ctx.textBaseline = 'middle';
    ctx.fillText(badgeTxt.toUpperCase(), padX + 16, topY + 16.5, bw - 28);

    // Right-aligned speaker / timestamp or mention pill
    var rightPill = '';
    if (isDef) {
      rightPill = opts.metaPill || 'SCIENCE LEXICON';
    } else if (opts.timeLabel) {
      rightPill = (opts.speaker ? (opts.speaker + '  •  ') : '') + '[' + opts.timeLabel + ']';
    } else if (opts.speaker) {
      rightPill = opts.speaker;
    }
    if (rightPill) {
      ctx.font = '700 15px ui-monospace, SFMono-Regular, Menlo, monospace';
      var rw = ctx.measureText(rightPill).width + 28;
      roundRect(ctx, W - padX - rw, topY, rw, 32, 16);
      ctx.fillStyle = isPaper ? '#F1F5F9' : (isSlide ? '#1A1A1A' : 'rgba(30,41,59,0.92)');
      ctx.fill();
      ctx.strokeStyle = isPaper ? '#CBD5E1' : 'rgba(255,255,255,0.22)';
      ctx.lineWidth = 1.2;
      ctx.stroke();
      ctx.fillStyle = isPaper ? '#334155' : '#E2E8F0';
      ctx.fillText(rightPill, W - padX - rw + 14, topY + 16.5);
    }

    // 3. Main Quote or Definition Body
    var bodyTop = 148;
    var quoteText = String(opts.quote || '').trim();

    if (isDef && opts.termTitle) {
      // Definition Card: Big Term Heading + Definition Body
      ctx.font = '900 42px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#132642' : (isSlide ? '#FFFFFF' : '#FDE68A');
      ctx.textBaseline = 'top';
      var termLines = wrapLines(ctx, opts.termTitle, contentW, 2);
      termLines.forEach(function (ln, li) {
        ctx.fillText(ln, padX, bodyTop + li * 48);
      });
      var defStartY = bodyTop + termLines.length * 48 + 22;
      // Accent rule under term
      ctx.fillStyle = isPaper ? '#1D4E89' : accent;
      ctx.fillRect(padX, defStartY - 12, 92, 4);

      var defSize = quoteText.length > 260 ? 24 : (quoteText.length > 160 ? 28 : 32);
      ctx.font = '500 ' + defSize + 'px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#1F2937' : '#F1F5F9';
      var defLines = wrapLines(ctx, quoteText, contentW, 6);
      defLines.forEach(function (ln, li) {
        ctx.fillText(ln, padX, defStartY + 10 + li * Math.round(defSize * 1.44));
      });
    } else {
      // Spoken Quote Card: Decorative open quote + large readable quote
      ctx.font = '900 96px ' + FONT_SERIF;
      ctx.fillStyle = isPaper ? 'rgba(29,78,137,0.16)' : hexToRgba(accent, 0.34);
      ctx.textBaseline = 'top';
      ctx.fillText('\u201C', padX - 8, bodyTop - 32);

      var qSize = quoteText.length > 320 ? 23 : (quoteText.length > 220 ? 26 : (quoteText.length > 130 ? 30 : 34));
      var lineH = Math.round(qSize * 1.42);
      ctx.font = (isPaper ? '600 ' : '700 ') + qSize + 'px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#111827' : '#FFFFFF';
      var wrapped = wrapLines(ctx, '\u201C' + quoteText + '\u201D', contentW - 14, 7);
      var qBlockH = wrapped.length * lineH;
      var qStartY = Math.max(bodyTop + 14, 150 + Math.floor((285 - qBlockH) / 2));

      // Vertical accent bar next to quote
      ctx.fillStyle = isPaper ? '#1D4E89' : accent;
      roundRect(ctx, padX, qStartY + 4, 5, Math.max(48, qBlockH - 10), 3);
      ctx.fill();

      wrapped.forEach(function (ln, li) {
        ctx.fillText(ln, padX + 22, qStartY + li * lineH);
      });
    }

    // 4. Optional PDB badges row above footer
    var pdbs = Array.isArray(opts.pdbs) ? opts.pdbs.filter(Boolean).slice(0, 5) : [];
    var footerTop = 508;
    if (pdbs.length) {
      var px = padX;
      var py = footerTop - 42;
      ctx.font = '800 13px ui-monospace, SFMono-Regular, Menlo, monospace';
      ctx.textBaseline = 'middle';
      pdbs.forEach(function (pid) {
        var lbl = 'PDB ' + String(pid).toUpperCase();
        var pw = ctx.measureText(lbl).width + 20;
        if (px + pw > W - padX) return;
        roundRect(ctx, px, py, pw, 26, 7);
        ctx.fillStyle = isPaper ? '#EAF5F4' : 'rgba(20,184,166,0.18)';
        ctx.fill();
        ctx.strokeStyle = isPaper ? '#1A6B72' : 'rgba(45,212,191,0.58)';
        ctx.lineWidth = 1.2;
        ctx.stroke();
        ctx.fillStyle = isPaper ? '#1A6B72' : '#5EEAD4';
        ctx.fillText(lbl, px + 10, py + 13.5);
        px += pw + 8;
      });
    }

    // 5. Divider + Episode Attribution & Colophon Footer
    ctx.strokeStyle = isPaper ? '#D8E0EA' : (isSlide ? 'rgba(255,255,255,0.35)' : 'rgba(255,255,255,0.14)');
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(padX, footerTop);
    ctx.lineTo(W - padX, footerTop);
    ctx.stroke();

    ctx.textBaseline = 'top';
    var epTitle = opts.title || 'Deep Dive Audio Treatise Network';
    ctx.font = '800 18px ' + FONT_SANS;
    ctx.fillStyle = isPaper ? '#132642' : '#FFFFFF';
    var titleLines = wrapLines(ctx, epTitle, contentW, 2);
    titleLines.forEach(function (ln, li) {
      ctx.fillText(ln, padX, footerTop + 16 + li * 24);
    });

    var footY = H - 72;
    ctx.font = '700 14px ' + FONT_SANS;
    ctx.fillStyle = isPaper ? '#526277' : '#94A3B8';
    ctx.fillText('Matthew S. Yorek, M.S.  •  Deep Dive Science & Medicine Network', padX, footY);

    var shortUrl = String(opts.url || 'yorekms.github.io/deep-dive-podcasts/').replace(/^https?:\/\//, '');
    if (shortUrl.length > 56) shortUrl = shortUrl.slice(0, 53) + '…';
    ctx.font = '700 13.5px ui-monospace, SFMono-Regular, Menlo, monospace';
    ctx.fillStyle = isPaper ? '#1D4E89' : accent;
    var uw = ctx.measureText(shortUrl).width;
    ctx.fillText(shortUrl, W - padX - uw, footY);

    ctx.restore();
  }

  function ensureModal() {
    if (modalEl) return modalEl;
    if (!document.getElementById('crp-qc-css')) {
      var st = document.createElement('style');
      st.id = 'crp-qc-css';
      st.textContent =
        '#crp-qc-modal{display:none;position:fixed;inset:0;z-index:1000010;background:rgba(3,7,18,0.88);backdrop-filter:blur(10px);align-items:center;justify-content:center;padding:14px;box-sizing:border-box;font-family:' + FONT_SANS + ';text-align:left}' +
        '#crp-qc-modal.open{display:flex}' +
        '#crp-qc-box{width:100%;max-width:860px;max-height:92vh;overflow-y:auto;background:#090E1A;border:1px solid rgba(56,189,248,0.52);border-radius:18px;padding:18px 20px;color:#F8FAFC;box-shadow:0 28px 80px rgba(0,0,0,0.94)}' +
        '#crp-qc-canvas{width:100%;height:auto;border-radius:12px;border:1px solid rgba(255,255,255,0.16);display:block;background:#060B16;box-shadow:0 12px 32px rgba(0,0,0,0.55)}' +
        '.crp-qc-btn{appearance:none;border:1px solid #334155;background:#131C31;color:#E2E8F0;font-size:12px;font-weight:800;padding:7px 13px;border-radius:9px;cursor:pointer;font-family:inherit;display:inline-flex;align-items:center;gap:5px;transition:all 0.14s}' +
        '.crp-qc-btn:hover{border-color:#38BDF8;color:#FFFFFF;background:#1E293B}' +
        '.crp-qc-btn.active,.crp-qc-btn.primary{background:linear-gradient(135deg,#38BDF8,#2DD4BF);color:#04131C;border-color:#5EEAD4}';
      document.head.appendChild(st);
    }

    modalEl = document.createElement('div');
    modalEl.id = 'crp-qc-modal';
    modalEl.setAttribute('role', 'dialog');
    modalEl.setAttribute('aria-modal', 'true');
    modalEl.setAttribute('aria-label', 'Shareable Quote Card PNG Studio');
    modalEl.innerHTML =
      '<div id="crp-qc-box">' +
        '<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:10px;margin-bottom:10px;">' +
          '<div>' +
            '<div style="font-size:10px;font-weight:900;color:#7DD3FC;text-transform:uppercase;letter-spacing:0.08em;">1200 &times; 675 Retina Slide &amp; Social Exporter</div>' +
            '<h3 style="margin:2px 0 0 0;font-size:18px;font-weight:900;color:#FFFFFF;" id="crp-qc-heading">Shareable Quote Card Studio</h3>' +
          '</div>' +
          '<button type="button" id="crp-qc-close" class="crp-qc-btn" style="font-size:17px;padding:2px 10px;">&times;</button>' +
        '</div>' +
        '<div style="display:flex;flex-wrap:wrap;gap:6px;align-items:center;justify-content:space-between;margin-bottom:10px;">' +
          '<div style="display:flex;flex-wrap:wrap;gap:6px;">' +
            '<button type="button" class="crp-qc-btn active" data-qc-theme="dark">&#127756; Cosmic Dark</button>' +
            '<button type="button" class="crp-qc-btn" data-qc-theme="paper">&#128196; Clinical Journal Paper</button>' +
            '<button type="button" class="crp-qc-btn" data-qc-theme="slide">&#10024; High-Contrast Slide</button>' +
          '</div>' +
          '<div style="display:flex;flex-wrap:wrap;gap:6px;">' +
            '<button type="button" id="crp-qc-copy" class="crp-qc-btn">&#128203; Copy PNG</button>' +
            '<button type="button" id="crp-qc-dl" class="crp-qc-btn primary">&#11015; Download PNG</button>' +
          '</div>' +
        '</div>' +
        '<canvas id="crp-qc-canvas"></canvas>' +
        '<div style="margin-top:10px;">' +
          '<label for="crp-qc-edit" style="display:block;font-size:11px;font-weight:800;color:#94A3B8;margin-bottom:4px;">Trim or polish text (updates card live):</label>' +
          '<textarea id="crp-qc-edit" rows="3" style="width:100%;padding:8px 10px;border-radius:10px;border:1px solid rgba(56,189,248,0.42);background:#050914;color:#F8FAFC;font-size:12.5px;font-family:inherit;box-sizing:border-box;outline:none;resize:vertical;"></textarea>' +
        '</div>' +
      '</div>';
    document.body.appendChild(modalEl);

    modalEl.addEventListener('click', function (ev) { if (ev.target === modalEl) close(); });
    document.getElementById('crp-qc-close').addEventListener('click', close);
    document.addEventListener('keydown', function (ev) { if (ev.key === 'Escape' && modalEl.classList.contains('open')) close(); });

    modalEl.querySelectorAll('[data-qc-theme]').forEach(function (b) {
      b.addEventListener('click', function () {
        activeTheme = b.getAttribute('data-qc-theme');
        syncThemeButtons();
        redraw();
      });
    });

    document.getElementById('crp-qc-edit').addEventListener('input', function (ev) {
      if (activeData) {
        activeData.quote = ev.target.value;
        redraw();
      }
    });

    document.getElementById('crp-qc-dl').addEventListener('click', function () {
      var canvas = document.getElementById('crp-qc-canvas');
      if (!canvas) return;
      var slug = String((activeData && (activeData.termTitle || activeData.title)) || 'deep-dive-quote')
        .toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 46);
      var a = document.createElement('a');
      a.download = slug + '-quote-card.png';
      a.href = canvas.toDataURL('image/png');
      document.body.appendChild(a);
      a.click();
      setTimeout(function () { a.remove(); }, 500);
    });

    document.getElementById('crp-qc-copy').addEventListener('click', function () {
      var btn = document.getElementById('crp-qc-copy');
      var canvas = document.getElementById('crp-qc-canvas');
      if (!canvas) return;
      var orig = btn.innerHTML;
      if (navigator.clipboard && window.ClipboardItem && canvas.toBlob) {
        canvas.toBlob(function (blob) {
          if (!blob) return;
          navigator.clipboard.write([new window.ClipboardItem({ 'image/png': blob })]).then(function () {
            btn.innerHTML = '&#10003; Image Copied!';
            setTimeout(function () { btn.innerHTML = orig; }, 1800);
          }).catch(function () {
            btn.innerHTML = 'Use Download PNG';
            setTimeout(function () { btn.innerHTML = orig; }, 1800);
          });
        }, 'image/png');
      } else {
        btn.innerHTML = 'Use Download PNG';
        setTimeout(function () { btn.innerHTML = orig; }, 1800);
      }
    });

    return modalEl;
  }

  function syncThemeButtons() {
    if (!modalEl) return;
    modalEl.querySelectorAll('[data-qc-theme]').forEach(function (b) {
      b.classList.toggle('active', b.getAttribute('data-qc-theme') === activeTheme);
    });
  }

  function redraw() {
    var canvas = document.getElementById('crp-qc-canvas');
    if (canvas && activeData) drawCard(canvas, activeData, activeTheme);
  }

  function close() {
    if (modalEl) modalEl.classList.remove('open');
  }

  function open(opts) {
    activeData = Object.assign({}, opts || {});
    if (opts && opts.defaultTheme) activeTheme = opts.defaultTheme;
    else if (document.documentElement.classList.contains('crp-theme-journal')) activeTheme = 'paper';
    else activeTheme = 'dark';

    ensureModal();
    var hdr = document.getElementById('crp-qc-heading');
    if (hdr) hdr.textContent = (activeData.kind === 'definition') ? 'Shareable Science Definition Card' : 'Shareable Spoken Quote Card';
    var ta = document.getElementById('crp-qc-edit');
    if (ta) ta.value = String(activeData.quote || '').trim();
    syncThemeButtons();
    modalEl.classList.add('open');
    redraw();
  }

  window.CRPQuoteCard = { open: open, close: close, drawCard: drawCard };
})();
