// A small supervised ranker for plans already offered by the browser menu.
// Features use the instruction and column labels, never source observations.
const INTENTS = [
  ['summary', /\b(?:describ\w*|summari[sz]\w*|descriptiv\w*|median|spread|missing|blanks?|readings)\b/i],
  ['histogram', /\b(?:histograms?|bins?|binning|binned|frequency distribution)\b/i],
  ['scatter', /\b(?:scatter\w*|point cloud|plot\s+points|observed points)\b/i],
  ['line', /\b(?:line plot|line chart|time[- ]series|over time|chronolog\w*)\b/i],
  ['box', /\b(?:box plots?|boxplots?|box and whisker)\b/i],
  ['ecdf', /\b(?:ecdf|empirical cumulative|cumulative distribution)\b/i],
  ['heatmap', /\b(?:heat[- ]?map|cross[- ]?tab\w*|contingency)\b/i],
  ['association', /\b(?:correlat\w*|associat\w*|relationship|related)\b/i],
  ['pearson', /\bpearson\b/i],
  ['spearman', /\bspearman\b/i],
  ['rank', /\b(?:ranks?|ordinal|non[- ]?parametric|rank[- ]based)\b/i],
  ['fit', /\b(?:regress\w*|predict\w*|coefficients?|slope|intercept|fitt?ed|fit|calibrat\w*|linear model|best[- ]fit)\b/i],
  ['no_fit', /\b(?:without|no|skip)\s+(?:a\s+|any\s+)?(?:fit\w*|regression|trend\s*line|line)\b/i],
  ['compare', /\b(?:compar\w*|differ\w*|test\w*|treatments?|groups?)\b/i],
  ['paired', /\b(?:paired|matched|within[- ]\w+|same .{1,36}? (?:times?|visits?)|repeated|before and after)\b/i],
  ['welch', /\b(?:welch|unequal variances?|two[- ]sample t)\b/i],
  ['anova', /\b(?:anova|analysis of variance|omnibus|all three groups|among the groups)\b/i],
  ['mannwhitney', /\b(?:mann[- –]?whitney|rank[- ]sum)\b/i],
  ['kruskal', /\bkruskal\b/i],
  ['categorical', /\b(?:chi[- ]?(?:square|squared)|categorical|categor\w*|cross[- ]?tab\w*|contingency|proportions?)\b/i],
  ['counts', /\b(?:weight(?:s|ed|ing)?|aggregat\w*|frequenc\w*|count column|represented)\b/i],
  ['uncertain_design', /\b(?:either|unclear|unsure|not sure|do not know|don['’]t know|not said|haven['’]t said|tell whether)\b/i],
  ['unsupported', /\b(?:bayes\w*|mixed[- ]effects?|survival|bootstrap|wilcoxon|regress\w*\s+with\s+(?:two|multiple)|imput\w*|forecast\w*)\b/i],
];
const ROLES = ['x', 'y', 'group', 'subject', 'count'];
const MAX_OFFSET = 1.75;

function normalized(value) {
  return String(value ?? '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
}

function hasRoleHint(request, name, role) {
  if (role === 'x') {
    return request.includes(` ${name} as the predictor `) || request.includes(` ${name} as predictor `) ||
      request.includes(` predictor ${name} `) || request.includes(` from ${name} `) ||
      request.includes(` against ${name} `) || request.includes(` ${name} on the x axis `);
  }
  if (role === 'y') {
    return request.includes(` ${name} as the response `) || request.includes(` ${name} as response `) ||
      request.includes(` ${name} as the outcome `) || request.includes(` predict ${name} `) ||
      request.includes(` regress ${name} on `) || request.includes(` ${name} against `) ||
      request.includes(` ${name} on the y axis `);
  }
  if (role === 'group') return request.includes(` by ${name} `) || request.includes(` across ${name} `);
  if (role === 'subject') return request.includes(` by ${name} `) || request.includes(` matched on ${name} `);
  return request.includes(` weighted by ${name} `) || request.includes(` using ${name} as `);
}

export function candidateFeatures(context, candidate) {
  const instruction = String(context?.instruction ?? '');
  const request = ` ${normalized(instruction)} `;
  const plan = candidate?.plan ?? {};
  const action = plan.action === 'clarify' ? 'clarify' : 'analyze';
  const method = action === 'clarify' ? 'clarify' : String(plan.method ?? 'none');
  const plot = String(plan.plot ?? 'none');
  const design = context?.design === 'independent' || context?.design === 'paired' ? context.design : 'unknown';
  const features = { [`method:${method}`]: 1, [`plot:${plot}`]: 1, [`design:${design}:${method}`]: 1 };
  for (const [intent, pattern] of INTENTS) {
    if (pattern.test(instruction)) {
      features[`intent:${intent}:method:${method}`] = 1;
      features[`intent:${intent}:plot:${plot}`] = 1;
    }
  }

  const quoted = new Set(Array.from(instruction.matchAll(/["`“‘]([^"`”’]+)["`”’]/gu), match => normalized(match[1])));
  for (const role of ROLES) {
    const name = normalized(plan[role]);
    if (!name) continue;
    if (quoted.has(name) || name.length > 1 && request.includes(` ${name} `)) {
      features[`role:${role}:mentioned`] = 1;
    }
    if (hasRoleHint(request, name, role)) features[`role:${role}:direction`] = 1;
  }
  return features;
}

export function learnedOffsets(context, menu, model) {
  if (model?.version !== 1 || !model.weights || typeof model.weights !== 'object' || Array.isArray(model.weights)) {
    return menu.map(() => 0);
  }
  return menu.map(candidate => {
    let score = 0;
    for (const [name, value] of Object.entries(candidateFeatures(context, candidate))) {
      const weight = model.weights[name];
      if (Number.isFinite(weight)) score += value * Math.max(-MAX_OFFSET, Math.min(MAX_OFFSET, weight));
    }
    return Math.max(-MAX_OFFSET, Math.min(MAX_OFFSET, score));
  });
}

export function learnedScores(context, menu, model) {
  return learnedOffsets(context, menu, model).map((offset, index) => offset - 1.45 * Math.log1p(index));
}
