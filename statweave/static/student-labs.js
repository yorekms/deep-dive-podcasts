/* StatWeave classroom exercises and private reflection downloads. */
(function () {
  'use strict';

  const labsApi = window.StatWeaveStudentLabs || {};
  window.StatWeaveStudentLabs = labsApi;
  const catalogPath = './student-labs/catalog.json' + new URL(document.currentScript.src).search;
  const mime = {
    csv: 'text/csv',
    tsv: 'text/tab-separated-values',
    xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  };
  const stages = [
    ['import', 'Opening the data'],
    ['design', 'Identifying the study design'],
    ['method', 'Choosing or running an analysis'],
    ['figure', 'Making a figure'],
    ['interpretation', 'Interpreting the result'],
    ['reproduction', 'Exporting or reproducing the work'],
    ['other', 'Something else']
  ];

  function node(tag, props, ...children) {
    const el = document.createElement(tag);
    Object.assign(el, props || {});
    el.append(...children);
    return el;
  }

  function checkedUrl(value) {
    if (typeof value !== 'string' || value.length > 1000 || /[\u0000-\u001f\u007f]/.test(value)) return '';
    try {
      const url = new URL(value);
      return url.protocol === 'https:' && !url.username && !url.password ? url.href : '';
    } catch (error) {
      return '';
    }
  }

  function validText(value, max) {
    return typeof value === 'string' && Boolean(value.trim()) && value.length <= max;
  }

  function readCatalog(payload) {
    if (!payload || payload.schema_version !== 1 || !Array.isArray(payload.labs) ||
        !payload.labs.length || payload.labs.length > 50) {
      throw new Error('The lab catalog could not be read.');
    }
    const seen = new Set();
    return payload.labs.map((lab) => {
      if (!lab || !validText(lab.id, 80)) throw new Error('The lab catalog contains an invalid case.');
      const match = typeof lab.source_file === 'string' &&
        lab.source_file.match(/^\.\/student-labs\/([a-z0-9]+(?:-[a-z0-9]+)*)\/original\.(csv|tsv|xlsx)$/);
      if (!match || match[1] !== lab.id || seen.has(lab.id) ||
          !validText(lab.title, 160) || !validText(lab.level, 60) ||
          !validText(lab.question, 1200) || !validText(lab.setup, 2000) ||
          !Array.isArray(lab.try_next) || lab.try_next.length > 10 ||
          !lab.try_next.every((item) => validText(item, 1200)) ||
          !validText(lab.license, 160) || !checkedUrl(lab.source_url) || !checkedUrl(lab.license_url) ||
          typeof lab.sha256 !== 'string' || !/^[a-f0-9]{64}$/i.test(lab.sha256)) {
        throw new Error('The lab catalog contains an invalid case.');
      }
      seen.add(lab.id);
      const extension = match[2];
      const safeName = typeof lab.original_name === 'string' &&
        /^[a-z0-9][a-z0-9._ -]{0,95}$/i.test(lab.original_name) &&
        lab.original_name.toLowerCase().endsWith('.' + extension);
      return Object.assign({}, lab, {
        original_name: safeName ? lab.original_name : lab.id + '.' + extension,
        extension: extension
      });
    });
  }

  async function localFile(relative) {
    const url = new URL(relative, document.baseURI);
    if (url.origin !== window.location.origin) throw new Error('This file must come from the StatWeave site.');
    const response = await window.fetch(url.href, {
      credentials: 'omit',
      mode: 'same-origin',
      redirect: 'error'
    });
    if (!response.ok) throw new Error('The classroom file could not be opened. Please try again.');
    return response;
  }

  async function loadOriginal(lab) {
    if (!window.crypto || !window.crypto.subtle) throw new Error('Open StatWeave over HTTPS to verify the original file.');
    const response = await localFile(lab.source_file);
    const bytes = await response.arrayBuffer();
    const digest = await window.crypto.subtle.digest('SHA-256', bytes);
    const checksum = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('');
    if (checksum !== lab.sha256.toLowerCase()) {
      throw new Error('The file does not match its recorded checksum. It was not loaded.');
    }
    return new File([bytes], lab.original_name, { type: mime[lab.extension] });
  }

  function button(label, css) {
    return node('button', { type: 'button', textContent: label, className: css || 'btn btn-secondary btn-sm' });
  }

  function link(label, href) {
    return node('a', { textContent: label, href: checkedUrl(href), target: '_blank', rel: 'noopener noreferrer' });
  }

  function fillOptions(select, pairs) {
    for (const [value, label] of pairs) select.append(node('option', { value: value, textContent: label }));
  }

  function fillLabOptions(select, labs) {
    const collections = new Map();
    for (const lab of labs) {
      const label = validText(lab.collection, 80) ? lab.collection : 'Other course examples';
      if (!collections.has(label)) collections.set(label, []);
      collections.get(label).push([lab.id, lab.title]);
    }
    for (const [label, options] of collections) {
      const group = node('optgroup', { label: label });
      fillOptions(group, options);
      select.append(group);
    }
  }

  function field(label, control) {
    return node('label', { className: 'student-lab-field' }, node('span', { textContent: label }), control);
  }

  function downloadFile(blob, filename) {
    const url = URL.createObjectURL(blob);
    const save = node('a', { href: url, download: filename, hidden: true });
    document.body.append(save);
    save.click();
    save.remove();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  function reflection() {
    const selectCase = node('select', { id: 'student-reflection-case' });
    fillOptions(selectCase, [['', 'My own data or no lab selected']]);
    const approach = node('select', { id: 'student-reflection-type', required: true });
    fillOptions(approach, [['', 'Choose one'], ['difficulty', 'I got stuck'], ['alternative', 'I tried a different approach']]);
    const stage = node('select', { id: 'student-reflection-stage', required: true });
    fillOptions(stage, [['', 'Choose a step'], ...stages]);
    const goal = node('textarea', { maxLength: 1000, rows: 2, required: true });
    const observation = node('textarea', { maxLength: 1500, rows: 3, required: true });
    const workaround = node('textarea', { maxLength: 1000, rows: 2 });
    const submit = node('button', { type: 'submit', className: 'btn btn-secondary btn-sm', textContent: 'Download reflection' });
    const note = node('p', { className: 'student-lab-status', role: 'status' });
    const form = node('form', { className: 'student-lab-reflection' },
      node('p', { textContent: 'Got stuck or found another way? Tell us what you tried and why. This optional download includes only your answers and the choices below. Leave out names, private data, and credentials. You decide whether to share it.' }),
      field('Lab', selectCase),
      field('What are you recording?', approach),
      field('Where did it happen?', stage),
      field('What were you trying to do?', goal),
      field('What happened, or what did you try differently and why?', observation),
      field('What helped, or what should StatWeave do differently? (optional)', workaround),
      node('div', { className: 'student-lab-actions' }, submit, note));
    form.addEventListener('submit', (event) => {
      event.preventDefault();
      if (!goal.value.trim() || !observation.value.trim()) {
        note.textContent = 'Write a brief goal and what happened before downloading.';
        return;
      }
      const entry = {
        schema_version: 1,
        case_id: selectCase.value || null,
        category: approach.value,
        stage: stage.value,
        goal: goal.value.trim(),
        observation: observation.value.trim(),
        what_helped_or_change: workaround.value.trim()
      };
      const blob = new Blob([JSON.stringify(entry, null, 2) + '\n'], { type: 'application/json' });
      downloadFile(blob, 'statweave-student-reflection.json');
      note.textContent = 'Reflection downloaded for you to keep or share.';
    });
    const details = node('details', { className: 'student-lab-reflection-toggle' },
      node('summary', { textContent: 'Write a reflection' }), form);
    return { details: details, selectCase: selectCase };
  }

  function start() {
    const intake = document.querySelector('.intake-bar');
    if (!intake || document.getElementById('student-labs-dialog')) return;

    const open = button('Student labs');
    open.id = 'open-student-labs';
    open.setAttribute('aria-haspopup', 'dialog');
    const close = button('Close', 'btn btn-ghost btn-sm');
    const heading = node('h2', { id: 'student-labs-heading', textContent: 'Student labs' });
    const status = node('p', { className: 'student-lab-status', role: 'status' });
    const picker = node('select', { id: 'student-lab-case-select' });
    const labPicker = field('Choose a lab', picker);
    const panel = node('section', { className: 'student-lab-card' });
    const response = reflection();
    const dialog = node('dialog', { id: 'student-labs-dialog', className: 'student-labs-dialog' },
      node('div', { className: 'student-labs-header' }, heading, close),
      node('p', { textContent: 'Start with a course example or use the reflection form for your own data.' }),
      response.details,
      status, labPicker, panel);
    dialog.setAttribute('aria-labelledby', heading.id);
    const benchmarkPicker = intake.querySelector('#r-learning-wrap');
    if (benchmarkPicker) benchmarkPicker.insertAdjacentElement('afterend', open);
    else intake.append(open);
    document.body.append(dialog);
    labPicker.hidden = true;
    let catalog;

    function renderLab(lab) {
      const citations = node('div', { className: 'student-lab-links' },
        link('Data source', lab.source_url), link(lab.license, lab.license_url));
      if (validText(lab.course_label, 160) && checkedUrl(lab.course_url)) {
        citations.append(link(lab.course_label, lab.course_url));
      }
      const steps = node('ul');
      for (const step of lab.try_next) steps.append(node('li', { textContent: step }));
      const result = node('p', { className: 'student-lab-status', role: 'status' });
      const fileLabel = ['transcription', 'extract'].includes(lab.source_kind) ? lab.source_kind : 'original';
      const load = button('Load ' + fileLabel);
      load.id = 'student-lab-load-original';
      const download = button('Download ' + fileLabel, 'btn btn-ghost btn-sm');
      download.addEventListener('click', async () => {
        download.disabled = true;
        result.textContent = 'Verifying the dataset file…';
        try {
          const file = await loadOriginal(lab);
          downloadFile(file, file.name);
          result.textContent = 'Dataset file downloaded.';
        } catch (error) {
          result.textContent = error.message || 'This file could not be downloaded.';
        } finally {
          download.disabled = false;
        }
      });
      load.addEventListener('click', async () => {
        load.disabled = true;
        picker.disabled = true;
        result.textContent = 'Verifying the dataset file…';
        try {
          const file = await loadOriginal(lab);
          if (typeof labsApi.onLoad !== 'function') throw new Error('The table importer is not ready.');
          await labsApi.onLoad(file, lab);
          response.selectCase.value = lab.id;
          const loaded = fileLabel.charAt(0).toUpperCase() + fileLabel.slice(1) + ' loaded.';
          result.textContent = loaded + ' Close these instructions when you’re ready to work, or leave a reflection here.';
        } catch (error) {
          result.textContent = error.message || 'This file could not be opened.';
        } finally {
          load.disabled = false;
          picker.disabled = false;
        }
      });
      panel.replaceChildren(
        node('p', { className: 'student-lab-level', textContent: lab.level }),
        node('h3', { textContent: lab.title }),
        node('p', { className: 'student-lab-question', textContent: lab.question }),
        node('p', { textContent: lab.setup }),
        ...(lab.try_next.length ? [node('h4', { textContent: 'Try next' }), steps] : []),
        ...(validText(lab.scope, 1200) ? [node('p', { className: 'student-lab-scope', textContent: lab.scope })] : []),
        citations,
        ...(validText(lab.attribution, 700) ? [node('p', { className: 'student-lab-scope', textContent: lab.attribution })] : []),
        node('div', { className: 'student-lab-actions' }, load, download, result)
      );
    }

    open.addEventListener('click', async () => {
      dialog.showModal();
      if (catalog) return;
      status.textContent = 'Opening the course examples…';
      try {
        const fetched = await localFile(catalogPath);
        const items = readCatalog(await fetched.json());
        if (catalog) return;
        catalog = items;
        fillLabOptions(picker, items);
        fillLabOptions(response.selectCase, items);
        labPicker.hidden = false;
        renderLab(catalog[0]);
        status.textContent = '';
      } catch (error) {
        status.textContent = error.message || 'The lab catalog is unavailable. The reflection form is still available.';
      }
    });
    picker.addEventListener('change', () => renderLab(catalog.find((lab) => lab.id === picker.value)));
    close.addEventListener('click', () => dialog.close());
    dialog.addEventListener('close', () => open.focus());
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
}());
