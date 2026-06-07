/* askdiff-cc UI patch v2
 * - WebSocket hook (在 React 之前抓 WS 实例)
 * - Enter 发送 / Shift+Enter 换行 / IME 安全
 * - IDEA 风右侧 tool window: 推内容/可折叠/可拖宽/搜索/状态记忆
 */
(function () {
  'use strict';

  // ============ WebSocket hook ============
  var OrigWS = window.WebSocket;
  window.WebSocket = function () {
    var ws = new (Function.prototype.bind.apply(OrigWS, [null].concat([].slice.call(arguments))))();
    window.__askdiff_ws = ws;
    return ws;
  };
  window.WebSocket.prototype = OrigWS.prototype;

  // ============ Enter handler ============
  document.addEventListener('keydown', function (e) {
    if (!e.target || e.target.tagName !== 'TEXTAREA') return;
    if (e.key !== 'Enter' || e.shiftKey) return;
    if (e.isComposing || e.keyCode === 229) return;
    var b = Array.from(document.querySelectorAll('button'))
      .find(function (x) { return x.textContent.trim() === 'Send'; });
    if (b && !b.disabled) { e.preventDefault(); b.click(); }
  }, true);

  // ============ Config ============
  var SIDEBAR_W_DEFAULT = 380;
  var SIDEBAR_W_MIN = 260;
  var SIDEBAR_W_MAX = 620;
  var COLLAPSED_W = 40;
  var SIDECAR_PORT = parseInt(location.port || '7837', 10) + 100;
  var SIDECAR = location.protocol + '//' + location.hostname + ':' + SIDECAR_PORT;
  var STORAGE_PREFIX = 'askdiff-cc.';

  function ls(key, val) {
    try {
      if (val === undefined) return localStorage.getItem(STORAGE_PREFIX + key);
      localStorage.setItem(STORAGE_PREFIX + key, val);
    } catch (e) {}
  }

  // ============ State ============
  var collapsed = ls('collapsed') === '1';
  var width = parseInt(ls('width') || SIDEBAR_W_DEFAULT, 10) || SIDEBAR_W_DEFAULT;
  width = Math.max(SIDEBAR_W_MIN, Math.min(SIDEBAR_W_MAX, width));
  var viewingSeq = 'current';
  var filter = '';
  var lastTopSeq = 0;
  var allItems = [];
  var sidebar, toggleBtn, searchInput, listEl, dragHandle, countEl, collapsedBadge;

  // ============ CSS ============
  var CSS = [
    '#askdiff-cc-sidebar {',
    '  position: fixed; top: 0; right: 0; bottom: 0;',
    '  width: ' + SIDEBAR_W_DEFAULT + 'px;',
    '  background: #0d1117; color: #c9d1d9;',
    '  border-left: 1px solid #21262d;',
    '  z-index: 999999;',
    '  display: flex; flex-direction: column;',
    '  font: 13px/1.5 -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC", "Microsoft YaHei", sans-serif;',
    '  transition: width 0.22s cubic-bezier(0.4, 0, 0.2, 1);',
    '  box-shadow: -2px 0 12px rgba(0,0,0,0.25);',
    '}',
    '.askdiff-cc-light #askdiff-cc-sidebar { background: #ffffff; color: #1f2328; border-left-color: #d0d7de; box-shadow: -2px 0 12px rgba(140,149,159,0.12); }',
    '#askdiff-cc-sidebar.collapsed { width: ' + COLLAPSED_W + 'px; }',
    '',
    '#askdiff-cc-drag {',
    '  position: absolute; left: -3px; top: 0; bottom: 0; width: 6px;',
    '  cursor: ew-resize; z-index: 2; transition: background 0.15s;',
    '}',
    '#askdiff-cc-drag:hover, #askdiff-cc-drag.dragging { background: rgba(88,166,255,0.4); }',
    '#askdiff-cc-sidebar.collapsed #askdiff-cc-drag { display: none; }',
    '',
    '.acc-header {',
    '  display: flex; align-items: center; gap: 10px;',
    '  padding: 12px 14px; border-bottom: 1px solid #21262d; flex-shrink: 0;',
    '}',
    '.askdiff-cc-light .acc-header { border-bottom-color: #d0d7de; }',
    '.acc-title { font-weight: 600; font-size: 13px; flex: 1; display: flex; align-items: center; gap: 8px; letter-spacing: 0.2px; }',
    '.acc-count {',
    '  background: rgba(88,166,255,0.15); color: #58a6ff;',
    '  border-radius: 11px; padding: 1px 9px; font-size: 11px; font-weight: 600;',
    '  min-width: 18px; text-align: center; font-variant-numeric: tabular-nums;',
    '}',
    '.askdiff-cc-light .acc-count { background: #ddf4ff; color: #0969da; }',
    '',
    '.acc-toggle {',
    '  background: transparent; border: 1px solid #30363d; color: #8b949e;',
    '  cursor: pointer; width: 26px; height: 26px; border-radius: 6px;',
    '  display: flex; align-items: center; justify-content: center;',
    '  transition: all 0.15s; font-size: 14px; padding: 0; line-height: 1;',
    '}',
    '.acc-toggle:hover { background: #21262d; color: #c9d1d9; border-color: #58a6ff; }',
    '.askdiff-cc-light .acc-toggle { border-color: #d0d7de; color: #57606a; }',
    '.askdiff-cc-light .acc-toggle:hover { background: #f6f8fa; color: #1f2328; border-color: #0969da; }',
    '',
    '.acc-search-wrap { padding: 10px 14px 10px; border-bottom: 1px solid #21262d; flex-shrink: 0; }',
    '.askdiff-cc-light .acc-search-wrap { border-bottom-color: #d0d7de; }',
    '.acc-search {',
    '  width: 100%; background: #161b22; border: 1px solid #30363d; color: #c9d1d9;',
    '  padding: 7px 11px; border-radius: 6px; font-size: 12px; box-sizing: border-box;',
    '  outline: none; transition: border-color 0.15s, box-shadow 0.15s;',
    '  font-family: inherit;',
    '}',
    '.acc-search::placeholder { color: #6e7681; }',
    '.acc-search:focus { border-color: #58a6ff; box-shadow: 0 0 0 3px rgba(88,166,255,0.15); }',
    '.askdiff-cc-light .acc-search { background: #f6f8fa; border-color: #d0d7de; color: #1f2328; }',
    '.askdiff-cc-light .acc-search:focus { border-color: #0969da; box-shadow: 0 0 0 3px rgba(9,105,218,0.15); }',
    '',
    '.acc-list { flex: 1; overflow-y: auto; padding: 6px; }',
    '.acc-list::-webkit-scrollbar { width: 8px; }',
    '.acc-list::-webkit-scrollbar-track { background: transparent; }',
    '.acc-list::-webkit-scrollbar-thumb { background: #30363d; border-radius: 4px; }',
    '.acc-list::-webkit-scrollbar-thumb:hover { background: #484f58; }',
    '.askdiff-cc-light .acc-list::-webkit-scrollbar-thumb { background: #d0d7de; }',
    '',
    '.acc-latest {',
    '  padding: 11px 12px; margin-bottom: 8px; border-radius: 7px; cursor: pointer;',
    '  background: rgba(63,185,80,0.07); border: 1px solid rgba(63,185,80,0.18);',
    '  transition: background 0.12s, border-color 0.12s; position: relative;',
    '}',
    '.acc-latest:hover { background: rgba(63,185,80,0.13); }',
    '.acc-latest.active { background: rgba(63,185,80,0.16); border-color: rgba(63,185,80,0.5); }',
    '.acc-latest-row { display: flex; align-items: center; gap: 8px; }',
    '.acc-dot { width: 8px; height: 8px; background: #3fb950; border-radius: 50%; flex-shrink: 0; box-shadow: 0 0 6px rgba(63,185,80,0.6); }',
    '.acc-latest-title { font-weight: 600; font-size: 13px; }',
    '.acc-latest-sub { font-size: 11px; color: #6e7681; margin-top: 3px; padding-left: 16px; }',
    '',
    '.acc-divider { height: 1px; background: #21262d; margin: 8px 4px; }',
    '.askdiff-cc-light .acc-divider { background: #d0d7de; }',
    '',
    '.acc-item {',
    '  padding: 10px 11px 10px 12px; border-radius: 7px; cursor: pointer;',
    '  margin-bottom: 3px; border-left: 2px solid transparent;',
    '  transition: background 0.12s, border-left-color 0.12s; position: relative;',
    '}',
    '.acc-item:hover { background: rgba(177,186,196,0.06); }',
    '.acc-item.active { background: rgba(56,139,253,0.12); border-left-color: #58a6ff; }',
    '.askdiff-cc-light .acc-item:hover { background: #f6f8fa; }',
    '.askdiff-cc-light .acc-item.active { background: #ddf4ff; border-left-color: #0969da; }',
    '',
    '.acc-item-head { display: flex; align-items: center; gap: 8px; margin-bottom: 5px; }',
    '.acc-seq { font-size: 11px; color: #58a6ff; font-weight: 700; font-family: ui-monospace,SFMono-Regular,monospace; letter-spacing: 0.3px; }',
    '.askdiff-cc-light .acc-seq { color: #0969da; }',
    '.acc-ts { font-size: 11px; color: #6e7681; font-variant-numeric: tabular-nums; }',
    '.acc-sha { font-size: 10px; color: #6e7681; font-family: ui-monospace,monospace; background: rgba(177,186,196,0.08); padding: 1px 5px; border-radius: 3px; margin-left: auto; }',
    '',
    '.acc-query {',
    '  font-size: 13px; line-height: 1.45; color: #c9d1d9;',
    '  overflow: hidden; word-break: break-word;',
    '  display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical;',
    '}',
    '.acc-query.empty { color: #6e7681; font-style: italic; }',
    '.askdiff-cc-light .acc-query { color: #1f2328; }',
    '',
    '.acc-files { font-size: 11px; color: #8b949e; margin-top: 5px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }',
    '.acc-files-count { color: #58a6ff; font-weight: 500; }',
    '.askdiff-cc-light .acc-files-count { color: #0969da; }',
    '',
    '.acc-del {',
    '  position: absolute; top: 8px; right: 8px;',
    '  width: 22px; height: 22px; border-radius: 5px;',
    '  background: transparent; border: none; color: #6e7681;',
    '  cursor: pointer; display: none; align-items: center; justify-content: center;',
    '  font-size: 14px; line-height: 1; padding: 0;',
    '  transition: background 0.12s, color 0.12s;',
    '}',
    '.acc-item:hover .acc-del { display: flex; }',
    '.acc-del:hover { background: rgba(248,81,73,0.15); color: #f85149; }',
    '',
    '.acc-empty { padding: 24px 14px; text-align: center; color: #6e7681; font-size: 12px; line-height: 1.6; }',
    '.acc-empty-icon { font-size: 28px; opacity: 0.4; margin-bottom: 8px; display: block; }',
    '.acc-error { padding: 14px; margin: 8px; background: rgba(248,81,73,0.08); border: 1px solid rgba(248,81,73,0.3); border-radius: 6px; color: #f85149; font-size: 11px; word-break: break-all; line-height: 1.5; }',
    '',
    '/* Collapsed state */',
    '#askdiff-cc-sidebar.collapsed > *:not(.acc-collapsed) { display: none; }',
    '.acc-collapsed { display: none; flex-direction: column; align-items: center; height: 100%; padding: 14px 0; cursor: pointer; gap: 14px; }',
    '#askdiff-cc-sidebar.collapsed .acc-collapsed { display: flex; }',
    '.acc-collapsed:hover .acc-collapsed-label { color: #c9d1d9; }',
    '.askdiff-cc-light .acc-collapsed:hover .acc-collapsed-label { color: #1f2328; }',
    '.acc-collapsed-icon { font-size: 18px; }',
    '.acc-collapsed-badge { background: #58a6ff; color: white; border-radius: 11px; padding: 2px 7px; font-size: 10px; font-weight: 700; min-width: 16px; text-align: center; font-variant-numeric: tabular-nums; }',
    '.acc-collapsed-label { writing-mode: vertical-rl; transform: rotate(180deg); font-size: 11px; font-weight: 600; letter-spacing: 1.5px; color: #6e7681; transition: color 0.15s; }',
    '',
    '/* Body push transition */',
    'body { transition: padding-right 0.22s cubic-bezier(0.4, 0, 0.2, 1); }'
  ].join('\n');

  function injectStyles() {
    if (document.getElementById('askdiff-cc-styles')) return;
    var s = document.createElement('style');
    s.id = 'askdiff-cc-styles';
    s.textContent = CSS;
    document.head.appendChild(s);
  }

  // ============ Theme ============
  function isLight() { return !document.documentElement.classList.contains('dark'); }
  function applyTheme() { sidebar.classList.toggle('askdiff-cc-light', isLight()); }

  // ============ Build ============
  function buildSidebar() {
    injectStyles();
    sidebar = document.createElement('div');
    sidebar.id = 'askdiff-cc-sidebar';
    sidebar.style.width = (collapsed ? COLLAPSED_W : width) + 'px';
    if (collapsed) sidebar.classList.add('collapsed');

    dragHandle = el('div', { id: 'askdiff-cc-drag' });
    sidebar.appendChild(dragHandle);

    // Header
    var header = el('div', { className: 'acc-header' });
    var title = el('div', { className: 'acc-title' });
    title.appendChild(el('span', {}, '📋 Pending review'));
    countEl = el('span', { className: 'acc-count' }, '0');
    title.appendChild(countEl);
    header.appendChild(title);

    toggleBtn = el('button', { className: 'acc-toggle', title: 'Collapse' }, collapsed ? '‹' : '›');
    toggleBtn.onclick = toggleCollapse;
    header.appendChild(toggleBtn);
    sidebar.appendChild(header);

    // Search
    var sw = el('div', { className: 'acc-search-wrap' });
    searchInput = el('input', { className: 'acc-search', type: 'text', placeholder: '🔍  search query or file…' });
    searchInput.oninput = function (e) { filter = e.target.value.toLowerCase(); renderList(); };
    sw.appendChild(searchInput);
    sidebar.appendChild(sw);

    // List
    listEl = el('div', { className: 'acc-list' });
    sidebar.appendChild(listEl);

    // Collapsed view
    var ct = el('div', { className: 'acc-collapsed', title: 'Expand' });
    ct.onclick = toggleCollapse;
    ct.appendChild(el('span', { className: 'acc-collapsed-icon' }, '📋'));
    collapsedBadge = el('span', { className: 'acc-collapsed-badge' }, '0');
    ct.appendChild(collapsedBadge);
    ct.appendChild(el('span', { className: 'acc-collapsed-label' }, 'PENDING REVIEW'));
    sidebar.appendChild(ct);

    document.body.appendChild(sidebar);
    document.body.style.paddingRight = (collapsed ? COLLAPSED_W : width) + 'px';

    applyTheme();
    setupDrag();
    new MutationObserver(applyTheme).observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  }

  function el(tag, attrs, text) {
    var e = document.createElement(tag);
    if (attrs) for (var k in attrs) {
      if (k === 'className') e.className = attrs[k];
      else if (k === 'title') e.title = attrs[k];
      else e.setAttribute(k, attrs[k]);
    }
    if (text != null) e.textContent = text;
    return e;
  }

  function toggleCollapse() {
    collapsed = !collapsed;
    sidebar.classList.toggle('collapsed', collapsed);
    var w = collapsed ? COLLAPSED_W : width;
    sidebar.style.width = w + 'px';
    document.body.style.paddingRight = w + 'px';
    toggleBtn.innerHTML = collapsed ? '‹' : '›';
    toggleBtn.title = collapsed ? 'Expand' : 'Collapse';
    ls('collapsed', collapsed ? '1' : '0');
  }

  function setupDrag() {
    var dragging = false, startX = 0, startW = 0;
    dragHandle.addEventListener('mousedown', function (e) {
      if (collapsed) return;
      dragging = true; startX = e.clientX; startW = width;
      dragHandle.classList.add('dragging');
      document.body.style.userSelect = 'none';
      e.preventDefault();
    });
    document.addEventListener('mousemove', function (e) {
      if (!dragging) return;
      var nw = startW - (e.clientX - startX);
      nw = Math.max(SIDEBAR_W_MIN, Math.min(SIDEBAR_W_MAX, nw));
      width = nw;
      sidebar.style.width = nw + 'px';
      document.body.style.paddingRight = nw + 'px';
    });
    document.addEventListener('mouseup', function () {
      if (dragging) {
        dragging = false;
        dragHandle.classList.remove('dragging');
        document.body.style.userSelect = '';
        ls('width', width);
      }
    });
  }

  // ============ Render ============
  function renderList() {
    if (!listEl) return;
    listEl.innerHTML = '';

    if (ls('hideLatest') !== '1') {
      var latest = el('div', { className: 'acc-latest' + (viewingSeq === 'current' ? ' active' : '') });
      var row = el('div', { className: 'acc-latest-row' });
      row.appendChild(el('span', { className: 'acc-dot' }));
      row.appendChild(el('span', { className: 'acc-latest-title' }, 'Live · git working tree'));
      var hide = el('span', { title: 'Hide this row (it is a live view, not an archive — can not be deleted)' }, '✕');
      hide.style.cssText = 'margin-left:auto;cursor:pointer;opacity:0.4;font-size:13px;padding:2px 6px;border-radius:4px;';
      hide.onmouseenter = function () { hide.style.opacity = '0.9'; hide.style.background = 'rgba(177,186,196,0.1)'; };
      hide.onmouseleave = function () { hide.style.opacity = '0.4'; hide.style.background = 'transparent'; };
      hide.onclick = function (e) { e.stopPropagation(); ls('hideLatest', '1'); renderList(); };
      row.appendChild(hide);
      latest.appendChild(row);
      latest.appendChild(el('div', { className: 'acc-latest-sub' }, 'realtime git diff HEAD · uncommitted state'));
      latest.onclick = function () { swap('current'); };
      listEl.appendChild(latest);
    } else if (allItems.length === 0) {
      // Latest 隐藏 + 没有 archive → 给个解释入口
      var hint = el('div', { className: 'acc-empty' });
      hint.innerHTML = '<span class="acc-empty-icon">·</span>(Latest hidden) <a href="#" id="acc-restore-latest" style="color:#58a6ff;text-decoration:none">restore</a>';
      hint.querySelector('#acc-restore-latest').onclick = function (e) {
        e.preventDefault(); ls('hideLatest', '0'); renderList();
      };
      listEl.appendChild(hint);
    }

    var f = filter.trim();
    var items = f ? allItems.filter(function (it) {
      return (it.query || '').toLowerCase().indexOf(f) >= 0
        || (it.label || '').toLowerCase().indexOf(f) >= 0;
    }) : allItems;

    if (countEl) countEl.textContent = allItems.length;
    if (collapsedBadge) collapsedBadge.textContent = allItems.length;

    if (!items.length) {
      var empty = el('div', { className: 'acc-empty' });
      empty.innerHTML = '<span class="acc-empty-icon">' + (f ? '🔍' : '✓') + '</span>'
        + (f ? 'No match for &ldquo;' + escapeHtml(f) + '&rdquo;' : 'No pending review.<br>Make changes to see history.');
      listEl.appendChild(empty);
      return;
    }

    if (allItems.length > 0) listEl.appendChild(el('div', { className: 'acc-divider' }));

    items.slice().reverse().forEach(function (it) { listEl.appendChild(itemEl(it)); });
  }

  function itemEl(it) {
    var div = el('div', { className: 'acc-item' + (viewingSeq == it.seq ? ' active' : '') });
    div.onclick = function () { swap(it.seq); };

    var head = el('div', { className: 'acc-item-head' });
    head.appendChild(el('span', { className: 'acc-seq' }, '#' + it.seq));
    head.appendChild(el('span', { className: 'acc-ts' }, it.ts || ''));
    if (it.sha) head.appendChild(el('span', { className: 'acc-sha', title: 'HEAD when archived' }, it.sha));
    div.appendChild(head);

    var query = it.query || '';
    var q = el('div', { className: 'acc-query' + (query ? '' : ' empty') });
    q.textContent = query || '(no query captured)';
    q.title = query;
    div.appendChild(q);

    var fc = it.files || 0;
    var files = el('div', { className: 'acc-files' });
    var fcSpan = el('span', { className: 'acc-files-count' }, fc + ' file' + (fc === 1 ? '' : 's'));
    files.appendChild(fcSpan);
    if (it.label) {
      files.appendChild(el('span', {}, ' · ' + shortenPaths(it.label)));
      files.title = it.label;
    }
    div.appendChild(files);

    var del = el('button', { className: 'acc-del', title: 'Mark as reviewed (delete)' }, '✕');
    del.onclick = function (e) { e.stopPropagation(); deleteEntry(it.seq); };
    div.appendChild(del);
    return div;
  }

  function shortenPaths(s) {
    return s.split(',').map(function (p) { return p.trim().split('/').pop(); }).filter(Boolean).join(', ');
  }

  function escapeHtml(s) {
    return s.replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }

  function showError(msg) {
    if (!listEl) return;
    listEl.innerHTML = '<div class="acc-error">⚠ ' + escapeHtml(msg) + '</div>';
  }

  // ============ Data ============
  function fetchHistory() {
    return fetch(SIDECAR + '/api/history').then(function (r) { return r.json(); }).then(function (j) { return j.items || []; });
  }

  function sendDiffRequest() {
    if (window.__askdiff_ws && window.__askdiff_ws.readyState === 1) {
      window.__askdiff_ws.send(JSON.stringify({ type: 'diff_request' }));
    }
  }

  function swap(seq) {
    fetch(SIDECAR + '/api/swap?seq=' + seq, { method: 'POST' })
      .then(function (r) { return r.json(); })
      .then(function (j) {
        if (j.ok) {
          viewingSeq = seq;
          setTimeout(sendDiffRequest, 50);
          fetchHistory().then(function (items) { allItems = items; renderList(); });
        }
      });
  }

  function deleteEntry(seq) {
    fetch(SIDECAR + '/api/history/' + seq, { method: 'DELETE' })
      .then(function (r) { return r.json(); })
      .then(function () {
        if (viewingSeq == seq) { swap('current'); return; }
        fetchHistory().then(function (items) { allItems = items; renderList(); });
      });
  }

  function poll() {
    fetchHistory().then(function (items) {
      allItems = items;
      renderList();
      var topSeq = items.length ? items[items.length - 1].seq : 0;
      if (topSeq > lastTopSeq && viewingSeq === 'current') sendDiffRequest();
      lastTopSeq = topSeq;
    }).catch(function (e) {
      console.error('[askdiff-cc] fetch failed:', e, 'URL:', SIDECAR);
      showError('sidecar unreachable: ' + SIDECAR + ' — ' + (e && e.message ? e.message : 'error'));
    });
  }

  // ============ Chat message tagging ============
  // 给每条新出现的 You-L 头加 "asked under #N" badge,
  // 让你一眼看出过去某条 chat 是在哪个 archive 下提问的 (避免不同 archive 同 file:line 串成一坨).
  function makeChatBadge() {
    var seqLabel = viewingSeq === 'current' ? 'Latest' : '#' + viewingSeq;
    var isLatest = viewingSeq === 'current';
    var bg = isLatest ? 'rgba(63,185,80,0.18)' : 'rgba(56,139,253,0.18)';
    var color = isLatest ? '#3fb950' : '#58a6ff';
    var span = document.createElement('span');
    span.className = 'acc-chat-tag';
    span.textContent = seqLabel;
    span.style.cssText =
      'display:inline-flex;align-items:center;justify-content:center;' +
      'background:' + bg + ';color:' + color + ';' +
      'padding:2px 8px;border-radius:10px;font-size:10.5px;font-weight:600;' +
      'letter-spacing:0.3px;margin-right:8px;vertical-align:middle;' +
      'border:1px solid ' + bg.replace(/0\.18/, '0.35') + ';' +
      'font-family:ui-monospace,SFMono-Regular,monospace;';
    span.title = 'Asked while viewing ' + seqLabel + ' archive';
    return span;
  }

  function isChatHeader(el) {
    if (!el || el.nodeType !== 1) return false;
    if (el.dataset && el.dataset.accTagged) return false;
    var txt = (el.textContent || '').trim();
    // "You L10-12 ..." 或 "You [L10] ..." 这类 chat 头
    return /^You[\s ]+L\d/.test(txt) && txt.length < 100;
  }

  function tagChat(el) {
    try {
      if (!el || el.dataset.accTagged) return;
      el.dataset.accTagged = '1';
      el.insertBefore(makeChatBadge(), el.firstChild);
    } catch (e) {}
  }

  function setupChatObserver() {
    var obs = new MutationObserver(function (muts) {
      for (var i = 0; i < muts.length; i++) {
        var added = muts[i].addedNodes;
        for (var j = 0; j < added.length; j++) {
          var node = added[j];
          if (node.nodeType !== 1) continue;
          // 节点本身是 chat 头吗?
          if (isChatHeader(node)) { tagChat(node); continue; }
          // 子树里找
          try {
            var candidates = node.querySelectorAll ? node.querySelectorAll('*') : [];
            for (var k = 0; k < candidates.length; k++) {
              if (isChatHeader(candidates[k])) tagChat(candidates[k]);
            }
          } catch (e) {}
        }
      }
    });
    obs.observe(document.body, { childList: true, subtree: true });
    // 也扫一遍当前已存在的 chat 头 (首次加载时)
    try {
      var all = document.querySelectorAll('*');
      for (var i = 0; i < all.length; i++) {
        if (isChatHeader(all[i])) tagChat(all[i]);
      }
    } catch (e) {}
  }

  // ============ 双击变量全文高亮 (IDEA 风) ============
  // 优先 CSS Custom Highlight API (新), 不支持就 fallback 到 wrap <mark> (老但通用).
  function setupDblClickHighlight() {
    var useApi = typeof CSS !== 'undefined' && CSS.highlights && typeof Highlight !== 'undefined';
    var hl = null;

    // 样式
    var hlStyle = document.createElement('style');
    hlStyle.textContent =
      '::highlight(askdiff-cc-hl) { background-color: rgba(255,235,59,0.40); color: inherit; }' +
      '.askdiff-cc-light ::highlight(askdiff-cc-hl) { background-color: rgba(255,222,84,0.55); }' +
      'mark.askdiff-cc-hl { background-color: rgba(255,235,59,0.40); color: inherit; padding: 0; border-radius: 2px; box-shadow: 0 0 0 1px rgba(255,235,59,0.3); }' +
      '.askdiff-cc-light mark.askdiff-cc-hl { background-color: rgba(255,222,84,0.55); }';
    document.head.appendChild(hlStyle);

    if (useApi) {
      hl = new Highlight();
      CSS.highlights.set('askdiff-cc-hl', hl);
      console.log('[askdiff-cc] using CSS Custom Highlight API');
    } else {
      console.log('[askdiff-cc] using <mark> fallback for highlight');
    }

    function isIdentChar(c) { return /[A-Za-z0-9_$]/.test(c); }

    function inSidebar(node) {
      while (node) {
        if (node.id === 'askdiff-cc-sidebar') return true;
        node = node.parentNode;
      }
      return false;
    }

    function clearHl() {
      if (useApi) hl.clear();
      // 不管哪种模式都清 <mark> (避免之前 fallback 留下的残留)
      var marks = document.querySelectorAll('mark.askdiff-cc-hl');
      for (var i = 0; i < marks.length; i++) {
        var m = marks[i], parent = m.parentNode;
        if (parent) {
          parent.replaceChild(document.createTextNode(m.textContent), m);
          parent.normalize();
        }
      }
    }

    function gatherTextNodes(root) {
      var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
        acceptNode: function (n) {
          if (inSidebar(n.parentNode)) return NodeFilter.FILTER_REJECT;
          var p = n.parentNode;
          if (p && p.tagName === 'MARK' && p.classList.contains('askdiff-cc-hl')) return NodeFilter.FILTER_REJECT;
          if (p && (p.tagName === 'SCRIPT' || p.tagName === 'STYLE')) return NodeFilter.FILTER_REJECT;
          return NodeFilter.FILTER_ACCEPT;
        }
      });
      var arr = [], n;
      while ((n = walker.nextNode())) arr.push(n);
      return arr;
    }

    function highlightWord(word) {
      clearHl();
      if (!word || word.length < 2) return;
      var root = document.getElementById('root') || document.body;
      var nodes = gatherTextNodes(root);
      var count = 0, MAX = 5000;
      for (var i = 0; i < nodes.length && count < MAX; i++) {
        var n = nodes[i];
        if (!n.parentNode) continue;
        var text = n.textContent;
        // 收集匹配
        var matches = [];
        var idx = 0;
        while ((idx = text.indexOf(word, idx)) !== -1) {
          var prev = idx > 0 ? text[idx - 1] : '';
          var next = idx + word.length < text.length ? text[idx + word.length] : '';
          if ((!prev || !isIdentChar(prev)) && (!next || !isIdentChar(next))) {
            matches.push(idx);
          }
          idx += word.length;
        }
        if (!matches.length) continue;
        if (useApi) {
          // CSS Highlight API: 加 Range
          for (var j = 0; j < matches.length && count < MAX; j++) {
            try {
              var r = document.createRange();
              r.setStart(n, matches[j]);
              r.setEnd(n, matches[j] + word.length);
              hl.add(r); count++;
            } catch (e) {}
          }
        } else {
          // Fallback: 切分 text node, 包 <mark>
          var frag = document.createDocumentFragment();
          var lastEnd = 0;
          for (var j = 0; j < matches.length && count < MAX; j++) {
            var s = matches[j], e = s + word.length;
            if (s > lastEnd) frag.appendChild(document.createTextNode(text.substring(lastEnd, s)));
            var mark = document.createElement('mark');
            mark.className = 'askdiff-cc-hl';
            mark.textContent = text.substring(s, e);
            frag.appendChild(mark);
            lastEnd = e;
            count++;
          }
          if (lastEnd < text.length) frag.appendChild(document.createTextNode(text.substring(lastEnd)));
          n.parentNode.replaceChild(frag, n);
        }
      }
    }

    document.addEventListener('dblclick', function () {
      setTimeout(function () {
        var sel = window.getSelection();
        if (!sel || sel.rangeCount === 0) { clearHl(); return; }
        var word = sel.toString().trim();
        if (!word || /\s/.test(word) || word.length < 2 || word.length > 80) { clearHl(); return; }
        if (!/^[A-Za-z0-9_$]+$/.test(word)) { clearHl(); return; }
        highlightWord(word);
      }, 0);
    });

    document.addEventListener('click', function (e) {
      if (e.detail === 2) return;
      if (inSidebar(e.target)) return;
      var sel = window.getSelection();
      if (!sel || sel.toString().trim() === '') clearHl();
    });

    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') clearHl();
    });
  }

  function init() {
    try {
      buildSidebar();
      renderList();
      poll();
      setInterval(poll, 3000);
      setupChatObserver();
      setupDblClickHighlight();
      console.log('[askdiff-cc] sidebar v2 initialized, sidecar=' + SIDECAR);
    } catch (e) {
      console.error('[askdiff-cc] init failed:', e);
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
