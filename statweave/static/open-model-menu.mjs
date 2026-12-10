// Build analysis choices from the user's wording and bounded column metadata.
const DESIGN = new Set(["unknown", "independent", "paired"]);
export const LETTERS = "ABCDEFGHIJKLMNOPQRST";

export function metadata(value) {
  if (!value || typeof value !== "object" ||
      typeof value.instruction !== "string" || !value.instruction.trim() ||
      value.instruction.length > 8000 || !Array.isArray(value.columns) ||
      value.columns.length < 1 || value.columns.length > 64) {
    throw new Error("Use an instruction of at most 8,000 characters and a table with 1–64 columns.");
  }
  const names = new Set();
  const columns = value.columns.map((column) => {
    if (!column || typeof column.name !== "string" || !column.name.trim() ||
        column.name.length > 120 || names.has(column.name)) {
      throw new Error("The model needs distinct, nonempty column names of at most 120 characters.");
    }
    names.add(column.name);
    return {
      name: column.name,
      analysis_type: typeof column.analysis_type === "string" ? column.analysis_type.slice(0, 32) : "unknown",
      distinct_count: Number.isSafeInteger(column.distinct_count) && column.distinct_count >= 0
        ? column.distinct_count : null,
    };
  });
  return {
    instruction: value.instruction.trim(),
    design: DESIGN.has(value.design) ? value.design : "unknown",
    layout: value.layout === "possible_parallel_tables" ? value.layout : null,
    columns,
  };
}

function isIdentifier({ name }) {
  const label = name.replace(/[_-]/g, " ").trim();
  return /\b(id|identifier)\b/i.test(label) ||
    /^(?:subject|participant|patient|person|student|animal|mouse|rat|unit|plot|pair|bottle|replicate|sample)(?: number| code)?$/i.test(label);
}

function isVisit({ name }) {
  return /\b(visit|time|phase|period|stage|session|occasion|condition|treatment)\b/i.test(name.replace(/[_-]/g, " "));
}

export function choices(context) {
  const { design, columns, instruction } = context;
  const lower = instruction.toLowerCase().replace(/[_-]/g, " ");
  const quoted = ({ name }) => JSON.stringify(name);
  const position = ({ name }, start = 0) => {
    const words = name.toLowerCase().replace(/[_-]/g, " ").trim();
    const label = words.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replace(/\s+/g, "\\s+");
    const match = new RegExp(`(?:^|[^a-z0-9])(${label})(?=$|[^a-z0-9])`).exec(lower.slice(start));
    return match ? start + match.index + match[0].length - match[1].length : -1;
  };
  const mention = (column) => position(column) >= 0 ? 2 : 0;
  const rank = (a, b) => mention(b) - mention(a);
  const numeric = columns.filter(c => c.analysis_type === "numeric" && !isIdentifier(c)).sort(rank).slice(0, 6);
  const categories = columns.filter(c => c.analysis_type === "categorical" && !isIdentifier(c)).sort(rank).slice(0, 6);
  const subjects = columns.filter(isIdentifier).sort(rank).slice(0, 3);
  const has = (pattern) => pattern.test(instruction);
  const histogram = has(/\b(histogram|binned|bins|binning|frequency)\b/i);
  const ecdf = has(/\becdf\b|empirical cumulative/i);
  const noFit = has(/\b(?:no|without|skip)\s+(?:a\s+)?(?:fit(?:ted|ting)?(?:\s+a)?(?:\s+line)?|regression|trend(?:\s+line)?)\b/i);
  const fit = !noFit && has(/predict|calibrat|straight.line|\bfit(?:ted)?\b|regress|slope|intercept|coefficients|equation/i);
  const correlation = has(/correlat|associat|relationship/i);
  const scatter = has(/\b(?:scatter|scatterplot|point cloud)\b/i) || numeric.filter(mention).length >= 2 &&
    has(/\b(?:dot plot|one dot|as points|plotted pairs|horizontal axis|horizontally)\b/i);
  const line = has(/\b(?:line (?:plot|graph|chart)|time[ -]series plot|time plot|connected line|connected .{0,35}curve)\b/i);
  const box = has(/\b(?:boxplots?|box(?:es)? (?:plots?|and whisker|for each|for the))\b/i);
  const distribution = has(/\bdistribution (?:plot|figure|chart)\b/i);
  const ranks = has(/rank|ordinal|mann.whitney|kruskal|nonparametric|non.parametric/i);
  const groupTest = has(/compar|differs?|effect|anova|t.test|\btest\b|treatment|omnibus/i);
  const categoriesTest = has(/chi.square|cross.tab|contingency|categorical|proportions/i);
  const clarificationFor = (message) => ({
    score: 0,
    label: "ask for clarification or explain the limitation",
    plan: { action: "clarify", message },
  });
  if (context.layout === "possible_parallel_tables") return [clarificationFor(
    "The sheet appears to contain separate blocks. Which block holds the observations, what does a row represent, and how are missing values coded? Review the original grid before comparing columns.",
  )];
  if (has(/\b(?:kaplan[ -]?meier|log[ -]?rank|survival analysis|censor(?:ed|ing)|never failed|time[ -]to[ -]event)\b/i) ||
      has(/\bstill[ -](?:working|operating|event.free|alive)\b.{0,70}\b(?:stopped|ended|cutoff|follow.up)\b/i)) return [clarificationFor(
    "Which columns record follow-up time and whether the event occurred? Use the offline survival workflow for a time-to-event analysis with censored observations.",
  )];
  if (has(/\b(?:fill|replace|turn|treat|interpret)\w*\s+(?:(?:the|each)\s+)?(?:blank|missing|unmeasured|unrecorded|absent)\b.{0,45}\b(?:zero|0|dry days?)\b/i)) return [clarificationFor(
    "A missing reading has an unknown value. Should I summarize the observed values and report how many readings are missing?",
  )];
  const weightClause = /\b(?:weighted\s+by|using\s+(?:the\s+)?(?:counts?\s+in|frequencies\s+in))\s+/i.exec(lower);
  const weighted = weightClause || has(/\b(?:using\s+(?:the\s+)?(?:counts?|frequencies)|frequency[ -]weight(?:s|ed|ing)?)\b/i);
  const count = weightClause
    ? numeric.find(c => {
      const start = weightClause.index + weightClause[0].length;
      const match = position(c, start);
      return match >= start && /^["`“‘\s]*$/.test(lower.slice(start, match));
    })
    : numeric.find(c => weighted && mention(c) && /count|freq|frequency|weight|observed|total|number/i.test(c.name)) ||
      (weighted && numeric.length === 1 && mention(numeric[0]) ? numeric[0] : null);
  if (weighted && categoriesTest && !count) return [clarificationFor(
    "Which numeric column holds the number of observations represented by each cell? Name it before I stage a weighted comparison.",
  )];
  const candidates = [];
  const add = (score, label, method, plot, fields) => {
    candidates.push({ score, label, plan: { action: "analyze", method, plot, message: `Propose ${label}.`, ...fields } });
  };
  for (const y of numeric) {
    if (y === count) continue;
    add(mention(y) + 2, `descriptive summary of ${quoted(y)}`, "describe", "distribution", { y: y.name });
    add(mention(y) + (histogram ? 15 : 1), `histogram of ${quoted(y)}`, "describe", "histogram", { y: y.name });
    if (box) for (const group of categories) {
      if (group.distinct_count != null && (group.distinct_count < 2 || group.distinct_count > 20)) continue;
      add(16 + mention(y) + mention(group), `descriptive box plot of ${quoted(y)} by ${quoted(group)}`,
        "describe", "box", { y: y.name, group: group.name });
    }
  }
  const directional = (x, y) => {
    const left = position(x);
    const right = position(y);
    if (left < 0 || right < 0) return 0;
    const xWords = /\b(?:horizontal(?:ly| axis)?|x axis|along the bottom)\b/;
    const yWords = /\b(?:vertical(?:ly| axis)?|y axis|up the side)\b/;
    const xText = lower.slice(left + x.name.length, left < right ? right : left + x.name.length + 32);
    const yText = lower.slice(right + y.name.length, right < left ? left : right + y.name.length + 32);
    if (xWords.test(xText) || yWords.test(yText)) return 4;
    if (xWords.test(yText) || yWords.test(xText)) return -2;
    const between = lower.slice(Math.min(left, right), Math.max(left, right));
    const outcomeFirst = /\b(?:against|versus|over|by|vs)\b/.test(between) && !/\b(?:horizontal|x axis)\b/.test(between);
    return (outcomeFirst ? right < left : left < right) ? 3 : -1;
  };
  if ((scatter || line) && !fit && !categoriesTest) for (const x of numeric) for (const y of numeric) {
    if (x === y) continue;
    const plot = line ? "line" : "scatter";
    const score = (correlation || ranks ? 4 : 11) + mention(x) + mention(y) + directional(x, y);
    add(score, `descriptive ${plot} plot of ${quoted(y)} on ${quoted(x)}`, "describe", plot, { x: x.name, y: y.name });
  }
  // Inferential options appear only for a design the user already supplied.
  if (design === "paired") {
    const conditions = columns.filter(c => !isIdentifier(c) &&
      (c.analysis_type === "categorical" || c.analysis_type === "numeric") &&
      (c.distinct_count === 2 || c.distinct_count == null && isVisit(c)))
      .sort((a, b) => rank(a, b) || Number(isVisit(b)) - Number(isVisit(a))).slice(0, 3);
    for (const subject of subjects) for (const group of conditions) for (const y of numeric) {
      if (y === group) continue;
      add(14 + mention(subject) + mention(group) + mention(y) + Number(isVisit(group)),
        `paired t-test of ${quoted(y)} across ${quoted(group)}, matched by ${quoted(subject)}`,
        "paired_t", "paired", { y: y.name, group: group.name, subject: subject.name });
    }
    for (let i = 0; i < numeric.length; i++) for (let j = i + 1; j < numeric.length; j++) {
      const [x, y] = [numeric[i], numeric[j]];
      add(11 + mention(x) + mention(y), `paired t-test of ${quoted(x)} and ${quoted(y)} within each row`,
        "paired_t", "paired", { x: x.name, y: y.name, columns: [x.name, y.name] });
    }
  }
  if (design === "independent") {
    for (const x of numeric) for (const y of numeric) {
      if (x === y) continue;
      const predictor = /dose|concentration|predictor|exposure|time|input/i.test(x.name) ? 1 : 0;
      const response = /response|outcome|absorbance|result|output/i.test(y.name) ? 1 : 0;
      const matches = mention(x) + mention(y);
      if (!noFit) add(matches + (fit ? 12 : 1) + predictor + response,
        `regression predicting ${quoted(y)} from ${quoted(x)}`, "regression", "scatter", { x: x.name, y: y.name });
      add(matches + (correlation && !fit ? 12 : 0) + predictor + response,
        `Pearson correlation, plot ${quoted(y)} against ${quoted(x)}`, "pearson", "scatter", { x: x.name, y: y.name });
      add(matches + (correlation && ranks ? 14 : -1) + predictor + response,
        `Spearman rank correlation of ${quoted(x)} and ${quoted(y)}`, "spearman", "scatter", { x: x.name, y: y.name });
    }
    const groups = columns.filter(c => !isIdentifier(c) &&
      (c.analysis_type === "categorical" || /group|treatment|condition|cohort|variety/i.test(c.name)) &&
      (c.distinct_count == null || c.distinct_count >= 2 && c.distinct_count <= 12)).sort(rank).slice(0, 6);
    for (const group of groups) for (const y of numeric) {
      if (group === y) continue;
      const matches = mention(group) + mention(y);
      if (group.distinct_count == null || group.distinct_count === 2) {
        add(matches + (groupTest && !ranks ? 12 : 3), `Welch t-test of ${quoted(y)} by ${quoted(group)}`,
          "ttest", "distribution", { y: y.name, group: group.name });
        add(matches + (ranks ? 14 : 2), `Mann–Whitney rank test of ${quoted(y)} by ${quoted(group)}`,
          "mannwhitney", ecdf ? "ecdf" : "box", { y: y.name, group: group.name });
      }
      if (group.distinct_count == null || group.distinct_count >= 3) {
        add(matches + (groupTest && !ranks ? 12 : 3), `one-way ANOVA of ${quoted(y)} by ${quoted(group)}`,
          "anova", "distribution", { y: y.name, group: group.name });
        add(matches + (ranks ? 14 : 2), `Kruskal–Wallis rank test of ${quoted(y)} by ${quoted(group)}`,
          "kruskal", ecdf ? "ecdf" : "box", { y: y.name, group: group.name });
      }
    }
    const levels = categories.filter(c => c.distinct_count == null || c.distinct_count >= 2 && c.distinct_count <= 12);
    for (let i = 0; i < levels.length; i++) for (let j = i + 1; j < levels.length; j++) {
      const [x, y] = [levels[i], levels[j]];
      const weight = count ? ` weighted by ${quoted(count)}` : "";
      add(mention(x) + mention(y) + (categoriesTest ? 13 : 2) + (count ? 7 : 0),
        `chi-square cross-tab of ${quoted(x)} and ${quoted(y)}${weight}`, "chi2", "heatmap",
        { x: x.name, y: y.name, ...(count ? { count: count.name } : {}) });
    }
  }

  const clarification = clarificationFor(design === "unknown"
      ? "What is the experimental unit, and are observations from separate units or repeated on the same unit? For a descriptive plot, tell me which column to plot."
      : "I need a clearer supported analysis choice. Which columns hold the outcome and the comparison, predictor, or matching ID?");
  const menu = candidates.sort((a, b) => b.score - a.score).slice(0, LETTERS.length - 1);
  // Place the safe answer first when an inferential request lacks a design.
  if (design === "unknown" && !histogram && !scatter && !line && !box && !distribution &&
      (groupTest || fit || correlation || ranks || categoriesTest)) return [clarification];
  else menu.push(clarification);
  return menu;
}
