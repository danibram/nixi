(function () {
  'use strict';

  function byId(id) {
    return document.getElementById(id);
  }

  function label(id, text, icon) {
    var el = byId(id);
    if (!el) return;
    el.setAttribute('data-icon', icon);
    el.setAttribute('aria-label', text);
    el.setAttribute('title', text);
    var caption = null;
    Array.prototype.slice.call(el.childNodes).forEach(function (node) {
      if (node.nodeType === 3 || node.nodeName === 'BR') {
        el.removeChild(node);
      } else if (node.nodeName === 'SPAN' && !node.classList.contains('q')) {
        caption = node;
      }
    });
    if (!caption) {
      caption = document.createElement('span');
      el.appendChild(caption);
    }
    if (!caption.classList.contains('archivos-label')) caption.classList.add('archivos-label');
    if (caption.textContent !== text) caption.textContent = text;
  }

  function controls() {

    [
      ['opa_srch', 'Buscar', 'search'],
      ['opa_del', 'Mis subidas', 'upload'],
      ['opa_mkd', 'Nueva carpeta', 'folder-plus'],
      ['opa_cfg', 'Ajustes', 'settings'],
      ['detree', 'Carpetas', 'folders'],
      ['fren', 'Renombrar', 'pen'],
      ['fdel', 'Eliminar', 'trash'],
      ['fcut', 'Cortar', 'scissors'],
      ['fcpy', 'Copiar', 'copy'],
      ['fpst', 'Pegar', 'clipboard'],
      ['seldl', 'Descargar', 'download'],
      ['selall', 'Seleccionar todo', 'list'],
      ['wtgrid', 'Cambiar vista', 'grid'],
      ['bprev', 'Anterior', 'prev'],
      ['bnext', 'Siguiente', 'next'],
      ['xdoc', 'Volver', 'back'],
      ['dldoc', 'Descargar', 'download'],
      ['prevdoc', 'Anterior', 'prev'],
      ['nextdoc', 'Siguiente', 'next'],
      ['editdoc', 'Editar', 'pen']
    ].forEach(function (item) {
      label(item[0], item[1], item[2]);
    });

    var up = byId('op_up2k');
    var eta = byId('u2etat');
    if (up) setAttr(up, 'data-idle', !eta || /aún no|not yet|no uploads/i.test(eta.textContent) ? 'true' : '');

    var searching = up && up.classList.contains('srch');
    label('opa_up', searching ? 'Buscar por archivo' : 'Subir archivos', searching ? 'search' : 'upload');

    var archive = byId('selzip');
    var format = archive && archive.getAttribute('fmt');
    format = format && format.indexOf('tar') === 0 ? 'TAR' : 'ZIP';
    label('selzip', 'Descargar en ' + format, 'archive');
    label('zip1', 'Descargar todo', 'archive');
    var bar = byId('wtoggle');
    label('fshr', bar && bar.classList.contains('sel') ? 'Compartir' : 'Compartir carpeta', 'share');

    ['fren', 'fdel', 'fcut', 'fcpy', 'fpst'].forEach(function (id) {
      var el = byId(id);
      if (el) el.setAttribute('aria-disabled', String(!el.classList.contains('en')));
    });
  }

  function describePermissions(permissions) {
    var actions = [];
    if (permissions.includes('read')) actions.push('ver');
    else if (permissions.includes('get')) actions.push('descargar');
    if (permissions.includes('write')) actions.push('subir');
    if (permissions.includes('move')) actions.push('mover');
    if (permissions.includes('delete')) actions.push('eliminar');

    if (actions.length === 4 && permissions.includes('read')) return 'Puedes ver, subir y organizar';
    if (actions.length === 1 && actions[0] === 'ver') {
      return /^\/s\//.test(location.pathname) ? 'Te han compartido estos archivos' : 'Solo lectura';
    }
    if (!actions.length) return 'Acceso limitado';
    var lastAction = actions.pop();
    return 'Puedes ' + (actions.length ? actions.join(', ') + ' y ' : '') + lastAction;
  }

  function account() {
    var info = byId('acc_info');
    if (!info) return;
    if (!info.querySelector('.archivos-title')) {
      var title = document.createElement('span');
      title.className = 'archivos-title';
      title.setAttribute('data-icon', 'folder');
      title.textContent = 'Archivos';
      info.insertBefore(title, info.firstChild);
    }
    var nativePermissions = document.body.getAttribute('perms');
    var nativeBadge = info.querySelector(':scope > span:not([id], .archivos-title, .archivos-perm)');
    if (nativePermissions === null || !nativeBadge) return;

    var permissions = nativePermissions.split(/\s+/);
    var role = permissions.includes('admin') ? 'admin' : permissions.includes('write') ? 'write' : 'read';
    setAttr(document.documentElement, 'data-role', role);
    var badge = info.querySelector('.archivos-perm');
    if (!badge) {
      badge = document.createElement('span');
      badge.className = 'archivos-perm';
      nativeBadge.before(badge);
    }
    setAttr(badge, 'data-icon', permissions.includes('write') ? 'upload' : 'eye');
    setValue(badge, 'textContent', describePermissions(permissions));
    nativeBadge.classList.add('archivos-raw');
  }

  function fileIcon(href, name) {
    if ((href || '').split('?')[0].slice(-1) === '/') return 'folder';
    name = name.toLowerCase();
    if (/\.(png|jpe?g|gif|webp|avif|heic|svg|bmp|tiff?)$/.test(name)) return 'image';
    if (/\.pdf$/.test(name)) return 'pdf';
    if (/\.(mp4|mkv|webm|mov|avi|m4v)$/.test(name)) return 'video';
    if (/\.(mp3|m4a|flac|wav|ogg|opus|aac)$/.test(name)) return 'music';
    if (/\.(zip|rar|7z|tar|gz|xz|bz2)$/.test(name)) return 'archive';
    if (/\.(txt|md|csv|json|log|docx?|odt|xlsx?|ods)$/.test(name)) return 'file-lines';
    return 'file';
  }

  var MONTHS = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

  function niceDate(text) {
    var m = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})/.exec(text || '');
    if (!m) return '';
    var date = new Date(+m[1], m[2] - 1, +m[3], +m[4], +m[5]);
    var now = new Date();
    var today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    var days = Math.round((today - new Date(+m[1], m[2] - 1, +m[3])) / 864e5);
    var time = m[4] + ':' + m[5];
    if (days === 0) return 'Hoy, ' + time;
    if (days === 1) return 'Ayer, ' + time;
    var label = date.getDate() + ' ' + MONTHS[date.getMonth()];
    return date.getFullYear() === now.getFullYear() ? label : label + ' ' + date.getFullYear();
  }

  function setAttr(el, name, value) {
    if (value) {
      if (el.getAttribute(name) !== value) el.setAttribute(name, value);
    } else if (el.hasAttribute(name)) {
      el.removeAttribute(name);
    }
  }

  function renderSelection() {
    var rows = document.querySelectorAll('#files tbody tr.sel');
    var counter = byId('wfs');
    if (counter) {
      var count = rows.length;
      setAttr(counter, 'data-nice', count ? count + (count === 1 ? ' seleccionado' : ' seleccionados') : '');
      setAttr(counter, 'data-short', count ? String(count) : '');
    }
    document.querySelectorAll('#files .archivos-select').forEach(function (button) {
      setAttr(button, 'aria-pressed', String(button.closest('tr').classList.contains('sel')));
    });
  }

  function addSelectionButton(row, name) {
    var lead = row.querySelector('td[data-col="lead"]');
    if (!lead || typeof row.cells[2]?.onclick !== 'function') return;
    var button = lead.querySelector('.archivos-select');
    if (!button) {
      button = document.createElement('button');
      button.type = 'button';
      button.className = 'archivos-select';
      lead.appendChild(button);
    }
    setAttr(button, 'aria-label', 'Seleccionar ' + name);
  }

  function files() {
    var table = byId('files');
    if (!table) return;
    var headings = { lead: '', href: 'Nombre', sz: 'Tamaño', ext: 'Tipo', ts: 'Modificado' };
    var cols = [];
    table.querySelectorAll('thead th').forEach(function (th, i) {
      var name = th.getAttribute('name') || '';
      cols[i] = name;
      setAttr(th, 'data-col', name);
      var text = headings[name];
      var span = th.querySelector('span');
      if (text === undefined || !span) return;

      setAttr(span, 'data-label', text || ' ');
      span.setAttribute('aria-hidden', 'true');
      th.setAttribute('aria-label', text || 'Acciones');
      th.setAttribute('scope', 'col');
    });
    table.querySelectorAll('tbody tr').forEach(function (row) {
      var size = '', when = '';
      Array.prototype.forEach.call(row.cells, function (cell, i) {
        var col = cols[i] || '';
        setAttr(cell, 'data-col', col);
        if (col === 'ts') {

          when = niceDate(cell.textContent.trim());
          setAttr(cell, 'data-nice', when);
        } else if (col === 'sz') {
          size = cell.textContent.trim();
        }
      });
      var nameCell = row.querySelector('td[data-col="href"]');
      var link = nameCell && nameCell.querySelector('a');
      if (!link) return;
      var icon = fileIcon(link.getAttribute('href'), link.textContent);
      setAttr(link, 'data-icon', icon);
      if (icon === 'folder') hideFolderSlashVisually(link);
      addSelectionButton(row, link.textContent.replace(/\/$/, ''));
      setAttr(row, 'data-kind', icon === 'folder' ? 'folder' : 'file');
      setAttr(nameCell, 'data-meta', [icon === 'folder' ? 'Carpeta' : size, when].filter(Boolean).join(' · '));
    });
    renderSelection();
    crumbs();
  }

  function handleFileClick(event) {
    var target = event.target;
    var link = target.closest('a');
    if (link) {
      if (!link.matches('td[data-col="href"] a[data-icon="file-lines"]') ||
          event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      var viewer = link.closest('tr').querySelector('td[data-col="lead"] a[hl]');
      if (!viewer) return;
      event.preventDefault();
      event.stopPropagation();
      viewer.click();
      return;
    }

    var cell = target.closest('td[data-col="lead"], td[data-col="href"]');
    var nativeSelectionCell = cell?.parentNode.cells[2];
    if (!cell?.parentNode.querySelector('.archivos-select') ||
        typeof nativeSelectionCell?.onclick !== 'function') return;
    event.preventDefault();
    nativeSelectionCell.dispatchEvent(new MouseEvent('click', { bubbles: true, shiftKey: event.shiftKey }));
  }

  function setValue(el, prop, value) {
    if (el && el[prop] !== value) el[prop] = value;
  }

  function searchBox() {
    setValue(byId('srch_namev'), 'placeholder', 'Escribe parte del nombre');
    var mkdir = byId('op_mkdir');
    if (mkdir) {
      setValue(mkdir.querySelector('input[name="name"]'), 'placeholder', 'Nombre de la carpeta');
      setValue(mkdir.querySelector('input[type="submit"]'), 'value', 'Crear carpeta');
    }
  }

  function hideFolderSlashVisually(el) {
    var last = el && el.lastChild;
    if (!last || last.nodeType !== 3 || !/\/$/.test(last.nodeValue) || last.nodeValue === '/') return;
    last.nodeValue = last.nodeValue.slice(0, -1);
    var slash = document.createElement('span');
    slash.className = 'archivos-slash';
    slash.textContent = '/';
    el.appendChild(slash);
  }

  function grid() {
    document.querySelectorAll('#ggrid > a').forEach(function (tile) {
      var span = tile.querySelector('span');
      setAttr(tile, 'data-icon', fileIcon(tile.getAttribute('href'), span ? span.textContent : ''));
      if (tile.getAttribute('data-icon') === 'folder') hideFolderSlashVisually(span);
    });
  }

  function menu() {
    [
      ['ropn', 'file'], ['rply', 'play'], ['rtxt', 'eye'], ['rcpl', 'copy'],
      ['rdl', 'download'], ['rzip', 'archive'], ['rdel', 'trash'], ['rcut', 'scissors'],
      ['rcpy', 'copy'], ['rsal', 'list'], ['rshr', 'share']
    ].forEach(function (item) {
      var el = byId(item[0]);
      if (el) setAttr(el, 'data-icon', item[1]);
    });
    document.querySelectorAll('#rcm > a').forEach(function (a) {
      var t = a.textContent;
      if (t && t.charAt(0) !== t.charAt(0).toUpperCase()) a.textContent = t.charAt(0).toUpperCase() + t.slice(1);
    });
    var txt = byId('rtxt');
    if (txt && txt.textContent !== 'Vista previa') txt.textContent = 'Vista previa';
    var zip = byId('rzip');
    if (zip && zip.textContent !== 'Descargar como ZIP') zip.textContent = 'Descargar como ZIP';
  }

  var READER_STYLE = '<style>html,body{background:transparent!important;color:#2f3a33!important;' +
    'font:16px/1.65 -apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif!important;margin:0}' +
    'body{padding:4px 2px}pre{font:inherit!important;white-space:pre-wrap;background:none!important;' +
    'border:0!important;margin:0;padding:0;color:inherit!important}' +
    'body>pre::first-line{font-size:1.15em;font-weight:650;color:#1f2b24}' +
    'h1,h2,h3{color:#1f2b24;letter-spacing:-.01em}a{color:#2c6b4c}</style>';

  function styleReadmeBeforeIframeCreation() {
    var renderSandbox = window.sandbox;
    if (typeof renderSandbox !== 'function') return;
    window.sandbox = function (target, rules, allow, className, html) {
      if ((target?.id === 'pro' || target?.id === 'epi') && rules && typeof html === 'string' && html.includes('<')) {
        html = READER_STYLE + html;
      }
      return renderSandbox.call(this, target, rules, allow, className, html);
    };

    if (!document.querySelector(':is(#pro, #epi) > iframe')) return;
    if (window.sb_lg && window.logues) {
      if (window.logues[0]) window.sandbox(byId('pro'), window.sb_lg, window.sba_lg, '', window.logues[0]);
      if (window.logues[1]) window.sandbox(byId('epi'), window.sb_lg, window.sba_lg, '', window.logues[1]);
    }
    if (Array.isArray(window.readmes) && typeof window.show_readme === 'function') {
      window.readmes.forEach(function (md, n) { if (md) window.show_readme(md, n); });
    }
  }

  function shareDialog() {
    var ui = byId('shui');
    if (!ui) return;
    var names = { nombre: '', origen: 'Qué compartes', 'contraseña': 'Contraseña (opcional)', caducidad: 'El enlace caduca en' };
    ui.querySelectorAll('tr > td:first-child:not([colspan])').forEach(function (td) {
      var key = td.getAttribute('data-key') || td.textContent.trim();
      td.setAttribute('data-key', key);
      if (names[key] !== undefined && td.textContent !== names[key]) td.textContent = names[key];
    });
    setValue(byId('sh_abrt'), 'textContent', 'Cancelar');
    setValue(byId('sh_apply'), 'textContent', 'Crear enlace');
    setValue(byId('sh_noex'), 'textContent', 'Sin caducidad');
    setValue(byId('sh_pw'), 'placeholder', 'Déjala vacía si no hace falta');

    var vp = byId('sh_vp');
    if (!vp) return;
    var what = vp.parentNode.querySelector('.archivos-what');
    if (!what) {
      what = document.createElement('span');
      what.className = 'archivos-what';
      vp.parentNode.appendChild(what);
    }
    var m = /^(\d+) files in (.*?)\s+((?:「[^」]*」)+)$/.exec(vp.value);
    var text;
    if (m) {
      var files = m[3].slice(1, -1).split('」「');
      text = files.length === 1 ? files[0] : files.length + ' elementos';
    } else {
      var parts = vp.value.split('/').filter(Boolean);
      text = 'La carpeta ' + (parts.length ? parts[parts.length - 1] : 'Archivos');
    }
    setValue(what, 'textContent', text);
    vp.hidden = true;
  }

  function modal() {
    var box = byId('modalc');
    if (!box || box.getAttribute('data-archivos')) return;
    var qr = box.querySelector('img.b64');
    if (qr && /Portapapeles|clipboard/i.test(box.textContent)) {

      box.setAttribute('data-archivos', '1');
      var url = box.firstChild && box.firstChild.nodeType === 3 ? box.firstChild.textContent.trim() : '';
      var buttons = byId('modalb');
      Array.prototype.slice.call(box.childNodes).forEach(function (node) {
        if (node !== buttons && node !== qr) box.removeChild(node);
      });
      var title = document.createElement('strong');
      title.className = 'archivos-modal-title';
      title.textContent = 'Enlace creado';
      var link = document.createElement('span');
      link.className = 'archivos-link';
      link.textContent = url;
      var hint = document.createElement('p');
      hint.className = 'archivos-modal-hint';
      hint.textContent = 'Cópialo y envíalo a quien quieras. Puede abrirlo sin cuenta.';
      box.insertBefore(title, qr);
      box.insertBefore(link, qr);
      box.insertBefore(hint, buttons);
      setValue(byId('modal-ok'), 'textContent', 'Copiar enlace');
      setValue(byId('modal-ng'), 'textContent', 'Cerrar');
      return;
    }
    var first = box.firstChild;
    var m = first && first.nodeType === 3 && /^\s*subir estos (\d+) archivos a\s*$/i.exec(first.textContent);
    if (!m) return;
    box.setAttribute('data-archivos', '1');
    var n = +m[1];
    first.textContent = '¿Subir ' + n + (n === 1 ? ' archivo' : ' archivos') + ' a ';
    var code = box.querySelector('code');
    if (code) {
      var parts = code.textContent.split('/').filter(Boolean);
      var name = parts.length ? parts[parts.length - 1] : 'Archivos';
      try { name = decodeURIComponent(name); } catch {}
      code.textContent = name;
      code.insertAdjacentText('afterend', '?');
    }
  }

  function toast() {
    var body = byId('toastb');
    if (!body || body.getAttribute('data-archivos') === body.textContent) return;

    Array.prototype.slice.call(body.childNodes).forEach(function (node) {
      if (node.nodeType !== 3) return;
      if (/\d\s*s\s*@\s*[\d.]+\s*\S*\/s/.test(node.textContent)) node.textContent = '';
      else node.textContent = node.textContent.replace(/^\s*OK:\s*/, '');
    });
    while (body.lastChild && (body.lastChild.nodeName === 'BR' || (body.lastChild.nodeType === 3 && !body.lastChild.textContent.trim()))) {
      body.removeChild(body.lastChild);
    }
    body.setAttribute('data-archivos', body.textContent);
  }

  function crumbs() {
    var wrap = byId('wrap');
    if (!wrap) return;
    var nav = wrap.querySelector('.archivos-crumbs');
    if (!nav) {
      nav = document.createElement('nav');
      nav.className = 'archivos-crumbs';
      nav.setAttribute('aria-label', 'Ubicación');
      wrap.insertBefore(nav, wrap.firstChild);
    }
    var path = location.pathname;
    var share = /^\/s\/[^/]+\//.exec(path);
    setAttr(document.documentElement, 'data-share', share ? 'true' : '');
    if (nav.getAttribute('data-path') === path) return;
    nav.setAttribute('data-path', path);
    nav.textContent = '';
    var parts = path.split('/').filter(Boolean);
    var href = '/';
    if (share) {

      href = share[0];
      parts = parts.slice(2);
    }
    var add = function (text, url, last, icon) {
      if (nav.childNodes.length) {
        var sep = document.createElement('span');
        sep.className = 'sep';
        sep.setAttribute('aria-hidden', 'true');
        sep.textContent = '›';
        nav.appendChild(sep);
      }
      var a = document.createElement('a');
      a.href = url;
      a.textContent = text;
      if (icon) a.setAttribute('data-icon', icon);
      if (last) a.setAttribute('aria-current', 'page');
      nav.appendChild(a);
    };
    add(share ? 'Compartido contigo' : 'Archivos', share ? share[0] : '/', !parts.length, 'home');
    parts.forEach(function (part, i) {
      href += part + '/';
      var text = part;
      try { text = decodeURIComponent(part); } catch {}
      add(text, href, i === parts.length - 1);
    });
  }

  function rootLabel() {
    var root = document.querySelector('#treeul > li > a + a');
    if (root && root.textContent === '[root]') root.textContent = 'Archivos';
    document.querySelectorAll('#treeul a[dst]').forEach(function (a) {
      setAttr(a, 'data-open', a.textContent === '-' ? 'true' : 'false');
      a.setAttribute('aria-label', a.textContent === '-' ? 'Plegar' : 'Desplegar');
      a.setAttribute('tabindex', '-1');
    });
  }

  function playback() {
    var play = byId('bplay');
    if (!play) return;
    var paused = play.textContent.indexOf('⏸') !== -1 ||
      play.getAttribute('data-icon') === 'pause' && play.textContent.indexOf('▶') === -1;
    label('bplay', paused ? 'Pausar' : 'Reproducir', paused ? 'pause' : 'play');
  }

  function safe(fn) {
    return function (...args) {
      try { return fn.apply(this, args); } catch (e) { if (window.console) console.warn('archivos:', e); }
    };
  }

  function observe(id, callback, options) {
    callback = safe(callback);
    var element = byId(id);
    if (!element) return;
    var pending = false;
    new MutationObserver(function () {
      if (pending) return;
      pending = true;
      requestAnimationFrame(function () {
        pending = false;
        callback();
      });
    }).observe(element, options || { childList: true, subtree: true });
  }

  function start() {
    safe(controls)();
    safe(account)();
    safe(files)();
    safe(rootLabel)();
    safe(playback)();
    safe(menu)();
    safe(grid)();
    safe(styleReadmeBeforeIframeCreation)();
    safe(searchBox)();
    observe('files', files);
    observe('files', function () { renderSelection(); controls(); }, { attributes: true, subtree: true, attributeFilter: ['class'] });
    observe('ggrid', function () { grid(); controls(); }, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] });
    var table = byId('files');
    if (table) table.addEventListener('click', safe(handleFileClick), true);
    observe('toast', toast);
    var shuiSeen = null;
    new MutationObserver(safe(function () {
      modal();
      var ui = byId('shui');
      if (ui && ui !== shuiSeen) {

        shuiSeen = ui;
        observe('shui', shareDialog, { attributes: true, attributeFilter: ['style'] });
      }
      shareDialog();
    })).observe(document.body, { childList: true });
    observe('rcm', menu, { attributes: true, attributeFilter: ['style', 'class'] });
    observe('bdoc', controls);
    observe('acc_info', function () { account(); controls(); });
    observe('ops', controls);
    observe('wtoggle', controls);
    observe('treeul', rootLabel);
    window.addEventListener('popstate', safe(crumbs));
    observe('bplay', playback);
    observe('wfm', controls, { attributes: true, subtree: true, attributeFilter: ['class'] });
    observe('op_up2k', controls, { attributes: true, attributeFilter: ['class'] });
    observe('u2etat', controls, { childList: true, characterData: true, subtree: true });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();
