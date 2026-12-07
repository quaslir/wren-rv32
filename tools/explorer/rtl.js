"use strict";
/* RTL browser: VHDL source, instance hierarchy, block status. Data comes from window.RTL_BUNDLE (artifact snapshot)
   or from tools/explorer/serve.py (/api/rtl, polled through /api/version for live reload). */
let RTLD = null, RTL_LIVE = false, RTL_VER = null;
let FILE = {}, ENT = {}, STAT = {}, IDX = {};
const NETNAMES = new Set(NAMES.map(n => n.toLowerCase()));
const ALIAS = {pc:'pc_int', pc_d:'pc_int_d', instr_f:'instr', ctl_d:'control_unit_inst', ctl_e:'reg_write_e', alu_result_m:'alu_result', wd_out:'write_data', result_w_fwd:'result_w', ex_result_m_fwd:'ex_result_m', hex_seg:'hex_seg'};
const vcls = v => (v || '').replace(' ', '');

function indexRTL(d) {
  RTLD = d; FILE = {}; ENT = {}; STAT = {}; IDX = {};
  for (const f of d.files) {
    FILE[f.file] = f;
    const m = new Map();
    (f.source || '').split('\n').forEach((ln, i) => {
      for (const w of ln.replace(/--.*$/, '').replace(/"[^"]*"/g, '').matchAll(/[A-Za-z]\w*/g)) {
        const k = w[0].toLowerCase(); if (!m.has(k)) m.set(k, []); const a = m.get(k); if (a[a.length - 1] !== i + 1) a.push(i + 1);
      }
    });
    IDX[f.file] = m;
  }
  for (const [k, e] of Object.entries(d.entities)) ENT[k] = e;
  for (const s of d.status) STAT[s.entity.toLowerCase()] = s;
}
function blockEntity(id) {
  const b = BLK[id]; if (!b || !RTLD) return null;
  const tok = (b.ent.match(/[A-Za-z]\w*/) || [''])[0].toLowerCase();
  if (ENT[tok]) return ENT[tok].name;
  const f = FILE[blockFiles(b)[0]]; return f && f.entities[0] ? f.entities[0].name : null;
}
function blockStatus(id) { const e = blockEntity(id); return e ? STAT[e.toLowerCase()] : null; }
const entityBlocks = name => BLOCKS.filter(b => (blockEntity(b.id) || '').toLowerCase() === name.toLowerCase()).map(b => b.id);
function paintBadges() {
  svg.classList.toggle('status', !!RTLD && $('#showstatus').checked);
  svg.querySelectorAll('.sbadge').forEach(c => { const s = blockStatus(c.dataset.sb); c.setAttribute('class', `sbadge ${s ? vcls(s.verdict) : ''}`); });
}
$('#showstatus').addEventListener('change', paintBadges);
function toast(t) {
  let el = $('#toast'); if (!el) { el = document.createElement('div'); el.id = 'toast'; document.body.appendChild(el); }
  el.textContent = t; el.style.opacity = 1; clearTimeout(toast.t); toast.t = setTimeout(() => el.style.opacity = 0, 2200);
}
const noRtl = () => `<p class="empty">No RTL data. Start the page with <code>make explore</code> to browse the VHDL.</p>`;

/* ===================== SOURCE ===================== */
const srcState = {file: null, q: '', line: 0, hits: [], hi: 0};
const KW = new Set(('abs access after alias all and architecture array assert attribute begin block body buffer bus case component configuration constant downto else elsif end entity exit file for function generate generic group guarded if impure in inertial inout is label library linkage literal loop map mod nand new next nor not null of on open or others out package port postponed procedure process pure range record register reject rem report return rol ror select severity signal shared sla sll sra srl subtype then to transport type unaffected units until use variable wait when while with xnor xor').split(' '));
const TYPES = new Set('std_logic std_logic_vector std_ulogic unsigned signed integer natural positive boolean string time real bit rising_edge falling_edge to_integer to_unsigned resize ieee work'.split(' '));
function hlLine(line, q) {
  const re = /(--.*$)|(\b[xXbBoO]"[0-9a-fA-F_]*")|("[^"]*")|('[01XZUWLH-]')|(\b\d[\d_]*\b)|([A-Za-z]\w*)|([^A-Za-z\d"'-]+|[\s\S])/g;
  let out = '', m;
  while ((m = re.exec(line))) {
    const [t, cm, bs, st, ch, nu, id] = m;
    if (cm) out += `<span class="cm">${esc(t)}</span>`;
    else if (bs || st || ch) out += `<span class="s">${esc(t)}</span>`;
    else if (nu) out += `<span class="nu">${esc(t)}</span>`;
    else if (id) {
      const k = t.toLowerCase();
      const cls = KW.has(k) ? 'kw' : TYPES.has(k) ? 'kw' : ENT[k] ? 'id ent' : NETNAMES.has(k) ? 'id net' : 'id';
      const inner = q && k === q ? `<mark>${esc(t)}</mark>` : esc(t);
      out += cls === 'kw' ? `<span class="kw">${inner}</span>` : `<span class="${cls}">${inner}</span>`;
    } else out += esc(t);
  }
  return out;
}
function bestLine(file, q, kind) {
  const f = FILE[file]; if (!f || !q) return 0;
  const lines = f.source.split('\n'), rx = [
    kind === 'blk' ? new RegExp(`^\\s*${q}\\s*:`, 'i') : null,
    new RegExp(`\\b${q}\\s*<=`, 'i'), new RegExp(`\\bsignal\\s+[\\w\\s,]*\\b${q}\\b`, 'i'), new RegExp(`^\\s*${q}\\s*:`, 'i')].filter(Boolean);
  for (const r of rx) { const i = lines.findIndex(l => r.test(l.replace(/--.*$/, ''))); if (i >= 0) return i + 1; }
  return (IDX[file].get(q) || [0])[0];
}
function openSource(file, o = {}) {
  if (!RTLD || !FILE[file]) return;
  srcState.file = file; srcState.q = (o.q || '').toLowerCase().match(/^[a-z]\w*$/) ? o.q.toLowerCase() : '';
  srcState.hits = srcState.q ? (IDX[file].get(srcState.q) || []) : [];
  srcState.line = o.line || (srcState.q ? bestLine(file, srcState.q, o.kind) : 0) || srcState.hits[0] || 0;
  srcState.hi = Math.max(0, srcState.hits.indexOf(srcState.line));
  if (!o.keepTab || curTab !== 'src') setTab('src');
  renderSource();
}
function openBlockSource(id, o = {}) {
  const b = BLK[id]; const files = blockFiles(b); const q = (b.inst.match(/[A-Za-z]\w*/) || [''])[0];
  const ql = q.toLowerCase(), lab = new RegExp(`^\\s*${ql}\\s*:`, 'im');
  const file = files.find(f => FILE[f] && IDX[f].has(ql)) || Object.keys(FILE).find(f => !f.startsWith('tb/') && lab.test(FILE[f].source)) || files[0];
  openSource(file, {q, kind:'blk', keepTab:o.keepTab});
}
function netFiles(q) { return Object.keys(IDX).filter(f => IDX[f].has(q)).map(f => [f, IDX[f].get(q).length]).sort((a, b) => (a[0].startsWith('tb/') - b[0].startsWith('tb/')) || b[1] - a[1]); }
function openNetSource(name, o = {}) {
  const q = (ALIAS[name] || name).toLowerCase(), n = mainNet(name);
  const drv = BLK[blkOf(n.from)];
  const pref = drv ? blockFiles(drv).find(f => FILE[f] && IDX[f].has(q)) : null;
  const file = pref || (netFiles(q)[0] || [])[0];
  if (!file) { toast(`"${name}" is a schematic name with no VHDL signal of that name`); if (drv) openBlockSource(drv.id, o); return; }
  openSource(file, {q, keepTab:o.keepTab});
}
function netUsesHtml(name) {
  const q = (ALIAS[name] || name).toLowerCase(), fs = netFiles(q);
  if (!fs.length) return `<p class="rtl">No VHDL signal named <code>${esc(q)}</code>; the schematic name differs from the RTL.</p>`;
  return `<p class="rtl">In the VHDL as <code>${esc(q)}</code>: ${fs.map(([f, c]) => `<span class="link" data-file="${esc(f)}" data-q="${esc(q)}">${esc(f.split('/').pop())}</span> (${c})`).join(', ')}</p>`;
}
function renderSource() {
  const el = $('#srcv');
  if (!RTLD) { el.innerHTML = noRtl(); return; }
  if (!srcState.file) srcState.file = 'rtl/soc/fpga_top.vhd';
  const f = FILE[srcState.file], st = STAT[(f.entities[0] || {name:''}).name.toLowerCase()];
  const groups = {rtl:[], tb:[], quartus:[]};
  for (const x of RTLD.files) (groups[x.file.split('/')[0]] || groups.rtl).push(x.file);
  const opts = Object.entries(groups).map(([g, fs]) => `<optgroup label="${g}">${fs.map(p => `<option ${p === srcState.file ? 'selected' : ''}>${esc(p)}</option>`).join('')}</optgroup>`).join('');
  const n = srcState.hits.length;
  el.innerHTML = `<div class="srchead"><select id="srcfile" aria-label="File">${opts}</select>
    ${st ? `<span class="bdg ${vcls(st.verdict)}">${esc(st.verdict)}</span>` : ''}${RTLD.git[srcState.file] ? `<span class="bdg git">${esc(RTLD.git[srcState.file])}</span>` : ''}
    <input id="srcq" type="text" value="${esc(srcState.q)}" placeholder="highlight identifier" style="width:150px;font-family:var(--f-mono);font-size:12px">
    <button class="sm" id="hprev" ${n ? '' : 'disabled'}>↑</button><button class="sm" id="hnext" ${n ? '' : 'disabled'}>↓</button>
    <span class="q">${n ? `${srcState.hi + 1}/${n} lines` : srcState.q ? 'no match' : `${f.lines} lines`}</span>
    <span class="q" style="flex-basis:100%">click a name to highlight it, an <span style="color:var(--top)">entity</span> to open it, a line number to copy <code>file:line</code></span></div>
    <div class="src">${f.source.split('\n').map((l, i) => `<span class="ln${srcState.hits.includes(i + 1) ? ' hit' : ''}${i + 1 === srcState.line ? ' cur' : ''}" data-l="${i + 1}"><span class="no">${i + 1}</span>${hlLine(l, srcState.q)}</span>`).join('')}</div>`;
  requestAnimationFrame(() => { const c = el.querySelector('.ln.cur'); if (c) { const side = $('#side'); side.scrollTop += c.getBoundingClientRect().top - side.getBoundingClientRect().top - side.clientHeight / 3; } });
}
const jumpHit = d => { const n = srcState.hits.length; if (!n) return; srcState.hi = (srcState.hi + d + n) % n; srcState.line = srcState.hits[srcState.hi]; renderSource(); };
$('#srcv').addEventListener('change', e => { if (e.target.id === 'srcfile') { openSource(e.target.value, {keepTab:true}); $('#side').scrollTop = 0; } });
$('#srcv').addEventListener('keydown', e => { if (e.target.id === 'srcq' && e.key === 'Enter') openSource(srcState.file, {q: e.target.value.trim(), keepTab:true}); });
$('#srcv').addEventListener('click', e => {
  if (e.target.id === 'hprev') return jumpHit(-1);
  if (e.target.id === 'hnext') return jumpHit(1);
  const no = e.target.closest('.no');
  if (no) { const ref = `${srcState.file}:${no.parentElement.dataset.l}`; navigator.clipboard?.writeText(ref).then(() => toast(`copied ${ref}`), () => toast(ref)); return; }
  const id = e.target.closest('.id');
  if (!id) return;
  const name = id.textContent, k = name.toLowerCase();
  if (id.classList.contains('ent') && ENT[k] && ENT[k].file !== srcState.file) { openSource(ENT[k].file, {line: ENT[k].line, q:k, keepTab:true}); return; }
  if (id.classList.contains('ent') && ENT[k]) { showEntity(ENT[k].name); return; }
  openSource(srcState.file, {q:k, line:+id.closest('.ln').dataset.l, keepTab:true});
  if (mainNet(k)) { pinned = {type:'net', id:k}; markPinned(); hlNet(k); writeHash(); }
});
$('#srcv').addEventListener('pointerover', e => { const id = e.target.closest('.id.net'); if (id) hlNet(id.textContent.toLowerCase()); });
$('#srcv').addEventListener('pointerout', e => { if (e.target.closest('.id.net')) restorePin(); });

/* ===================== HIERARCHY ===================== */
let selEnt = 'fpga_top';
const openNodes = new Set();
function showEntity(name) { selEnt = name; setTab('tree'); hlBlks(entityBlocks(name)); }
function badge(s) { return s ? `<span class="bdg ${vcls(s.verdict)}">${esc(s.verdict)}</span>${s.stale ? '<span class="bdg stale">stale</span>' : ''}${s.git ? `<span class="bdg git">${esc(s.git)}</span>` : ''}` : ''; }
function treeHtml(node, path, depth) {
  const key = path + '/' + (node.label || node.entity), kids = node.children || [];
  const open = openNodes.has(key) || (!openNodes.has('!' + key) && depth < 2);
  // collapse runs of identical leaf children (pipe_reg × 30)
  const groups = []; for (const c of kids) { const g = groups[groups.length - 1]; if (g && !c.children.length && !g[0].children.length && g[0].entity === c.entity) g.push(c); else groups.push([c]); }
  const s = STAT[node.entity.toLowerCase()];
  let h = `<li><div class="node ${node.entity.toLowerCase() === selEnt.toLowerCase() ? 'sel' : ''}" data-ent="${esc(node.entity)}" data-key="${esc(key)}"><span class="tw">${kids.length ? (open ? '▾' : '▸') : ''}</span>${node.label ? `<span class="lb">${esc(node.label)} :</span>` : ''}<span>${esc(node.entity)}</span>${node.known ? badge(s) : '<span class="cnt">(external)</span>'}</div>`;
  if (kids.length && open) h += `<ul>${groups.map(g => g.length > 1 ? `<li><div class="node" data-ent="${esc(g[0].entity)}"><span class="tw"></span><span class="lb">${esc(g[0].label)}, … (${g.length})</span><span>${esc(g[0].entity)}</span>${badge(STAT[g[0].entity.toLowerCase()])}</div></li>` : treeHtml(g[0], key, depth + 1)).join('')}</ul>`;
  return h + '</li>';
}
function entityCard(name) {
  const e = ENT[name.toLowerCase()]; if (!e) return '';
  const s = STAT[name.toLowerCase()], blocks = entityBlocks(name);
  const w = p => typeof p.width === 'number' ? (p.width === 1 ? '1' : `[${p.width - 1}:0]`) : esc(p.width);
  const runs = s ? [...s.direct_runs, ...s.indirect_runs] : [];
  return `<div class="ent"><h3>${esc(e.name)} ${badge(s)}</h3>
    <div class="kind">${e.kind} · <span class="link" data-file="${esc(e.file)}" data-line="${e.line}">${esc(e.file)}:${e.line}</span>${e.arch ? ` · architecture ${esc(e.arch.name)}` : ''} · ${e.processes} process${e.processes === 1 ? '' : 'es'}</div>
    <div class="acts"><button class="sm" data-file="${esc(e.file)}" data-line="${e.line}">VHDL ↗</button>${blocks.map(b => `<button class="sm" data-goblk="${b}">${esc(BLK[b].name)}</button>`).join('')}</div>
    ${s && s.notes.length ? `<ul>${s.notes.map(n => `<li>${esc(n)}</li>`).join('')}</ul>` : ''}
    ${e.generics.length ? `<div class="sec">Generics</div><table class="ports">${e.generics.map(g => `<tr><td>${esc(g.name)}</td><td>${esc(g.type)}</td><td class="val">${esc(g.default || '')}</td></tr>`).join('')}</table>` : ''}
    ${e.ports.length ? `<div class="sec">Ports</div><table class="ports">${e.ports.map(p => `<tr><td>${mainNet(p.name) ? `<span class="link" data-go="${esc(p.name)}">${esc(p.name)}</span>` : `<span class="link" data-file="${esc(e.file)}" data-line="${p.line}" data-q="${esc(p.name)}">${esc(p.name)}</span>`}</td><td class="dir dir-${p.dir}">${p.dir}</td><td class="val">${w(p)}</td></tr>`).join('')}</table>` : ''}
    ${e.instances.length ? `<div class="sec">Instances (${e.instances.length})</div><table>${e.instances.map(i => `<tr><td><span class="link" data-file="${esc(e.file)}" data-line="${i.line}" data-q="${esc(i.label)}">${esc(i.label)}</span></td><td>${ENT[i.entity.toLowerCase()] ? `<span class="link" data-ent="${esc(i.entity)}">${esc(i.entity)}</span>` : esc(i.entity)}${i.port_map.some(a => a.actual.toLowerCase() === 'open') ? ` <span class="rtl">open: ${esc(i.port_map.filter(a => a.actual.toLowerCase() === 'open').map(a => a.formal).join(', '))}</span>` : ''}</td></tr>`).join('')}</table>` : ''}
    ${s && s.parents.length ? `<div class="sec">Instantiated by</div><p class="rtl">${s.parents.map(p => `<span class="link" data-file="${esc(p.file)}" data-line="${p.line}" data-q="${esc(p.label)}">${esc(p.entity)}.${esc(p.label)}</span>`).join(', ')}</p>` : ''}
    ${runs.length ? `<div class="sec">Test runs</div><table>${runs.map(r => `<tr><td style="color:${r.ok ? 'var(--top)' : 'var(--haz)'}">${r.ok ? 'PASS' : 'FAIL'}</td><td class="mono">${esc(r.test)}${r.log && !r.ok ? `<br><span class="rtl">${esc(r.log)}</span>` : ''}</td></tr>`).join('')}</table>` : s ? `<p class="rtl">${s.direct.length + s.indirect.length ? 'Testbenches exist but have no result yet: <code>make status-run</code>.' : 'No testbench reaches this entity.'}</p>` : ''}
    ${s && s.markers.length ? `<div class="sec">Markers</div>${s.markers.map(m => `<div class="link" data-file="${esc(e.file)}" data-line="${m.line}">${m.line}: ${esc(m.text)}</div>`).join('')}` : ''}
  </div>`;
}
function renderTree() {
  const el = $('#treev'); if (!RTLD) { el.innerHTML = noRtl(); return; }
  el.innerHTML = `${entityCard(selEnt)}<div class="sec" style="font-size:10.5px;text-transform:uppercase;letter-spacing:.06em;color:var(--muted);font-weight:600;margin:14px 0 4px">Instance tree</div>
    <div class="tree"><ul>${RTLD.hierarchy.map(n => treeHtml(n, '', 0)).join('')}</ul></div>
    <details style="margin-top:10px"><summary class="rtl" style="cursor:pointer">Testbenches (${RTLD.tb_hierarchy.length})</summary><div class="tree"><ul>${RTLD.tb_hierarchy.map(n => treeHtml(n, 'tb', 1)).join('')}</ul></div></details>`;
}
$('#treev').addEventListener('click', e => {
  const tw = e.target.closest('.tw'), node = e.target.closest('.node'), f = e.target.closest('[data-file]'), g = e.target.closest('[data-go]'), gb = e.target.closest('[data-goblk]'), en = e.target.closest('[data-ent]');
  if (tw && node && node.dataset.key) { const k = node.dataset.key; const open = tw.textContent === '▾'; openNodes.delete(k); openNodes.delete('!' + k); openNodes.add(open ? '!' + k : k); renderTree(); return; }
  if (f) return openSource(f.dataset.file, {line: +f.dataset.line, q: f.dataset.q});
  if (g) return pin('net', g.dataset.go, {keepTab:true});
  if (gb) { pin('blk', gb.dataset.goblk, {keepTab:true}); zoomToBlock(gb.dataset.goblk); return; }
  if (en) { const k = node && node.dataset.key; if (k && !openNodes.has(k)) { openNodes.delete('!' + k); openNodes.add(k); } showEntity(en.dataset.ent); $('#side').scrollTop = 0; }
});
$('#treev').addEventListener('pointerover', e => { const n = e.target.closest('[data-ent]'); if (n) hlBlks(entityBlocks(n.dataset.ent)); });
$('#treev').addEventListener('pointerleave', restorePin);

/* ===================== STATUS ===================== */
function ago(t) { if (!t) return 'never'; const s = Date.now() / 1000 - t; return s < 5400 ? `${Math.round(s / 60)} min ago` : s < 172800 ? `${(s / 3600).toFixed(1)} h ago` : `${Math.round(s / 86400)} days ago`; }
function renderStatus() {
  const el = $('#statv'); if (!RTLD) { el.innerHTML = noRtl(); return; }
  const rows = RTLD.status, cnt = {};
  rows.forEach(r => cnt[r.verdict] = (cnt[r.verdict] || 0) + 1);
  const fails = Object.entries(RTLD.tests).filter(([, r]) => !r.ok);
  el.innerHTML = `<p class="rtl">Last test run: <b>${ago(RTLD.results_time)}</b>${rows.some(r => r.stale) ? ' · some sources changed since' : ''}. Refresh with <code>make status-run</code> (or <code>make status-quick</code>, testbenches only); this page reloads by itself. Terminal view: <code>make status</code>.</p>
    <div class="sum">${Object.entries(cnt).map(([k, n]) => `<span class="bdg ${vcls(k)}">${n} ${esc(k)}</span>`).join('')}</div>
    ${fails.length ? `<p class="rtl" style="color:var(--haz)">Failing: ${fails.map(([k, r]) => `<b>${esc(k)}</b>${r.log ? ` <span class="mono">(${esc(r.log)})</span>` : ''}`).join(', ')}</p>` : ''}
    <table class="stt"><tr><th>Block</th><th>Verdict</th><th>Tests</th></tr>${rows.map(r => {
      const runs = r.direct_runs.length ? r.direct_runs : r.indirect_runs, ok = runs.filter(x => x.ok).length;
      const tests = r.direct.length ? `${r.direct.slice(0, 2).join(', ')}${r.direct.length > 2 ? '…' : ''}` : r.indirect.length ? `via ${r.indirect.length} system tb` : '—';
      const notes = [...(r.git ? [`git: ${r.git}`] : []), ...r.notes, ...(r.markers.length ? [`${r.markers.length} TODO`] : [])];
      return `<tr data-ent="${esc(r.entity)}"><td class="mono">${esc(r.entity)}</td><td>${badge(r)}</td><td>${esc(tests)}${runs.length ? ` <b>${ok}/${runs.length}</b>` : ''}${notes.length ? `<div class="nt">${esc(notes.join('; '))}</div>` : ''}</td></tr>`;
    }).join('')}</table>
    <p class="rtl" style="margin-top:10px"><b>done</b>: under fpga_top, own testbench, all runs pass · <b>covered</b>: no own testbench, a passing system testbench contains it · <b>not run</b> / <b>untested</b>: no result / no testbench · <b>failing</b>: its own testbench (or the only one reaching it) failed · <b>stale</b>: a file below it changed after the run.</p>`;
}
$('#statv').addEventListener('click', e => { const r = e.target.closest('[data-ent]'); if (r) showEntity(r.dataset.ent); });
$('#statv').addEventListener('pointerover', e => { const r = e.target.closest('[data-ent]'); if (r) hlBlks(entityBlocks(r.dataset.ent)); });
$('#statv').addEventListener('pointerleave', restorePin);

/* ===================== FIND ===================== */
function fillFind() {
  const ents = RTLD ? Object.values(ENT).filter(e => e.kind !== 'tb').map(e => e.name) : [];
  $('#netlist').innerHTML = [...NAMES.slice().sort(), ...BLOCKS.map(b => b.name), ...ents, ...(RTLD ? RTLD.files.map(f => f.file) : [])].map(n => `<option value="${esc(n)}">`).join('');
}
$('#find').addEventListener('change', e => {
  const q = e.target.value.trim(), ql = q.toLowerCase(); if (!q) return;
  const bl = BLOCKS.find(b => b.name === q || b.inst === q || b.ent === q);
  const nm = NAMES.find(n => n === ql) || NAMES.find(n => n.includes(ql));
  if (RTLD && FILE[q]) openSource(q);
  else if (bl) { pin('blk', bl.id); zoomToBlock(bl.id); }
  else if (RTLD && ENT[ql]) showEntity(ENT[ql].name);
  else if (nm) pin('net', nm);
  else if (RTLD) { const fs = netFiles(ql); if (fs.length) openSource(fs[0][0], {q: ql}); else toast(`nothing named "${q}"`); }
  e.target.blur();
});

/* ===================== LOAD ===================== */
function applyRTL(d, quiet) {
  indexRTL(d); paintBadges(); fillFind(); $('#statuswrap').hidden = false;
  const fails = d.status.filter(s => s.verdict === 'failing').length;
  document.querySelector('[data-tab="stat"]').innerHTML = `Status${fails ? `<span class="cnt">${fails}✘</span>` : ''}`;
  $('#srcnote').innerHTML = RTL_LIVE ? `Live RTL from <code>${esc(d.root)}</code> (${esc(d.rev || '')}): edits show up here as you save.` : `RTL snapshot of <code>${esc(d.rev || '')}</code> taken ${new Date(d.generated * 1000).toLocaleString()}. Run <code>make explore</code> in the repository for the live version.`;
  if (srcState.file && !FILE[srcState.file]) srcState.file = null;
  if (srcState.file) { srcState.hits = srcState.q ? (IDX[srcState.file].get(srcState.q) || []) : []; }
  if (curTab === 'src') renderSource(); else if (curTab === 'tree') renderTree(); else if (curTab === 'stat') renderStatus(); else renderInsp();
  if (!quiet) toast('RTL reloaded');
}
async function loadRTL() {
  if (window.RTL_BUNDLE) { applyRTL(window.RTL_BUNDLE, true); return; }
  if (!/^https?:$/.test(location.protocol)) { $('#statuswrap').hidden = true; return; }
  try {
    const r = await fetch('api/rtl'); if (!r.ok) throw 0;
    RTL_LIVE = true; const d = await r.json(); RTL_VER = d.version; applyRTL(d, true);
    setInterval(async () => {
      try { const v = await (await fetch('api/version')).text(); if (v !== RTL_VER) { const d2 = await (await fetch('api/rtl')).json(); RTL_VER = d2.version; applyRTL(d2); } } catch {}
    }, 2000);
  } catch { $('#statuswrap').hidden = true; }
}

/* ===================== BOOT ===================== */
loadSample(Object.keys(SAMPLES)[0]);
renderInsp();
run();
loadRTL().then(readHash);
