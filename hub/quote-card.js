/*!
 * Deep Dive Podcast Network — Client-Side 1200x675 HD Quote, Summary & Definition Card Studio (v1.1.0)
 * Pure HTML5 <canvas> renderer (zero external APIs, zero CORS taint, instant PNG download + clipboard copy).
 * Modes: 'quote' (verbatim spoken quote), 'summary' (episode summary/takeaway), 'definition' (Science Lexicon).
 * Editing a verbatim quote beyond trimming automatically transitions the card to an unlabeled-as-quote Edited Excerpt.
 * Themes: 'dark' (Cosmic Dark), 'paper' (Clinical Journal / NEJM Paper), 'slide' (High-Contrast Auditorium Slide).
 */
(function () {
  'use strict';
  if (window.CRPQuoteCard && window.CRPQuoteCard.version === '1.1.0') return;

  var W = 1200;
  var H = 675;
  var DPR = 2; // 2400x1350 retina backing store for razor-sharp text in slides & LinkedIn/X
  var FONT_SANS = '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, Helvetica, Arial, sans-serif';
  var FONT_SERIF = 'Georgia, "Source Serif 4", "Iowan Old Style", "Times New Roman", serif';

  var modalEl = null;
  var activeData = null;
  var activeTheme = 'dark';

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

  function normWS(s) {
    return String(s == null ? '' : s).replace(/\s+/g, ' ').trim();
  }

  function stripTrimEllipsis(s) {
    return normWS(s)
      .replace(/^["'\u201C\u201D]+|["'\u201C\u201D]+$/g, '')
      .replace(/^(?:\u2026|\.{3})\s*/, '')
      .replace(/\s*(?:\u2026|\.{3})$/, '')
      .trim();
  }

  function computeCardState(opts) {
    var baseKind = (opts && (opts.kind === 'definition' || opts.kind === 'summary')) ? opts.kind : 'quote';
    var curText = normWS(opts && opts.quote);
    var hasOrig = !!(opts && typeof opts.originalQuote === 'string');
    var origText = hasOrig ? normWS(opts.originalQuote) : curText;
    var isEdited = !!(opts && opts.edited === true);

    if (!isEdited && hasOrig) {
      if (baseKind === 'quote') {
        var curCore = stripTrimEllipsis(curText);
        var origCore = stripTrimEllipsis(origText);
        // Preserving a contiguous verbatim excerpt (even trimmed with ellipses) remains verbatim;
        // altering, inserting, or paraphrasing words flips to Edited Excerpt.
        if (!curCore || origCore.indexOf(curCore) === -1) {
          isEdited = true;
        }
      } else {
        if (stripTrimEllipsis(curText) !== stripTrimEllipsis(origText)) {
          isEdited = true;
        }
      }
    }

    var isVerbatimQuote = (baseKind === 'quote' && !isEdited);
    var eyebrow = '';
    var rightPill = '';
    var modalTitle = 'Shareable Spoken Quote Card';
    var fileSuffix = 'quote-card';

    if (baseKind === 'definition') {
      rightPill = isEdited ? 'EDITED DEFINITION' : (opts.metaPill || 'SCIENCE LEXICON');
      modalTitle = isEdited ? 'Shareable Edited Definition Card' : 'Shareable Science Definition Card';
      fileSuffix = 'definition-card';
    } else if (baseKind === 'summary') {
      var sumLbl = String((opts && opts.summaryLabel) || 'EPISODE SUMMARY').toUpperCase();
      eyebrow = isEdited ? 'EDITED SUMMARY' : sumLbl;
      rightPill = eyebrow;
      modalTitle = isEdited ? 'Shareable Edited Summary Card' : 'Shareable Episode Summary Card';
      fileSuffix = 'summary-card';
    } else if (isEdited) {
      eyebrow = 'EDITED EXCERPT';
      rightPill = 'EDITED EXCERPT' + (opts && opts.timeLabel ? ('  •  [' + opts.timeLabel + ']') : '');
      modalTitle = 'Shareable Edited Excerpt Card';
      fileSuffix = 'excerpt-card';
    } else {
      if (opts && opts.timeLabel) {
        rightPill = (opts.speaker ? (opts.speaker + '  •  ') : '') + '[' + opts.timeLabel + ']';
      } else if (opts && opts.speaker) {
        rightPill = opts.speaker;
      } else {
        rightPill = 'SPOKEN QUOTE';
      }
      modalTitle = 'Shareable Spoken Quote Card';
      fileSuffix = 'quote-card';
    }

    return {
      baseKind: baseKind,
      isEdited: isEdited,
      isVerbatimQuote: isVerbatimQuote,
      eyebrow: eyebrow,
      rightPill: rightPill,
      modalTitle: modalTitle,
      fileSuffix: fileSuffix
    };
  }

  function wrapLines(ctx, text, maxW, maxLines) {
    var paragraphs = String(text || '').replace(/\r\n?/g, '\n').split('\n');
    var lines = [];
    var truncated = false;

    for (var p = 0; p < paragraphs.length; p++) {
      var words = paragraphs[p].replace(/\s+/g, ' ').trim().split(' ').filter(Boolean);
      if (!words.length) continue;
      var cur = '';
      for (var i = 0; i < words.length; i++) {
        var w = words[i];
        var test = cur ? (cur + ' ' + w) : w;
        if (ctx.measureText(test).width <= maxW) {
          cur = test;
        } else {
          if (cur) {
            lines.push(cur);
            if (lines.length >= maxLines) { truncated = true; break; }
            cur = '';
          }
          // Break an oversized single token cleanly without dropping math symbols
          if (ctx.measureText(w).width > maxW) {
            var chunk = '';
            for (var c = 0; c < w.length; c++) {
              if (chunk && ctx.measureText(chunk + w[c]).width > maxW) {
                lines.push(chunk);
                if (lines.length >= maxLines) { truncated = true; chunk = ''; break; }
                chunk = w[c];
              } else {
                chunk += w[c];
              }
            }
            cur = chunk;
            if (truncated) break;
          } else {
            cur = w;
          }
        }
      }
      if (truncated) break;
      if (cur && lines.length < maxLines) lines.push(cur);
      else if (cur) { truncated = true; break; }
      if (lines.length >= maxLines && p < paragraphs.length - 1) { truncated = true; break; }
    }

    if (truncated && lines.length === maxLines) {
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

    var accent = (opts && opts.accent) || '#38BDF8';
    var isPaper = (theme === 'paper');
    var isSlide = (theme === 'slide');
    var cardState = computeCardState(opts || {});
    var isDef = (cardState.baseKind === 'definition');

    // 1. Background
    if (isPaper) {
      ctx.fillStyle = '#F6F8FA';
      ctx.fillRect(0, 0, W, H);
      ctx.fillStyle = '#FFFFFF';
      roundRect(ctx, 32, 32, W - 64, H - 64, 18);
      ctx.fill();
      ctx.strokeStyle = '#D8E0EA';
      ctx.lineWidth = 2;
      ctx.stroke();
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

      ctx.fillStyle = 'rgba(15,23,42,0.82)';
      roundRect(ctx, 34, 34, W - 68, H - 68, 24);
      ctx.fill();
      ctx.strokeStyle = hexToRgba(accent, 0.48);
      ctx.lineWidth = 2;
      ctx.stroke();
    }

    var padX = 76;
    var contentW = W - padX * 2;

    // 2. Top Kicker / Hub Badge + Right Attribution / Mode Pill
    var topY = 74;
    var badgeTxt = ((opts && opts.hubLabel) || (isDef ? 'Deep Dive Science Lexicon' : 'Deep Dive Podcast Network')).replace(/^[^\w\s]+\s*/, '');
    ctx.font = '800 15px ' + FONT_SANS;
    var bw = Math.min(contentW - 260, ctx.measureText(badgeTxt.toUpperCase()).width + 32);
    roundRect(ctx, padX, topY, bw, 32, 16);
    ctx.fillStyle = isPaper ? '#EAF2FA' : (isSlide ? '#1A1A1A' : hexToRgba(accent, 0.20));
    ctx.fill();
    ctx.strokeStyle = isPaper ? '#1D4E89' : (isSlide ? accent : hexToRgba(accent, 0.65));
    ctx.lineWidth = 1.5;
    ctx.stroke();

    ctx.fillStyle = isPaper ? '#132642' : (isSlide ? '#FFFFFF' : accent);
    ctx.textBaseline = 'middle';
    ctx.fillText(badgeTxt.toUpperCase(), padX + 16, topY + 16.5, bw - 28);

    var rightPill = cardState.rightPill;
    if (rightPill) {
      ctx.font = '700 15px ui-monospace, SFMono-Regular, Menlo, monospace';
      var rw = Math.min(contentW - bw - 18, ctx.measureText(rightPill).width + 28);
      var rx = W - padX - rw;
      roundRect(ctx, rx, topY, rw, 32, 16);
      if (cardState.isEdited) {
        ctx.fillStyle = isPaper ? '#FEF3C7' : (isSlide ? '#262626' : 'rgba(120,53,15,0.45)');
        ctx.fill();
        ctx.strokeStyle = isPaper ? '#B45309' : '#FBBF24';
      } else if (cardState.baseKind === 'summary') {
        ctx.fillStyle = isPaper ? '#E0F2FE' : (isSlide ? '#1A1A1A' : 'rgba(14,116,144,0.34)');
        ctx.fill();
        ctx.strokeStyle = isPaper ? '#0369A1' : hexToRgba(accent, 0.62);
      } else {
        ctx.fillStyle = isPaper ? '#F1F5F9' : (isSlide ? '#1A1A1A' : 'rgba(30,41,59,0.92)');
        ctx.fill();
        ctx.strokeStyle = isPaper ? '#CBD5E1' : 'rgba(255,255,255,0.22)';
      }
      ctx.lineWidth = 1.2;
      ctx.stroke();
      ctx.fillStyle = cardState.isEdited
        ? (isPaper ? '#92400E' : '#FDE68A')
        : (isPaper ? '#334155' : '#E2E8F0');
      ctx.fillText(rightPill, rx + 14, topY + 16.5, rw - 24);
    }

    // 3. Main Body (Definition vs Verbatim Spoken Quote vs Summary / Edited Excerpt)
    var bodyTop = 148;
    var bodyText = String((opts && opts.quote) || '').trim();

    if (isDef && opts && opts.termTitle) {
      // Definition Card: Big Term Heading + Definition Body
      ctx.font = '900 42px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#132642' : (isSlide ? '#FFFFFF' : '#FDE68A');
      ctx.textBaseline = 'top';
      var termLines = wrapLines(ctx, opts.termTitle, contentW, 2);
      termLines.forEach(function (ln, li) {
        ctx.fillText(ln, padX, bodyTop + li * 48);
      });
      var defStartY = bodyTop + termLines.length * 48 + 22;
      ctx.fillStyle = isPaper ? '#1D4E89' : accent;
      ctx.fillRect(padX, defStartY - 12, 92, 4);

      var defSize = bodyText.length > 260 ? 24 : (bodyText.length > 160 ? 28 : 32);
      ctx.font = '500 ' + defSize + 'px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#1F2937' : '#F1F5F9';
      var defLines = wrapLines(ctx, bodyText, contentW, 6);
      defLines.forEach(function (ln, li) {
        ctx.fillText(ln, padX, defStartY + 10 + li * Math.round(defSize * 1.44));
      });
    } else if (cardState.isVerbatimQuote) {
      // Verbatim Spoken Quote Card: Decorative open quote + quotation marks
      ctx.font = '900 96px ' + FONT_SERIF;
      ctx.fillStyle = isPaper ? 'rgba(29,78,137,0.16)' : hexToRgba(accent, 0.34);
      ctx.textBaseline = 'top';
      ctx.fillText('\u201C', padX - 8, bodyTop - 32);

      var qSize = bodyText.length > 320 ? 23 : (bodyText.length > 220 ? 26 : (bodyText.length > 130 ? 30 : 34));
      var lineH = Math.round(qSize * 1.42);
      ctx.font = (isPaper ? '600 ' : '700 ') + qSize + 'px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#111827' : '#FFFFFF';
      var wrapped = wrapLines(ctx, '\u201C' + bodyText + '\u201D', contentW - 22, 7);
      var qBlockH = wrapped.length * lineH;
      var qStartY = Math.max(bodyTop + 14, 150 + Math.floor((285 - qBlockH) / 2));

      ctx.fillStyle = isPaper ? '#1D4E89' : accent;
      roundRect(ctx, padX, qStartY + 4, 5, Math.max(48, qBlockH - 10), 3);
      ctx.fill();

      ctx.fillStyle = isPaper ? '#111827' : '#FFFFFF';
      wrapped.forEach(function (ln, li) {
        ctx.fillText(ln, padX + 22, qStartY + li * lineH);
      });
    } else {
      // Episode Summary / Key Takeaway / Edited Excerpt Card:
      // Distinct editorial styling with explicit label eyebrow and NO verbatim quotation marks
      ctx.textBaseline = 'top';
      var sSize = bodyText.length > 320 ? 23 : (bodyText.length > 220 ? 26 : (bodyText.length > 130 ? 29 : 33));
      var sLineH = Math.round(sSize * 1.44);
      ctx.font = (isPaper ? '500 ' : '600 ') + sSize + 'px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      var sWrapped = wrapLines(ctx, bodyText, contentW - 22, 7);
      var sBlockH = sWrapped.length * sLineH + 30;
      var sStartY = Math.max(bodyTop + 4, 148 + Math.floor((290 - sBlockH) / 2));

      var ruleColor = cardState.isEdited ? (isPaper ? '#B45309' : '#FBBF24') : (isPaper ? '#1D4E89' : accent);
      ctx.fillStyle = ruleColor;
      roundRect(ctx, padX, sStartY + 2, 5, Math.max(64, sBlockH - 6), 3);
      ctx.fill();

      ctx.font = '800 13.5px ' + FONT_SANS;
      ctx.fillStyle = cardState.isEdited ? (isPaper ? '#92400E' : '#FDE68A') : (isPaper ? '#1D4E89' : accent);
      ctx.fillText(cardState.eyebrow || 'EPISODE SUMMARY', padX + 22, sStartY);

      ctx.font = (isPaper ? '500 ' : '600 ') + sSize + 'px ' + (isPaper ? FONT_SERIF : FONT_SANS);
      ctx.fillStyle = isPaper ? '#111827' : '#F8FAFC';
      sWrapped.forEach(function (ln, li) {
        ctx.fillText(ln, padX + 22, sStartY + 26 + li * sLineH);
      });
    }

    // 4. Optional PDB badges row above footer
    var pdbs = (opts && Array.isArray(opts.pdbs)) ? opts.pdbs.filter(Boolean).slice(0, 5) : [];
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
    var epTitle = (opts && opts.title) || 'Deep Dive Audio Treatise Network';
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

    var shortUrl = String((opts && opts.url) || 'yorekms.github.io/deep-dive-podcasts/').replace(/^https?:\/\//, '');
    if (shortUrl.length > 56) shortUrl = shortUrl.slice(0, 53) + '…';
    ctx.font = '700 13.5px ui-monospace, SFMono-Regular, Menlo, monospace';
    ctx.fillStyle = isPaper ? '#1D4E89' : accent;
    var uw = ctx.measureText(shortUrl).width;
    ctx.fillText(shortUrl, W - padX - uw, footY);

    ctx.restore();
    return cardState;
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
        '.crp-qc-btn.active,.crp-qc-btn.primary{background:linear-gradient(135deg,#38BDF8,#2DD4BF);color:#04131C;border-color:#5EEAD4}' +
        '#crp-qc-status{font-size:10.5px;font-weight:800;padding:2px 8px;border-radius:999px;border:1px solid rgba(56,189,248,0.42);background:rgba(14,116,144,0.24);color:#7DD3FC}' +
        '#crp-qc-status.edited{border-color:rgba(251,191,36,0.58);background:rgba(120,53,15,0.42);color:#FDE68A}';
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
          '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;margin-bottom:5px;">' +
            '<label for="crp-qc-edit" style="font-size:11px;font-weight:800;color:#94A3B8;">Trim or edit text (altering words labels the card as an Edited Excerpt):</label>' +
            '<div style="display:flex;align-items:center;gap:6px;">' +
              '<span id="crp-qc-status">Spoken Quote</span>' +
              '<button type="button" id="crp-qc-reset" class="crp-qc-btn" style="display:none;padding:2px 8px;font-size:10.5px;">&#8634; Reset Original</button>' +
            '</div>' +
          '</div>' +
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

    document.getElementById('crp-qc-reset').addEventListener('click', function () {
      if (!activeData || typeof activeData.originalQuote !== 'string') return;
      activeData.quote = activeData.originalQuote;
      var ta = document.getElementById('crp-qc-edit');
      if (ta) ta.value = activeData.originalQuote;
      redraw();
    });

    document.getElementById('crp-qc-dl').addEventListener('click', function () {
      var canvas = document.getElementById('crp-qc-canvas');
      if (!canvas) return;
      var st = computeCardState(activeData || {});
      var slug = String((activeData && (activeData.termTitle || activeData.title)) || 'deep-dive')
        .toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 46);
      var a = document.createElement('a');
      a.download = slug + '-' + st.fileSuffix + '.png';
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

  function syncCardLabels(st) {
    var hdr = document.getElementById('crp-qc-heading');
    if (hdr) hdr.textContent = st.modalTitle;
    var badge = document.getElementById('crp-qc-status');
    if (badge) {
      badge.classList.toggle('edited', !!st.isEdited);
      if (st.baseKind === 'definition') badge.textContent = st.isEdited ? 'Edited Definition' : 'Science Definition';
      else if (st.baseKind === 'summary') badge.textContent = st.isEdited ? 'Edited Summary' : (st.eyebrow || 'Episode Summary');
      else badge.textContent = st.isEdited ? 'Edited Excerpt (quote marks removed)' : 'Verbatim Spoken Quote';
    }
    var rst = document.getElementById('crp-qc-reset');
    if (rst) {
      var changed = activeData && typeof activeData.originalQuote === 'string' && normWS(activeData.quote) !== normWS(activeData.originalQuote);
      rst.style.display = changed ? 'inline-flex' : 'none';
    }
  }

  function redraw() {
    var canvas = document.getElementById('crp-qc-canvas');
    if (canvas && activeData) {
      var st = drawCard(canvas, activeData, activeTheme);
      syncCardLabels(st);
    }
  }

  function close() {
    if (modalEl) modalEl.classList.remove('open');
  }

  function open(opts) {
    activeData = Object.assign({}, opts || {});
    var initialText = String(activeData.quote || '').trim();
    activeData.quote = initialText;
    activeData.originalQuote = (typeof activeData.originalQuote === 'string') ? activeData.originalQuote : initialText;

    if (opts && opts.defaultTheme) activeTheme = opts.defaultTheme;
    else if (document.documentElement.classList.contains('crp-theme-journal')) activeTheme = 'paper';
    else activeTheme = 'dark';

    ensureModal();
    var ta = document.getElementById('crp-qc-edit');
    if (ta) ta.value = initialText;
    syncThemeButtons();
    modalEl.classList.add('open');
    redraw();
  }

  window.CRPQuoteCard = {
    version: '1.1.0',
    open: open,
    close: close,
    drawCard: drawCard,
    computeCardState: computeCardState
  };
})();
