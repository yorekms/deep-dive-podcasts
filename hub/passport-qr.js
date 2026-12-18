/*!
 * Deep Dive Podcast Network — Share Link & Instant Phone QR Handoff (v1.1.0)
 * Zero-dependency, 100% offline pure-JS ISO/IEC 18004 QR Code encoder (Byte Mode, V1-V16, ECC M & L).
 * Lazily loaded when clicking Share / Phone QR across all 15 hubs (Carrd & GitHub Pages) and /lexicon/.
 */
(function () {
  'use strict';
  if (window.CRPPassportQR && window.CRPPassportQR.version === '1.1.0') return;

  var FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif";

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c];
    });
  }

  function fmtTime(sec) {
    sec = Math.max(0, Math.floor(Number(sec) || 0));
    var h = Math.floor(sec / 3600);
    var m = Math.floor((sec % 3600) / 60);
    var s = sec % 60;
    if (h > 0) return h + ':' + (m < 10 ? '0' : '') + m + ':' + (s < 10 ? '0' : '') + s;
    return m + ':' + (s < 10 ? '0' : '') + s;
  }

  function toUtf8Bytes(str) {
    var s = String(str || '');
    if (typeof TextEncoder !== 'undefined') return Array.prototype.slice.call(new TextEncoder().encode(s));
    var out = [];
    for (var i = 0; i < s.length; i++) {
      var c = s.charCodeAt(i);
      if (c < 0x80) out.push(c);
      else if (c < 0x800) out.push(0xC0 | (c >> 6), 0x80 | (c & 0x3F));
      else if ((c & 0xFC00) === 0xD800 && i + 1 < s.length && (s.charCodeAt(i + 1) & 0xFC00) === 0xDC00) {
        var cp = 0x10000 + (((c & 0x3FF) << 10) | (s.charCodeAt(++i) & 0x3FF));
        out.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
      } else {
        out.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 0x3F), 0x80 | (c & 0x3F));
      }
    }
    return out;
  }

  // ========================================================================
  // 1. PURE-JS ISO/IEC 18004 QR CODE ENCODER (Byte Mode, V1-V16, ECC M / L)
  // ========================================================================
  var QR_ALIGN = {
    1: [], 2: [6, 18], 3: [6, 22], 4: [6, 26], 5: [6, 30], 6: [6, 34],
    7: [6, 22, 38], 8: [6, 24, 42], 9: [6, 26, 46], 10: [6, 28, 50],
    11: [6, 30, 54], 12: [6, 32, 58], 13: [6, 34, 62], 14: [6, 26, 46, 66],
    15: [6, 26, 48, 70], 16: [6, 26, 50, 74]
  };

  var QR_EC_SPEC = {
    L: {
      1: [7, 1, 19, 0, 0],   2: [10, 1, 34, 0, 0],  3: [15, 1, 55, 0, 0],  4: [20, 1, 80, 0, 0],
      5: [26, 1, 108, 0, 0], 6: [18, 2, 68, 0, 0],  7: [20, 2, 78, 0, 0],  8: [24, 2, 97, 0, 0],
      9: [30, 2, 116, 0, 0], 10: [18, 2, 68, 2, 69], 11: [20, 4, 81, 0, 0], 12: [24, 2, 92, 2, 93],
      13: [26, 4, 107, 0, 0], 14: [30, 3, 115, 1, 116], 15: [22, 5, 87, 1, 88], 16: [24, 5, 98, 1, 99]
    },
    M: {
      1: [10, 1, 16, 0, 0],  2: [16, 1, 28, 0, 0],  3: [26, 1, 44, 0, 0],  4: [18, 2, 32, 0, 0],
      5: [24, 2, 43, 0, 0],  6: [16, 4, 27, 0, 0],  7: [18, 4, 31, 0, 0],  8: [22, 2, 38, 2, 39],
      9: [22, 3, 36, 2, 37], 10: [26, 4, 43, 1, 44], 11: [30, 1, 50, 4, 51], 12: [22, 6, 36, 2, 37],
      13: [22, 8, 37, 1, 38], 14: [24, 4, 40, 5, 41], 15: [24, 5, 41, 5, 42], 16: [28, 7, 45, 3, 46]
    }
  };

  var GF_EXP = new Uint8Array(512);
  var GF_LOG = new Uint8Array(256);
  (function initGF() {
    var x = 1;
    for (var i = 0; i < 255; i++) {
      GF_EXP[i] = x;
      GF_LOG[x] = i;
      x <<= 1;
      if (x & 0x100) x ^= 0x11D;
    }
    for (var j = 255; j < 512; j++) GF_EXP[j] = GF_EXP[j - 255];
  })();

  function gfMul(a, b) {
    if (a === 0 || b === 0) return 0;
    return GF_EXP[GF_LOG[a] + GF_LOG[b]];
  }

  var rsGenCache = {};
  function rsGenerator(degree) {
    if (rsGenCache[degree]) return rsGenCache[degree];
    var poly = [1];
    for (var i = 0; i < degree; i++) {
      var next = new Array(poly.length + 1);
      for (var k = 0; k < next.length; k++) next[k] = 0;
      var factor = GF_EXP[i];
      for (var j = 0; j < poly.length; j++) {
        next[j] ^= poly[j];
        next[j + 1] ^= gfMul(poly[j], factor);
      }
      poly = next;
    }
    rsGenCache[degree] = poly;
    return poly;
  }

  function rsComputeRemainder(data, ecLen) {
    var gen = rsGenerator(ecLen);
    var rem = new Array(ecLen);
    for (var i = 0; i < ecLen; i++) rem[i] = 0;
    for (var d = 0; d < data.length; d++) {
      var factor = data[d] ^ rem.shift();
      rem.push(0);
      if (factor !== 0) {
        for (var j = 0; j < ecLen; j++) rem[j] ^= gfMul(gen[j + 1], factor);
      }
    }
    return rem;
  }

  function qrFormatBits(ecLevel, mask) {
    var ecInd = (ecLevel === 'L') ? 1 : 0;
    var data = (ecInd << 3) | (mask & 7);
    var rem = data;
    for (var i = 0; i < 10; i++) rem = (rem << 1) ^ (((rem >> 9) & 1) ? 0x537 : 0);
    return (((data << 10) | rem) ^ 0x5412) & 0x7FFF;
  }

  function qrVersionBits(ver) {
    var rem = ver;
    for (var i = 0; i < 12; i++) rem = (rem << 1) ^ (((rem >> 11) & 1) ? 0x1F25 : 0);
    return (ver << 12) | rem;
  }

  function qrMaskBit(mask, r, c) {
    switch (mask) {
      case 0: return ((r + c) % 2) === 0;
      case 1: return (r % 2) === 0;
      case 2: return (c % 3) === 0;
      case 3: return ((r + c) % 3) === 0;
      case 4: return ((Math.floor(r / 2) + Math.floor(c / 3)) % 2) === 0;
      case 5: return (((r * c) % 2) + ((r * c) % 3)) === 0;
      case 6: return ((((r * c) % 2) + ((r * c) % 3)) % 2) === 0;
      case 7: return ((((r + c) % 2) + ((r * c) % 3)) % 2) === 0;
    }
    return false;
  }

  function qrPenalty(mod) {
    var n = mod.length;
    var pen = 0, r, c, run, prev, dark = 0;
    for (r = 0; r < n; r++) {
      prev = mod[r][0]; run = 1;
      for (c = 1; c < n; c++) {
        if (mod[r][c] === prev) { run++; if (run === 5) pen += 3; else if (run > 5) pen += 1; }
        else { prev = mod[r][c]; run = 1; }
      }
    }
    for (c = 0; c < n; c++) {
      prev = mod[0][c]; run = 1;
      for (r = 1; r < n; r++) {
        if (mod[r][c] === prev) { run++; if (run === 5) pen += 3; else if (run > 5) pen += 1; }
        else { prev = mod[r][c]; run = 1; }
      }
    }
    for (r = 0; r < n - 1; r++) {
      for (c = 0; c < n - 1; c++) {
        var v = mod[r][c];
        if (v === mod[r][c + 1] && v === mod[r + 1][c] && v === mod[r + 1][c + 1]) pen += 3;
      }
    }
    for (r = 0; r < n; r++) {
      for (c = 0; c < n - 10; c++) {
        if ((mod[r][c] && !mod[r][c + 1] && mod[r][c + 2] && mod[r][c + 3] && mod[r][c + 4] && !mod[r][c + 5] && mod[r][c + 6] && !mod[r][c + 7] && !mod[r][c + 8] && !mod[r][c + 9] && !mod[r][c + 10]) ||
            (!mod[r][c] && !mod[r][c + 1] && !mod[r][c + 2] && !mod[r][c + 3] && mod[r][c + 4] && !mod[r][c + 5] && mod[r][c + 6] && mod[r][c + 7] && mod[r][c + 8] && !mod[r][c + 9] && mod[r][c + 10])) {
          pen += 40;
        }
      }
    }
    for (c = 0; c < n; c++) {
      for (r = 0; r < n - 10; r++) {
        if ((mod[r][c] && !mod[r + 1][c] && mod[r + 2][c] && mod[r + 3][c] && mod[r + 4][c] && !mod[r + 5][c] && mod[r + 6][c] && !mod[r + 7][c] && !mod[r + 8][c] && !mod[r + 9][c] && !mod[r + 10][c]) ||
            (!mod[r][c] && !mod[r + 1][c] && !mod[r + 2][c] && !mod[r + 3][c] && mod[r + 4][c] && !mod[r + 5][c] && mod[r + 6][c] && mod[r + 7][c] && mod[r + 8][c] && !mod[r + 9][c] && mod[r + 10][c])) {
          pen += 40;
        }
      }
    }
    for (r = 0; r < n; r++) for (c = 0; c < n; c++) if (mod[r][c]) dark++;
    pen += Math.floor(Math.abs(((dark * 100) / (n * n)) - 50) / 5) * 10;
    return pen;
  }

  function encodeQR(text, preferredEc) {
    var bytes = toUtf8Bytes(text);
    var ec = (preferredEc === 'L') ? 'L' : 'M';
    function pickVersion(level) {
      for (var v = 1; v <= 16; v++) {
        var sp = QR_EC_SPEC[level][v];
        var capBytes = sp[1] * sp[2] + sp[3] * sp[4];
        var headerBits = 4 + (v <= 9 ? 8 : 16);
        if (Math.ceil((headerBits + bytes.length * 8) / 8) <= capBytes) return { v: v, sp: sp, cap: capBytes };
      }
      return null;
    }
    var pick = pickVersion(ec);
    if (!pick && ec === 'M') { ec = 'L'; pick = pickVersion('L'); }
    if (!pick) throw new Error('QR payload too large (' + bytes.length + ' bytes)');
    var ver = pick.v, spec = pick.sp, dataCap = pick.cap;

    var bits = [];
    function pushBits(val, count) { for (var i = count - 1; i >= 0; i--) bits.push((val >> i) & 1); }
    pushBits(4, 4);
    pushBits(bytes.length, ver <= 9 ? 8 : 16);
    for (var bi = 0; bi < bytes.length; bi++) pushBits(bytes[bi], 8);
    var term = Math.min(4, dataCap * 8 - bits.length);
    for (var ti = 0; ti < term; ti++) bits.push(0);
    while (bits.length % 8 !== 0) bits.push(0);
    var dataCW = [];
    for (var k = 0; k < bits.length; k += 8) {
      var bVal = 0;
      for (var b2 = 0; b2 < 8; b2++) bVal = (bVal << 1) | bits[k + b2];
      dataCW.push(bVal);
    }
    var padToggle = 0;
    while (dataCW.length < dataCap) { dataCW.push(padToggle ? 0x11 : 0xEC); padToggle ^= 1; }

    var ecPerBlock = spec[0], g1Cnt = spec[1], g1Len = spec[2], g2Cnt = spec[3], g2Len = spec[4];
    var blocksData = [], blocksEc = [], offset = 0, blk;
    for (blk = 0; blk < g1Cnt; blk++) {
      var s1 = dataCW.slice(offset, offset + g1Len); offset += g1Len;
      blocksData.push(s1); blocksEc.push(rsComputeRemainder(s1, ecPerBlock));
    }
    for (blk = 0; blk < g2Cnt; blk++) {
      var s2 = dataCW.slice(offset, offset + g2Len); offset += g2Len;
      blocksData.push(s2); blocksEc.push(rsComputeRemainder(s2, ecPerBlock));
    }
    var finalCW = [];
    var maxDataLen = Math.max(g1Len, g2Len);
    for (var di = 0; di < maxDataLen; di++) {
      for (blk = 0; blk < blocksData.length; blk++) if (di < blocksData[blk].length) finalCW.push(blocksData[blk][di]);
    }
    for (var ei = 0; ei < ecPerBlock; ei++) {
      for (blk = 0; blk < blocksEc.length; blk++) finalCW.push(blocksEc[blk][ei]);
    }

    var N = 17 + 4 * ver;
    var mod = [], isFunc = [];
    for (var r = 0; r < N; r++) { mod.push(new Array(N).fill(false)); isFunc.push(new Array(N).fill(false)); }
    function setFunc(rr, cc, val) {
      if (rr >= 0 && rr < N && cc >= 0 && cc < N) { mod[rr][cc] = !!val; isFunc[rr][cc] = true; }
    }
    function drawFinder(r0, c0) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          var dist = Math.max(Math.abs(dr - 3), Math.abs(dc - 3));
          setFunc(r0 + dr, c0 + dc, (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) && (dist !== 2 && dist !== 4));
        }
      }
    }
    drawFinder(0, 0); drawFinder(0, N - 7); drawFinder(N - 7, 0);
    for (var t = 8; t < N - 8; t++) { setFunc(6, t, (t % 2) === 0); setFunc(t, 6, (t % 2) === 0); }
    var pts = QR_ALIGN[ver] || [];
    for (var ai = 0; ai < pts.length; ai++) {
      for (var aj = 0; aj < pts.length; aj++) {
        if ((ai === 0 && aj === 0) || (ai === 0 && aj === pts.length - 1) || (ai === pts.length - 1 && aj === 0)) continue;
        for (var dr2 = -2; dr2 <= 2; dr2++) {
          for (var dc2 = -2; dc2 <= 2; dc2++) {
            setFunc(pts[ai] + dr2, pts[aj] + dc2, Math.max(Math.abs(dr2), Math.abs(dc2)) !== 1);
          }
        }
      }
    }
    for (var fi = 0; fi <= 8; fi++) { if (fi !== 6) { setFunc(8, fi, false); setFunc(fi, 8, false); } }
    for (var fi2 = N - 8; fi2 < N; fi2++) { setFunc(8, fi2, false); setFunc(fi2, 8, false); }
    setFunc(N - 8, 8, true);
    if (ver >= 7) {
      var vBits = qrVersionBits(ver);
      for (var vi = 0; vi < 18; vi++) {
        var vDark = ((vBits >> vi) & 1) === 1;
        var vr = Math.floor(vi / 3), vc = N - 11 + (vi % 3);
        setFunc(vr, vc, vDark); setFunc(vc, vr, vDark);
      }
    }

    var bitIdx = 0, totalBits = finalCW.length * 8, goingUp = true;
    for (var col = N - 1; col >= 1; col -= 2) {
      if (col === 6) col--;
      for (var step = 0; step < N; step++) {
        var row = goingUp ? (N - 1 - step) : step;
        for (var dx = 0; dx < 2; dx++) {
          var cc2 = col - dx;
          if (!isFunc[row][cc2]) {
            var bit = false;
            if (bitIdx < totalBits) { bit = (((finalCW[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1) === 1); bitIdx++; }
            mod[row][cc2] = bit;
          }
        }
      }
      goingUp = !goingUp;
    }

    function applyFormat(grid, m) {
      var fb = qrFormatBits(ec, m);
      var tl = [[8,0],[8,1],[8,2],[8,3],[8,4],[8,5],[8,7],[8,8],[7,8],[5,8],[4,8],[3,8],[2,8],[1,8],[0,8]];
      var br = [[N-1,8],[N-2,8],[N-3,8],[N-4,8],[N-5,8],[N-6,8],[N-7,8],[8,N-8],[8,N-7],[8,N-6],[8,N-5],[8,N-4],[8,N-3],[8,N-2],[8,N-1]];
      for (var i = 0; i < 15; i++) {
        var dark = (((fb >> (14 - i)) & 1) === 1);
        grid[tl[i][0]][tl[i][1]] = dark; grid[br[i][0]][br[i][1]] = dark;
      }
      grid[N - 8][8] = true;
    }

    var bestMask = 0, bestPen = Infinity, bestGrid = null;
    for (var m = 0; m < 8; m++) {
      var cand = [];
      for (var rr2 = 0; rr2 < N; rr2++) {
        var rArr = new Array(N);
        for (var cc3 = 0; cc3 < N; cc3++) {
          rArr[cc3] = isFunc[rr2][cc3] ? mod[rr2][cc3] : (qrMaskBit(m, rr2, cc3) ? !mod[rr2][cc3] : mod[rr2][cc3]);
        }
        cand.push(rArr);
      }
      applyFormat(cand, m);
      var p = qrPenalty(cand);
      if (p < bestPen) { bestPen = p; bestMask = m; bestGrid = cand; }
    }
    return { version: ver, size: N, ec: ec, mask: bestMask, bytes: bytes.length, modules: bestGrid };
  }

  function renderQRSvg(qr, opts) {
    opts = opts || {};
    var qz = opts.quietZone != null ? opts.quietZone : 4;
    var dim = qr.size + qz * 2;
    var dParts = [];
    for (var r = 0; r < qr.size; r++) {
      for (var c = 0; c < qr.size; c++) {
        if (qr.modules[r][c]) dParts.push('M' + (c + qz) + ',' + (r + qz) + 'h1v1h-1z');
      }
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + dim + ' ' + dim + '" shape-rendering="crispEdges" role="img" aria-label="QR Code" style="width:100%;height:100%;display:block;border-radius:12px;">' +
      '<rect width="' + dim + '" height="' + dim + '" fill="' + (opts.bg || '#FFFFFF') + '"/>' +
      '<path fill="' + (opts.fg || '#090E1A') + '" d="' + dParts.join('') + '"/>' +
    '</svg>';
  }

  function renderQRSlidePng(qr, opts) {
    opts = opts || {};
    var W = 880, H = 1040;
    var cv = document.createElement('canvas');
    cv.width = W; cv.height = H;
    var ctx = cv.getContext('2d');
    var accent = opts.accent || '#38BDF8';

    ctx.fillStyle = '#FFFFFF';
    ctx.fillRect(0, 0, W, H);
    ctx.fillStyle = '#090E1A';
    ctx.fillRect(0, 0, W, 134);
    ctx.fillStyle = accent;
    ctx.fillRect(0, 128, W, 6);

    ctx.fillStyle = accent;
    ctx.font = '800 22px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif';
    ctx.fillText(String(opts.hubLabel || 'DEEP DIVE PODCAST NETWORK').toUpperCase().slice(0, 56), 44, 52);

    ctx.fillStyle = '#FFFFFF';
    ctx.font = '800 28px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif';
    var titleTxt = String(opts.title || 'Scan to Listen on Phone');
    if (titleTxt.length > 48) titleTxt = titleTxt.slice(0, 47) + '…';
    ctx.fillText(titleTxt, 44, 98);

    var qz = 4, dim = qr.size + qz * 2, cell = Math.floor(680 / dim), actual = cell * dim;
    var ox = Math.floor((W - actual) / 2), oy = 176;
    ctx.fillStyle = '#FFFFFF';
    ctx.fillRect(ox, oy, actual, actual);
    ctx.fillStyle = '#090E1A';
    for (var r = 0; r < qr.size; r++) {
      for (var c = 0; c < qr.size; c++) {
        if (qr.modules[r][c]) ctx.fillRect(ox + (c + qz) * cell, oy + (r + qz) * cell, cell, cell);
      }
    }

    ctx.fillStyle = '#0F172A';
    ctx.font = '800 24px -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif';
    ctx.textAlign = 'center';
    ctx.fillText(opts.subtitle || 'Point phone camera here to resume audio & synced transcript', W / 2, oy + actual + 48);

    ctx.fillStyle = '#475569';
    ctx.font = '600 18px ui-monospace,SFMono-Regular,Menlo,monospace';
    var urlShort = String(opts.url || '').replace(/^https?:\/\//, '');
    if (urlShort.length > 68) urlShort = urlShort.slice(0, 67) + '…';
    ctx.fillText(urlShort, W / 2, oy + actual + 84);
    ctx.textAlign = 'left';

    return cv.toDataURL('image/png');
  }

  // ========================================================================
  // 2. STYLES & UNIFIED SHARE + PHONE QR MODAL
  // ========================================================================
  function injectStyles(accent) {
    var A = accent || (window.__crpBridge && window.__crpBridge.accent) || '#38BDF8';
    if (document.getElementById('crp-pqr-css')) return;
    var st = document.createElement('style');
    st.id = 'crp-pqr-css';
    st.textContent = [
      '.crp-pqr-backdrop{display:none;position:fixed;inset:0;z-index:1000012;background:rgba(3,7,18,0.86);backdrop-filter:blur(12px);align-items:center;justify-content:center;padding:14px;box-sizing:border-box;font-family:' + FONT + ';text-align:left}',
      '.crp-pqr-backdrop.open{display:flex}',
      '.crp-pqr-box{width:100%;max-width:660px;max-height:90vh;overflow-y:auto;background:#090E1A;border:1px solid ' + A + '88;border-radius:18px;padding:18px 20px;color:#F8FAFC;box-shadow:0 28px 80px rgba(0,0,0,0.92);box-sizing:border-box}',
      '.crp-pqr-tabs{display:flex;gap:6px;flex-wrap:wrap;margin:10px 0 14px 0;padding:4px;background:rgba(15,23,42,0.86);border:1px solid rgba(255,255,255,0.12);border-radius:12px}',
      '.crp-pqr-tab{appearance:none;border:1px solid transparent;background:transparent;color:#CBD5E1;font-size:12px;font-weight:800;padding:6px 12px;border-radius:9px;cursor:pointer;font-family:inherit;transition:all 0.14s}',
      '.crp-pqr-tab:hover{color:#FFFFFF;background:rgba(30,41,59,0.72)}',
      '.crp-pqr-tab.active{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      '.crp-pqr-btn{appearance:none;border:1px solid rgba(255,255,255,0.18);background:rgba(15,23,42,0.9);color:#E2E8F0;font-size:11.5px;font-weight:800;padding:6px 11px;border-radius:9px;cursor:pointer;font-family:inherit;display:inline-flex;align-items:center;gap:5px;text-decoration:none;white-space:nowrap;transition:all 0.14s}',
      '.crp-pqr-btn:hover{border-color:' + A + ';color:#FFFFFF;background:#1E293B}',
      '.crp-pqr-btn.primary{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      '.crp-pqr-btn.primary:hover{filter:brightness(1.08);color:#090E1A}',
      '.crp-pqr-card{background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.12);border-radius:12px;padding:10px 12px;margin-bottom:10px}',
      '.crp-pqr-input{width:100%;padding:7px 10px;border-radius:9px;border:1px solid rgba(255,255,255,0.18);background:#050914;color:#F8FAFC;font-size:11px;font-family:monospace;outline:none;box-sizing:border-box}',
      '.crp-pqr-input:focus{border-color:' + A + '}',
      '.crp-pqr-qr-wrap{width:236px;height:236px;margin:0 auto;padding:10px;background:#FFFFFF;border-radius:16px;box-shadow:0 12px 36px rgba(0,0,0,0.55);box-sizing:border-box}',
      '.crp-pqr-grid2{display:grid;grid-template-columns:246px 1fr;gap:16px;align-items:start}',
      '@media(max-width:620px){.crp-pqr-grid2{grid-template-columns:1fr}}',
      '.crp-pqr-pill{appearance:none;border:1px solid rgba(255,255,255,0.16);background:rgba(15,23,42,0.88);color:#CBD5E1;font-size:11px;font-weight:800;padding:4px 9px;border-radius:999px;cursor:pointer;font-family:inherit;transition:all 0.13s}',
      '.crp-pqr-pill.active{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      /* Clinical Journal Light Paper Overrides */
      'html.crp-theme-journal .crp-pqr-box{background:#FFFFFF !important;border:1px solid #CBD5E1 !important;color:#132642 !important;box-shadow:0 24px 64px rgba(19,38,66,0.24) !important}',
      'html.crp-theme-journal .crp-pqr-tabs{background:#F1F5F9 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-tab{color:#475569 !important}',
      'html.crp-theme-journal .crp-pqr-tab.active{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}',
      'html.crp-theme-journal .crp-pqr-card{background:#FAFBFD !important;border-color:#D8E0EA !important;color:#1F2937 !important}',
      'html.crp-theme-journal .crp-pqr-btn{background:#FFFFFF !important;color:#132642 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-btn.primary{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}',
      'html.crp-theme-journal .crp-pqr-input{background:#FFFFFF !important;color:#0F172A !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-pill{background:#F8FAFC !important;color:#334155 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-pill.active{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}'
    ].join('\n');
    document.head.appendChild(st);
  }

  function resolveBaseHubUrl() {
    var B = window.__crpBridge;
    if (B && B.cfg && B.cfg.url && location.hostname.indexOf('github.io') === -1 && location.hostname !== 'localhost' && location.hostname !== '127.0.0.1') {
      return B.cfg.url.replace(/\/+$/, '') + '/';
    }
    return (location.origin + location.pathname).replace(/index\.html$/, '').replace(/\/+$/, '') + '/';
  }

  function openPhoneQR(opts) {
    opts = opts || {};
    var B = window.__crpBridge;
    var A = opts.accent || (B && B.accent) || '#38BDF8';
    injectStyles(A);

    var modal = document.getElementById('crp-qr-modal');
    if (!modal) {
      modal = document.createElement('div');
      modal.id = 'crp-qr-modal';
      modal.className = 'crp-pqr-backdrop';
      modal.setAttribute('role', 'dialog');
      modal.setAttribute('aria-modal', 'true');
      modal.innerHTML = '<div class="crp-pqr-box" id="crp-qr-box"></div>';
      document.body.appendChild(modal);
      modal.addEventListener('click', function (ev) { if (ev.target === modal) modal.classList.remove('open'); });
    }

    var box = document.getElementById('crp-qr-box');
    var curCtx = (B && typeof B.getCurrentEpisodeContext === 'function') ? B.getCurrentEpisodeContext() : null;
    var audioEl = opts.audioEl || document.getElementById('crp-audio-el');
    var driveId = opts.driveId || (curCtx && curCtx.driveId) || '';
    var epTitle = opts.title || (curCtx && curCtx.title) || document.title || 'Deep Dive Podcast Network';
    var hubTitle = opts.hubTitle || (B && B.cfg && B.cfg.title) || 'Deep Dive Podcast Network';
    var curSec = (opts.sec != null) ? Math.floor(opts.sec) : Math.floor((audioEl && audioEl.currentTime) || 0);
    var rssHub = opts.rss || (B && B.cfg && B.cfg.rss) || 'https://yorekms.github.io/deep-dive-podcasts/feed.xml';
    var rssMaster = 'https://yorekms.github.io/deep-dive-podcasts/feed.xml';

    var st = {
      tab: opts.tab === 'rss' ? 'rss' : 'resume',
      includeTime: curSec >= 3,
      openTr: !!opts.openTr,
      rssMode: 'hub'
    };

    function computeTarget() {
      if (st.tab === 'rss') {
        var feedUrl = (st.rssMode === 'master') ? rssMaster : rssHub;
        return {
          url: feedUrl,
          title: st.rssMode === 'master' ? 'Master Network RSS Feed' : (hubTitle + ' RSS'),
          subtitle: 'Scan on phone or copy into Apple Podcasts, Overcast, or Pocket Casts'
        };
      }
      var u = opts.url || '';
      if (!u) {
        var baseU = opts.baseUrl || resolveBaseHubUrl();
        if (driveId) {
          u = baseU + '?ep=' + encodeURIComponent(driveId);
          if (st.includeTime && curSec > 0) u += '&t=' + curSec;
          if (st.openTr) u += '&tr=1';
        } else {
          u = location.href.split('#')[0];
        }
      } else if (driveId && !st.includeTime) {
        u = u.replace(/([?&])t=\d+&?/, '$1').replace(/[?&]$/, '');
      }
      return {
        url: u,
        title: epTitle,
        subtitle: (driveId && st.includeTime && curSec > 0)
          ? ('Copy link or scan with your phone camera to resume at ' + fmtTime(curSec))
          : 'Copy direct link or scan with your phone camera to listen'
      };
    }

    function render() {
      var target = computeTarget();
      var qr = null;
      try { qr = encodeQR(target.url, target.url.length > 260 ? 'L' : 'M'); } catch (e) {}
      var isPlaying = !!(audioEl && !audioEl.paused && !audioEl.ended);

      box.innerHTML =
        '<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;">' +
          '<div>' +
            '<div style="font-size:10px;font-weight:900;color:' + A + ';text-transform:uppercase;letter-spacing:0.08em;">Direct Link &bull; Instant Phone Handoff</div>' +
            '<h3 style="margin:2px 0 0 0;font-size:18px;font-weight:900;">&#128279; Share &amp; Listen on Phone</h3>' +
          '</div>' +
          '<button type="button" id="crp-qr-close" class="crp-pqr-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
        '</div>' +
        '<div class="crp-pqr-tabs">' +
          '<button type="button" class="crp-pqr-tab' + (st.tab === 'resume' ? ' active' : '') + '" data-qr-tab="resume">&#127911; ' + (driveId ? 'Share / Resume on Phone' : 'Share This Page') + '</button>' +
          '<button type="button" class="crp-pqr-tab' + (st.tab === 'rss' ? ' active' : '') + '" data-qr-tab="rss">&#128225; Podcast App RSS</button>' +
        '</div>' +
        '<div class="crp-pqr-grid2">' +
          '<div>' +
            '<div class="crp-pqr-qr-wrap">' + (qr ? renderQRSvg(qr) : '') + '</div>' +
            (qr ? ('<div style="text-align:center;font-size:10.5px;opacity:0.68;margin-top:6px;">Scan with iPhone or Android camera &bull; offline QR</div>') : '') +
          '</div>' +
          '<div style="min-width:0;">' +
            '<div style="font-size:14px;font-weight:900;line-height:1.32;margin-bottom:5px;">' + esc(target.title) + '</div>' +
            '<div style="font-size:12px;opacity:0.82;line-height:1.45;margin-bottom:10px;">' + esc(target.subtitle) + '</div>' +
            (st.tab === 'resume' && driveId ? (
              '<div class="crp-pqr-card">' +
                '<label style="display:flex;align-items:center;gap:7px;font-size:12px;font-weight:700;cursor:pointer;margin-bottom:6px;">' +
                  '<input type="checkbox" id="crp-qr-time" ' + (st.includeTime ? 'checked' : '') + ' ' + (curSec < 1 ? 'disabled' : '') + '> Start at current timestamp (' + esc(fmtTime(curSec)) + ')' +
                '</label>' +
                '<label style="display:flex;align-items:center;gap:7px;font-size:12px;font-weight:700;cursor:pointer;">' +
                  '<input type="checkbox" id="crp-qr-tr" ' + (st.openTr ? 'checked' : '') + '> Open Synced Transcript automatically' +
                '</label>' +
              '</div>' +
              (audioEl ? (
                '<div style="margin-bottom:10px;">' +
                  '<button type="button" id="crp-qr-pause" class="crp-pqr-btn' + (isPlaying ? ' primary' : '') + '" style="width:100%;justify-content:center;">' +
                    (isPlaying ? '&#9208; Pause Desktop Audio' : '&#10003; Desktop Paused — Ready to Scan') +
                  '</button>' +
                '</div>'
              ) : '')
            ) : '') +
            (st.tab === 'rss' ? (
              '<div class="crp-pqr-card">' +
                '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px;">' +
                  '<button type="button" class="crp-pqr-pill' + (st.rssMode === 'hub' ? ' active' : '') + '" data-rss-mode="hub">This Hub Feed</button>' +
                  '<button type="button" class="crp-pqr-pill' + (st.rssMode === 'master' ? ' active' : '') + '" data-rss-mode="master">Master Network Feed</button>' +
                '</div>' +
                '<div style="font-size:11.5px;opacity:0.84;line-height:1.45;">Paste into <strong>Apple Podcasts</strong>, <strong>Overcast</strong>, or <strong>Pocket Casts</strong> for offline commuting.</div>' +
              '</div>'
            ) : '') +
            '<input type="text" readonly class="crp-pqr-input" value="' + esc(target.url) + '" onclick="this.select()" style="margin-bottom:9px;">' +
            '<div style="display:flex;gap:7px;flex-wrap:wrap;">' +
              '<button type="button" id="crp-qr-copy" class="crp-pqr-btn primary">&#128203; Copy Link</button>' +
              (qr ? '<button type="button" id="crp-qr-dl" class="crp-pqr-btn">&#11015; Slide QR PNG</button>' : '') +
            '</div>' +
          '</div>' +
        '</div>';

      document.getElementById('crp-qr-close').addEventListener('click', function () { modal.classList.remove('open'); });
      box.querySelectorAll('[data-qr-tab]').forEach(function (tb) {
        tb.addEventListener('click', function () { st.tab = tb.getAttribute('data-qr-tab'); render(); });
      });
      var timeCb = document.getElementById('crp-qr-time');
      if (timeCb) timeCb.addEventListener('change', function () { st.includeTime = timeCb.checked; render(); });
      var trCb = document.getElementById('crp-qr-tr');
      if (trCb) trCb.addEventListener('change', function () { st.openTr = trCb.checked; render(); });
      var pauseBtn = document.getElementById('crp-qr-pause');
      if (pauseBtn && audioEl) {
        pauseBtn.addEventListener('click', function () { if (!audioEl.paused) audioEl.pause(); render(); });
      }
      box.querySelectorAll('[data-rss-mode]').forEach(function (rb) {
        rb.addEventListener('click', function () { st.rssMode = rb.getAttribute('data-rss-mode'); render(); });
      });
      var copyBtn = document.getElementById('crp-qr-copy');
      if (copyBtn) {
        copyBtn.addEventListener('click', function () {
          if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(target.url).catch(function () {});
          var orig = copyBtn.innerHTML;
          copyBtn.innerHTML = '&#10003; Copied!';
          setTimeout(function () { copyBtn.innerHTML = orig; }, 1600);
        });
      }
      var dlBtn = document.getElementById('crp-qr-dl');
      if (dlBtn && qr) {
        dlBtn.addEventListener('click', function () {
          var dataUrl = renderQRSlidePng(qr, { accent: A, hubLabel: hubTitle, title: target.title, subtitle: target.subtitle, url: target.url });
          var a = document.createElement('a');
          a.href = dataUrl;
          a.download = 'deep-dive-qr-' + (driveId || st.tab) + '.png';
          document.body.appendChild(a);
          a.click();
          setTimeout(function () { a.remove(); }, 200);
        });
      }
    }

    render();
    modal.classList.add('open');
  }

  document.addEventListener('keydown', function (ev) {
    if (ev.key === 'Escape') {
      var el = document.getElementById('crp-qr-modal');
      if (el && el.classList.contains('open')) el.classList.remove('open');
    }
  });

  window.CRPPassportQR = {
    version: '1.1.0',
    encodeQR: encodeQR,
    renderQRSvg: renderQRSvg,
    renderQRSlidePng: renderQRSlidePng,
    openPhoneQR: openPhoneQR
  };
})();
