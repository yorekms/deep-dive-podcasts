/* StatWeave browser-only inference channel. The model never receives files or API keys. */
(function () {
  'use strict';

  const workerURL = new URL('open-model-worker.js?v=106', document.currentScript.src);
  let worker = null;
  let pending = null;
  let sequence = 0;

  function stop(message) {
    if (worker) worker.terminate();
    worker = null;
    if (pending) {
      const current = pending;
      pending = null;
      clearTimeout(current.timer);
      current.reject(new Error(message || 'Stopped the open model. You can send the request again.'));
    }
  }

  function getWorker() {
    if (worker) return worker;
    worker = new Worker(workerURL, { type: 'module' });
    worker.onmessage = function (event) {
      const data = event.data || {};
      if (!pending) return;
      if (data.type === 'progress') {
        pending.onStatus(String(data.detail || 'Working in this browser…'));
        return;
      }
      if (data.id !== pending.id || !['result', 'error'].includes(data.type)) return;
      const current = pending;
      pending = null;
      clearTimeout(current.timer);
      if (data.type === 'result') current.resolve(data.decision);
      else current.reject(new Error(data.error || 'The open model could not finish.'));
    };
    worker.onerror = function () {
      stop('The browser could not load the open model. Check your connection or select Offline Commands.');
    };
    return worker;
  }

  window.StatWeaveOpenModel = {
    stop: function () { stop(); },
    generate: function (context, onStatus) {
      if (pending) return Promise.reject(new Error('The open model is already working.'));
      return new Promise(function (resolve, reject) {
        const id = ++sequence;
        const active = getWorker();
        const timer = setTimeout(function () {
          stop('The open model timed out. Try again or use Offline Commands.');
        }, 12 * 60 * 1000);
        pending = { id: id, resolve: resolve, reject: reject, onStatus: onStatus, timer: timer };
        try {
          active.postMessage({ type: 'generate', id: id, context: context });
        } catch (error) {
          stop(error.message);
        }
      });
    }
  };
}());
