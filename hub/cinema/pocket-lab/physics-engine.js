/*!
 * Deep Dive Podcast Network — Phase 3 Biophysical Pocket Force, Blood pH & Viscosity Engine
 * Real-time Henderson-Hasselbalch protonation, Debye-Huckel electrostatics,
 * directional H-bonds/salt bridges, steric walls, Stokes-Einstein viscosity drag,
 * Kramers kinetics (k_on/k_off vs invariant ΔG), and competitive Serum Albumin crowding.
 * Zero external dependencies; runs at 60-120 Hz in browser, Carrd embeds, Resonance PWA & WebViews.
 */
(function (global) {
  'use strict';

  var RT_310K = 0.616; // kcal/mol at 310 K (37 C physiological)
  var KCAL_TO_PN_A = 69.477; // 1 kcal/(mol * Angstrom) = 69.477 pN
  var COULOMB_K = 332.0637; // kcal*A/(mol*e^2)
  var DEBYE_KAPPA = 0.127; // A^-1 at physiological 150 mM NaCl

  var IONIZABLE_DEFAULT = {
    HIS: { pKa: 6.25, kind: 'base' },
    ASP: { pKa: 3.95, kind: 'acid' },
    GLU: { pKa: 4.30, kind: 'acid' },
    CYS: { pKa: 8.30, kind: 'acid' },
    TYR: { pKa: 10.10, kind: 'acid' },
    LYS: { pKa: 10.50, kind: 'base' },
    ARG: { pKa: 12.50, kind: 'base' }
  };

  var SOLVENT_SET = {
    HOH:1,WAT:1,DOD:1,SO4:1,PO4:1,GOL:1,EDO:1,PEG:1,PGE:1,PG4:1,CL:1,NA:1,K:1,MG:1,CA:1,ZN:1,FE:1,MN:1,CU:1,
    ACT:1,FMT:1,MPD:1,MES:1,TRS:1,DMS:1,DMSO:1,ACE:1,NME:1,CLR:1,OLC:1,OLA:1,NAG:1,MAN:1,BMA:1,FUC:1,GLC:1,
    CIT:1,MAL:1,SUC:1,NO3:1,UNL:1,UNX:1,DTT:1,BME:1,BOG:1,DDM:1,LMT:1,Y01:1
  };
  var METAL_Q = { ZN: 2, MG: 2, CA: 2, FE: 2, MN: 2, CU: 2, NA: 1 };

  function clamp(v, lo, hi) { return v < lo ? lo : (v > hi ? hi : v); }

  function residueCharge(kind, pKa, pH) {
    if (pKa == null || !isFinite(pKa)) return 0;
    if (kind === 'base') {
      return 1.0 / (1.0 + Math.pow(10, pH - pKa));
    }
    if (kind === 'acid') {
      return -1.0 / (1.0 + Math.pow(10, pKa - pH));
    }
    return 0;
  }

  function drugNetCharge(pocket, pH) {
    var kind = pocket.drugKind || 'neutral';
    if (kind === 'neutral' || !pocket.drugPka) return 0;
    return residueCharge(kind, pocket.drugPka, pH);
  }

  function computeProtonationMap(pocket, pH) {
    var resCharges = [];
    var flips = [];
    var qDrug = drugNetCharge(pocket, pH);
    var qDrugRef = drugNetCharge(pocket, 7.4);
    if (Math.abs(qDrug - qDrugRef) >= 0.08) {
      flips.push({
        label: pocket.drugName + ' (Drug)',
        kind: pocket.drugKind,
        pKa: pocket.drugPka,
        qRef: qDrugRef,
        qNow: qDrug,
        delta: qDrug - qDrugRef,
        isDrug: true
      });
    }
    var list = pocket.residues || [];
    for (var i = 0; i < list.length; i++) {
      var r = list[i];
      var qNow = r.pKa != null ? residueCharge(r.kind, r.pKa, pH) : 0;
      var qRef = r.pKa != null ? residueCharge(r.kind, r.pKa, 7.4) : 0;
      resCharges.push(qNow);
      if (r.pKa != null && Math.abs(qNow - qRef) >= 0.08) {
        flips.push({
          label: r.label,
          resn: r.resn,
          kind: r.kind,
          pKa: r.pKa,
          qRef: qRef,
          qNow: qNow,
          delta: qNow - qRef,
          minD: r.minD,
          isDrug: false
        });
      }
    }
    flips.sort(function (a, b) { return Math.abs(b.delta) - Math.abs(a.delta); });
    return { qDrug: qDrug, qDrugRef: qDrugRef, resCharges: resCharges, flips: flips };
  }

  function createAlbuminCrowders(count) {
    var list = [];
    for (var i = 0; i < count; i++) {
      var ang = (i / Math.max(1, count)) * Math.PI * 2 + (i % 2) * 0.4;
      var rad = 11.5 + (i % 3) * 4.2;
      list.push({
        x: Math.cos(ang) * rad,
        y: 10.5 + (i % 4) * 3.8,
        z: Math.sin(ang) * rad,
        vx: (Math.sin(i * 7.1) * 0.6),
        vy: (Math.cos(i * 3.7) * 0.4),
        vz: (Math.cos(i * 5.3) * 0.6),
        radius: 3.9 + (i % 2) * 0.5,
        snagging: 0
      });
    }
    return list;
  }

  function createSimulationState(pocket) {
    return {
      // Ligand center-of-mass displacement from crystal pose [0,0,0] in Angstroms
      pos: [0, 0, 0],
      vel: [0, 0, 0],
      // Virtual glove / hand target position in Angstroms
      handPos: [0, 0, 0],
      grabbed: false,
      // Instantaneous force readouts (pN)
      fBind: [0, 0, 0],
      fElec: [0, 0, 0],
      fVdw: [0, 0, 0],
      fHbond: [0, 0, 0],
      fDrag: [0, 0, 0],
      fAlbumin: [0, 0, 0],
      fHand: [0, 0, 0],
      fNetMag: 0,
      fHandMag: 0,
      fElecMag: 0,
      fDragMag: 0,
      fAlbuminMag: 0,
      stericClash: 0,
      activeBonds: [],
      energyKcal: 0,
      elecKcal: 0,
      deltaG_pH: 0,
      kdNm_pH: pocket.kdNm || 10,
      kOnRatio: 1.0,
      kOffRatio: 1.0,
      resTimeEffSec: pocket.resTimeSec || 60,
      diffUm2s: 450,
      albuminBoundFrac: 0,
      snaggedByAlbumin: false,
      albumins: createAlbuminCrowders(9),
      // Force-extension trace: [{r, f, e}]
      trace: [],
      pinnedTrace: null,
      pinnedLabel: '',
      peakPullPn: 0,
      prevBondCount: 0,
      bondSnapEvent: 0
    };
  }

  /**
   * Calibrated equilibrium binding energy at reference pH 7.4 from experimental Kd.
   */
  function baseDeltaGKcal(pocket) {
    var kdM = Math.max(1e-12, (pocket.kdNm || 10) * 1e-9);
    return RT_310K * Math.log(kdM); // negative kcal/mol, e.g., -12.6 for 1.2 nM
  }

  /**
   * Evaluate forces at current ligand displacement (dx, dy, dz) in Angstroms.
   */
  function evaluatePocketField(pocket, pos, pH, protMap) {
    var dx = pos[0], dy = pos[1], dz = pos[2];
    var disp = Math.sqrt(dx * dx + dy * dy + dz * dz);
    var res = pocket.residues || [];
    var lig = pocket.ligAtoms || [];
    var metals = pocket.metals || [];

    // Ligand effective ionizable centers
    var ionCenters = [];
    for (var li = 0; li < lig.length; li++) {
      if (lig[li].ion) ionCenters.push(lig[li]);
    }
    var nIon = ionCenters.length || 1;
    var qPerLigSite = protMap.qDrug / nIon;

    // Effective dielectric transitions smoothly from buried pocket (~12) to bulk blood (~78)
    var epsEff = 11.5 + 66.5 * clamp(disp / 14.0, 0, 1);

    // Base target depth scaled from experimental Kd (so picomolar drugs pull much harder!)
    var dgRef = Math.abs(baseDeltaGKcal(pocket)); // typically 6.5 .. 14.8 kcal/mol
    var depthScale = clamp(dgRef / 10.5, 0.55, 1.55);

    var fxE = 0, fyE = 0, fzE = 0, uElec = 0;
    var fxV = 0, fyV = 0, fzV = 0, uVdw = 0;
    var fxH = 0, fyH = 0, fzH = 0, uHb = 0;
    var stericClash = 0;
    var activeBonds = [];

    // 1. Pocket residue interactions (electrostatic + H-bond/salt bridge + LJ/hydrophobic + steric wall)
    for (var i = 0; i < res.length; i++) {
      var r = res[i];
      var qR = protMap.resCharges[i] || 0;
      var rx = r.tip[0], ry = r.tip[1], rz = r.tip[2];

      // Nearest ligand atom or functional center to this residue tip
      var bestD = 999, bestVx = 0, bestVy = 0, bestVz = 0, bestLigIdx = 0;
      for (var j = 0; j < lig.length; j++) {
        var lx = lig[j].c[0] + dx;
        var ly = lig[j].c[1] + dy;
        var lz = lig[j].c[2] + dz;
        var vx = lx - rx, vy = ly - ry, vz = lz - rz;
        var d2 = vx * vx + vy * vy + vz * vz;
        if (d2 < bestD * bestD) {
          bestD = Math.sqrt(d2);
          bestVx = vx; bestVy = vy; bestVz = vz;
          bestLigIdx = j;
        }
      }
      var d = Math.max(1.35, bestD);
      var ux = bestVx / d, uy = bestVy / d, uz = bestVz / d;

      // Soft steric repulsion when pushing into pocket wall (closer than crystal contact * 0.78)
      var rContact = clamp((r.minD || 3.4) * 0.86, 2.25, 3.6);
      if (d < rContact) {
        var pen = rContact - d;
        var fRep = 42.0 * pen * pen * (1.0 + 0.5 * pen); // pN pushback
        fxV += fRep * ux;
        fyV += fRep * uy;
        fzV += fRep * uz;
        uVdw += 0.45 * pen * pen;
        stericClash += pen;
      }

      // Dispersion / hydrophobic attraction well anchored around crystal distance
      var rWell = clamp(r.minD || 3.8, 3.0, 5.2);
      var sigma = r.kind === 'hydrophobic' ? 2.45 : 2.15;
      var epsWell = (r.kind === 'hydrophobic' ? 0.36 : 0.24) * depthScale;
      if (d < 12.0) {
        var delta = d - rWell;
        var g = Math.exp(-(delta * delta) / (2 * sigma * sigma));
        var uLoc = -epsWell * g;
        var fMag = -(epsWell * delta / (sigma * sigma)) * g * KCAL_TO_PN_A * 0.42; // attractive toward rWell
        uVdw += uLoc;
        fxV += fMag * ux;
        fyV += fMag * uy;
        fzV += fMag * uz;
      }

      // Debye-Huckel electrostatics between charged residue and ionizable drug sites
      if (Math.abs(qR) > 0.04 && Math.abs(qPerLigSite) > 0.03) {
        for (var ic = 0; ic < ionCenters.length; ic++) {
          var ia = ionCenters[ic];
          var evx = (ia.c[0] + dx) - rx;
          var evy = (ia.c[1] + dy) - ry;
          var evz = (ia.c[2] + dz) - rz;
          var ed = Math.max(2.3, Math.sqrt(evx * evx + evy * evy + evz * evz));
          if (ed < 16.0) {
            var screen = Math.exp(-DEBYE_KAPPA * ed);
            var uE = (COULOMB_K * qR * qPerLigSite / (epsEff * ed)) * screen * 0.55;
            // F = -dU/dr along unit vector (attractive when qR * qDrug < 0!)
            var fE_kcal = (COULOMB_K * qR * qPerLigSite / epsEff) * screen * (1.0 / (ed * ed) + DEBYE_KAPPA / ed) * 0.55;
            var fE_pn = clamp(fE_kcal * KCAL_TO_PN_A, -120, 120);
            uElec += uE;
            fxE += fE_pn * (evx / ed);
            fyE += fE_pn * (evy / ed);
            fzE += fE_pn * (evz / ed);

            if (ed < 4.8 && qR * qPerLigSite < -0.14) {
              activeBonds.push({
                type: 'salt',
                resLabel: r.label,
                resPos: r.tip,
                ligPos: [ia.c[0] + dx, ia.c[1] + dy, ia.c[2] + dz],
                dist: ed,
                strength: clamp(-uE / 3.5, 0.2, 1.0)
              });
            } else if (ed < 4.6 && qR * qPerLigSite > 0.14) {
              activeBonds.push({
                type: 'repel',
                resLabel: r.label,
                resPos: r.tip,
                ligPos: [ia.c[0] + dx, ia.c[1] + dy, ia.c[2] + dz],
                dist: ed,
                strength: clamp(uE / 3.5, 0.2, 1.0)
              });
            }
          }
        }
      }

      // Directional Hydrogen Bonds (polar / ionizable residues near N/O/F ligand atoms)
      if (r.kind !== 'hydrophobic' && d < 4.3) {
        var bestAtom = lig[bestLigIdx];
        if (bestAtom && (bestAtom.e === 'N' || bestAtom.e === 'O' || bestAtom.e === 'S' || bestAtom.e === 'F')) {
          // His protonation modulates H-bond polarity!
          var phMod = 1.0;
          if (r.resn === 'HIS') {
            phMod = 0.65 + 0.70 * Math.abs(qR); // protonated His+ creates stronger polar/ionic bridge
          }
          var hbOpt = 2.9;
          var hbW = 0.95;
          var hbEps = 1.15 * depthScale * phMod;
          var hDel = d - hbOpt;
          var hG = Math.exp(-(hDel * hDel) / (2 * hbW * hbW));
          var fHb = -(hbEps * hDel / (hbW * hbW)) * hG * KCAL_TO_PN_A * 0.36;
          uHb -= hbEps * hG;
          fxH += fHb * ux;
          fyH += fHb * uy;
          fzH += fHb * uz;
          if (d < 3.85) {
            activeBonds.push({
              type: 'hbond',
              resLabel: r.label,
              resPos: r.tip,
              ligPos: [bestAtom.c[0] + dx, bestAtom.c[1] + dy, bestAtom.c[2] + dz],
              dist: d,
              strength: clamp(hG, 0.2, 1.0)
            });
          }
        }
      }
    }

    // 2. Catalytic metal coordination (Zn2+, Mg2+, Na+)
    for (var m = 0; m < metals.length; m++) {
      var met = metals[m];
      var mx = met.c[0], my = met.c[1], mz = met.c[2];
      // Find closest polar ligand atom
      var md = 999, mvx = 0, mvy = 0, mvz = 0, mlIdx = 0;
      for (var lj = 0; lj < lig.length; lj++) {
        if (lig[lj].e !== 'O' && lig[lj].e !== 'N' && lig[lj].e !== 'S') continue;
        var vx2 = (lig[lj].c[0] + dx) - mx;
        var vy2 = (lig[lj].c[1] + dy) - my;
        var vz2 = (lig[lj].c[2] + dz) - mz;
        var d2m = vx2 * vx2 + vy2 * vy2 + vz2 * vz2;
        if (d2m < md * md) { md = Math.sqrt(d2m); mvx = vx2; mvy = vy2; mvz = vz2; mlIdx = lj; }
      }
      if (md < 8.0) {
        var rM = Math.max(1.9, md);
        var mDel = rM - 2.35;
        var mG = Math.exp(-(mDel * mDel) / 2.6);
        var mEps = 2.6 * (met.q || 2) * 0.5;
        var fM = -(mEps * mDel / 1.3) * mG * KCAL_TO_PN_A * 0.45;
        uHb -= mEps * mG;
        fxH += fM * (mvx / rM);
        fyH += fM * (mvy / rM);
        fzH += fM * (mvz / rM);
        if (rM < 4.0) {
          activeBonds.push({
            type: 'metal',
            resLabel: met.elem + (met.q === 2 ? '²⁺' : '⁺'),
            resPos: met.c,
            ligPos: [lig[mlIdx].c[0] + dx, lig[mlIdx].c[1] + dy, lig[mlIdx].c[2] + dz],
            dist: rM,
            strength: clamp(mG, 0.3, 1.0)
          });
        }
      }
    }

    // 3. Soft restoring funnel for the crystal-calibrated pocket basin (ensures clean unbinding barrier)
    // Peak unbinding force occurs around 2.8-4.5 A displacement, then decays into bulk blood!
    var r0 = 3.6;
    var funnelG = Math.exp(-(disp * disp) / (2 * r0 * r0));
    var fFunnelMag = disp > 0.02 ? -(dgRef * 0.48 * disp / (r0 * r0)) * funnelG * KCAL_TO_PN_A : 0;
    if (disp > 0.02) {
      fxV += fFunnelMag * (dx / disp);
      fyV += fFunnelMag * (dy / disp);
      fzV += fFunnelMag * (dz / disp);
    }
    uVdw -= dgRef * 0.48 * funnelG;

    // Limit activeBonds to top 8 strongest for crisp visual clarity
    activeBonds.sort(function (a, b) { return b.strength - a.strength; });
    if (activeBonds.length > 8) activeBonds.length = 8;

    return {
      fElec: [fxE, fyE, fzE],
      fVdw: [fxV, fyV, fzV],
      fHbond: [fxH, fyH, fzH],
      fBind: [fxE + fxV + fxH, fyE + fyV + fyH, fzE + fzV + fzH],
      uElec: uElec,
      uTotal: uElec + uVdw + uHb,
      stericClash: stericClash,
      activeBonds: activeBonds
    };
  }

  /**
   * Advance simulation one timestep dt (seconds, e.g. 1/60) with overdamped Langevin + Steered MD.
   * env = { pH, viscosityCp, albuminMgMl, temperatureK, autoPull, autoPullPhase }
   */
  function stepSimulation(pocket, state, env, dt) {
    var pH = clamp(env.pH != null ? env.pH : 7.4, 4.5, 8.5);
    var etaCp = clamp(env.viscosityCp != null ? env.viscosityCp : 3.8, 0.5, 20.0);
    var albConc = clamp(env.albuminMgMl != null ? env.albuminMgMl : 45.0, 0, 80.0);
    var dtSafe = clamp(dt || 0.016, 0.004, 0.033);

    var protMap = computeProtonationMap(pocket, pH);
    var protRef = computeProtonationMap(pocket, 7.4);

    // Evaluate pocket force field at current ligand position
    var field = evaluatePocketField(pocket, state.pos, pH, protMap);

    // Compute pH-shifted equilibrium ΔG_bind(pH) at crystal origin (r=0) vs pH 7.4 reference
    // Pure viscosity does NOT change equilibrium ΔG — ONLY pH / protonation changes ΔG & Kd!
    var fieldAt0 = evaluatePocketField(pocket, [0, 0, 0], pH, protMap);
    var fieldRef0 = evaluatePocketField(pocket, [0, 0, 0], 7.4, protRef);
    var ddgPh = clamp((fieldAt0.uTotal - fieldRef0.uTotal) * 0.55, -3.8, 4.2);
    var dg0 = baseDeltaGKcal(pocket);
    var dgPh = dg0 + ddgPh;
    var kdNmPh = Math.exp(dgPh / RT_310K) * 1e9;

    // Stokes-Einstein diffusion D = kBT / (6 * pi * eta * Rh)
    // At water (0.7 cP, 37C) and Rh=4.5 A: D ~ 700 um^2/s
    var rhA = pocket.rhA || 4.8;
    var diffUm2s = (1.380649e-23 * 310.15) / (6 * Math.PI * (etaCp * 1e-3) * (rhA * 1e-10)) * 1e12;

    // Kramers overdamped kinetics relative to healthy blood plasma (1.5 cP)
    var etaRef = 1.5;
    var kOnRatio = etaRef / etaCp; // diffusion-limited association slows as 1/eta
    var kOffPhFactor = Math.exp(ddgPh / RT_310K); // weaker ΔG -> faster k_off
    var kOffRatio = (etaRef / etaCp) * kOffPhFactor; // Kramers escape slows linearly with viscosity
    var resTimeEff = clamp((pocket.resTimeSec || 60) / Math.max(1e-4, kOffRatio), 0.1, 1e6);

    // Competitive Serum Albumin crowding & snagging
    var fAlbX = 0, fAlbY = 0, fAlbZ = 0;
    var ppb = clamp((pocket.ppbPct || 50) / 100.0, 0.05, 0.995);
    var albFactor = (albConc / 45.0) * Math.pow(ppb, 1.35);
    var nActiveAlb = albConc <= 1 ? 0 : Math.max(2, Math.round((albConc / 70.0) * state.albumins.length));
    var snagged = false;
    var disp = Math.sqrt(state.pos[0] * state.pos[0] + state.pos[1] * state.pos[1] + state.pos[2] * state.pos[2]);

    for (var ai = 0; ai < state.albumins.length; ai++) {
      var alb = state.albumins[ai];
      alb.snagging = 0;
      if (ai >= nActiveAlb) continue;
      // Brownian + gentle plasma drift slowed by viscosity
      var speedScale = Math.sqrt(1.5 / etaCp);
      alb.vx += (Math.random() - 0.5) * 2.2 * speedScale * dtSafe;
      alb.vy += (Math.random() - 0.5) * 1.4 * speedScale * dtSafe;
      alb.vz += (Math.random() - 0.5) * 2.2 * speedScale * dtSafe;
      alb.vx *= 0.97; alb.vy *= 0.97; alb.vz *= 0.97;
      alb.x += alb.vx * dtSafe * 3.5;
      alb.y += alb.vy * dtSafe * 3.5;
      alb.z += alb.vz * dtSafe * 3.5;
      // Keep albumins circulating in the blood/plasma zone above/around the receptor entrance
      if (alb.y < 6.8) { alb.y = 6.8; alb.vy = Math.abs(alb.vy) + 0.3; }
      if (alb.y > 23.0) { alb.y = 23.0; alb.vy = -Math.abs(alb.vy); }
      var radXZ = Math.sqrt(alb.x * alb.x + alb.z * alb.z);
      if (radXZ > 21.0) {
        alb.x *= 21.0 / radXZ; alb.z *= 21.0 / radXZ;
        alb.vx *= -0.7; alb.vz *= -0.7;
      }
      if (radXZ < 6.5 && alb.y < 12.0) {
        alb.x *= 6.5 / Math.max(0.1, radXZ);
        alb.z *= 6.5 / Math.max(0.1, radXZ);
      }

      // Albumin snagging pull when drug emerges out of deep pocket into plasma space
      if (disp > 3.2) {
        var avx = alb.x - state.pos[0];
        var avy = alb.y - state.pos[1];
        var avz = alb.z - state.pos[2];
        var ad = Math.max(2.2, Math.sqrt(avx * avx + avy * avy + avz * avz));
        if (ad < 12.5) {
          var pull = 78.0 * albFactor * Math.exp(-((ad - 4.2) * (ad - 4.2)) / 24.0);
          if (ad < 4.0) {
            // Excluded volume soft core
            pull = -35.0 * (4.0 - ad);
          } else if (pull > 14.0) {
            alb.snagging = clamp(pull / 65.0, 0.25, 1.0);
            snagged = true;
          }
          fAlbX += pull * (avx / ad);
          fAlbY += pull * (avy / ad);
          fAlbZ += pull * (avz / ad);
        }
      }
    }

    // Virtual Digital Glove Spring Tether F_hand = k_spring * (r_hand - r_lig)
    var fHandX = 0, fHandY = 0, fHandZ = 0;
    if (state.grabbed || env.autoPull) {
      var kSpring = env.autoPull ? 74.0 : 48.0; // pN / Angstrom — stiff enough to cross deep barriers, soft enough to feel snap-ins!
      fHandX = kSpring * (state.handPos[0] - state.pos[0]);
      fHandY = kSpring * (state.handPos[1] - state.pos[1]);
      fHandZ = kSpring * (state.handPos[2] - state.pos[2]);
    }

    // Viscous drag F_drag = -gamma(eta) * v (feels thick like honey at high cP!)
    var gamma = 3.8 * (etaCp / 1.0) * (rhA / 4.5); // pN * s / A
    var fDragX = -gamma * state.vel[0];
    var fDragY = -gamma * state.vel[1];
    var fDragZ = -gamma * state.vel[2];

    // Brownian thermal jitter (quiets down visually at high viscosity due to damping)
    var thermAmp = 9.5 * Math.sqrt(1.5 / etaCp);
    var fThX = (Math.random() - 0.5) * 2 * thermAmp;
    var fThY = (Math.random() - 0.5) * 2 * thermAmp;
    var fThZ = (Math.random() - 0.5) * 2 * thermAmp;

    var fTotX = field.fBind[0] + fAlbX + fHandX + fDragX + fThX;
    var fTotY = field.fBind[1] + fAlbY + fHandY + fDragY + fThY;
    var fTotZ = field.fBind[2] + fAlbZ + fHandZ + fDragZ + fThZ;

    // Velocity-Verlet / damped integration with viscosity-controlled mobility
    var effMass = 1.6 + 0.35 * etaCp;
    state.vel[0] = clamp(state.vel[0] + (fTotX / effMass) * dtSafe, -28, 28);
    state.vel[1] = clamp(state.vel[1] + (fTotY / effMass) * dtSafe, -28, 28);
    state.vel[2] = clamp(state.vel[2] + (fTotZ / effMass) * dtSafe, -28, 28);

    // Extra viscous damping stability factor
    var damp = Math.exp(-dtSafe * (1.8 + 1.15 * etaCp));
    state.vel[0] *= damp;
    state.vel[1] *= damp;
    state.vel[2] *= damp;

    state.pos[0] = clamp(state.pos[0] + state.vel[0] * dtSafe, -16, 16);
    state.pos[1] = clamp(state.pos[1] + state.vel[1] * dtSafe, -6, 20);
    state.pos[2] = clamp(state.pos[2] + state.vel[2] * dtSafe, -16, 16);

    // Recompute drag & magnitudes for telemetry
    var fBindMag = Math.sqrt(field.fBind[0] * field.fBind[0] + field.fBind[1] * field.fBind[1] + field.fBind[2] * field.fBind[2]);
    var fElecMag = Math.sqrt(field.fElec[0] * field.fElec[0] + field.fElec[1] * field.fElec[1] + field.fElec[2] * field.fElec[2]);
    var fHandMag = Math.sqrt(fHandX * fHandX + fHandY * fHandY + fHandZ * fHandZ);
    var fDragMag = Math.sqrt(fDragX * fDragX + fDragY * fDragY + fDragZ * fDragZ);
    var fAlbMag = Math.sqrt(fAlbX * fAlbX + fAlbY * fAlbY + fAlbZ * fAlbZ);

    state.fBind = field.fBind;
    state.fElec = field.fElec;
    state.fVdw = field.fVdw;
    state.fHbond = field.fHbond;
    state.fDrag = [fDragX, fDragY, fDragZ];
    state.fAlbumin = [fAlbX, fAlbY, fAlbZ];
    state.fHand = [fHandX, fHandY, fHandZ];
    state.fNetMag = fBindMag;
    state.fElecMag = fElecMag;
    state.fHandMag = fHandMag;
    state.fDragMag = fDragMag;
    state.fAlbuminMag = fAlbMag;
    state.stericClash = field.stericClash;
    state.activeBonds = field.activeBonds;
    state.energyKcal = field.uTotal;
    state.elecKcal = field.uElec;
    state.deltaG_pH = dgPh;
    state.kdNm_pH = kdNmPh;
    state.kOnRatio = kOnRatio;
    state.kOffRatio = kOffRatio;
    state.resTimeEffSec = resTimeEff;
    state.diffUm2s = diffUm2s;
    state.albuminBoundFrac = albConc <= 1 ? 0 : (ppb * (albConc / (albConc + 12.0)));
    state.snaggedByAlbumin = snagged;

    // Detect bond snap-in haptic trigger
    var bCnt = field.activeBonds.length;
    state.bondSnapEvent = bCnt > state.prevBondCount ? (bCnt - state.prevBondCount) : 0;
    state.prevBondCount = bCnt;

    // Record live force-extension point when pulling or moving along reaction coordinate
    var newDisp = Math.sqrt(state.pos[0] * state.pos[0] + state.pos[1] * state.pos[1] + state.pos[2] * state.pos[2]);
    var pullMetric = state.grabbed || env.autoPull ? fHandMag : fBindMag;
    if (pullMetric > state.peakPullPn) state.peakPullPn = pullMetric;
    if (state.grabbed || env.autoPull || state.trace.length < 2) {
      var last = state.trace.length ? state.trace[state.trace.length - 1] : null;
      if (!last || Math.abs(last.r - newDisp) > 0.18 || Math.abs(last.f - pullMetric) > 6) {
        state.trace.push({ r: newDisp, f: pullMetric, e: field.uTotal });
        if (state.trace.length > 260) state.trace.shift();
      }
    }

    return protMap;
  }

  /**
   * Universal browser-side mmCIF parser so ANY of the 2,086 PDBs in the Deep Dive network
   * can be loaded dynamically into the Pocket Force Lab!
   */
  function parseAnyCifToPocket(pdbId, cifText, metaTitle) {
    var lines = cifText.split(/\r?\n/);
    var headers = [];
    var hmap = null;
    var inLoop = false;
    var reading = false;
    var prot = [];
    var hets = {};
    var metals = [];

    for (var i = 0; i < lines.length; i++) {
      var ln = lines[i].trim();
      if (!ln || ln.charAt(0) === '#') {
        if (reading) break;
        continue;
      }
      if (ln === 'loop_') {
        if (reading) break;
        headers = [];
        hmap = null;
        inLoop = false;
        continue;
      }
      if (ln.indexOf('_atom_site.') === 0) {
        inLoop = true;
        headers.push(ln.slice(11).split(/\s+/)[0]);
        continue;
      }
      if (inLoop && ln.charAt(0) !== '_') {
        reading = true;
        if (!hmap) {
          hmap = {};
          for (var hi = 0; hi < headers.length; hi++) hmap[headers[hi]] = hi;
        }
        var parts = ln.split(/\s+/);
        if (parts.length < headers.length) continue;
        var mod = hmap.pdbx_PDB_model_num != null ? parts[hmap.pdbx_PDB_model_num] : '1';
        if (mod !== '1') continue;
        var alt = hmap.label_alt_id != null ? parts[hmap.label_alt_id] : '.';
        if (alt !== '.' && alt !== '?' && alt !== 'A' && alt !== '1') continue;
        var elem = (parts[hmap.type_symbol] || '').toUpperCase();
        if (elem === 'H') continue;
        var grp = parts[hmap.group_PDB];
        var resn = (parts[hmap.label_comp_id] || '').toUpperCase();
        var atomName = (parts[hmap.label_atom_id] || '').replace(/["']/g, '');
        var chain = parts[hmap.auth_asym_id != null ? hmap.auth_asym_id : hmap.label_asym_id] || 'A';
        var resi = parseInt(parts[hmap.auth_seq_id != null ? hmap.auth_seq_id : hmap.label_seq_id], 10) || 0;
        var x = parseFloat(parts[hmap.Cartn_x]);
        var y = parseFloat(parts[hmap.Cartn_y]);
        var z = parseFloat(parts[hmap.Cartn_z]);
        if (!isFinite(x)) continue;

        if (grp === 'ATOM') {
          prot.push({ elem: elem, atom: atomName, resn: resn, ch: chain, resi: resi, x: x, y: y, z: z });
        } else if (grp === 'HETATM') {
          if (METAL_Q[resn]) {
            metals.push({ elem: resn, q: METAL_Q[resn], x: x, y: y, z: z });
          } else if (!SOLVENT_SET[resn]) {
            var hk = resn + ':' + chain + ':' + resi;
            (hets[hk] || (hets[hk] = [])).push({ elem: elem, atom: atomName, resn: resn, ch: chain, resi: resi, x: x, y: y, z: z });
          }
        }
      }
    }

    // Choose best drug-like HETATM (or fallback to an interactive probe ligand in the central cleft)
    var bestKey = null, bestScore = -1;
    Object.keys(hets).forEach(function (k) {
      var arr = hets[k];
      if (arr.length < 6 || arr.length > 90) return;
      var nHet = arr.filter(function (a) { return a.elem === 'N' || a.elem === 'O' || a.elem === 'S' || a.elem === 'F' || a.elem === 'CL'; }).length;
      if (!nHet) return;
      var sc = nHet * 3 + Math.min(arr.length, 45);
      if (sc > bestScore) { bestScore = sc; bestKey = k; }
    });

    var ligRaw = bestKey ? hets[bestKey] : null;
    var ligCode = bestKey ? bestKey.split(':')[0] : 'PROBE';
    var cx = 0, cy = 0, cz = 0;

    if (ligRaw && ligRaw.length) {
      for (var li = 0; li < ligRaw.length; li++) { cx += ligRaw[li].x; cy += ligRaw[li].y; cz += ligRaw[li].z; }
      cx /= ligRaw.length; cy /= ligRaw.length; cz /= ligRaw.length;
    } else if (prot.length) {
      // No small-molecule HETATM (apo structure): place an interactive amphipathic test probe near a His/active pocket
      var anchor = prot.find(function (a) { return a.resn === 'HIS'; }) || prot[Math.floor(prot.length / 2)];
      cx = anchor.x + 2.8; cy = anchor.y + 2.2; cz = anchor.z;
      ligRaw = [
        { atom: 'C1', elem: 'C', x: cx - 1.2, y: cy, z: cz },
        { atom: 'C2', elem: 'C', x: cx, y: cy + 0.8, z: cz },
        { atom: 'C3', elem: 'C', x: cx + 1.2, y: cy, z: cz },
        { atom: 'C4', elem: 'C', x: cx + 0.8, y: cy - 1.1, z: cz },
        { atom: 'C5', elem: 'C', x: cx - 0.8, y: cy - 1.1, z: cz },
        { atom: 'N1', elem: 'N', x: cx, y: cy + 2.1, z: cz },
        { atom: 'O1', elem: 'O', x: cx + 2.3, y: cy + 0.4, z: cz }
      ];
    }

    var nCount = ligRaw.filter(function (a) { return a.elem === 'N'; }).length;
    var oCount = ligRaw.filter(function (a) { return a.elem === 'O'; }).length;
    var drugKind = nCount > 0 ? 'base' : (oCount >= 2 ? 'acid' : 'neutral');
    var drugPka = drugKind === 'base' ? 8.1 : (drugKind === 'acid' ? 4.5 : 0);

    var ligAtoms = ligRaw.map(function (a) {
      return {
        a: a.atom, e: a.elem,
        c: [+(a.x - cx).toFixed(2), +(a.y - cy).toFixed(2), +(a.z - cz).toFixed(2)],
        ion: ((drugKind === 'base' && a.elem === 'N') || (drugKind === 'acid' && a.elem === 'O')) ? 1 : 0
      };
    });
    // Cap ionizable sites at 2
    var ic = 0;
    for (var k = 0; k < ligAtoms.length; k++) {
      if (ligAtoms[k].ion) { ic++; if (ic > 2) ligAtoms[k].ion = 0; }
    }
    var ligBonds = [];
    for (var bi = 0; bi < ligAtoms.length; bi++) {
      for (var bj = bi + 1; bj < ligAtoms.length; bj++) {
        var dx = ligAtoms[bi].c[0] - ligAtoms[bj].c[0];
        var dy = ligAtoms[bi].c[1] - ligAtoms[bj].c[1];
        var dz = ligAtoms[bi].c[2] - ligAtoms[bj].c[2];
        var dd = dx * dx + dy * dy + dz * dz;
        if (dd > 0.65 && dd <= 3.7) ligBonds.push([bi, bj]);
      }
    }

    // Group nearby protein residues within 8.5 A of ligand center
    var resMap = {};
    var shell = [];
    for (var pi = 0; pi < prot.length; pi++) {
      var pa = prot[pi];
      var d2c = (pa.x - cx) * (pa.x - cx) + (pa.y - cy) * (pa.y - cy) + (pa.z - cz) * (pa.z - cz);
      if (d2c <= 110) {
        var rk = pa.ch + ':' + pa.resi + ':' + pa.resn;
        (resMap[rk] || (resMap[rk] = [])).push(pa);
      } else if (d2c <= 240 && pa.atom === 'CA' && shell.length < 85) {
        shell.push([+(pa.x - cx).toFixed(2), +(pa.y - cy).toFixed(2), +(pa.z - cz).toFixed(2)]);
      }
    }
    var residues = [];
    Object.keys(resMap).forEach(function (rk) {
      var arr = resMap[rk];
      var r0 = arr[0];
      var minD = 999, tip = arr[0], ca = arr[0];
      for (var q = 0; q < arr.length; q++) {
        if (arr[q].atom === 'CA') ca = arr[q];
        var dd = Math.sqrt((arr[q].x - cx) * (arr[q].x - cx) + (arr[q].y - cy) * (arr[q].y - cy) + (arr[q].z - cz) * (arr[q].z - cz));
        if (dd < minD) { minD = dd; tip = arr[q]; }
      }
      var ionDef = IONIZABLE_DEFAULT[r0.resn];
      residues.push({
        ch: r0.ch, resi: r0.resi, resn: r0.resn,
        label: r0.resn.charAt(0) + r0.resn.slice(1).toLowerCase() + r0.resi,
        minD: +Math.max(2.6, minD - 2.2).toFixed(2),
        ca: [+(ca.x - cx).toFixed(2), +(ca.y - cy).toFixed(2), +(ca.z - cz).toFixed(2)],
        tip: [+(tip.x - cx).toFixed(2), +(tip.y - cy).toFixed(2), +(tip.z - cz).toFixed(2)],
        kind: ionDef ? ionDef.kind : (/^(PHE|TRP|LEU|ILE|VAL|MET|ALA|PRO)$/.test(r0.resn) ? 'hydrophobic' : 'polar'),
        pKa: ionDef ? ionDef.pKa : null
      });
    });
    residues.sort(function (a, b) { return a.minD - b.minD; });
    residues = residues.slice(0, 32);

    var nearMetals = [];
    for (var mi = 0; mi < metals.length; mi++) {
      var md = Math.sqrt((metals[mi].x - cx) * (metals[mi].x - cx) + (metals[mi].y - cy) * (metals[mi].y - cy) + (metals[mi].z - cz) * (metals[mi].z - cz));
      if (md <= 10.5) {
        nearMetals.push({
          elem: metals[mi].elem, q: metals[mi].q, d: +md.toFixed(2),
          c: [+(metals[mi].x - cx).toFixed(2), +(metals[mi].y - cy).toFixed(2), +(metals[mi].z - cz).toFixed(2)]
        });
      }
    }

    return {
      pdb: pdbId.toUpperCase(),
      name: (metaTitle ? metaTitle.slice(0, 64) : ('PDB ' + pdbId.toUpperCase())) + ' (Live RCSB Pocket)',
      drugName: ligCode === 'PROBE' ? 'Amphipathic Probe (Apo Cleft)' : ('Ligand ' + ligCode),
      receptor: metaTitle || ('RCSB PDB ' + pdbId.toUpperCase()),
      ligCode: ligCode,
      drugPka: drugPka,
      drugKind: drugKind,
      ppbPct: 75.0,
      kdNm: 25.0,
      resTimeSec: 120.0,
      mw: Math.round(ligAtoms.length * 13.5),
      rhA: 4.8,
      accent: '#22D3EE',
      phStory: 'Live experimental coordinates streamed directly from RCSB PDB ' + pdbId.toUpperCase() + ' (' + residues.filter(function (r) { return r.pKa != null; }).length + ' ionizable pocket residues). Slide blood/tissue pH to watch Henderson-Hasselbalch protonation states flip live.',
      viscStory: 'Adjust fluid viscosity (water -> whole blood -> crowded cytosol) and Serum Albumin concentration to feel kinetic k_on/k_off drag vs invariant thermodynamic ΔG.',
      ligAtoms: ligAtoms,
      ligBonds: ligBonds,
      residues: residues,
      metals: nearMetals,
      shell: shell,
      isLiveAdhoc: true
    };
  }

  global.DeepDivePocketPhysics = {
    RT_310K: RT_310K,
    residueCharge: residueCharge,
    drugNetCharge: drugNetCharge,
    computeProtonationMap: computeProtonationMap,
    createSimulationState: createSimulationState,
    evaluatePocketField: evaluatePocketField,
    stepSimulation: stepSimulation,
    parseAnyCifToPocket: parseAnyCifToPocket,
    baseDeltaGKcal: baseDeltaGKcal
  };
})(typeof window !== 'undefined' ? window : globalThis);
