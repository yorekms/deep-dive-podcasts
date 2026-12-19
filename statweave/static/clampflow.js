/* A self-contained, local-only study in the browser workbench. */
(() => {
  'use strict';
  const request = window.statweaveClampRequest;
  if (!request) return;
  const open = document.createElement('button');
  open.className = 'btn btn-primary btn-sm';
  open.id = 'cf-open';
  open.type = 'button';
  open.textContent = 'ClampFlow folder';
  document.querySelector('.intake-bar').prepend(open);
  const dialog = document.createElement('dialog');
  dialog.id = 'cf';
  dialog.setAttribute('aria-labelledby', 'cf-title');
  dialog.innerHTML = `
    <header>
      <div><small>STATWEAVE &nbsp; / &nbsp; CLAMPFLOW</small>
        <h2 id="cf-title">Control vs KO</h2></div>
      <div class="cf-actions">
        <button id="cf-pick">Choose folder</button>
        <button id="cf-pick-files">Select workbooks</button>
        <button id="cf-restore" hidden>Restore map</button>
        <button id="cf-save" hidden>Save record</button>
        <button id="cf-close" aria-label="Close ClampFlow study" title="Keep study in this tab">Close</button>
      </div>
      <input type="file" id="cf-folder" webkitdirectory multiple hidden>
      <input type="file" id="cf-files" accept=".xlsx" multiple hidden>
      <input type="file" id="cf-record" accept=".json" hidden>
    </header>
    <div id="cf-status" role="status" hidden></div>
    <div id="cf-start">
      <div>
        <svg aria-hidden="true" viewBox="0 0 200 60" width="200" height="60" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round">
          <path d="M2 42h30l14 -4 3 -30 5 45 7 -13 14 -3 4 -25 5 40 7 -12 16 -3 4 -23 5 37 8 -11 18 -2 5 -19 4 30 9 -7h38"/>
        </svg>
        <h2>Drop a folder of ClampFlow workbooks here</h2>
        <p>Use one .xlsx per recording or paired voltage-clamp experiment. We’ll match cells to mice together before comparing genotypes.</p>
        <button id="cf-browse" class="cf-primary">Choose a folder</button>
        <p>Workbooks stay in this tab. No AI key is needed.</p>
      </div>
    </div>
    <div id="cf-study" hidden>
      <section id="cf-conversation">
        <div class="cf-heading"><strong>Study conversation</strong><small>Guided · local</small></div>
        <div id="cf-log" role="log" aria-label="Study conversation"></div>
        <div id="cf-prompts"></div>
        <form id="cf-form">
          <textarea id="cf-input" rows="3" aria-label="Ask about your ClampFlow study" maxlength="3000"
            placeholder="Which cells came from each mouse?"></textarea>
          <div class="cf-heading"><small>Shift + Enter adds a line</small>
            <button id="cf-send" class="cf-primary">Send</button></div>
        </form>
      </section>
      <section id="cf-review">
        <div class="cf-heading">
          <div class="cf-actions">
            <button id="cf-assignments">Assignments</button>
            <button id="cf-output" disabled>Figure &amp; table</button>
          </div>
          <small id="cf-progress"></small>
        </div>
        <div id="cf-map">
          <strong id="cf-counts"></strong>
          <div id="cf-instructions"></div>
          <details id="cf-notes" hidden><summary></summary><ul></ul></details>
          <div class="cf-scroll">
            <table aria-label="Recording assignments">
              <thead><tr><th>#</th><th>Workbook / recording</th><th>Cell ID</th><th>Mouse ID</th><th>Genotype</th></tr></thead>
              <tbody id="cf-roster"></tbody>
            </table>
          </div>
          <div class="cf-actions cf-controls">
            <span id="cf-map-state"></span>
            <button id="cf-revert" hidden>Undo edits</button>
            <button id="cf-apply" class="cf-primary" hidden>Apply edits</button>
            <button id="cf-confirm" class="cf-primary">Confirm assignments</button>
          </div>
        </div>
        <div id="cf-result" hidden>
          <div class="cf-heading"><strong id="cf-measure"></strong>
            <div class="cf-actions"><button>PDF</button><button>SVG</button><button>PNG</button><button>CSV</button></div>
          </div>
          <img id="cf-figure" alt="">
          <p id="cf-caption"></p>
          <div class="cf-scroll"><table id="cf-table" aria-label="Comparison results"></table></div>
        </div>
      </section>
    </div>
    <footer>Local to this tab. Save the record before reloading. It includes file names, assignments, conversation and results. Keep the original workbooks separately.</footer>
  `;
  document.body.append(dialog);
  const by = id => dialog.querySelector('#cf-' + id);
  const el = (tag, text) => {
    const element = document.createElement(tag);
    if (text !== undefined) element.textContent = text;
    return element;
  };
  let study = null;
  let busy = false;
  let dirty = false;
  let viewingResult = false;
  function show() {
    if (!dialog.open) dialog.showModal();
  }
  function status(text, error = false) {
    by('status').textContent = text;
    by('status').hidden = !text;
    by('status').classList.toggle('cf-error', error);
  }
  async function work(message, task) {
    if (busy) return;
    busy = true;
    status(message);
    dialog.setAttribute('aria-busy', 'true');
    by('study').inert = true;
    try {
      await task();
      status('');
    } catch (error) {
      status(error.message || 'The local engine could not complete this request.', true);
    } finally {
      by('study').inert = false;
      busy = false;
      dialog.removeAttribute('aria-busy');
    }
  }
  function tab(result) {
    viewingResult = !!(result && study?.result && !dirty);
    by('map').hidden = viewingResult;
    by('result').hidden = !viewingResult;
    by('assignments').setAttribute('aria-pressed', !viewingResult);
    by('output').setAttribute('aria-pressed', viewingResult);
    by('output').disabled = !study?.result || dirty;
  }
  function controls(editing) {
    dirty = editing;
    if (dirty) tab(false);
    by('progress').textContent = dirty ? 'Unsaved edits' : study.confirmed ? 'Confirmed' : 'Review needed';
    by('confirm').hidden = dirty || study.confirmed;
    by('confirm').disabled = !!study.problem;
    by('revert').hidden = by('apply').hidden = !dirty;
    by('map-state').textContent = dirty ? 'Apply edits to update the counts and clear the current comparison.' :
      study.problem || (study.confirmed ? 'Changes will require a new review.' : 'Check for repeat cells before confirming.');
    by('counts').textContent = dirty ? 'Review your edits' : study.counts;
    by('save').disabled = by('restore').disabled = by('send').disabled = dirty;
    by('prompts').inert = dirty;
    by('input').disabled = dirty;
  }
  function renderMap() {
    by('instructions').textContent = study.roster.length +
      ' recordings. Reuse a cell ID within a mouse only for repeated recordings of that cell. IDs ignore letter case.';
    const notes = by('notes');
    notes.hidden = !study.notes.length;
    notes.querySelector('summary').textContent = 'Import notes (' + study.notes.length + ')';
    notes.querySelector('ul').replaceChildren(...study.notes.map(note => el('li', note)));
    const table = by('roster');
    const scroll = table.parentElement.scrollTop;
    table.replaceChildren();
    for (const row of study.roster) {
      const tr = el('tr');
      const name = el('td', row.name);
      name.append(el('small', [row.recording, row.protocol].filter(Boolean).join(' · ')));
      tr.append(el('td', row.number), name);
      for (const key of ['cell', 'mouse', 'group']) {
        const td = el('td');
        const input = el(key === 'group' ? 'select' : 'input');
        input.setAttribute('aria-label', 'Recording ' + row.number + ' ' + key);
        if (key === 'group') {
          for (const choice of ['', 'Control', 'KO']) input.add(new Option(choice || 'Choose', choice));
        } else {
          input.maxLength = 64;
          input.autocomplete = 'off';
          input.placeholder = key === 'mouse' ? 'ID' : 'Cell';
        }
        input.value = row[key];
        input.name = key;
        input.required = true;
        td.append(input);
        tr.append(td);
      }
      table.append(tr);
    }
    table.parentElement.scrollTop = scroll;
    controls(false);
  }
  function renderOutput() {
    const result = study.result;
    if (!result) {
      by('figure').removeAttribute('src');
      by('table').replaceChildren();
      return;
    }
    by('figure').src = 'data:image/svg+xml;base64,' + result.svg;
    by('figure').alt = result.label + ' by genotype. Numeric values follow the figure.';
    by('measure').textContent = result.label;
    by('caption').textContent = result.caption;
    const table = by('table');
    table.replaceChildren();
    for (const [index, row] of [result.columns, ...result.rows].entries()) {
      const tr = el('tr');
      for (const value of row) {
        const format = typeof value === 'number' ? Number(value.toPrecision(6)) : value;
        tr.append(el(index ? 'td' : 'th', format ?? '—'));
      }
      table.append(tr);
    }
  }
  function render(next, selectOutput = false) {
    study = next;
    by('start').hidden = true;
    by('study').hidden = by('save').hidden = by('restore').hidden = false;
    open.textContent = 'ClampFlow folder (' + study.roster.length + ')';
    renderMap();
    renderOutput();
    tab(selectOutput);
    const log = by('log');
    log.replaceChildren();
    for (const item of study.messages) {
      const div = el('div');
      if (item.event === 'student') div.className = 'cf-student';
      div.append(el('small', item.event === 'student' ? 'You' : 'StatWeave'), el('p', item.text));
      log.append(div);
    }
    log.scrollTop = log.scrollHeight;
    const prompts = by('prompts');
    prompts.replaceChildren();
    function prompt(label, message) {
      const button = el('button', label);
      button.onclick = () => talk(message || label);
      prompts.append(button);
    }
    if (study.pending) {
      prompt('Run that');
      prompt('Cancel');
    }
    if (study.confirmed) {
      if (study.available.length) {
        const select = el('select');
        select.setAttribute('aria-label', 'Review a measure');
        select.add(new Option('Compare a measure…', ''));
        for (const item of study.available) select.add(new Option(item.name, item.key));
        select.onchange = () => { if (select.value) talk('Compare ' + select.value); };
        prompts.append(select);
      }
      if (study.result) prompt('Explain this');
    } else if (!study.problem) prompt('Confirm assignments');
    else {
      prompt('Check protocols', 'Which protocols did I use?');
      if (study.available.some(item => item.key === 'Rheobase_pA')) {
        prompt('Check rheobase', 'Which files have no rheobase?');
      }
      prompt('What’s missing?', 'Which recordings are unassigned?');
    }
    prompt('Why count mice?');
    by('input').placeholder = study.confirmed ? 'Ask about a measure, comparison or result…' : '1–5 came from mouse M1, control…';
  }
  async function talk(message) {
    if (!message.trim() || dirty || busy) return;
    const fromInput = message === by('input').value;
    await work('Reviewing your study…', async () => {
      const next = await request('talk', {message});
      const ran = study.pending && !next.pending && next.result && next.messages.at(-1).text === next.result?.reply;
      const updated = next.result && (!study.result || next.result.svg !== study.result.svg);
      render(next, viewingResult || ran || updated);
      if (fromInput) by('input').value = '';
    });
    by('input').focus({preventScroll:true});
  }
  async function download(format) {
    await work('Preparing your download…', async () => {
      const {data} = await request('export', {format});
      const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0));
      const link = el('a');
      const types = {pdf:'application/pdf', png:'image/png', svg:'image/svg+xml', csv:'text/csv', json:'application/json'};
      link.href = URL.createObjectURL(new Blob([bytes], {type:types[format]}));
      link.download = 'ClampFlow-' + (format === 'json' ? 'study' : study.result.metric) + '.' + format;
      link.click();
      setTimeout(() => URL.revokeObjectURL(link.href), 30000);
    });
  }
  by('roster').oninput = () => controls(true);
  by('apply').onclick = () => work('Checking assignments…', async () => {
    const roster = Array.from(by('roster').rows, (row, i) => {
      const edit = {sha256:study.roster[i].sha256};
      row.querySelectorAll('input,select').forEach(input => { edit[input.name] = input.value; });
      return edit;
    });
    render(await request('map', {roster}));
  });
  by('revert').onclick = () => { renderMap(); tab(false); status(''); };
  by('confirm').onclick = () => talk('Confirm assignments');
  by('assignments').onclick = () => tab(false);
  by('output').onclick = () => tab(true);
  by('form').onsubmit = event => { event.preventDefault(); talk(by('input').value); };
  by('input').onkeydown = event => {
    if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
      event.preventDefault();
      talk(by('input').value);
    }
  };
  by('save').onclick = () => download('json');
  by('result').querySelectorAll('button').forEach(btn => {
    btn.onclick = () => download(btn.textContent.toLowerCase());
  });
  by('restore').onclick = () => { if (!busy) by('record').click(); };
  by('record').onchange = event => {
    const file = event.target.files[0];
    event.target.value = '';
    if (!file || busy || dirty) return;
    work('Matching original files…', async () => {
      if (file.size > 32 * 1024 * 1024) throw new Error('Choose a study record under 32 MiB.');
      let data;
      try { data = JSON.parse(await file.text()); }
      catch { throw new Error('Choose a saved ClampFlow study record (.json).'); }
      render(await request('restore', {document:data}));
    });
  };

  // Capture entries synchronously while the drop event still owns the file handles.
  async function walk(entry, files, parent = '') {
    if (entry.isDirectory) {
      const reader = entry.createReader();
      for (;;) {
        const batch = await new Promise((resolve, reject) => reader.readEntries(resolve, reject));
        if (!batch.length) break;
        for (const child of batch) await walk(child, files, parent + entry.name + '/');
      }
    } else if (entry.isFile) {
      const file = await new Promise((resolve, reject) => entry.file(resolve, reject));
      files.push({file, name:parent + file.name});
    }
  }
  function loadFiles(list, entries = []) {
    show();
    if (busy) return;
    if (study && !window.confirm('Replace this study? Save your record first if you need to keep the current conversation.')) return;
    work('Checking folder contents…', async () => {
      const files = [];
      if (entries.length) {
        for (const entry of entries) await walk(entry, files);
      } else {
        for (const file of list) files.push({file, name:file.webkitRelativePath || file.name});
      }
      const books = files.filter(({file}) => /\.xlsx$/i.test(file.name) && !file.name.startsWith('~$') && !file.name.startsWith('._'));
      if (!books.length) throw new Error('Choose a folder of .xlsx files or select multiple workbooks. Unzip practice files first.');
      const collator = new Intl.Collator('en', {numeric:true, sensitivity:'base'});
      books.sort((a, b) => collator.compare(a.name, b.name) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
      status('Starting the local reader…');
      await request('begin');
      try {
        for (const [index, item] of books.entries()) {
          status('Reading workbook ' + (index + 1) + ' of ' + books.length + ' · ' + item.file.name);
          let bytes;
          if (item.file.size <= 64 * 1024 * 1024) {
            try { bytes = await item.file.arrayBuffer(); }
            catch { /* Keep unavailable files visible in the import record. */ }
          }
          await request('add', {name:item.name, unreadable:!bytes}, bytes);
        }
        const next = await request('finish', {ignored:files.length - books.length});
        by('input').value = '';
        by('notes').open = false;
        render(next);
      } catch (error) {
        await request('cancel').catch(() => {});
        throw error;
      }
    });
  }
  open.onclick = show;
  by('close').onclick = () => dialog.close();
  by('pick').onclick = by('browse').onclick = () => { if (!busy) by('folder').click(); };
  by('pick-files').onclick = () => { if (!busy) by('files').click(); };
  for (const input of [by('folder'), by('files')]) {
    input.onchange = () => {
      const list = Array.from(input.files);
      input.value = '';
      if (list.length) loadFiles(list);
    };
  }
  window.addEventListener('dragover', event => {
    if (event.dataTransfer.types.includes('Files')) event.preventDefault();
  });
  window.addEventListener('drop', event => {
    const transfer = event.dataTransfer;
    if (!transfer.types.includes('Files')) return;
    event.preventDefault();
    const entries = Array.from(transfer.items, item => item.webkitGetAsEntry?.()).filter(Boolean);
    const list = Array.from(transfer.files);
    if (!dialog.open && entries.length && !entries.some(e => e.isDirectory) && list.length === 1) {
      // Preserve the existing single-file upload flow.
      const input = document.getElementById('file-upload-input');
      if (input && input.accept.split(',').some(ext => list[0].name.toLowerCase().endsWith(ext))) {
        input.files = transfer.files;
        input.dispatchEvent(new Event('change', {bubbles:true}));
        return;
      }
    }
    loadFiles(list, entries.length === transfer.items.length ? entries : []);
  });
  if (new URLSearchParams(location.search).get('study') === 'clampflow') show();
})();
