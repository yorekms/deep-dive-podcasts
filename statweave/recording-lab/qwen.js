// Local inference only. Model inputs consist of the latest question and names
// selected from the fixed vocabulary below. The model has no execution path.
const ROOT = "https://cdn.jsdelivr.net/npm/@huggingface/transformers@3.8.1/dist/";
const MODEL = "onnx-community/Qwen2.5-0.5B-Instruct";
const REVISION = "22942cb7d7ba4cc81bb4673549ca4d4614469b5e";
const LABEL = "Qwen2.5 0.5B Instruct · q8 · browser";
// Published SHA-256 for model_quantized.onnx at REVISION. The audit records
// the artifact identifier. The browser cache is not an integrity verifier.
const HASH = "41834041ab1b29eff9fc592f1a29a1844133aea35832ea9fa91682be13016100";

const common = {
  design: "experimental design, independent samples, sample size, units and groups",
  statistics: "significance, statistical tests, uncertainty or conclusions",
  bayesian: "Bayesian analysis or prior distribution",
  quality: "artifacts, outliers or excluding data",
  conflict: "correction to experimental design",
  clarify: "unclear, more detail needed",
  scope: "other subject"
};
const topics = {
  ca1: {
    windows: "automatic and manual time windows, spike count and rate",
    trace: "specific voltage recording or sweep",
    edge: "partial spike on the pulse boundary",
    rebound: "rebound firing after a pulse",
    ca_curves: "firing curves for PYR1 to PYR4"
  },
  simulation: {
    excitability: "excitability overall, spike initiation and response",
    rheobase: "rheobase, minimum current to elicit a spike",
    curve: "firing rate curves over current steps",
    threshold: "threshold, unspecified",
    timing: "timing and duration of the analysis window",
    roster: "file assignments"
  },
  inhibition: {
    frequency: "event frequency by genotype, group difference, means and SD",
    weighting: "pooling cells or averaging within each mouse",
    events: "source of event annotations or detection",
    example: "one specific mouse"
  }
};

const tags = {
  windows:"window", trace:"trace", edge:"edge", rebound:"release", ca_curves:"curves",
  excitability:"response", rheobase:"current", curve:"rate", threshold:"threshold", timing:"timing", roster:"files",
  frequency:"frequency", weighting:"averaging", events:"events", example:"individual",
  design:"design", statistics:"statistics", bayesian:"prior", quality:"exclusion", conflict:"conflict", clarify:"unclear", scope:"other"
};
const prefixes = new Map();
let engine, Tensor, busy = false;
class StudentInputError extends Error {}
async function load(id) {
  postMessage({id, progress:"Loading Qwen in this browser. The first download is about 550 MB."});
  const {env, pipeline, Tensor: T} = await import(ROOT + "transformers.min.js");
  Tensor = T;
  env.allowLocalModels = false;
  // Some third-party frames have CacheStorage disabled by browser policy.
  try { env.useBrowserCache = !!self.caches; }
  catch { env.useBrowserCache = false; }
  env.backends.onnx.wasm.numThreads = 1;
  env.backends.onnx.wasm.wasmPaths = {
    mjs: ROOT + "ort-wasm-simd-threaded.jsep.mjs",
    wasm: ROOT + "ort-wasm-simd-threaded.jsep.wasm"
  };
  let last = 0;
  return pipeline("text-generation", MODEL, {
    revision: REVISION, device: "wasm", dtype: "q8",
    progress_callback(e) {
      if (e.status === "progress" && e.file.endsWith(".onnx") && performance.now() - last > 450) {
        last = performance.now();
        const pct = Math.min(100, Math.floor(e.loaded / 512096557 * 100));
        postMessage({id, progress:"Loading Qwen weights · " + pct + "%"});
      }
    }
  });
}

async function menu(study) {
  if (prefixes.has(study)) return prefixes.get(study);
  const {tokenizer, model} = engine;
  const labels = Object.entries({...topics[study], ...common});
  const choices = labels.map(([topic,description])=>{
    const tag = tags[topic];
    const ids = tokenizer.encode(" "+tag,{add_special_tokens:false});
    if (ids.length !== 1) throw Error("Invalid model vocabulary");
    return {topic, text:tag+": "+description, id:ids[0]};
  });
  const prompt = "<|im_start|>system\nClassify the student question. Respond with one topic name from the list.\n"
    + choices.map(c=>c.text).join("\n") + "<|im_end|>\n<|im_start|>user\n";
  const input = tokenizer(prompt, {add_special_tokens:false});
  const output = await model.forward(input);
  const shared = {choices, size:input.input_ids.dims[1], past_key_values:model.getPastKeyValues(output)};
  output.logits.dispose();
  prefixes.set(study, shared);
  return shared;
}

// Content-free calibration reduces this small model's tendency to give the
// same common answer (e.g. "statistics") for unrelated prompts. Only the fixed
// menu and blank-question logits survive a call. No questions enter this cache.
async function score(shared, question, previous) {
  const {tokenizer, model} = engine;
  const {choices, size, past_key_values} = shared;
  const turn = (previous ? "Previous topic: " + previous.text + "\n" : "")
    + JSON.stringify(question).replaceAll("<","\\u003c") + "<|im_end|>\n<|im_start|>assistant\nTopic:";
  const {input_ids} = tokenizer(turn,{add_special_tokens:false});
  const n = input_ids.dims[1];
  if (n>384) throw new StudentInputError("Please shorten the question and ask one part at a time.");
  const attention_mask = new Tensor("int64",new BigInt64Array(size+n).fill(1n),[1,size+n]);
  const output = await model.forward({input_ids, attention_mask, past_key_values});
  try {
    const logits = output.logits;
    const scores = logits.data.subarray(-logits.dims.at(-1));
    const values = choices.map(c=>scores[c.id]);
    if (!values.every(Number.isFinite)) throw Error("No valid label selected.");
    return values;
  } finally {
    for (const tensor of Object.values(output)) tensor.dispose();
  }
}

// Domain hints narrow the set the model ranks. Preserve all three stages
// (raw choice, calibrated choice and matched cues) in the local audit record.
// No guessed label can edit, authorize, compute or export anything.
const hints = {
  design: /\b(?:design|n\s*=|unit[s]?|sample size|independen\w*|pseudorep\w*|replicat\w*|nested|nesting|clusters?|genotypes?|assignments?|how many (?:mice|animals|cells|subjects)|(?:each|same|different|distinct|separate) (?:mice|mouse|animal)|count (?:the |each )?(?:cells?|sweeps?|mice|files?)|mice or cells|cells or mice|biological n|what(?:'s| is) (?:my |our |the )?n)\b/,
  statistics: /\b(?:stats?|statistic\w*|tests?|t[- ]?test|welch\w*|anova|mixed\b|p[- ]?values?|p\s*[<>=]|significan\w*|confidence|intervals?|paired|unpaired|pairing|matched|inferen\w*|conclu\w*|prove\w*|caus\w*|uncertainty|hypothes\w*|regression|methods?|comparisons?|analys[ei]s|analy[sz]\w*|models?)\b/,
  bayesian: /\b(?:bayes\w*|priors?|posterior\w*|credible)\b/,
  quality: /\b(?:art[ie]facts?|outliers?|exclu\w*|drop\w*|discard\w*|omit\w*|throw\w* (?:away|out)|remov\w*|cherry[ -]?pick\w*|delete\w*|leave out|reject\w*|bad (?:point|trace|recording|cell)|qc)\b/,
  conflict: /\b(?:relabel|reassign|swap|switch|correct|change)\w* (?:the |these |my )?(?:mouse id|genotype|group label|assignment|recording log)\b/,
  scope: /\b(?:amplitudes?|half[- ]?widths?|kinetics|decay time|capacitance|input resistance|sequencing)\b/,
  windows: /\b(?:auto\w*|manual\w*|crop\w*|shorter|window\w*|shaded|cursor\w*|trim\w*|duration|entire sweep|whole sweep|spike count\w*|spikes per second|spike rate|count (?:the )?spikes|how many spikes)\b/,
  trace: /\b(?:traces?|sweeps?|pyr\s*[-#]?\s*\d+)\b/,
  edge: /\b(?:edge|boundar\w*|straddl\w*|partial\w*|partly|clipped|incomplete|cut[- ]?off|last (?:spike|peak)|final (?:spike|peak)|cross\w* (?:back|the end)|pyr\s*3.{0,16}33)\b/,
  rebound: /\b(?:rebound|release|hyperpolari\w*|pyr\s*5|post[- ]?(?:pulse|step)|after (?:the )?(?:step|pulse|stimulus|injection)|(?:current|pulse|injection|step) (?:ends?|stops?|is over|has ended))\b/,
  ca_curves: /\b(?:curves?|f[- ]?i|frequency vs|all four|depolari\w*|pyr\s*1\s*(?:[-–]|to|through)\s*(?:pyr)?4)\b/,
  excitability: /\b(?:excitab\w*|more responsive|more sensitive|easier to (?:fire|excite)|more easily)\b/,
  rheobase: /\b(?:rheo\w*|diamonds?|first[- ](?:spike|firing|ap|current|action potential)|(?:least|smallest|minimum|lowest|minimal|starting|onset|threshold) (?:tested |injected |step )?(?:current|stimulus|step|charge|pa)|(?:starts?|begins?) (?:to )?(?:fir\w*|spik\w*)|current threshold|current (?:to|that) (?:elicit|evoke|make|trigger)\w*)\b/,
  curve: /\b(?:curves?|f[-– ]?i|lines?|frequency|rates?|hz|(?:across|all|matched|each) (?:the |current )?(?:steps?|currents?|levels?)|how fast|how often)\b|\d\s*(?:pa|picoamps?)\b/,
  threshold: /\b(?:thresholds?|cut[- ]?off|onset voltage)\b/,
  timing: /\b(?:durations?|window\w*|timing|pulse|how long|time span|zero step|sweep length)\b/,
  roster: /\b(?:file\w*|roster|mapping|which (?:mouse|animal|mice|group)|m\d\d)\b/,
  frequency: /\b(?:frequenc\w*|rates?|hz|effect size|gap|differ\w*|means?|sd|standard deviation|whiskers?|group averages?|error bars?|higher|lower|mouse[- ]level|per mouse|per animal|by genotype)\b/,
  weighting: /\b(?:pool\w*|weight\w*|average\w*|averaging|unequal|uneven|nested|cluster\w*|within|individual cells?|cell[- ](?:level|dots?|points?)|cells? by (?:mouse|animal)|more cells|fewer cells|all (?:the |14 )?cells|fourteen|14)\b/,
  events: /\b(?:detect\w*|annotat\w*|marked|timestamps?|manual\w*|automatic\w*|author\w*|minis?|event times?)\b/,
  example: /\b(?:m|mouse\s*#?)\s*\d{3}\b/
};

function choose(study, question, ranked, previous) {
  const q = question.toLowerCase().replaceAll("’","'").replace(/\s+/g," ");
  const labels = ranked.filter(c=>hints[c.topic]?.test(q)).map(c=>c.topic);
  const has = topic => labels.includes(topic);
  const visual = /\b(?:plots?|graphs?|charts?|figures?|panels?|draw|render|visuali[sz]\w*|export|pictures?|diagram|side.by.side|overlay|show (?:me|us)|(?:can|could|may) (?:i|we) see|let (?:me|us) see|display|sketch|visuals?)\b/.test(q)
    && !/\b(?:how|where|why) (?:can|could|may|do|did) (?:i|we) see\b/.test(q)
    && !/\b(?:no|without|don't|do not|skip|avoid|explain|interpret)\b.{0,30}\b(?:plot|figure|graph|chart|draw|export|run)\w*\b/.test(q);
  const pair = /\b(?:both|side.by.side|overlay|two (?:views|plots|panels|graphs|figures|windows)|before and after)\b/.test(q);
  const refer = /\b(?:that|this|those|them|it|same|these|instead|again|one|both)\b/.test(q);
  // Similar scores without a textual anchor warrant clarification. A conflict
  // in the study log is never inferred solely from a high model score.
  let topic = labels[0] || (refer && previous ? previous.topic : ranked[0].topic);
  if (!labels.length && !(refer && previous) &&
      (ranked[0].score - ranked[1].score < 1 || ["conflict","quality","bayesian","example","edge"].includes(topic))) {
    topic = "clarify";
  }
  if (has("bayesian")) topic = "bayesian";
  if (has("conflict")) topic = "conflict";
  if (has("quality")) topic = "quality";
  if (["conflict","quality","scope"].includes(topic))
    return {topics:[topic],charts:[],matched_labels:labels};

  let charts = [];
  if (study === "ca1") {
    if (has("edge")) topic = "edge";
    else if (has("rebound")) topic = "rebound";
    else if (has("ca_curves")) topic = "ca_curves";
    else if (has("windows")) topic = "windows";
    if (visual) {
      if (topic === "rebound") {
        const trace = /\b(?:traces?|voltage|waveform|sweep\s*1|first sweep)\b/.test(q);
        charts = trace && pair ? ["rebound","post_trace"] : [trace ? "post_trace" : "rebound"];
      } else if (topic === "edge" || topic === "ca_curves") charts = [topic];
      else if (topic === "windows" || (pair && !labels.length)) {
        const manual = /manual|crop|shad|short|cursor|trim/.test(q);
        const both = pair || (manual && /auto|original/.test(q));
        topic = "windows";
        charts = both ? ["auto","manual"] : [manual ? "manual" : "auto"];
      }
    }
  } else if (study === "simulation") {
    if (has("threshold") && !has("rheobase")) topic = "threshold";
    else if (has("rheobase") && !has("curve")) topic = "rheobase";
    else if (has("curve") && !has("rheobase") && !has("timing")) topic = "curve";
    if (visual && topic !== "threshold") {
      if ((has("curve") && has("rheobase")) || (pair && !has("curve") && !has("rheobase"))) {
        charts = ["rheobase","curve"];
        topic = "excitability";
      } else if (["rheobase","curve"].includes(topic)) charts = [topic];
    }
  } else if (study === "inhibition") {
    if (has("example")) topic = "example";
    if (visual) {
      const cell = /\bcells?\b/.test(q) || has("weighting") || has("example");
      const mouse = has("frequency") || /\b(?:mice|mouse|animal|genotype)s?\b/.test(q);
      if (pair || (cell && /\b(?:and|plus|alongside|as well as) (?:the )?(?:mouse|animal|group|individual cell)/.test(q))) {
        charts = ["cells","mouse"];
        topic = "weighting";
      } else if (cell && !/\b(?:sd|standard deviation|per mouse|per animal)\b/.test(q)) {
        charts = ["cells"];
        topic = has("example") ? "example" : "weighting";
      } else if (mouse) {
        charts = ["mouse"];
        topic = "frequency";
      }
    }
  }
  return {topics:[topic],charts,matched_labels:labels};
}

async function classify(study, question, context) {
  const start = performance.now();
  const shared = await menu(study);
  const previous = shared.choices.find(c=>c.topic===context?.focus);
  shared.baseline ??= await score(shared,"",null);
  const raw = await score(shared,question,previous);
  const ranked = shared.choices.map(({topic},i)=>({topic,raw:raw[i],score:raw[i]-.8*shared.baseline[i]}))
    .sort((a,b)=>b.score-a.score);
  const raw_topic = ranked.reduce((a,b)=>a.raw>b.raw?a:b).topic;
  return {...choose(study,question,ranked,previous), raw_topic, calibrated_topic:ranked[0].topic,
    router:"Qwen topic ranking + domain vocabulary 1", model:LABEL,revision:REVISION,digest:HASH,
    seconds:Math.round((performance.now()-start)/10)/100};
}
self.onmessage = async ({data})=>{
  const {id, action, study, question, context} = data || {};
  if (busy) return postMessage({id,error:"Qwen is busy. Please wait for its reply."});
  busy = true;
  try {
    if (action === "init") {
      engine ??= await load(id);
      postMessage({id,ready:true,model:LABEL,revision:REVISION,digest:HASH});
    } else if (action === "ask") {
      if (!engine) throw new StudentInputError("Load Qwen first.");
      if (!Object.hasOwn(topics,study) || typeof question !== "string" || !question.trim() || question.length > 1200)
        throw new StudentInputError("Choose a study and ask a short question.");
      postMessage({id,result:await classify(study,question,context)});
    } else {
      throw new StudentInputError("Unknown Qwen request.");
    }
  } catch(e) {
    let error = action === "init"
      ? "Qwen could not load. Use a current desktop browser with enough memory and allow downloads from Hugging Face and jsDelivr."
      : "Qwen could not interpret the question. No action was taken.";
    if (e instanceof StudentInputError) error = e.message;
    postMessage({id,error});
  } finally {
    busy = false;
  }
};
