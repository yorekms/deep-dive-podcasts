/*!
 * Deep Dive Podcast Network — Personal Learning Passport, Timestamped Bookmarks & Instant Phone QR Handoff (v1.0.0)
 * Zero-dependency, 100% client-side companion shared by all 15 hubs (Carrd & GitHub Pages), /lexicon/, and /topics/.
 * Includes a verified pure-JS ISO/IEC 18004 QR Code encoder (Byte Mode, Versions 1-16, ECC M & L).
 */
(function () {
  'use strict';
  if (window.CRPPassportQR) return;

  var FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif";
  var KEYS = {
    bookmarks: 'crp_bookmarks_v1',
    studyDays: 'crp_study_days_v1',
    meta: 'crp_passport_meta_v1',
    wcMastery: 'crp_wc_mastery_v1'
  };

  var TAG_STYLES = {
    'Key Concept':      { bg: 'rgba(56,189,248,0.18)',  bd: 'rgba(56,189,248,0.52)',  fg: '#7DD3FC', icon: '💡' },
    'Exam / Quiz':      { bg: 'rgba(251,191,36,0.18)',  bd: 'rgba(251,191,36,0.52)',  fg: '#FDE68A', icon: '🎯' },
    'Paper / Citation': { bg: 'rgba(52,211,153,0.18)',  bd: 'rgba(52,211,153,0.52)',  fg: '#6EE7B7', icon: '📚' },
    'Revisit':          { bg: 'rgba(167,139,250,0.18)', bd: 'rgba(167,139,250,0.52)', fg: '#DDD6FE', icon: '🔁' },
    'Glossary':         { bg: 'rgba(251,146,60,0.18)',  bd: 'rgba(251,146,60,0.52)',  fg: '#FDBA74', icon: '📖' }
  };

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

  function todayStr(offsetDays) {
    var d = new Date();
    if (offsetDays) d.setDate(d.getDate() + offsetDays);
    var y = d.getFullYear();
    var m = d.getMonth() + 1;
    var day = d.getDate();
    return y + '-' + (m < 10 ? '0' : '') + m + '-' + (day < 10 ? '0' : '') + day;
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

  function b64uEncode(str) {
    var bytes = toUtf8Bytes(str);
    var bin = '';
    for (var i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  function b64uDecode(tok) {
    var s = String(tok || '').replace(/-/g, '+').replace(/_/g, '/');
    while (s.length % 4) s += '=';
    var bin = atob(s);
    var bytes = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    if (typeof TextDecoder !== 'undefined') return new TextDecoder('utf-8').decode(bytes);
    return decodeURIComponent(escape(bin));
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

  // ISO/IEC 18004 Table 9: [ecPerBlock, g1Blocks, g1Data, g2Blocks, g2Data]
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

  // Precompute GF(256) exp/log tables with primitive polynomial 0x11D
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
        for (var j = 0; j < ecLen; j++) {
          rem[j] ^= gfMul(gen[j + 1], factor);
        }
      }
    }
    return rem;
  }

  function qrFormatBits(ecLevel, mask) {
    var ecInd = (ecLevel === 'L') ? 1 : 0; // L=01, M=00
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
    var pen = 0;
    var r, c, run, prev, dark = 0;
    // Rule 1: horizontal & vertical runs >= 5
    for (r = 0; r < n; r++) {
      prev = mod[r][0]; run = 1;
      for (c = 1; c < n; c++) {
        if (mod[r][c] === prev) {
          run++;
          if (run === 5) pen += 3;
          else if (run > 5) pen += 1;
        } else { prev = mod[r][c]; run = 1; }
      }
    }
    for (c = 0; c < n; c++) {
      prev = mod[0][c]; run = 1;
      for (r = 1; r < n; r++) {
        if (mod[r][c] === prev) {
          run++;
          if (run === 5) pen += 3;
          else if (run > 5) pen += 1;
        } else { prev = mod[r][c]; run = 1; }
      }
    }
    // Rule 2: 2x2 uniform blocks
    for (r = 0; r < n - 1; r++) {
      for (c = 0; c < n - 1; c++) {
        var v = mod[r][c];
        if (v === mod[r][c + 1] && v === mod[r + 1][c] && v === mod[r + 1][c + 1]) pen += 3;
      }
    }
    // Rule 3: finder-like 1:1:3:1:1 patterns with 4-module white border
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
    // Rule 4: dark ratio balance
    for (r = 0; r < n; r++) for (c = 0; c < n; c++) if (mod[r][c]) dark++;
    var pct = (dark * 100) / (n * n);
    pen += Math.floor(Math.abs(pct - 50) / 5) * 10;
    return pen;
  }

  function encodeQR(text, preferredEc) {
    var bytes = toUtf8Bytes(text);
    var ec = (preferredEc === 'L') ? 'L' : 'M';
    var ver = -1;
    var spec = null;

    function pickVersion(level) {
      for (var v = 1; v <= 16; v++) {
        var sp = QR_EC_SPEC[level][v];
        var capBytes = sp[1] * sp[2] + sp[3] * sp[4];
        var headerBits = 4 + (v <= 9 ? 8 : 16);
        var needBytes = Math.ceil((headerBits + bytes.length * 8) / 8);
        if (needBytes <= capBytes) return { v: v, sp: sp, cap: capBytes };
      }
      return null;
    }

    var pick = pickVersion(ec);
    if (!pick && ec === 'M') {
      ec = 'L';
      pick = pickVersion('L');
    }
    if (!pick) throw new Error('QR payload too large (' + bytes.length + ' bytes; max 586 bytes)');
    ver = pick.v;
    spec = pick.sp;
    var dataCap = pick.cap;

    // 1. Build bit stream: Byte Mode (0100) + length (8 or 16 bits) + payload + terminator + pad bytes
    var bits = [];
    function pushBits(val, count) {
      for (var i = count - 1; i >= 0; i--) bits.push((val >> i) & 1);
    }
    pushBits(4, 4); // Byte mode
    pushBits(bytes.length, ver <= 9 ? 8 : 16);
    for (var bi = 0; bi < bytes.length; bi++) pushBits(bytes[bi], 8);
    var capBits = dataCap * 8;
    var term = Math.min(4, capBits - bits.length);
    for (var ti = 0; ti < term; ti++) bits.push(0);
    while (bits.length % 8 !== 0) bits.push(0);
    var dataCW = [];
    for (var k = 0; k < bits.length; k += 8) {
      var bVal = 0;
      for (var b2 = 0; b2 < 8; b2++) bVal = (bVal << 1) | bits[k + b2];
      dataCW.push(bVal);
    }
    var padToggle = 0;
    while (dataCW.length < dataCap) {
      dataCW.push(padToggle ? 0x11 : 0xEC);
      padToggle ^= 1;
    }

    // 2. Split into Reed-Solomon blocks and interleave data + EC codewords
    var ecPerBlock = spec[0], g1Cnt = spec[1], g1Len = spec[2], g2Cnt = spec[3], g2Len = spec[4];
    var blocksData = [];
    var blocksEc = [];
    var offset = 0;
    var blk;
    for (blk = 0; blk < g1Cnt; blk++) {
      var slice1 = dataCW.slice(offset, offset + g1Len);
      offset += g1Len;
      blocksData.push(slice1);
      blocksEc.push(rsComputeRemainder(slice1, ecPerBlock));
    }
    for (blk = 0; blk < g2Cnt; blk++) {
      var slice2 = dataCW.slice(offset, offset + g2Len);
      offset += g2Len;
      blocksData.push(slice2);
      blocksEc.push(rsComputeRemainder(slice2, ecPerBlock));
    }
    var finalCW = [];
    var maxDataLen = Math.max(g1Len, g2Len);
    for (var di = 0; di < maxDataLen; di++) {
      for (blk = 0; blk < blocksData.length; blk++) {
        if (di < blocksData[blk].length) finalCW.push(blocksData[blk][di]);
      }
    }
    for (var ei = 0; ei < ecPerBlock; ei++) {
      for (blk = 0; blk < blocksEc.length; blk++) finalCW.push(blocksEc[blk][ei]);
    }

    // 3. Allocate matrix & place function patterns
    var N = 17 + 4 * ver;
    var mod = [];
    var isFunc = [];
    for (var r = 0; r < N; r++) {
      mod.push(new Array(N).fill(false));
      isFunc.push(new Array(N).fill(false));
    }
    function setFunc(rr, cc, val) {
      if (rr >= 0 && rr < N && cc >= 0 && cc < N) {
        mod[rr][cc] = !!val;
        isFunc[rr][cc] = true;
      }
    }
    function drawFinder(r0, c0) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          var dist = Math.max(Math.abs(dr - 3), Math.abs(dc - 3));
          var dark = (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) && (dist !== 2 && dist !== 4);
          setFunc(r0 + dr, c0 + dc, dark);
        }
      }
    }
    drawFinder(0, 0);
    drawFinder(0, N - 7);
    drawFinder(N - 7, 0);

    // Timing patterns
    for (var t = 8; t < N - 8; t++) {
      setFunc(6, t, (t % 2) === 0);
      setFunc(t, 6, (t % 2) === 0);
    }

    // Alignment patterns
    var pts = QR_ALIGN[ver] || [];
    for (var ai = 0; ai < pts.length; ai++) {
      for (var aj = 0; aj < pts.length; aj++) {
        var ar = pts[ai], ac = pts[aj];
        if ((ai === 0 && aj === 0) || (ai === 0 && aj === pts.length - 1) || (ai === pts.length - 1 && aj === 0)) continue;
        for (var dr2 = -2; dr2 <= 2; dr2++) {
          for (var dc2 = -2; dc2 <= 2; dc2++) {
            var d2 = Math.max(Math.abs(dr2), Math.abs(dc2));
            setFunc(ar + dr2, ac + dc2, d2 !== 1);
          }
        }
      }
    }

    // Reserve format info + dark module
    for (var fi = 0; fi <= 8; fi++) {
      if (fi !== 6) { setFunc(8, fi, false); setFunc(fi, 8, false); }
    }
    for (var fi2 = N - 8; fi2 < N; fi2++) {
      setFunc(8, fi2, false);
      setFunc(fi2, 8, false);
    }
    setFunc(N - 8, 8, true); // Dark module (4*ver + 9, 8)

    // Version info (v >= 7)
    if (ver >= 7) {
      var vBits = qrVersionBits(ver);
      for (var vi = 0; vi < 18; vi++) {
        var vDark = ((vBits >> vi) & 1) === 1;
        var vr = Math.floor(vi / 3);
        var vc = N - 11 + (vi % 3);
        setFunc(vr, vc, vDark);
        setFunc(vc, vr, vDark);
      }
    }

    // 4. Zigzag data placement
    var bitIdx = 0;
    var totalBits = finalCW.length * 8;
    var goingUp = true;
    for (var col = N - 1; col >= 1; col -= 2) {
      if (col === 6) col--;
      for (var step = 0; step < N; step++) {
        var row = goingUp ? (N - 1 - step) : step;
        for (var dx = 0; dx < 2; dx++) {
          var cc2 = col - dx;
          if (!isFunc[row][cc2]) {
            var bit = false;
            if (bitIdx < totalBits) {
              bit = (((finalCW[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1) === 1);
              bitIdx++;
            }
            mod[row][cc2] = bit;
          }
        }
      }
      goingUp = !goingUp;
    }

    // 5. Evaluate all 8 masks and pick the lowest penalty
    function applyFormat(grid, m) {
      var fb = qrFormatBits(ec, m);
      var tlCoords = [
        [8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5], [8, 7], [8, 8],
        [7, 8], [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8]
      ];
      var brCoords = [
        [N - 1, 8], [N - 2, 8], [N - 3, 8], [N - 4, 8], [N - 5, 8], [N - 6, 8], [N - 7, 8],
        [8, N - 8], [8, N - 7], [8, N - 6], [8, N - 5], [8, N - 4], [8, N - 3], [8, N - 2], [8, N - 1]
      ];
      for (var i = 0; i < 15; i++) {
        var dark = (((fb >> (14 - i)) & 1) === 1);
        grid[tlCoords[i][0]][tlCoords[i][1]] = dark;
        grid[brCoords[i][0]][brCoords[i][1]] = dark;
      }
      grid[N - 8][8] = true;
    }

    var bestMask = 0;
    var bestPen = Infinity;
    var bestGrid = null;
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
      if (p < bestPen) {
        bestPen = p;
        bestMask = m;
        bestGrid = cand;
      }
    }

    return { version: ver, size: N, ec: ec, mask: bestMask, bytes: bytes.length, modules: bestGrid };
  }

  function renderQRSvg(qr, opts) {
    opts = opts || {};
    var qz = opts.quietZone != null ? opts.quietZone : 4;
    var fg = opts.fg || '#090E1A';
    var bg = opts.bg || '#FFFFFF';
    var dim = qr.size + qz * 2;
    var dParts = [];
    for (var r = 0; r < qr.size; r++) {
      for (var c = 0; c < qr.size; c++) {
        if (qr.modules[r][c]) {
          dParts.push('M' + (c + qz) + ',' + (r + qz) + 'h1v1h-1z');
        }
      }
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + dim + ' ' + dim + '" shape-rendering="crispEdges" role="img" aria-label="QR Code" style="width:100%;height:100%;display:block;border-radius:12px;">' +
      '<rect width="' + dim + '" height="' + dim + '" fill="' + bg + '"/>' +
      '<path fill="' + fg + '" d="' + dParts.join('') + '"/>' +
    '</svg>';
  }

  function renderQRSlidePng(qr, opts) {
    opts = opts || {};
    var W = 880, H = 1040;
    var cv = document.createElement('canvas');
    cv.width = W; cv.height = H;
    var ctx = cv.getContext('2d');
    var accent = opts.accent || '#38BDF8';

    // Crisp slide-friendly white card with dark header strip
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

    // Draw QR matrix centered with generous quiet zone
    var qz = 4;
    var dim = qr.size + qz * 2;
    var boxSize = 680;
    var cell = Math.floor(boxSize / dim);
    var actual = cell * dim;
    var ox = Math.floor((W - actual) / 2);
    var oy = 176;
    ctx.fillStyle = '#FFFFFF';
    ctx.fillRect(ox, oy, actual, actual);
    ctx.fillStyle = '#090E1A';
    for (var r = 0; r < qr.size; r++) {
      for (var c = 0; c < qr.size; c++) {
        if (qr.modules[r][c]) {
          ctx.fillRect(ox + (c + qz) * cell, oy + (r + qz) * cell, cell, cell);
        }
      }
    }

    // Footer metadata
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
  // 2. PERSONAL LEARNING PASSPORT & BOOKMARKS STORAGE ENGINE
  // ========================================================================
  var changeListeners = [];
  function emitChanged() {
    changeListeners.forEach(function (fn) { try { fn(); } catch (e) {} });
    pushToSyncBridge();
  }

  function loadJson(key, fallback) {
    try {
      var raw = localStorage.getItem(key);
      if (!raw) return fallback;
      var parsed = JSON.parse(raw);
      return (parsed && typeof parsed === 'object') ? parsed : fallback;
    } catch (e) { return fallback; }
  }

  function saveJson(key, val) {
    try { localStorage.setItem(key, JSON.stringify(val)); } catch (e) {}
  }

  function getBookmarks() {
    var arr = loadJson(KEYS.bookmarks, []);
    return Array.isArray(arr) ? arr : [];
  }

  function saveBookmarks(arr) {
    saveJson(KEYS.bookmarks, Array.isArray(arr) ? arr : []);
    emitChanged();
  }

  function getStudyDays() {
    var d = loadJson(KEYS.studyDays, {});
    return (d && !Array.isArray(d)) ? d : {};
  }

  function getMeta() {
    var m = loadJson(KEYS.meta, {});
    if (!m || Array.isArray(m)) m = {};
    if (!Array.isArray(m.hubsVisited)) m.hubsVisited = [];
    return m;
  }

  function recordStudyDay(hubSlug) {
    var days = getStudyDays();
    var t = todayStr(0);
    days[t] = (days[t] || 0) + 1;
    // Prune older than 365 days
    var ks = Object.keys(days).sort();
    if (ks.length > 365) {
      ks.slice(0, ks.length - 365).forEach(function (old) { delete days[old]; });
    }
    saveJson(KEYS.studyDays, days);
    if (hubSlug) {
      var meta = getMeta();
      meta.lastHub = hubSlug;
      if (meta.hubsVisited.indexOf(hubSlug) === -1) meta.hubsVisited.push(hubSlug);
      saveJson(KEYS.meta, meta);
    }
  }

  function addBookmark(bm) {
    var list = getBookmarks();
    var cleanText = String(bm.text || '').replace(/\s+/g, ' ').trim().slice(0, 420);
    var cleanNote = String(bm.note || '').trim().slice(0, 400);
    var sec = Math.max(0, Math.floor(Number(bm.sec) || 0));
    var driveId = String(bm.driveId || '');
    var kind = bm.kind || 'moment';
    var term = String(bm.term || '').trim();

    // Deduplicate identical moment (within 3s on same episode) or same glossary term
    var existingIdx = -1;
    for (var i = 0; i < list.length; i++) {
      var it = list[i];
      if (kind === 'glossary' && it.kind === 'glossary' && term && String(it.term || '').toLowerCase() === term.toLowerCase()) {
        existingIdx = i; break;
      }
      if (kind !== 'glossary' && driveId && it.driveId === driveId && Math.abs((it.sec || 0) - sec) <= 3 && (!cleanText || it.text === cleanText)) {
        existingIdx = i; break;
      }
    }

    var item = {
      id: (existingIdx !== -1 && list[existingIdx].id) ? list[existingIdx].id : ('bm_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 6)),
      kind: kind,
      driveId: driveId,
      hub: String(bm.hub || (window.__crpBridge && window.__crpBridge.HUB) || ''),
      hubTitle: String(bm.hubTitle || (window.__crpBridge && window.__crpBridge.cfg && window.__crpBridge.cfg.title) || bm.hub || 'Deep Dive Network'),
      epTitle: String(bm.epTitle || bm.title || 'Deep Dive Episode'),
      sec: sec,
      speaker: String(bm.speaker || ''),
      text: cleanText,
      note: cleanNote,
      tag: TAG_STYLES[bm.tag] ? bm.tag : (kind === 'glossary' ? 'Glossary' : 'Key Concept'),
      term: term,
      url: String(bm.url || ''),
      createdAt: Date.now()
    };
    if (existingIdx !== -1) {
      if (!item.note && list[existingIdx].note) item.note = list[existingIdx].note;
      list.splice(existingIdx, 1);
    }
    list.unshift(item);
    if (list.length > 500) list = list.slice(0, 500);
    recordStudyDay(item.hub);
    saveBookmarks(list);
    return item;
  }

  function updateBookmarkNote(id, note, tag) {
    var list = getBookmarks();
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        if (note !== undefined) list[i].note = String(note || '').trim().slice(0, 400);
        if (tag && TAG_STYLES[tag]) list[i].tag = tag;
        saveBookmarks(list);
        return true;
      }
    }
    return false;
  }

  function deleteBookmark(id) {
    var list = getBookmarks().filter(function (b) { return b.id !== id; });
    saveBookmarks(list);
  }

  // Optional cross-hub sync via existing sync-bridge.html iframe when accessible
  var bridgeReady = false;
  function getSyncBridgeFrame() {
    var iframes = document.querySelectorAll('iframe[src*="sync-bridge.html"]');
    return iframes.length ? iframes[0] : null;
  }
  function pushToSyncBridge() {
    var fr = getSyncBridgeFrame();
    if (!fr || !fr.contentWindow) return;
    try {
      fr.contentWindow.postMessage({
        type: 'CRPPassportSave',
        payload: {
          bookmarks: getBookmarks().slice(0, 250),
          studyDays: getStudyDays(),
          meta: getMeta()
        }
      }, 'https://yorekms.github.io');
    } catch (e) {}
  }

  function mergePassportPayload(payload) {
    if (!payload || typeof payload !== 'object') return { addedDone: 0, addedBm: 0 };
    var addedDone = 0;
    var addedBm = 0;
    try {
      // Done IDs
      var doneIds = Array.isArray(payload.doneIds) ? payload.doneIds : [];
      doneIds.forEach(function (id) {
        if (/^[a-zA-Z0-9_-]{8,}$/.test(String(id || ''))) {
          if (localStorage.getItem('crp_done_' + id) !== '1') {
            localStorage.setItem('crp_done_' + id, '1');
            localStorage.removeItem('crp_undone_' + id);
            addedDone++;
          }
        }
      });
      // Play counts
      if (payload.counts && typeof payload.counts === 'object') {
        Object.keys(payload.counts).forEach(function (id) {
          var v = parseInt(payload.counts[id], 10) || 0;
          var cur = parseInt(localStorage.getItem('crp_count_' + id) || '0', 10) || 0;
          if (v > cur && v > 0) {
            localStorage.setItem('crp_count_' + id, String(v));
            localStorage.setItem('crp_done_' + id, '1');
            localStorage.removeItem('crp_undone_' + id);
          }
        });
      }
      // Bookmarks
      if (Array.isArray(payload.bookmarks) && payload.bookmarks.length) {
        var curList = getBookmarks();
        var seenKey = {};
        curList.forEach(function (b) {
          seenKey[(b.driveId || b.term || '') + '|' + (b.sec || 0) + '|' + String(b.text || '').slice(0, 40)] = 1;
        });
        payload.bookmarks.forEach(function (b) {
          if (!b || typeof b !== 'object') return;
          var k = (b.driveId || b.term || '') + '|' + (b.sec || 0) + '|' + String(b.text || '').slice(0, 40);
          if (!seenKey[k]) {
            seenKey[k] = 1;
            curList.unshift({
              id: b.id || ('bm_' + Date.now().toString(36) + '_' + Math.random().toString(36).slice(2, 6)),
              kind: b.kind || 'moment',
              driveId: String(b.driveId || ''),
              hub: String(b.hub || ''),
              hubTitle: String(b.hubTitle || b.hub || 'Deep Dive Network'),
              epTitle: String(b.epTitle || 'Deep Dive Episode'),
              sec: Math.max(0, Math.floor(Number(b.sec) || 0)),
              speaker: String(b.speaker || ''),
              text: String(b.text || '').slice(0, 420),
              note: String(b.note || '').slice(0, 400),
              tag: TAG_STYLES[b.tag] ? b.tag : 'Key Concept',
              term: String(b.term || ''),
              url: String(b.url || ''),
              createdAt: Number(b.createdAt) || Date.now()
            });
            addedBm++;
          }
        });
        if (addedBm > 0) {
          curList.sort(function (a, b) { return (b.createdAt || 0) - (a.createdAt || 0); });
          saveJson(KEYS.bookmarks, curList.slice(0, 500));
        }
      }
      // Study days
      if (payload.studyDays && typeof payload.studyDays === 'object') {
        var days = getStudyDays();
        Object.keys(payload.studyDays).forEach(function (dk) {
          if (/^\d{4}-\d{2}-\d{2}$/.test(dk)) {
            days[dk] = Math.max(days[dk] || 0, parseInt(payload.studyDays[dk], 10) || 0);
          }
        });
        saveJson(KEYS.studyDays, days);
      }
      // Worked math mastery
      if (payload.wcMastery && typeof payload.wcMastery === 'object') {
        var wm = loadJson(KEYS.wcMastery, {});
        Object.keys(payload.wcMastery).forEach(function (mk) {
          if (payload.wcMastery[mk]) wm[mk] = 1;
        });
        saveJson(KEYS.wcMastery, wm);
      }
      // Meta
      if (payload.meta && typeof payload.meta === 'object') {
        var meta = getMeta();
        if (payload.meta.learnerName && !meta.learnerName) meta.learnerName = String(payload.meta.learnerName).slice(0, 80);
        if (Array.isArray(payload.meta.hubsVisited)) {
          payload.meta.hubsVisited.forEach(function (h) {
            if (h && meta.hubsVisited.indexOf(h) === -1) meta.hubsVisited.push(h);
          });
        }
        saveJson(KEYS.meta, meta);
      }
      if ((addedDone > 0 || addedBm > 0) && window.__crpBridge) {
        if (typeof window.__crpBridge.refreshCardStates === 'function') window.__crpBridge.refreshCardStates();
        if (typeof window.__crpBridge.buildSyncToken === 'function') window.__crpBridge.buildSyncToken();
      }
      emitChanged();
    } catch (e) {}
    return { addedDone: addedDone, addedBm: addedBm };
  }

  window.addEventListener('message', function (ev) {
    if (ev.origin !== 'https://yorekms.github.io' || !ev.data || typeof ev.data !== 'object') return;
    if (ev.data.type === 'CRPPassportState' && ev.data.payload) {
      bridgeReady = true;
      mergePassportPayload(ev.data.payload);
    }
  });

  function requestBridgeInit() {
    var fr = getSyncBridgeFrame();
    if (!fr || !fr.contentWindow) return;
    try {
      fr.contentWindow.postMessage({
        type: 'CRPPassportInit',
        payload: { bookmarks: getBookmarks().slice(0, 250), studyDays: getStudyDays(), meta: getMeta() }
      }, 'https://yorekms.github.io');
    } catch (e) {}
  }
  setTimeout(requestBridgeInit, 600);

  // ========================================================================
  // 3. PASSPORT ANALYTICS & STATS
  // ========================================================================
  function getPassportStats() {
    var doneMap = {};
    var countMap = {};
    var posList = [];
    var totalListens = 0;
    try {
      for (var i = 0; i < localStorage.length; i++) {
        var k = localStorage.key(i) || '';
        if (k.indexOf('crp_done_') === 0 && localStorage.getItem(k) === '1') {
          doneMap[k.slice(9)] = 1;
        } else if (k.indexOf('crp_count_') === 0) {
          var cnt = parseInt(localStorage.getItem(k) || '0', 10) || 0;
          if (cnt > 0) {
            countMap[k.slice(10)] = cnt;
            doneMap[k.slice(10)] = 1;
          }
        } else if (k.indexOf('crp_pos_') === 0) {
          var sec = parseFloat(localStorage.getItem(k) || '0') || 0;
          if (sec >= 10) posList.push({ id: k.slice(8), sec: Math.floor(sec) });
        }
      }
    } catch (e) {}

    var doneIds = Object.keys(doneMap);
    doneIds.forEach(function (id) { totalListens += (countMap[id] || 1); });

    // Hub-local done count
    var B = window.__crpBridge;
    var hubEpIds = (B && B.epMetaById) ? Object.keys(B.epMetaById) : [];
    var hubDoneCount = 0;
    hubEpIds.forEach(function (id) { if (doneMap[id]) hubDoneCount++; });

    // Estimate listening hours: avg Deep Dive episode ~ 42 min + in-progress minutes
    var inProgMin = posList.reduce(function (acc, p) { return acc + (p.sec / 60); }, 0);
    var estHours = ((totalListens * 42) + inProgMin) / 60;

    // Study streak + 14-day heat strip
    var days = getStudyDays();
    var streak = 0;
    for (var dOff = 0; dOff < 365; dOff++) {
      var ds = todayStr(-dOff);
      if (days[ds] && days[ds] > 0) streak++;
      else if (dOff === 0) continue; // grace: streak still alive before today's first action
      else break;
    }
    var last14 = [];
    for (var j = 13; j >= 0; j--) {
      var ds2 = todayStr(-j);
      last14.push({ date: ds2, count: days[ds2] || 0 });
    }

    var wm = loadJson(KEYS.wcMastery, {});
    var mathMastered = Object.keys(wm).filter(function (k) { return !!wm[k]; }).length;
    var bookmarks = getBookmarks();
    var meta = getMeta();

    // Milestones
    var badges = [
      { id: 'first',   icon: '🎧', title: 'First Deep Dive',       desc: 'Complete 1 episode',             unlocked: doneIds.length >= 1 },
      { id: 'seminar', icon: '🔬', title: 'Lab Seminar',           desc: 'Complete 5 episodes',            unlocked: doneIds.length >= 5 },
      { id: 'fellow',  icon: '🏛️', title: 'Research Fellow',       desc: 'Complete 25 episodes',           unlocked: doneIds.length >= 25 },
      { id: 'annot',   icon: '🔖', title: 'Active Annotator',      desc: 'Save 5 timestamped bookmarks',   unlocked: bookmarks.length >= 5 },
      { id: 'quant',   icon: '🧮', title: 'Quantitative Thinker',  desc: 'Master 3 Worked Math cards',     unlocked: mathMastered >= 3 },
      { id: 'streak3', icon: '🔥', title: '3-Day Study Streak',    desc: 'Study 3 consecutive days',       unlocked: streak >= 3 },
      { id: 'poly',    icon: '🧭', title: 'Cross-Disciplinary',    desc: 'Explore 3+ subject hubs',        unlocked: (meta.hubsVisited || []).length >= 3 }
    ];

    return {
      doneIds: doneIds,
      doneCount: doneIds.length,
      totalListens: totalListens,
      hubDoneCount: hubDoneCount,
      hubTotalEps: hubEpIds.length,
      estHours: estHours,
      inProgress: posList,
      streak: streak,
      last14: last14,
      mathMastered: mathMastered,
      bookmarks: bookmarks,
      bookmarkCount: bookmarks.length,
      meta: meta,
      badges: badges
    };
  }

  // ========================================================================
  // 4. STYLES & TOAST
  // ========================================================================
  function injectStyles(accent) {
    var A = accent || (window.__crpBridge && window.__crpBridge.accent) || '#38BDF8';
    var existing = document.getElementById('crp-pqr-css');
    if (existing) return;
    var st = document.createElement('style');
    st.id = 'crp-pqr-css';
    st.textContent = [
      '.crp-pqr-backdrop{display:none;position:fixed;inset:0;z-index:1000012;background:rgba(3,7,18,0.86);backdrop-filter:blur(12px);align-items:center;justify-content:center;padding:14px;box-sizing:border-box;font-family:' + FONT + ';text-align:left}',
      '.crp-pqr-backdrop.open{display:flex}',
      '.crp-pqr-box{width:100%;max-width:780px;max-height:90vh;overflow-y:auto;background:#090E1A;border:1px solid ' + A + '88;border-radius:18px;padding:18px 20px;color:#F8FAFC;box-shadow:0 28px 80px rgba(0,0,0,0.92);box-sizing:border-box}',
      '.crp-pqr-box.compact{max-width:520px}',
      '.crp-pqr-tabs{display:flex;gap:6px;flex-wrap:wrap;margin:10px 0 14px 0;padding:4px;background:rgba(15,23,42,0.86);border:1px solid rgba(255,255,255,0.12);border-radius:12px}',
      '.crp-pqr-tab{appearance:none;border:1px solid transparent;background:transparent;color:#CBD5E1;font-size:12px;font-weight:800;padding:6px 12px;border-radius:9px;cursor:pointer;font-family:inherit;transition:all 0.14s}',
      '.crp-pqr-tab:hover{color:#FFFFFF;background:rgba(30,41,59,0.72)}',
      '.crp-pqr-tab.active{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      '.crp-pqr-btn{appearance:none;border:1px solid rgba(255,255,255,0.18);background:rgba(15,23,42,0.9);color:#E2E8F0;font-size:11.5px;font-weight:800;padding:6px 11px;border-radius:9px;cursor:pointer;font-family:inherit;display:inline-flex;align-items:center;gap:5px;text-decoration:none;white-space:nowrap;transition:all 0.14s}',
      '.crp-pqr-btn:hover{border-color:' + A + ';color:#FFFFFF;background:#1E293B}',
      '.crp-pqr-btn.primary{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      '.crp-pqr-btn.primary:hover{filter:brightness(1.08);color:#090E1A}',
      '.crp-pqr-btn.warn{border-color:rgba(248,113,113,0.45);color:#FCA5A5}',
      '.crp-pqr-btn.warn:hover{background:rgba(127,29,29,0.45);border-color:#F87171;color:#FFFFFF}',
      '.crp-pqr-stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(135px,1fr));gap:9px;margin-bottom:14px}',
      '.crp-pqr-stat{background:rgba(15,23,42,0.9);border:1px solid rgba(255,255,255,0.12);border-radius:12px;padding:10px 12px}',
      '.crp-pqr-stat-n{font-size:21px;font-weight:900;line-height:1.1;font-variant-numeric:tabular-nums}',
      '.crp-pqr-stat-l{font-size:10.5px;color:#94A3B8;font-weight:700;margin-top:3px;text-transform:uppercase;letter-spacing:0.04em}',
      '.crp-pqr-card{background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.12);border-radius:12px;padding:11px 13px;margin-bottom:9px}',
      '.crp-pqr-input{width:100%;padding:8px 10px;border-radius:9px;border:1px solid rgba(255,255,255,0.18);background:#050914;color:#F8FAFC;font-size:12.5px;font-family:inherit;outline:none;box-sizing:border-box}',
      '.crp-pqr-input:focus{border-color:' + A + '}',
      '.crp-pqr-qr-wrap{width:248px;height:248px;margin:0 auto;padding:10px;background:#FFFFFF;border-radius:16px;box-shadow:0 12px 36px rgba(0,0,0,0.55);box-sizing:border-box}',
      '.crp-pqr-grid2{display:grid;grid-template-columns:258px 1fr;gap:16px;align-items:start}',
      '@media(max-width:640px){.crp-pqr-grid2{grid-template-columns:1fr}}',
      '.crp-pqr-heat{display:grid;grid-template-columns:repeat(14,1fr);gap:4px;margin-top:7px}',
      '.crp-pqr-hcell{height:18px;border-radius:4px;background:rgba(148,163,184,0.14);border:1px solid rgba(255,255,255,0.06)}',
      '.crp-pqr-hcell.l1{background:rgba(56,189,248,0.38);border-color:rgba(56,189,248,0.55)}',
      '.crp-pqr-hcell.l2{background:rgba(56,189,248,0.72);border-color:#7DD3FC}',
      '.crp-pqr-hcell.l3{background:#10B981;border-color:#6EE7B7}',
      '.crp-pqr-badge{display:flex;align-items:center;gap:8px;padding:8px 10px;border-radius:10px;border:1px solid rgba(255,255,255,0.1);background:rgba(15,23,42,0.55);opacity:0.46}',
      '.crp-pqr-badge.on{opacity:1;border-color:rgba(16,185,129,0.5);background:rgba(6,78,59,0.22)}',
      '.crp-pqr-tag-pill{appearance:none;border:1px solid rgba(255,255,255,0.16);background:rgba(15,23,42,0.88);color:#CBD5E1;font-size:11px;font-weight:800;padding:4px 9px;border-radius:999px;cursor:pointer;font-family:inherit;transition:all 0.13s}',
      '.crp-pqr-tag-pill.active{background:' + A + ';color:#090E1A;border-color:' + A + '}',
      '#crp-pqr-toast{position:fixed;bottom:84px;left:50%;transform:translateX(-50%) translateY(12px);z-index:1000020;background:rgba(9,14,26,0.96);border:1px solid ' + A + ';color:#F8FAFC;font-family:' + FONT + ';font-size:12.5px;font-weight:800;padding:8px 15px;border-radius:999px;box-shadow:0 14px 36px rgba(0,0,0,0.72);opacity:0;pointer-events:none;transition:all 0.2s ease;white-space:nowrap;max-width:92vw;overflow:hidden;text-overflow:ellipsis}',
      '#crp-pqr-toast.show{opacity:1;transform:translateX(-50%) translateY(0)}',
      /* Clinical Journal Light Paper Theme Overrides */
      'html.crp-theme-journal .crp-pqr-box{background:#FFFFFF !important;border:1px solid #CBD5E1 !important;color:#132642 !important;box-shadow:0 24px 64px rgba(19,38,66,0.24) !important}',
      'html.crp-theme-journal .crp-pqr-tabs{background:#F1F5F9 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-tab{color:#475569 !important}',
      'html.crp-theme-journal .crp-pqr-tab.active{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}',
      'html.crp-theme-journal .crp-pqr-stat,html.crp-theme-journal .crp-pqr-card{background:#FAFBFD !important;border-color:#D8E0EA !important;color:#1F2937 !important}',
      'html.crp-theme-journal .crp-pqr-btn{background:#FFFFFF !important;color:#132642 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-btn.primary{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}',
      'html.crp-theme-journal .crp-pqr-input{background:#FFFFFF !important;color:#0F172A !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-badge{background:#F8FAFC !important;border-color:#E2E8F0 !important;color:#334155 !important}',
      'html.crp-theme-journal .crp-pqr-badge.on{background:#ECFDF5 !important;border-color:#6EE7B7 !important;color:#065F46 !important}',
      'html.crp-theme-journal .crp-pqr-tag-pill{background:#F8FAFC !important;color:#334155 !important;border-color:#CBD5E1 !important}',
      'html.crp-theme-journal .crp-pqr-tag-pill.active{background:#132642 !important;color:#FFFFFF !important;border-color:#132642 !important}',
      'html.crp-theme-journal #crp-pqr-toast{background:#132642 !important;color:#FFFFFF !important;border-color:#1D4E89 !important}'
    ].join('\n');
    document.head.appendChild(st);
  }

  var toastTimer = null;
  function showToast(msg) {
    injectStyles();
    var el = document.getElementById('crp-pqr-toast');
    if (!el) {
      el = document.createElement('div');
      el.id = 'crp-pqr-toast';
      el.setAttribute('role', 'status');
      el.setAttribute('aria-live', 'polite');
      document.body.appendChild(el);
    }
    el.textContent = String(msg || '');
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.classList.remove('show'); }, 2600);
  }

  function downloadBlob(filename, content, mime) {
    var blob = new Blob([content], { type: mime || 'text/plain;charset=utf-8' });
    var a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    setTimeout(function () { URL.revokeObjectURL(a.href); a.remove(); }, 400);
  }

  function copyText(txt, btn) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(txt).catch(function () {});
    }
    if (btn) {
      var orig = btn.innerHTML;
      btn.innerHTML = '&#10003; Copied!';
      setTimeout(function () { btn.innerHTML = orig; }, 1600);
    } else {
      showToast('Copied to clipboard');
    }
  }

  function resolveBaseHubUrl() {
    var B = window.__crpBridge;
    if (B && B.cfg && B.cfg.url && location.hostname.indexOf('github.io') === -1 && location.hostname !== 'localhost' && location.hostname !== '127.0.0.1') {
      return B.cfg.url.replace(/\/+$/, '') + '/';
    }
    return (location.origin + location.pathname).replace(/index\.html$/, '').replace(/\/+$/, '') + '/';
  }

  // Build compact base64url transfer hash (#crp_pb=...) fitting cleanly in a scannable QR code
  function buildCompactTransferHash(maxBm) {
    var stats = getPassportStats();
    var limit = maxBm || 6;
    var bms = stats.bookmarks.slice(0, limit).map(function (b) {
      return [
        b.driveId || '',
        b.sec || 0,
        String(b.epTitle || '').slice(0, 48),
        String(b.note || b.text || '').slice(0, 72),
        b.tag || 'Key Concept',
        b.hub || ''
      ];
    });
    var payload = { v: 1, d: stats.doneIds.slice(0, 28), b: bms };
    return b64uEncode(JSON.stringify(payload));
  }

  // ========================================================================
  // 5. QUICK BOOKMARK CAPTURE MODAL & INSTANT SAVE
  // ========================================================================
  function saveInstantBookmark(opts) {
    var saved = addBookmark(opts || {});
    var label = saved.kind === 'glossary'
      ? ('🔖 Saved "' + saved.term + '" to Learning Passport')
      : ('🔖 Bookmarked @ ' + fmtTime(saved.sec) + ' in Learning Passport');
    showToast(label);
    return saved;
  }

  function openQuickBookmark(opts) {
    opts = opts || {};
    injectStyles(opts.accent);
    var modal = document.getElementById('crp-bm-modal');
    if (!modal) {
      modal = document.createElement('div');
      modal.id = 'crp-bm-modal';
      modal.className = 'crp-pqr-backdrop';
      modal.setAttribute('role', 'dialog');
      modal.setAttribute('aria-modal', 'true');
      modal.innerHTML = '<div class="crp-pqr-box compact" id="crp-bm-box"></div>';
      document.body.appendChild(modal);
      modal.addEventListener('click', function (ev) { if (ev.target === modal) modal.classList.remove('open'); });
    }
    var box = document.getElementById('crp-bm-box');
    var sec = Math.max(0, Math.floor(Number(opts.sec) || 0));
    var selectedTag = opts.tag || (opts.kind === 'glossary' ? 'Glossary' : 'Key Concept');
    var tagNames = ['Key Concept', 'Exam / Quiz', 'Paper / Citation', 'Revisit'];
    if (opts.kind === 'glossary') tagNames.unshift('Glossary');

    box.innerHTML =
      '<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:10px;">' +
        '<div>' +
          '<div style="font-size:10px;font-weight:900;color:#FDE68A;text-transform:uppercase;letter-spacing:0.08em;">Personal Learning Passport &bull; Timestamped Bookmark</div>' +
          '<h3 style="margin:2px 0 0 0;font-size:16.5px;font-weight:900;">&#128278; Save Study Moment @ ' + esc(fmtTime(sec)) + '</h3>' +
        '</div>' +
        '<button type="button" id="crp-bm-close" class="crp-pqr-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
      '</div>' +
      '<div style="font-size:12px;font-weight:800;margin-bottom:8px;opacity:0.9;">' + esc(opts.epTitle || opts.title || 'Current Episode') + '</div>' +
      (opts.text ? ('<div class="crp-pqr-card" style="font-size:11.8px;line-height:1.48;margin-bottom:10px;border-left:3px solid #FBBF24;">' +
        (opts.speaker ? ('<strong style="color:#FDE68A;">' + esc(opts.speaker) + ':</strong> ') : '') +
        '&ldquo;' + esc(String(opts.text).slice(0, 260)) + (String(opts.text).length > 260 ? '…' : '') + '&rdquo;</div>') : '') +
      '<div style="font-size:11px;font-weight:800;opacity:0.78;margin-bottom:5px;">Tag</div>' +
      '<div id="crp-bm-tags" style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:10px;">' +
        tagNames.map(function (t) {
          var ts = TAG_STYLES[t];
          return '<button type="button" class="crp-pqr-tag-pill' + (t === selectedTag ? ' active' : '') + '" data-bm-tag="' + esc(t) + '">' + ts.icon + ' ' + esc(t) + '</button>';
        }).join('') +
      '</div>' +
      '<div style="font-size:11px;font-weight:800;opacity:0.78;margin-bottom:5px;">Personal Study Note (optional — press Enter to save)</div>' +
      '<textarea id="crp-bm-note" rows="3" class="crp-pqr-input" placeholder="e.g. Compare this with Hodgkin-Huxley gating or review before exam...">' + esc(opts.note || '') + '</textarea>' +
      '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-top:12px;flex-wrap:wrap;">' +
        '<button type="button" id="crp-bm-open-pp" class="crp-pqr-btn">&#128706; View All Bookmarks</button>' +
        '<div style="display:flex;gap:7px;">' +
          '<button type="button" id="crp-bm-cancel" class="crp-pqr-btn">Cancel</button>' +
          '<button type="button" id="crp-bm-save" class="crp-pqr-btn primary">&#128278; Save Bookmark</button>' +
        '</div>' +
      '</div>';

    var noteEl = document.getElementById('crp-bm-note');
    box.querySelectorAll('[data-bm-tag]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        selectedTag = btn.getAttribute('data-bm-tag');
        box.querySelectorAll('[data-bm-tag]').forEach(function (b) {
          b.classList.toggle('active', b.getAttribute('data-bm-tag') === selectedTag);
        });
      });
    });
    function doSave() {
      var saved = addBookmark({
        kind: opts.kind || 'moment',
        driveId: opts.driveId || '',
        hub: opts.hub || '',
        hubTitle: opts.hubTitle || '',
        epTitle: opts.epTitle || opts.title || '',
        sec: sec,
        speaker: opts.speaker || '',
        text: opts.text || '',
        note: noteEl ? noteEl.value : '',
        tag: selectedTag,
        term: opts.term || '',
        url: opts.url || ''
      });
      modal.classList.remove('open');
      showToast('🔖 Saved @ ' + fmtTime(saved.sec) + ' (' + saved.tag + ')');
      if (typeof opts.onSaved === 'function') opts.onSaved(saved);
    }
    document.getElementById('crp-bm-save').addEventListener('click', doSave);
    document.getElementById('crp-bm-close').addEventListener('click', function () { modal.classList.remove('open'); });
    document.getElementById('crp-bm-cancel').addEventListener('click', function () { modal.classList.remove('open'); });
    document.getElementById('crp-bm-open-pp').addEventListener('click', function () {
      modal.classList.remove('open');
      openPassport({ tab: 'bookmarks' });
    });
    if (noteEl) {
      noteEl.addEventListener('keydown', function (ev) {
        if (ev.key === 'Enter' && !ev.shiftKey) { ev.preventDefault(); doSave(); }
      });
    }
    modal.classList.add('open');
    setTimeout(function () { if (noteEl) noteEl.focus(); }, 60);
  }

  // ========================================================================
  // 6. "LISTEN ON PHONE" INSTANT QR HANDOFF MODAL
  // ========================================================================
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
      modal.innerHTML = '<div class="crp-pqr-box" id="crp-qr-box" style="max-width:680px;"></div>';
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

    var state = {
      tab: opts.tab || 'resume', // 'resume' | 'rss' | 'passport'
      includeTime: curSec >= 3,
      openTr: !!opts.openTr,
      includeSync: false,
      rssMode: 'hub', // 'hub' | 'master'
      bmLimit: 6
    };

    function computeTarget() {
      if (state.tab === 'rss') {
        var feedUrl = (state.rssMode === 'master') ? rssMaster : rssHub;
        return {
          url: feedUrl,
          title: state.rssMode === 'master' ? 'Master Network RSS Feed' : (hubTitle + ' RSS'),
          subtitle: 'Scan to open RSS feed URL on phone (Apple Podcasts / Overcast / Pocket Casts)'
        };
      }
      if (state.tab === 'passport') {
        var baseP = opts.baseUrl || resolveBaseHubUrl();
        var hashTok = buildCompactTransferHash(state.bmLimit);
        var urlP = baseP + '#crp_pb=' + hashTok;
        return {
          url: urlP,
          title: 'Learning Passport Transfer',
          subtitle: 'Scan on phone to merge your listened history & recent bookmarks instantly'
        };
      }
      // Resume / Deep Link tab
      var u = opts.url || '';
      if (!u) {
        var baseU = opts.baseUrl || resolveBaseHubUrl();
        if (driveId) {
          u = baseU + '?ep=' + encodeURIComponent(driveId);
          if (state.includeTime && curSec > 0) u += '&t=' + curSec;
          if (state.openTr) u += '&tr=1';
        } else {
          u = location.href.split('#')[0];
        }
      } else if (driveId && !state.includeTime) {
        u = u.replace(/([?&])t=\d+&?/, '$1').replace(/[?&]$/, '');
      }
      if (state.includeSync) {
        var miniHash = buildCompactTransferHash(3);
        u += (u.indexOf('#') === -1 ? '#' : '&') + 'crp_pb=' + miniHash;
      }
      return {
        url: u,
        title: epTitle,
        subtitle: (driveId && state.includeTime && curSec > 0)
          ? ('Scan to resume right at ' + fmtTime(curSec) + ' on your phone')
          : 'Point your phone camera here to open immediately'
      };
    }

    function render() {
      var target = computeTarget();
      var qr = null;
      var qrErr = '';
      try {
        qr = encodeQR(target.url, target.url.length > 260 ? 'L' : 'M');
      } catch (e) {
        qrErr = e.message || 'URL too long for QR code';
      }
      var isPlaying = !!(audioEl && !audioEl.paused && !audioEl.ended);

      box.innerHTML =
        '<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;">' +
          '<div>' +
            '<div style="font-size:10px;font-weight:900;color:' + A + ';text-transform:uppercase;letter-spacing:0.08em;">Zero-Server Instant Mobile Handoff</div>' +
            '<h3 style="margin:2px 0 0 0;font-size:18px;font-weight:900;">&#128241; Listen on Phone &amp; Slide QR</h3>' +
          '</div>' +
          '<button type="button" id="crp-qr-close" class="crp-pqr-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
        '</div>' +
        '<div class="crp-pqr-tabs">' +
          '<button type="button" class="crp-pqr-tab' + (state.tab === 'resume' ? ' active' : '') + '" data-qr-tab="resume">&#127911; ' + (driveId ? 'Resume Episode' : 'Open This Page') + '</button>' +
          '<button type="button" class="crp-pqr-tab' + (state.tab === 'rss' ? ' active' : '') + '" data-qr-tab="rss">&#128225; Podcast App RSS</button>' +
          '<button type="button" class="crp-pqr-tab' + (state.tab === 'passport' ? ' active' : '') + '" data-qr-tab="passport">&#128706; Transfer Passport</button>' +
        '</div>' +
        '<div class="crp-pqr-grid2">' +
          '<div>' +
            '<div class="crp-pqr-qr-wrap">' +
              (qr ? renderQRSvg(qr) : ('<div style="color:#DC2626;font-size:12px;font-weight:700;padding:18px;text-align:center;">' + esc(qrErr) + '</div>')) +
            '</div>' +
            (qr ? ('<div style="text-align:center;font-size:10.5px;opacity:0.68;margin-top:6px;">ISO QR v' + qr.version + ' (' + qr.size + '&times;' + qr.size + ', ECC ' + qr.ec + ', ' + qr.bytes + ' B &bull; offline generated)</div>') : '') +
          '</div>' +
          '<div style="min-width:0;">' +
            '<div style="font-size:14px;font-weight:900;line-height:1.32;margin-bottom:5px;">' + esc(target.title) + '</div>' +
            '<div style="font-size:12px;opacity:0.82;line-height:1.45;margin-bottom:10px;">' + esc(target.subtitle) + '</div>' +

            (state.tab === 'resume' ? (
              '<div class="crp-pqr-card" style="padding:9px 11px;">' +
                (driveId ? (
                  '<label style="display:flex;align-items:center;gap:7px;font-size:12px;font-weight:700;cursor:pointer;margin-bottom:6px;">' +
                    '<input type="checkbox" id="crp-qr-time" ' + (state.includeTime ? 'checked' : '') + ' ' + (curSec < 1 ? 'disabled' : '') + '> Resume at exact timestamp (' + esc(fmtTime(curSec)) + ')' +
                  '</label>' +
                  '<label style="display:flex;align-items:center;gap:7px;font-size:12px;font-weight:700;cursor:pointer;margin-bottom:6px;">' +
                    '<input type="checkbox" id="crp-qr-tr" ' + (state.openTr ? 'checked' : '') + '> Auto-open Synced Transcript on phone' +
                  '</label>'
                ) : '') +
                '<label style="display:flex;align-items:center;gap:7px;font-size:12px;font-weight:700;cursor:pointer;">' +
                  '<input type="checkbox" id="crp-qr-sync" ' + (state.includeSync ? 'checked' : '') + '> Carry my Learning Passport progress too' +
                '</label>' +
              '</div>' +
              (audioEl && driveId ? (
                '<div style="margin-bottom:10px;">' +
                  '<button type="button" id="crp-qr-pause" class="crp-pqr-btn' + (isPlaying ? ' primary' : '') + '" style="width:100%;justify-content:center;">' +
                    (isPlaying ? '&#9208; Pause Desktop Audio Before Walking Away' : '&#10003; Desktop Audio Paused — Ready to Scan') +
                  '</button>' +
                '</div>'
              ) : '')
            ) : '') +

            (state.tab === 'rss' ? (
              '<div class="crp-pqr-card" style="padding:9px 11px;">' +
                '<div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px;">' +
                  '<button type="button" class="crp-pqr-tag-pill' + (state.rssMode === 'hub' ? ' active' : '') + '" data-rss-mode="hub">This Hub Feed</button>' +
                  '<button type="button" class="crp-pqr-tag-pill' + (state.rssMode === 'master' ? ' active' : '') + '" data-rss-mode="master">Master Network Feed</button>' +
                '</div>' +
                '<div style="font-size:11.5px;opacity:0.84;line-height:1.45;">Scan with your phone camera, copy the RSS link, and paste into <strong>Apple Podcasts</strong>, <strong>Overcast</strong>, or <strong>Pocket Casts</strong> for offline commuting.</div>' +
              '</div>'
            ) : '') +

            (state.tab === 'passport' ? (
              '<div class="crp-pqr-card" style="padding:9px 11px;">' +
                '<div style="font-size:11.8px;line-height:1.45;margin-bottom:7px;">Packs your completed episodes + up to <strong>' + state.bmLimit + ' recent bookmarks</strong> directly inside this QR code (no account or server needed).</div>' +
                '<div style="display:flex;gap:6px;flex-wrap:wrap;">' +
                  [3, 6, 10].map(function (lim) {
                    return '<button type="button" class="crp-pqr-tag-pill' + (state.bmLimit === lim ? ' active' : '') + '" data-bm-lim="' + lim + '">' + lim + ' Bookmarks</button>';
                  }).join('') +
                '</div>' +
              '</div>'
            ) : '') +

            '<input type="text" readonly class="crp-pqr-input" value="' + esc(target.url) + '" onclick="this.select()" style="font-family:monospace;font-size:10.8px;margin-bottom:9px;">' +
            '<div style="display:flex;gap:7px;flex-wrap:wrap;">' +
              '<button type="button" id="crp-qr-copy" class="crp-pqr-btn primary">&#128203; Copy Link</button>' +
              (qr ? '<button type="button" id="crp-qr-dl" class="crp-pqr-btn">&#11015; Save Slide QR PNG</button>' : '') +
            '</div>' +
          '</div>' +
        '</div>';

      document.getElementById('crp-qr-close').addEventListener('click', function () { modal.classList.remove('open'); });
      box.querySelectorAll('[data-qr-tab]').forEach(function (tb) {
        tb.addEventListener('click', function () { state.tab = tb.getAttribute('data-qr-tab'); render(); });
      });
      var timeCb = document.getElementById('crp-qr-time');
      if (timeCb) timeCb.addEventListener('change', function () { state.includeTime = timeCb.checked; render(); });
      var trCb = document.getElementById('crp-qr-tr');
      if (trCb) trCb.addEventListener('change', function () { state.openTr = trCb.checked; render(); });
      var syncCb = document.getElementById('crp-qr-sync');
      if (syncCb) syncCb.addEventListener('change', function () { state.includeSync = syncCb.checked; render(); });
      var pauseBtn = document.getElementById('crp-qr-pause');
      if (pauseBtn && audioEl) {
        pauseBtn.addEventListener('click', function () {
          if (!audioEl.paused) audioEl.pause();
          render();
        });
      }
      box.querySelectorAll('[data-rss-mode]').forEach(function (rb) {
        rb.addEventListener('click', function () { state.rssMode = rb.getAttribute('data-rss-mode'); render(); });
      });
      box.querySelectorAll('[data-bm-lim]').forEach(function (lb) {
        lb.addEventListener('click', function () { state.bmLimit = parseInt(lb.getAttribute('data-bm-lim'), 10) || 6; render(); });
      });
      var copyBtn = document.getElementById('crp-qr-copy');
      if (copyBtn) copyBtn.addEventListener('click', function () { copyText(target.url, copyBtn); });
      var dlBtn = document.getElementById('crp-qr-dl');
      if (dlBtn && qr) {
        dlBtn.addEventListener('click', function () {
          var dataUrl = renderQRSlidePng(qr, {
            accent: A,
            hubLabel: hubTitle,
            title: target.title,
            subtitle: target.subtitle,
            url: target.url
          });
          var a = document.createElement('a');
          a.href = dataUrl;
          a.download = 'deep-dive-qr-' + (driveId || state.tab) + '.png';
          document.body.appendChild(a);
          a.click();
          setTimeout(function () { a.remove(); }, 200);
          showToast('Saved Slide QR PNG (880x1040)');
        });
      }
    }

    render();
    modal.classList.add('open');
  }

  // ========================================================================
  // 7. PERSONAL LEARNING PASSPORT & NOTEBOOK MODAL
  // ========================================================================
  function openPrintableStudyLog(stats) {
    var name = stats.meta.learnerName || 'Independent Learner';
    var dateStr = new Date().toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric' });
    var B = window.__crpBridge;
    var doneItems = stats.doneIds.slice(0, 60).map(function (id) {
      var m = (B && B.epMetaById && B.epMetaById[id]) ? B.epMetaById[id].ep : null;
      return m ? m.label : ('Episode ID: ' + id);
    });
    var bmHtml = stats.bookmarks.slice(0, 40).map(function (b) {
      return '<li style="margin-bottom:7px;"><strong>' + esc(b.kind === 'glossary' ? b.term : (b.epTitle + ' [' + fmtTime(b.sec) + ']')) + '</strong> <em>(' + esc(b.tag) + ')</em>' +
        (b.text ? ('<br/><span style="font-size:9.5pt;color:#334155;">&ldquo;' + esc(b.text.slice(0, 220)) + '&rdquo;</span>') : '') +
        (b.note ? ('<br/><span style="font-size:9.5pt;color:#0F172A;"><strong>Note:</strong> ' + esc(b.note) + '</span>') : '') + '</li>';
    }).join('');

    var docHtml = '<!DOCTYPE html><html><head><meta charset="utf-8"><title>Deep Dive Study Log</title>' +
      '<style>@page{margin:0.55in}body{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;color:#0F172A;max-width:760px;margin:0 auto;padding:18px;line-height:1.45}' +
      'h1{margin:4px 0 4px 0;font-size:20pt;color:#0F172A}h2{font-size:12pt;border-bottom:1.5px solid #CBD5E1;padding-bottom:3px;margin:16px 0 8px 0;color:#132642;text-transform:uppercase;letter-spacing:0.05em}' +
      '.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin:12px 0}.card{border:1px solid #CBD5E1;border-radius:8px;padding:8px 10px;background:#F8FAFC}.n{font-size:16pt;font-weight:900;color:#132642}.l{font-size:8.5pt;color:#475569;text-transform:uppercase}' +
      '@media print{.noprint{display:none}}</style></head><body>' +
      '<div class="noprint" style="margin-bottom:12px;text-align:right;"><button onclick="window.print()" style="padding:7px 14px;font-weight:800;border-radius:7px;border:1px solid #132642;background:#132642;color:#FFF;cursor:pointer;">Print / Save as PDF</button></div>' +
      '<div style="font-size:9pt;font-weight:800;color:#1D4E89;text-transform:uppercase;letter-spacing:0.08em;">Deep Dive Science Podcast Network &bull; Independent Study Record</div>' +
      '<h1>Personal Learning Passport</h1>' +
      '<div style="font-size:10pt;color:#475569;">Learner: <strong>' + esc(name) + '</strong> &bull; Generated: ' + esc(dateStr) + ' &bull; Network: https://yorekms.github.io/deep-dive-podcasts/</div>' +
      '<div class="grid">' +
        '<div class="card"><div class="n">' + stats.doneCount + '</div><div class="l">Episodes Completed</div></div>' +
        '<div class="card"><div class="n">' + stats.estHours.toFixed(1) + ' h</div><div class="l">Est. Study Hours</div></div>' +
        '<div class="card"><div class="n">' + stats.bookmarkCount + '</div><div class="l">Study Bookmarks</div></div>' +
        '<div class="card"><div class="n">' + stats.mathMastered + '</div><div class="l">Worked Math Mastered</div></div>' +
      '</div>' +
      (bmHtml ? ('<h2>Annotated Study Moments &amp; Vocabulary (' + stats.bookmarkCount + ')</h2><ol style="font-size:10pt;">' + bmHtml + '</ol>') : '') +
      (doneItems.length ? ('<h2>Completed Episodes (' + stats.doneCount + ')</h2><ul style="font-size:9.5pt;columns:2;column-gap:18px;">' + doneItems.map(function (t) { return '<li>' + esc(t) + '</li>'; }).join('') + '</ul>') : '') +
      '</body></html>';
    var w = window.open('', '_blank', 'width=860,height=780');
    if (w) { w.document.open(); w.document.write(docHtml); w.document.close(); }
    else showToast('Allow popups to open the Printable Study Log');
  }

  function exportBookmarksMarkdown(bookmarks) {
    var lines = [
      '# Deep Dive Podcast Network — Study Notebook',
      '',
      '_Exported ' + new Date().toISOString().slice(0, 10) + ' • ' + bookmarks.length + ' saved study moments_',
      ''
    ];
    bookmarks.forEach(function (b) {
      var head = b.kind === 'glossary'
        ? ('## 📖 ' + (b.term || b.epTitle))
        : ('## 🔖 ' + b.epTitle + ' (`' + fmtTime(b.sec) + '`)');
      lines.push(head);
      lines.push('- **Hub:** ' + (b.hubTitle || b.hub || 'Deep Dive Network') + '  |  **Tag:** `' + (b.tag || 'Key Concept') + '`');
      if (b.url) lines.push('- **Direct Link:** ' + b.url);
      if (b.text) lines.push('> ' + (b.speaker ? ('**' + b.speaker + ':** ') : '') + b.text);
      if (b.note) lines.push('\n**My Note:** ' + b.note);
      lines.push('');
    });
    downloadBlob('deep-dive-study-notes-' + todayStr(0) + '.md', lines.join('\n'), 'text/markdown;charset=utf-8');
    showToast('Exported ' + bookmarks.length + ' bookmarks to Markdown (.md)');
  }

  function exportBookmarksAnki(bookmarks) {
    var rows = ['#separator:tab', '#html:true', '#tags column:3'];
    var clean = function (s) { return String(s || '').replace(/\t/g, ' ').replace(/\r?\n/g, '<br>').trim(); };
    bookmarks.forEach(function (b) {
      var front, back;
      if (b.kind === 'glossary') {
        front = '<b>Define:</b> ' + esc(b.term || b.epTitle);
        back = esc(b.text || '') + (b.note ? ('<br><br><b>My Note:</b> ' + esc(b.note)) : '');
      } else {
        front = '<b>' + esc(b.epTitle) + '</b> <small>[' + esc(fmtTime(b.sec)) + ']</small>' + (b.note ? ('<br>' + esc(b.note)) : '<br><i>Recall the key insight from this timestamp:</i>');
        back = (b.text ? ('&ldquo;' + esc(b.text) + '&rdquo;') : esc(b.note || b.epTitle)) +
          (b.url ? ('<br><small><a href="' + esc(b.url) + '">Hear @ ' + esc(fmtTime(b.sec)) + '</a></small>') : '');
      }
      var tag = 'deep-dive passport ' + String(b.tag || 'bookmark').toLowerCase().replace(/[^a-z0-9]+/g, '_');
      rows.push(clean(front) + '\t' + clean(back) + '\t' + tag);
    });
    downloadBlob('deep-dive-bookmarks-anki-' + todayStr(0) + '.tsv', rows.join('\n') + '\n', 'text/tab-separated-values;charset=utf-8');
    showToast('Exported ' + bookmarks.length + ' cards to Anki (.tsv)');
  }

  function openPassport(opts) {
    opts = opts || {};
    var B = window.__crpBridge;
    var A = opts.accent || (B && B.accent) || '#38BDF8';
    injectStyles(A);

    var modal = document.getElementById('crp-passport-modal');
    if (!modal) {
      modal = document.createElement('div');
      modal.id = 'crp-passport-modal';
      modal.className = 'crp-pqr-backdrop';
      modal.setAttribute('role', 'dialog');
      modal.setAttribute('aria-modal', 'true');
      modal.innerHTML = '<div class="crp-pqr-box" id="crp-passport-box"></div>';
      document.body.appendChild(modal);
      modal.addEventListener('click', function (ev) { if (ev.target === modal) modal.classList.remove('open'); });
    }

    var box = document.getElementById('crp-passport-box');
    var st = {
      tab: opts.tab || 'overview', // 'overview' | 'bookmarks' | 'sync'
      tagFilter: 'ALL',
      hubOnly: false,
      search: ''
    };

    function render() {
      var stats = getPassportStats();
      var curHub = (B && B.HUB) || '';
      var filteredBm = stats.bookmarks.filter(function (b) {
        if (st.tagFilter !== 'ALL' && b.tag !== st.tagFilter) return false;
        if (st.hubOnly && curHub && b.hub && b.hub !== curHub) return false;
        if (st.search) {
          var q = st.search.toLowerCase();
          var hay = ((b.epTitle || '') + ' ' + (b.term || '') + ' ' + (b.text || '') + ' ' + (b.note || '') + ' ' + (b.hubTitle || '')).toLowerCase();
          if (hay.indexOf(q) === -1) return false;
        }
        return true;
      });

      var bodyHtml = '';
      if (st.tab === 'overview') {
        // In-progress episodes resolvable on this hub
        var resumeRows = stats.inProgress.slice(0, 6).map(function (p) {
          var epRec = (B && B.epMetaById) ? B.epMetaById[p.id] : null;
          var label = (epRec && epRec.ep && epRec.ep.label) ? epRec.ep.label : ('Saved Episode (' + p.id.slice(0, 10) + '…)');
          var canPlayHere = !!(epRec && B && typeof B.playEpisode === 'function');
          return '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;padding:7px 9px;border-radius:9px;background:rgba(5,9,20,0.45);border:1px solid rgba(255,255,255,0.08);margin-top:6px;flex-wrap:wrap;">' +
            '<div style="min-width:0;flex:1;"><div style="font-size:12px;font-weight:800;">' + esc(label) + '</div>' +
            '<div style="font-size:10.5px;opacity:0.72;">Paused at ' + esc(fmtTime(p.sec)) + '</div></div>' +
            '<div style="display:flex;gap:5px;">' +
              (canPlayHere ? ('<button type="button" class="crp-pqr-btn primary" data-pp-resume="' + esc(p.id) + '" data-pp-sec="' + p.sec + '">&#9654; ' + esc(fmtTime(p.sec)) + '</button>') : '') +
              '<button type="button" class="crp-pqr-btn" data-pp-qr="' + esc(p.id) + '" data-pp-sec="' + p.sec + '" data-pp-title="' + esc(label) + '">&#128241; QR</button>' +
            '</div>' +
          '</div>';
        }).join('');

        bodyHtml =
          '<div class="crp-pqr-stats">' +
            '<div class="crp-pqr-stat"><div class="crp-pqr-stat-n" style="color:#34D399;">' + stats.doneCount + '</div><div class="crp-pqr-stat-l">Listened Episodes' + (stats.hubTotalEps ? (' (' + stats.hubDoneCount + ' here)') : '') + '</div></div>' +
            '<div class="crp-pqr-stat"><div class="crp-pqr-stat-n" style="color:' + A + ';">' + stats.estHours.toFixed(1) + 'h</div><div class="crp-pqr-stat-l">Est. Study Time</div></div>' +
            '<div class="crp-pqr-stat"><div class="crp-pqr-stat-n" style="color:#FBBF24;">' + stats.bookmarkCount + '</div><div class="crp-pqr-stat-l">Saved Bookmarks</div></div>' +
            '<div class="crp-pqr-stat"><div class="crp-pqr-stat-n" style="color:#C084FC;">' + stats.streak + 'd</div><div class="crp-pqr-stat-l">Study Streak &bull; ' + stats.mathMastered + ' Math</div></div>' +
          '</div>' +
          '<div class="crp-pqr-card">' +
            '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;">' +
              '<div style="font-size:11.5px;font-weight:900;text-transform:uppercase;letter-spacing:0.06em;opacity:0.82;">14-Day Study Activity</div>' +
              '<div style="font-size:11px;opacity:0.74;">Tracked privately in your browser &bull; Zero login</div>' +
            '</div>' +
            '<div class="crp-pqr-heat">' +
              stats.last14.map(function (d) {
                var cls = d.count >= 4 ? 'l3' : (d.count >= 2 ? 'l2' : (d.count >= 1 ? 'l1' : ''));
                return '<div class="crp-pqr-hcell ' + cls + '" title="' + esc(d.date + ': ' + d.count + ' study actions') + '"></div>';
              }).join('') +
            '</div>' +
          '</div>' +
          (resumeRows ? (
            '<div class="crp-pqr-card">' +
              '<div style="font-size:11.5px;font-weight:900;text-transform:uppercase;letter-spacing:0.06em;color:#7DD3FC;">&#9654; Continue Listening</div>' +
              resumeRows +
            '</div>'
          ) : '') +
          '<div class="crp-pqr-card">' +
            '<div style="font-size:11.5px;font-weight:900;text-transform:uppercase;letter-spacing:0.06em;opacity:0.82;margin-bottom:8px;">Science Milestones</div>' +
            '<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:7px;">' +
              stats.badges.map(function (bg) {
                return '<div class="crp-pqr-badge' + (bg.unlocked ? ' on' : '') + '">' +
                  '<span style="font-size:19px;">' + bg.icon + '</span>' +
                  '<div><div style="font-size:11.8px;font-weight:900;">' + esc(bg.title) + (bg.unlocked ? ' &#10003;' : '') + '</div>' +
                  '<div style="font-size:10.3px;opacity:0.75;">' + esc(bg.desc) + '</div></div>' +
                '</div>';
              }).join('') +
            '</div>' +
          '</div>' +
          '<div style="display:flex;gap:7px;flex-wrap:wrap;justify-content:space-between;align-items:center;">' +
            '<div style="display:flex;gap:7px;flex-wrap:wrap;">' +
              '<button type="button" id="crp-pp-print" class="crp-pqr-btn">&#128424;&#65039; Print Study Log / PDF</button>' +
              '<button type="button" id="crp-pp-qr-sync" class="crp-pqr-btn primary">&#128241; Sync to Phone via QR</button>' +
            '</div>' +
            '<button type="button" id="crp-pp-go-bm" class="crp-pqr-btn">&#128278; Open Bookmarks (' + stats.bookmarkCount + ') &rarr;</button>' +
          '</div>';
      } else if (st.tab === 'bookmarks') {
        var tags = ['ALL', 'Key Concept', 'Exam / Quiz', 'Paper / Citation', 'Revisit', 'Glossary'];
        bodyHtml =
          '<div style="display:flex;gap:7px;flex-wrap:wrap;align-items:center;margin-bottom:9px;">' +
            '<input type="search" id="crp-pp-bm-q" class="crp-pqr-input" style="flex:1;min-width:190px;" placeholder="Filter bookmarks, quotes, notes, or glossary terms…" value="' + esc(st.search) + '">' +
            (curHub ? ('<button type="button" id="crp-pp-hub-only" class="crp-pqr-tag-pill' + (st.hubOnly ? ' active' : '') + '">This Hub Only</button>') : '') +
            '<button type="button" id="crp-pp-exp-md" class="crp-pqr-btn" ' + (filteredBm.length ? '' : 'disabled') + '>&#128221; Markdown (.md)</button>' +
            '<button type="button" id="crp-pp-exp-anki" class="crp-pqr-btn" ' + (filteredBm.length ? '' : 'disabled') + '>&#127183; Anki (.tsv)</button>' +
          '</div>' +
          '<div style="display:flex;gap:5px;flex-wrap:wrap;margin-bottom:11px;">' +
            tags.map(function (t) {
              var lbl = t === 'ALL' ? ('All (' + stats.bookmarkCount + ')') : ((TAG_STYLES[t].icon + ' ') + t);
              return '<button type="button" class="crp-pqr-tag-pill' + (st.tagFilter === t ? ' active' : '') + '" data-pp-tag="' + esc(t) + '">' + esc(lbl) + '</button>';
            }).join('') +
          '</div>' +
          (filteredBm.length ? filteredBm.map(function (b) {
            var ts = TAG_STYLES[b.tag] || TAG_STYLES['Key Concept'];
            var canPlayLocal = !!(b.driveId && B && B.epMetaById && B.epMetaById[b.driveId]);
            var deepUrl = b.url || (b.driveId ? (resolveBaseHubUrl() + '?ep=' + encodeURIComponent(b.driveId) + (b.sec ? '&t=' + b.sec : '') + '&tr=1') : '');
            return '<div class="crp-pqr-card" data-bm-card="' + esc(b.id) + '">' +
              '<div style="display:flex;align-items:flex-start;justify-content:space-between;gap:8px;flex-wrap:wrap;margin-bottom:5px;">' +
                '<div style="min-width:0;flex:1;">' +
                  '<div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap;margin-bottom:3px;">' +
                    '<span style="font-size:10px;font-weight:900;padding:2px 8px;border-radius:999px;background:' + ts.bg + ';border:1px solid ' + ts.bd + ';color:' + ts.fg + ';">' + ts.icon + ' ' + esc(b.tag) + '</span>' +
                    '<span style="font-size:10.5px;opacity:0.72;font-weight:700;">' + esc(b.hubTitle || b.hub || 'Deep Dive') + '</span>' +
                  '</div>' +
                  '<div style="font-size:13px;font-weight:900;line-height:1.3;">' + esc(b.kind === 'glossary' ? b.term : b.epTitle) + '</div>' +
                '</div>' +
                '<div style="display:flex;gap:5px;flex-wrap:wrap;align-items:center;">' +
                  (b.kind !== 'glossary' ? (
                    canPlayLocal
                      ? ('<button type="button" class="crp-pqr-btn primary" data-bm-jump="' + esc(b.id) + '">&#9654; ' + esc(fmtTime(b.sec)) + '</button>')
                      : (deepUrl ? ('<a href="' + esc(deepUrl) + '" target="_blank" rel="noopener" data-no-player="true" class="crp-pqr-btn primary">&#9654; ' + esc(fmtTime(b.sec)) + ' &#8599;</a>') : '')
                  ) : (deepUrl ? ('<a href="' + esc(deepUrl) + '" target="_blank" rel="noopener" data-no-player="true" class="crp-pqr-btn">&#128214; Lexicon &#8599;</a>') : '')) +
                  '<button type="button" class="crp-pqr-btn" data-bm-card-png="' + esc(b.id) + '" title="Create 1200x675 Shareable Quote/Definition Card PNG">&#128444;&#65039;</button>' +
                  (deepUrl ? ('<button type="button" class="crp-pqr-btn" data-bm-qr="' + esc(b.id) + '" title="Scan QR to open this moment on Phone">&#128241;</button>') : '') +
                  '<button type="button" class="crp-pqr-btn warn" data-bm-del="' + esc(b.id) + '" title="Delete bookmark">&times;</button>' +
                '</div>' +
              '</div>' +
              (b.text ? ('<div style="font-size:12px;line-height:1.5;opacity:0.9;padding:6px 9px;border-radius:8px;background:rgba(5,9,20,0.42);border-left:2.5px solid ' + A + ';margin:6px 0;">' +
                (b.speaker ? ('<strong>' + esc(b.speaker) + ':</strong> ') : '') + esc(b.text) + '</div>') : '') +
              '<div style="display:flex;gap:6px;align-items:center;margin-top:6px;">' +
                '<input type="text" class="crp-pqr-input" data-bm-edit="' + esc(b.id) + '" placeholder="Add or edit a personal study note…" value="' + esc(b.note || '') + '" style="padding:5px 8px;font-size:11.8px;">' +
              '</div>' +
            '</div>';
          }).join('') : (
            '<div class="crp-pqr-card" style="text-align:center;padding:22px 16px;">' +
              '<div style="font-size:24px;margin-bottom:6px;">&#128278;</div>' +
              '<div style="font-size:13.5px;font-weight:800;margin-bottom:4px;">No bookmarks here yet</div>' +
              '<div style="font-size:12px;opacity:0.78;max-width:440px;margin:0 auto;">Press <strong>B</strong> while listening, click <strong>&#128278;</strong> on any player bar or transcript turn, or click <strong>&#128278; Save</strong> on any spoken quote or glossary term in the Lexicon.</div>' +
            '</div>'
          ));
      } else {
        // Backup & Sync tab
        bodyHtml =
          '<div class="crp-pqr-card">' +
            '<div style="font-size:12px;font-weight:900;margin-bottom:6px;">Learner Name (Optional — shown on Printable Study Log)</div>' +
            '<div style="display:flex;gap:7px;">' +
              '<input type="text" id="crp-pp-name" class="crp-pqr-input" placeholder="e.g. Alex Chen, B.S." value="' + esc(stats.meta.learnerName || '') + '">' +
              '<button type="button" id="crp-pp-save-name" class="crp-pqr-btn primary">Save</button>' +
            '</div>' +
          '</div>' +
          '<div class="crp-pqr-card">' +
            '<div style="font-size:12.5px;font-weight:900;margin-bottom:4px;">&#128241; Instant Laptop &harr; Phone Transfer</div>' +
            '<div style="font-size:12px;opacity:0.82;line-height:1.45;margin-bottom:9px;">Move your listened episodes and latest bookmarks to your phone in 2 seconds with a scannable QR code — zero login, zero cloud account.</div>' +
            '<button type="button" id="crp-pp-open-qr" class="crp-pqr-btn primary">&#128241; Open Passport Transfer QR</button>' +
          '</div>' +
          '<div class="crp-pqr-card">' +
            '<div style="font-size:12.5px;font-weight:900;margin-bottom:4px;">&#128190; Full Passport Backup &amp; Merge (.json)</div>' +
            '<div style="font-size:12px;opacity:0.82;line-height:1.45;margin-bottom:9px;">Export every listened episode, play count, timestamped bookmark, study streak day, and worked-math mastery card as a portable JSON file. Importing merges safely without wiping existing progress.</div>' +
            '<div style="display:flex;gap:7px;flex-wrap:wrap;">' +
              '<button type="button" id="crp-pp-exp-json" class="crp-pqr-btn primary">&#11015; Export Passport JSON</button>' +
              '<label class="crp-pqr-btn" style="cursor:pointer;">&#11014; Import &amp; Merge JSON<input type="file" id="crp-pp-imp-json" accept="application/json,.json" style="display:none;"></label>' +
              '<button type="button" id="crp-pp-reset" class="crp-pqr-btn warn">Reset Bookmarks &amp; Streak</button>' +
            '</div>' +
          '</div>';
      }

      box.innerHTML =
        '<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;">' +
          '<div>' +
            '<div style="font-size:10px;font-weight:900;color:' + A + ';text-transform:uppercase;letter-spacing:0.08em;">Zero-Account &bull; Local-First Scientific Study Record</div>' +
            '<h3 style="margin:2px 0 0 0;font-size:18.5px;font-weight:900;">&#128706; Personal Learning Passport</h3>' +
          '</div>' +
          '<button type="button" id="crp-pp-close" class="crp-pqr-btn" style="font-size:16px;padding:2px 10px;">&times;</button>' +
        '</div>' +
        '<div class="crp-pqr-tabs">' +
          '<button type="button" class="crp-pqr-tab' + (st.tab === 'overview' ? ' active' : '') + '" data-pp-tab="overview">&#128202; Overview</button>' +
          '<button type="button" class="crp-pqr-tab' + (st.tab === 'bookmarks' ? ' active' : '') + '" data-pp-tab="bookmarks">&#128278; Bookmarks &amp; Notes (' + stats.bookmarkCount + ')</button>' +
          '<button type="button" class="crp-pqr-tab' + (st.tab === 'sync' ? ' active' : '') + '" data-pp-tab="sync">&#128260; Backup &amp; Sync</button>' +
        '</div>' +
        bodyHtml;

      // Wire shared controls
      document.getElementById('crp-pp-close').addEventListener('click', function () { modal.classList.remove('open'); });
      box.querySelectorAll('[data-pp-tab]').forEach(function (tb) {
        tb.addEventListener('click', function () { st.tab = tb.getAttribute('data-pp-tab'); render(); });
      });

      // Wire Overview controls
      var prBtn = document.getElementById('crp-pp-print');
      if (prBtn) prBtn.addEventListener('click', function () { openPrintableStudyLog(stats); });
      var qrSyncBtn = document.getElementById('crp-pp-qr-sync');
      if (qrSyncBtn) qrSyncBtn.addEventListener('click', function () { modal.classList.remove('open'); openPhoneQR({ tab: 'passport' }); });
      var goBm = document.getElementById('crp-pp-go-bm');
      if (goBm) goBm.addEventListener('click', function () { st.tab = 'bookmarks'; render(); });

      box.querySelectorAll('[data-pp-resume]').forEach(function (rb) {
        rb.addEventListener('click', function () {
          var eid = rb.getAttribute('data-pp-resume');
          var sVal = parseInt(rb.getAttribute('data-pp-sec') || '0', 10) || 0;
          var rec = B && B.epMetaById && B.epMetaById[eid];
          if (rec && B && typeof B.playEpisode === 'function') {
            modal.classList.remove('open');
            B.playEpisode(eid, rec.ep.label, rec.ep.gh || '', rec.sec || '', sVal);
          }
        });
      });
      box.querySelectorAll('[data-pp-qr]').forEach(function (qb) {
        qb.addEventListener('click', function () {
          modal.classList.remove('open');
          openPhoneQR({
            tab: 'resume',
            driveId: qb.getAttribute('data-pp-qr'),
            sec: parseInt(qb.getAttribute('data-pp-sec') || '0', 10) || 0,
            title: qb.getAttribute('data-pp-title') || ''
          });
        });
      });

      // Wire Bookmarks controls
      var qIn = document.getElementById('crp-pp-bm-q');
      if (qIn) {
        qIn.addEventListener('input', function () {
          st.search = qIn.value || '';
          var caret = qIn.selectionStart;
          render();
          var q2 = document.getElementById('crp-pp-bm-q');
          if (q2) { q2.focus(); try { q2.setSelectionRange(caret, caret); } catch (e) {} }
        });
      }
      var hoBtn = document.getElementById('crp-pp-hub-only');
      if (hoBtn) hoBtn.addEventListener('click', function () { st.hubOnly = !st.hubOnly; render(); });
      box.querySelectorAll('[data-pp-tag]').forEach(function (tb) {
        tb.addEventListener('click', function () { st.tagFilter = tb.getAttribute('data-pp-tag'); render(); });
      });
      var mdBtn = document.getElementById('crp-pp-exp-md');
      if (mdBtn) mdBtn.addEventListener('click', function () { exportBookmarksMarkdown(filteredBm); });
      var akBtn = document.getElementById('crp-pp-exp-anki');
      if (akBtn) akBtn.addEventListener('click', function () { exportBookmarksAnki(filteredBm); });

      var bmById = {};
      stats.bookmarks.forEach(function (b) { bmById[b.id] = b; });

      box.querySelectorAll('[data-bm-jump]').forEach(function (jb) {
        jb.addEventListener('click', function () {
          var b = bmById[jb.getAttribute('data-bm-jump')];
          if (!b || !B) return;
          var cur = B.getCurrentEpisodeContext ? B.getCurrentEpisodeContext() : null;
          modal.classList.remove('open');
          if (cur && cur.driveId === b.driveId && typeof B.seekTo === 'function') {
            B.seekTo(b.sec || 0);
          } else if (B.epMetaById && B.epMetaById[b.driveId] && typeof B.playEpisode === 'function') {
            var rec = B.epMetaById[b.driveId];
            B.playEpisode(b.driveId, rec.ep.label, rec.ep.gh || '', rec.sec || '', b.sec || 0);
          }
        });
      });
      box.querySelectorAll('[data-bm-card-png]').forEach(function (cb) {
        cb.addEventListener('click', function () {
          var b = bmById[cb.getAttribute('data-bm-card-png')];
          if (!b) return;
          var openQC = function () {
            if (window.CRPQuoteCard) {
              window.CRPQuoteCard.open({
                kind: b.kind === 'glossary' ? 'definition' : 'quote',
                termTitle: b.term || '',
                quote: b.text || b.note || b.epTitle,
                title: b.epTitle || 'Deep Dive Audio Treatise',
                hubLabel: b.hubTitle || b.hub || 'Deep Dive Network',
                accent: A,
                speaker: b.speaker || b.tag || 'Saved Insight',
                timeLabel: b.kind === 'glossary' ? '' : fmtTime(b.sec),
                url: b.url || ''
              });
            }
          };
          if (window.CRPQuoteCard) openQC();
          else if (B && B.BASE) {
            var s = document.createElement('script');
            s.src = B.BASE + 'quote-card.js?v=1.0.0';
            s.onload = openQC;
            document.head.appendChild(s);
          }
        });
      });
      box.querySelectorAll('[data-bm-qr]').forEach(function (qb) {
        qb.addEventListener('click', function () {
          var b = bmById[qb.getAttribute('data-bm-qr')];
          if (!b) return;
          modal.classList.remove('open');
          openPhoneQR({
            tab: 'resume',
            driveId: b.driveId,
            sec: b.sec || 0,
            title: b.kind === 'glossary' ? b.term : b.epTitle,
            url: b.url || ''
          });
        });
      });
      box.querySelectorAll('[data-bm-del]').forEach(function (db) {
        db.addEventListener('click', function () {
          deleteBookmark(db.getAttribute('data-bm-del'));
          render();
        });
      });
      box.querySelectorAll('[data-bm-edit]').forEach(function (inp) {
        inp.addEventListener('change', function () {
          updateBookmarkNote(inp.getAttribute('data-bm-edit'), inp.value);
          showToast('Saved note update');
        });
      });

      // Wire Backup & Sync controls
      var snBtn = document.getElementById('crp-pp-save-name');
      if (snBtn) {
        snBtn.addEventListener('click', function () {
          var meta = getMeta();
          meta.learnerName = (document.getElementById('crp-pp-name').value || '').trim().slice(0, 80);
          saveJson(KEYS.meta, meta);
          showToast('Learner name saved');
        });
      }
      var oqrBtn = document.getElementById('crp-pp-open-qr');
      if (oqrBtn) oqrBtn.addEventListener('click', function () { modal.classList.remove('open'); openPhoneQR({ tab: 'passport' }); });
      var ejBtn = document.getElementById('crp-pp-exp-json');
      if (ejBtn) {
        ejBtn.addEventListener('click', function () {
          var counts = {};
          stats.doneIds.forEach(function (id) {
            var c = parseInt(localStorage.getItem('crp_count_' + id) || '1', 10) || 1;
            counts[id] = c;
          });
          var dump = {
            schema: 'deep-dive-passport-v1',
            exportedAt: new Date().toISOString(),
            doneIds: stats.doneIds,
            counts: counts,
            bookmarks: stats.bookmarks,
            studyDays: getStudyDays(),
            wcMastery: loadJson(KEYS.wcMastery, {}),
            meta: stats.meta
          };
          downloadBlob('deep-dive-passport-' + todayStr(0) + '.json', JSON.stringify(dump, null, 2), 'application/json;charset=utf-8');
          showToast('Exported Passport backup JSON');
        });
      }
      var ijIn = document.getElementById('crp-pp-imp-json');
      if (ijIn) {
        ijIn.addEventListener('change', function () {
          var file = ijIn.files && ijIn.files[0];
          if (!file) return;
          var reader = new FileReader();
          reader.onload = function () {
            try {
              var parsed = JSON.parse(String(reader.result || '{}'));
              var res = mergePassportPayload(parsed);
              showToast('🛂 Merged Passport: +' + res.addedDone + ' listened, +' + res.addedBm + ' bookmarks');
              render();
            } catch (e) {
              showToast('Invalid Passport JSON file');
            }
          };
          reader.readAsText(file);
        });
      }
      var rstBtn = document.getElementById('crp-pp-reset');
      if (rstBtn) {
        rstBtn.addEventListener('click', function () {
          if (!confirm('Clear all saved bookmarks and study streak days in this browser? (Listened episode checks will be kept.)')) return;
          saveBookmarks([]);
          saveJson(KEYS.studyDays, {});
          render();
          showToast('Cleared bookmarks & streak');
        });
      }
    }

    render();
    modal.classList.add('open');
  }

  // ========================================================================
  // 8. INCOMING #crp_pb=... HASH RECEIVER (PHONE QR HANDOFF!)
  // ========================================================================
  function processIncomingHashTransfer() {
    try {
      if (!location.hash || location.hash.indexOf('crp_pb=') === -1) return null;
      var raw = location.hash.slice(1);
      var parts = raw.split('&');
      var tok = '';
      var kept = [];
      parts.forEach(function (p) {
        if (p.indexOf('crp_pb=') === 0) tok = p.slice(7);
        else if (p) kept.push(p);
      });
      if (!tok) return null;
      var parsed = JSON.parse(b64uDecode(tok));
      var bms = Array.isArray(parsed.b) ? parsed.b.map(function (row) {
        return {
          driveId: row[0] || '',
          sec: row[1] || 0,
          epTitle: row[2] || 'Deep Dive Episode',
          note: row[3] || '',
          tag: row[4] || 'Key Concept',
          hub: row[5] || '',
          kind: 'moment'
        };
      }) : [];
      var res = mergePassportPayload({ doneIds: parsed.d || [], bookmarks: bms });
      var cleanUrl = location.pathname + location.search + (kept.length ? ('#' + kept.join('&')) : '');
      try { history.replaceState(null, '', cleanUrl); } catch (e) {}
      if (res.addedDone > 0 || res.addedBm > 0) {
        setTimeout(function () {
          showToast('🛂 Synced from Desktop: +' + res.addedDone + ' listened, +' + res.addedBm + ' bookmarks');
        }, 450);
      } else {
        setTimeout(function () { showToast('🛂 Passport already up to date on this device'); }, 450);
      }
      return res;
    } catch (e) {
      return null;
    }
  }

  document.addEventListener('keydown', function (ev) {
    if (ev.key === 'Escape') {
      ['crp-bm-modal', 'crp-qr-modal', 'crp-passport-modal'].forEach(function (id) {
        var el = document.getElementById(id);
        if (el && el.classList.contains('open')) el.classList.remove('open');
      });
    }
  });

  window.CRPPassportQR = {
    version: '1.0.0',
    encodeQR: encodeQR,
    renderQRSvg: renderQRSvg,
    renderQRSlidePng: renderQRSlidePng,
    recordStudyDay: recordStudyDay,
    getBookmarks: getBookmarks,
    addBookmark: addBookmark,
    updateBookmarkNote: updateBookmarkNote,
    deleteBookmark: deleteBookmark,
    getPassportStats: getPassportStats,
    openQuickBookmark: openQuickBookmark,
    saveInstantBookmark: saveInstantBookmark,
    openPhoneQR: openPhoneQR,
    openPassport: openPassport,
    processIncomingHashTransfer: processIncomingHashTransfer,
    showToast: showToast,
    onChange: function (fn) { if (typeof fn === 'function') changeListeners.push(fn); }
  };

  // Auto-process incoming Phone QR passport sync payload if present in hash
  processIncomingHashTransfer();
})();
