"use strict";
/* Schematic interaction, inspector, simulation UI, full-page mode. RTL browsing lives in rtl.js. */

/* ===================== ZOOM / PAN ===================== */
const VB0 = {x:0, y:0, w:1900, h:1040};
let vb = {...VB0};
const setVB = () => svg.setAttribute('viewBox', `${vb.x} ${vb.y} ${vb.w} ${vb.h}`);
function zoomAt(f, cx, cy) {
  const nw = Math.min(VB0.w * 1.2, Math.max(200, vb.w * f)); const k = nw / vb.w;
  vb.x = cx - (cx - vb.x) * k; vb.y = cy - (cy - vb.y) * k; vb.w = nw; vb.h = vb.w * VB0.h / VB0.w; setVB();
}
function svgPt(e) {
  // the viewBox is letterboxed (meet) when the svg's aspect ratio differs, as in full-page mode
  const r = svg.getBoundingClientRect(), s = Math.min(r.width / vb.w, r.height / vb.h);
  const ox = (r.width - vb.w * s) / 2, oy = (r.height - vb.h * s) / 2;
  return [vb.x + (e.clientX - r.left - ox) / s, vb.y + (e.clientY - r.top - oy) / s];
}
const pxScale = () => { const r = svg.getBoundingClientRect(); return Math.min(r.width / vb.w, r.height / vb.h); };
svg.addEventListener('wheel', e => { e.preventDefault(); const [x, y] = svgPt(e); zoomAt(e.deltaY > 0 ? 1.15 : 1 / 1.15, x, y); }, {passive:false});
$('#zin').onclick = () => zoomAt(1 / 1.3, vb.x + vb.w / 2, vb.y + vb.h / 2);
$('#zout').onclick = () => zoomAt(1.3, vb.x + vb.w / 2, vb.y + vb.h / 2);
$('#zfit').onclick = () => { vb = {...VB0}; setVB(); };
function zoomToBlock(id) {
  const b = BLK[id]; if (!b) return;
  const pts = b.rect ? [[b.rect[0], b.rect[1]], [b.rect[0] + b.rect[2], b.rect[1] + b.rect[3]]] : b.poly;
  const xs = pts.map(p => p[0]), ys = pts.map(p => p[1]);
  const cx = (Math.min(...xs) + Math.max(...xs)) / 2, cy = (Math.min(...ys) + Math.max(...ys)) / 2;
  const w = Math.max(520, (Math.max(...xs) - Math.min(...xs)) * 3);
  vb = {w, h: w * VB0.h / VB0.w, x: cx - w / 2, y: cy - w * VB0.h / VB0.w / 2}; setVB();
}
let drag = null;
svg.addEventListener('pointerdown', e => { drag = {x:e.clientX, y:e.clientY, vx:vb.x, vy:vb.y, moved:false}; });
window.addEventListener('pointermove', e => {
  if (!drag) return;
  const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
  if (!drag.moved && Math.hypot(dx, dy) < 5) return;
  if (!drag.moved) { drag.moved = true; svg.setPointerCapture?.(e.pointerId); svg.classList.add('drag'); hideTip(); }
  const s = pxScale();
  vb.x = drag.vx - dx / s; vb.y = drag.vy - dy / s; setVB();
});
window.addEventListener('pointerup', e => {
  if (!drag) return; const moved = drag.moved; drag = null; svg.classList.remove('drag');
  if (!moved) clickAt(e.target);
});

/* ===================== HOVER / INSPECT ===================== */
const tip = $('#tip');
let pinned = null; // {type:'net'|'blk', id}
function hideTip() { tip.hidden = true; }
function clearHL() { svg.classList.remove('hov'); svg.querySelectorAll('.hl').forEach(e => e.classList.remove('hl')); }
function hlNet(name) {
  clearHL(); svg.classList.add('hov');
  svg.querySelectorAll(`[data-net="${CSS.escape(name)}"]`).forEach(e => e.classList.add('hl'));
  for (const n of netByName(name)) for (const ep of [n.from, ...n.to]) { const g = svg.querySelector(`[data-blk="${CSS.escape(blkOf(ep))}"]`); g && g.classList.add('hl'); }
}
function netsOfBlock(id) { return NAMES.filter(nm => netByName(nm).some(n => [n.from, ...n.to].some(ep => blkOf(ep) === id))); }
function hlBlks(ids) {
  clearHL(); if (!ids.length) return; svg.classList.add('hov');
  for (const id of ids) {
    svg.querySelector(`[data-blk="${id}"]`)?.classList.add('hl');
    for (const nm of netsOfBlock(id)) svg.querySelectorAll(`[data-net="${CSS.escape(nm)}"]`).forEach(e => e.classList.add('hl'));
  }
}
const hlBlk = id => hlBlks([id]);
function epLabel(ep) { const [b, ...p] = ep.split('.'); const bl = BLK[b]; return `${bl ? bl.name : b}${p.length ? '.' + p.join('.') : ''}`; }
function fmtVal(name, v) {
  if (v === undefined || v === null) return '—';
  if (typeof v === 'string') return v;
  const n = mainNet(name); const w = n ? n.w : 32;
  if (w === 1) return String(v ? 1 : 0);
  if (w === 5) return 'x' + v;
  if (w > 1 && w <= 4) return v.toString(2).padStart(w, '0');
  return hex(v);
}
function netTip(name) {
  const n = mainNet(name); const s = cur();
  const all = netByName(name); const to = [...new Set(all.flatMap(x => x.to))];
  let h = `<b>${esc(name)}</b> <span style="color:var(--muted)">${n.w ? n.w + '-bit' : 'bundle'} ${n.k === 'c' ? 'control' : 'data'} · ${n.st || ''}</span><br>`;
  h += `<span style="color:var(--muted)">from</span> ${esc(epLabel(n.from))}<br><span style="color:var(--muted)">to</span> ${to.map(t => esc(epLabel(t))).join(', ') || '(open)'}<br>`;
  h += `<div style="margin-top:4px">${esc(n.desc)}</div>`;
  if (s) h += `<div style="margin-top:4px">value <span class="val">${esc(fmtVal(name, s.v[name]))}</span>${all.some(x => x.act(s)) ? '' : ' <span style="color:var(--muted)">(not used this cycle)</span>'}</div>`;
  return h;
}
function blkTip(id) {
  const b = BLK[id]; const st = blockStatus(id);
  return `<b>${esc(b.name)}</b> <span style="color:var(--muted)">${esc(b.ent)} · ${esc(b.inst)}</span>${st ? ` <span class="bdg ${st.verdict.replace(' ', '')}">${esc(st.verdict)}</span>` : ''}<div style="margin-top:4px">${esc(b.desc.length > 220 ? b.desc.slice(0, 220) + '…' : b.desc)}</div><div style="color:var(--muted);margin-top:4px">Click for ports and details${RTLD ? ', double-click for the VHDL' : ''}.</div>`;
}
function showTip(html, e) {
  tip.innerHTML = html; tip.hidden = false;
  const r = svg.parentElement.getBoundingClientRect(); let x = e.clientX - r.left + 14, y = e.clientY - r.top + 14;
  const tw = tip.offsetWidth, th = tip.offsetHeight;
  if (x + tw > r.width - 6) x = Math.max(6, e.clientX - r.left - tw - 14);
  if (y + th > r.height - 6) y = Math.max(6, e.clientY - r.top - th - 14);
  tip.style.left = x + 'px'; tip.style.top = y + 'px';
}
svg.addEventListener('pointermove', e => {
  if (drag && drag.moved) return;
  const n = e.target.closest('[data-net]'), b = e.target.closest('[data-blk]');
  if (n) { hlNet(n.dataset.net); showTip(netTip(n.dataset.net), e); }
  else if (b) { hlBlk(b.dataset.blk); showTip(blkTip(b.dataset.blk), e); }
  else { hideTip(); restorePin(); }
});
svg.addEventListener('pointerleave', () => { hideTip(); restorePin(); });
svg.addEventListener('dblclick', e => {
  const b = e.target.closest('[data-blk]'), n = e.target.closest('[data-net]');
  if (b && RTLD) { openBlockSource(b.dataset.blk); }
  else if (n && RTLD) { openNetSource(n.dataset.net); }
});
function restorePin() { clearHL(); if (pinned?.type === 'net') hlNet(pinned.id); }
function clickAt(t) {
  const n = t.closest?.('[data-net]'), b = t.closest?.('[data-blk]');
  if (n) pin('net', n.dataset.net); else if (b) pin('blk', b.dataset.blk); else { pinned = null; renderInsp(); restorePin(); markPinned(); writeHash(); }
}
function pin(type, id, opts = {}) {
  pinned = {type, id}; renderInsp(); markPinned(); if (type === 'net') hlNet(id);
  if (!opts.keepTab && curTab !== 'src' && curTab !== 'tree') setTab('insp');
  if (curTab === 'src') (type === 'net' ? openNetSource : openBlockSource)(id, {keepTab:true});
  writeHash();
}
function markPinned() { svg.querySelectorAll('.blk.pin').forEach(e => e.classList.remove('pin')); if (pinned?.type === 'blk') svg.querySelector(`[data-blk="${pinned.id}"]`)?.classList.add('pin'); }
function renderInsp() {
  const el = $('#insp'); const s = cur();
  if (!pinned) {
    el.innerHTML = `<p>Hover a wire or block for a quick description. Click one to pin it here with its ports and current values; double-click to jump to its VHDL.</p>
    <p>Try <span class="link" data-go="imem_addr">imem_addr</span>, <span class="link" data-go="read_data">read_data</span>, <span class="link" data-go="ecall">ecall</span>, the <span class="link" data-goblk="gpio">gpio</span>, <span class="link" data-goblk="irqc">irqc</span> or <span class="link" data-goblk="board">fpga_top</span>.</p>
    <p class="rtl">Colours in simulation follow the instruction occupying each stage, matching the chips in the pipeline chart and the stage cards. Dots on the blocks show the test status from the <b>Status</b> tab.</p>`;
  } else if (pinned.type === 'net') {
    const name = pinned.id, n = mainNet(name), all = netByName(name), to = [...new Set(all.flatMap(x => x.to))];
    el.innerHTML = `<h3>${esc(name)}</h3><div class="kind">${n.w ? n.w + '-bit' : 'bundle'} ${n.k === 'c' ? 'control' : 'data'} signal · stage ${n.st}</div>
    ${RTLD ? `<div class="acts"><button class="sm" data-act="netsrc">VHDL ↗</button></div>` : ''}
    <p>${esc(n.desc)}</p>
    <table><tr><th>Driver</th><td>${esc(epLabel(n.from))}</td></tr><tr><th>Loads</th><td>${to.map(t => esc(epLabel(t))).join('<br>') || '(unconnected)'}</td></tr>
    ${s ? `<tr><th>Value</th><td class="val">${esc(fmtVal(name, s.v[name]))}${typeof s.v[name] === 'number' && n.w === 32 ? ' = ' + (s.v[name] | 0) : ''}</td></tr><tr><th>Used now</th><td>${all.some(x => x.act(s)) ? 'yes' : 'no'}</td></tr>` : ''}</table>
    <p class="rtl" style="margin-top:10px">Blocks: ${[...new Set([n.from, ...to].map(blkOf))].filter(b => BLK[b]).map(b => `<span class="link" data-goblk="${b}">${esc(BLK[b].name)}</span>`).join(', ')}</p>
    ${RTLD ? netUsesHtml(name) : ''}`;
  } else {
    const b = BLK[pinned.id]; const nets = netsOfBlock(b.id); const st = blockStatus(b.id);
    const rows = nets.map(nm => {
      const all = netByName(nm); const ports = [];
      for (const x of all) { if (blkOf(x.from) === b.id) ports.push(['out', x.from.split('.').slice(1).join('.')]); for (const t of x.to) if (blkOf(t) === b.id) ports.push(['in', t.split('.').slice(1).join('.')]); }
      const p = [...new Map(ports.map(q => [q.join(), q])).values()];
      return p.map(([dir, port]) => `<tr><td>${esc(port)}</td><td>${dir}</td><td class="n" data-go="${esc(nm)}">${esc(nm)}</td>${s ? `<td class="val">${esc(fmtVal(nm, s.v[nm]))}</td>` : ''}</tr>`).join('');
    }).join('');
    const ent = blockEntity(b.id);
    el.innerHTML = `<h3>${esc(b.name)} ${st ? `<span class="bdg ${st.verdict.replace(' ', '')}">${esc(st.verdict)}</span>` : ''}</h3><div class="kind">entity <b>${esc(b.ent)}</b> · ${esc(b.inst)}${b.st ? ' · stage ' + b.st : ''}</div>
    ${RTLD ? `<div class="acts"><button class="sm" data-act="blksrc">VHDL ↗</button>${ent ? `<button class="sm" data-act="ent" data-ent="${esc(ent)}">entity ${esc(ent)} ▸</button>` : ''}<button class="sm" data-act="zoom">zoom</button></div>` : `<div class="acts"><button class="sm" data-act="zoom">zoom</button></div>`}
    <p>${esc(b.desc)}</p>
    <p class="rtl">RTL: ${blockFiles(b).map(f => RTLD ? `<span class="link" data-file="${esc(f)}" data-q="${esc(b.inst)}">${esc(f)}</span>` : `<code>${esc(f)}</code>`).join(', ')}</p>
    ${rows ? `<table><tr><th>Port</th><th>Dir</th><th>Net</th>${s ? '<th>Value</th>' : ''}</tr>${rows}</table>` : ''}`;
  }
}
$('#insp').addEventListener('click', e => {
  const g = e.target.closest('[data-go]'), gb = e.target.closest('[data-goblk]'), a = e.target.closest('[data-act]'), f = e.target.closest('[data-file]');
  if (a) {
    const k = a.dataset.act;
    if (k === 'netsrc') openNetSource(pinned.id); else if (k === 'blksrc') openBlockSource(pinned.id);
    else if (k === 'ent') showEntity(a.dataset.ent); else if (k === 'zoom') zoomToBlock(pinned.id);
  } else if (f) openSource(f.dataset.file, {q: f.dataset.q, line: +f.dataset.line || 0});
  else if (g) pin('net', g.dataset.go); else if (gb) pin('blk', gb.dataset.goblk);
});
$('#insp').addEventListener('pointerover', e => { const g = e.target.closest('[data-go]'); if (g && mainNet(g.dataset.go)) hlNet(g.dataset.go); });
$('#insp').addEventListener('pointerout', e => { if (e.target.closest('[data-go]')) restorePin(); });

/* ===================== SIDE PANEL TABS ===================== */
let curTab = 'insp';
const TABS = ['insp', 'src', 'tree', 'stat', 'stg'];
function setTab(t) {
  curTab = t;
  document.querySelectorAll('.tabs button').forEach(b => b.classList.toggle('on', b.dataset.tab === t));
  document.querySelectorAll('#side .tab').forEach(d => d.hidden = d.dataset.tab !== t);
  if (t === 'stg') renderStages();
  if (t === 'tree') renderTree();
  if (t === 'stat') renderStatus();
  if (t === 'src' && !srcState.file) { if (pinned && RTLD) (pinned.type === 'net' ? openNetSource : openBlockSource)(pinned.id, {keepTab:true}); else renderSource(); }
  $('#side').scrollTop = 0;
}
document.querySelector('.tabs').addEventListener('click', e => { const b = e.target.closest('[data-tab]'); if (b) setTab(b.dataset.tab); });

/* ===================== FULL PAGE ===================== */
function setFull(on) {
  document.body.classList.toggle('full', on);
  $('#full').textContent = on ? '✕ Exit full page' : '⛶ Full page';
  if (on) window.scrollTo(0, 0);
  writeHash();
}
$('#full').onclick = () => setFull(!document.body.classList.contains('full'));
$('#fullrun').onclick = () => { setFull(false); $('#prog').scrollIntoView({block:'center'}); $('#prog').focus(); };
function writeHash() {
  const p = [];
  if (document.body.classList.contains('full')) p.push('full');
  if (pinned) p.push(`${pinned.type}=${encodeURIComponent(pinned.id)}`);
  if (curTab !== 'insp') p.push(`tab=${curTab}`);
  history.replaceState(null, '', p.length ? '#' + p.join('&') : location.pathname + location.search);
}
function readHash() {
  const h = new URLSearchParams(location.hash.slice(1).replace(/&/g, '&'));
  if (h.has('full')) setFull(true);
  if (h.get('net') && mainNet(h.get('net'))) pin('net', h.get('net'));
  else if (h.get('blk') && BLK[h.get('blk')]) pin('blk', h.get('blk'));
  if (TABS.includes(h.get('tab'))) setTab(h.get('tab'));
}

/* ===================== SIM UI ===================== */
let SIM = null, ci = 0, timer = null;
const cur = () => SIM ? SIM.snaps[ci] : null;
const colorOf = inst => inst == null ? null : `var(--i${(inst.pi >= 0 ? inst.pi : inst.id) % 8})`;
const instOf = t => (SIM && t !== null && t !== undefined) ? SIM.insts[t] : null;
const STAGE_OF_KEY = {IF:'F', ID:'D', EX:'E', MEM:'M', WB:'W'};

function applySim() {
  const s = cur();
  svg.classList.toggle('sim', !!s);
  const showVals = $('#showvals').checked;
  svg.querySelectorAll('.net').forEach(g => { g.classList.remove('on'); g.style.removeProperty('--nc'); });
  svg.querySelectorAll('.nl').forEach(t => { t.classList.remove('on'); t.style.removeProperty('--nc'); t.textContent = t.dataset.base; });
  svg.querySelectorAll('.blk').forEach(g => { g.classList.remove('on'); g.style.removeProperty('--nc'); });
  if (!s) return;
  const onNames = {};
  const lightBlk = (id, col) => { const bg = svg.querySelector(`[data-blk="${id}"]`); if (bg && col) { bg.classList.add('on'); bg.style.setProperty('--nc', col); } };
  for (const n of NETS) {
    if (!n.act(s)) continue;
    const inst = instOf(s.tags[STAGE_OF_KEY[n.st]]); const col = colorOf(inst) || 'var(--hl)';
    const g = svg.querySelector(`.net[data-id="${n.id}"]`); g.classList.add('on'); g.style.setProperty('--nc', col);
    onNames[n.name] = onNames[n.name] || col;
    for (const ep of [n.from, ...n.to]) {
      const b = BLK[blkOf(ep)]; if (!b || b.cls === 'pipe' || b.id === 'hz' || b.id === 'board') continue;
      lightBlk(b.id, colorOf(instOf(s.tags[STAGE_OF_KEY[b.st]])));
    }
  }
  if (s.vM && s.M.mem && (s.v.alu_result_m >>> 31)) { const d = ioDec(s.v.alu_result_m); if (d.inr && d.dev < 5) { const col = colorOf(instOf(s.tags.M)); lightBlk('mmio', col); lightBlk(DEVBLK[d.dev], col); } }
  if (s.io.u.busy || s.io.u.rstate) lightBlk('uart', 'var(--i3)');
  if (s.v.irq) lightBlk('irqc', 'var(--core)');
  if (s.v.key_edge || s.io.pr) lightBlk('gpio', 'var(--core)');
  if (s.v.key_edge || s.io.u.busy || s.v.uart_rx === 0) lightBlk('board', 'var(--top)');
  if (s.v.stall_f || s.v.flush_e || s.v.forward_a_e || s.v.forward_b_e) lightBlk('hz', 'var(--haz)');
  svg.querySelectorAll('.nl').forEach(t => {
    const nm = t.dataset.net; if (onNames[nm]) { t.classList.add('on'); t.style.setProperty('--nc', onNames[nm]); }
    if (showVals && s.v[nm] !== undefined && t.getAttribute('y') !== '962') t.textContent = `${t.dataset.base} = ${fmtVal(nm, s.v[nm])}`;
  });
}
$('#showvals').addEventListener('change', applySim);

const chr = b => b >= 32 && b < 127 ? `'${String.fromCharCode(b)}'` : hex(b, 2);
function events(s) {
  const e = []; const v = s.v, ev = v.uart_ev || {};
  if (v.forward_a_e) e.push(['fwd', `fwd A ← ${v.forward_a_e === 2 ? 'MEM' : 'WB'}`]);
  if (v.forward_b_e) e.push(['fwd', `fwd B ← ${v.forward_b_e === 2 ? 'MEM' : 'WB'}`]);
  if (v.lw_stall) e.push(['haz', 'load-use stall']);
  if (v.pc_src === 1) e.push(['haz', 'taken: flush ID, EX']);
  if (v.pc_src === 2) e.push(['haz', v.take_irq ? `${v.irq_cause} interrupt taken` : 'ecall: trap to mtvec']);
  if (v.pc_src === 3) e.push(['haz', 'mret: return to mepc']);
  if (v.mis) e.push(['haz', 'misaligned: access masked']);
  if (v.irq && !v.take_irq) e.push(['core', 'irq pending']);
  if (v.mtip && !v.take_irq) e.push(['core', 'mtip = 1']);
  if (v.key_edge) e.push(['core', `KEY1 ${(s.io.gin >>> 20) & 1 ? 'pressed' : 'released'}`]);
  if (ev.gpioEv) e.push(['core', `GPIO edge → PR |= ${hex(ev.gpioEv)}`]);
  if (ev.prClr) e.push(['ok', `GPIO PR cleared ${hex(ev.prClr)}`]);
  if (v.ram_we) e.push(['ok', `store ${region(v.alu_result_m)} ${hex(v.alu_result_m)}`]);
  if (v.io_we) e.push(['ok', `store ${region(v.alu_result_m)} ${hex(v.alu_result_m)}`]);
  if (v.mem_write && !v.ram_we && !v.io_we) e.push(['haz', 'store to ROM range dropped']);
  if (s.vW && s.W.k === 'load') e.push(['ok', `load data ← ${v.is_io_w ? 'MMIO' : v.is_rom_w ? 'ROM' : 'RAM'}`]);
  if (ev.tx !== undefined) e.push(['tx', `UART TX starts ${chr(ev.tx)}`]);
  if (ev.txDrop) e.push(['haz', 'TXDATA write dropped (busy)']);
  if (ev.rx !== undefined) e.push(['tx', `UART RX got ${chr(ev.rx)}`]);
  if (ev.rxRead) e.push(['tx', 'RXDATA read: rx_valid cleared']);
  if (ev.ovr) e.push(['haz', 'UART overrun']);
  if (ev.ferr) e.push(['haz', 'UART frame error']);
  if (s.wrote > 0) e.push(['ok', `x${s.wrote} ← ${hex(v.result_w)}`]);
  return e;
}
const RSN = ['ALU result', 'load data (filled in WB)', 'pc+4 (link)', 'immediate', 'CSR read value'];
const IMMN = ['I', 'S', 'B', 'J', 'U'];
const FWD = ['regfile', 'WB result_w', 'MEM ex_result_m', '0'];
const LDN = ['lb', 'lh', 'lw', '?', 'lbu', 'lhu', '?', '?'];
function stageCard(key, s) {
  const k = STAGE_OF_KEY[key]; const inst = s ? instOf(s.tags[k]) : null; const v = s ? s.v : null;
  let how = '', rows = [];
  const r = (n, val) => rows.push([n, val === undefined ? fmtVal(n, v[n]) : val]);
  if (!s) how = {IF:'Puts pc_next (or pc while stalled) on imem_addr; RAM or ROM returns that word one edge later as instr_f. Computes pc+4; PCMux picks the next PC.', ID:'Decodes the instruction, reads rs1/rs2 from the register file and builds the immediate.', EX:'Forwards operands, runs the ALU, resolves branches and jumps, reads and writes CSRs, takes interrupts and ecall traps.', MEM:'Aligns store data and writes RAM or MMIO; sends a load\'s address to RAM, ROM and MMIO, whose answer is registered at the edge.', WB:'Picks the load word (RAM, ROM or MMIO), extends it in load_ext, and writes result_w into rd on the falling edge.'}[key];
  else if (key === 'IF') {
    how = `pc = ${hex(v.pc)}; instr_f ${hex(v.instr_f)} came from ${v.is_rom_f ? 'the boot ROM' : 'RAM'} port A, read at the last edge. imem_addr = ${hex(v.imem_addr)} (${v.stall_f ? 'pc: stall_f holds the fetch, so the same word is read again' : 'pc_next'}). Next PC = ${['pc+4', 'pc_target (taken)', v.take_irq ? 'mtvec (interrupt)' : 'mtvec (ecall)', 'mepc (mret)'][v.pc_src]}.`;
    r('pc'); r('imem_addr'); r('instr_f'); r('is_rom_f'); r('pc_plus4'); r('pc_src'); r('pc_next'); r('stall_f');
  } else if (key === 'ID') {
    const D = s.D, c = D.c;
    if (!s.vD) how = 'Bubble. IF/ID was flushed or is still empty after reset (valid_d = 0).';
    else {
      how = `${D.k === 'illegal' ? 'Illegal instruction. ' : ''}Reads ${D.r1 ? `x${v.rs1_d} = ${hex(v.rd1)}` : 'no rs1'}${D.r2 ? `, x${v.rs2_d} = ${hex(v.rd2)}` : ''}${D.imm ? `; ${IMMN[c.imm_src]}-type immediate ${hex(v.imm_ext)} (${v.imm_ext | 0})` : ''}.`;
      if (s.wrote > 0 && (s.wrote === v.rs1_d && D.r1 || s.wrote === v.rs2_d && D.r2)) how += ` x${s.wrote} is written by WB on the falling edge of this same cycle, so the new value is read.`;
      if (v.lw_stall) how += ` Load-use hazard with the load in EX (rd x${v.rd_e}): this instruction stays in ID one more cycle.`;
    }
    r('instr_d'); r('rs1_d'); r('rs2_d'); r('rd_d'); r('rd1'); r('rd2'); r('imm_ext');
    if (s.vD) rows.push(['ctl', `rw=${c.reg_write} alu=${ALUN[c.alu_op] || c.alu_op} alu_src=${c.alu_src} res=${c.result_src} mw=${c.mem_write} br=${c.branch} j=${c.jump}${c.ecall ? ' ecall' : ''}${c.mret ? ' mret' : ''}`]);
  } else if (key === 'EX') {
    const E = s.E;
    if (!s.vE) how = 'Bubble. The ID/EX control register was cleared by flush_e, so nothing in EX writes anything.';
    else {
      const fa = v.forward_a_e ? ` rs1 forwarded from ${v.forward_a_e === 2 ? 'MEM' : 'WB'}.` : '', fb = v.forward_b_e ? ` rs2 forwarded from ${v.forward_b_e === 2 ? 'MEM' : 'WB'}.` : '';
      const op = `${hex(v.src_a)} ${ALUS[v.alu_op_e] || '?'} ${hex(v.mux_y)} = ${hex(v.alu_result_e)}`;
      switch (E.k) {
        case 'R': case 'I': how = `ALU ${ALUN[v.alu_op_e]}: ${op}.`; break;
        case 'auipc': how = `auipc: pc_e + imm = ${op}.`; break;
        case 'lui': how = `lui: ResultMux picks imm_e = ${hex(v.imm_e)}; the ALU is not used.`; break;
        case 'load': case 'store': how = `Address = rs1 + imm = ${op} (${region(v.alu_result_e)}).${E.k === 'store' ? ` Store data fwd_b_e = ${hex(v.fwd_b_e)}.` : ''}${v.mis ? ' Misaligned: the access will be masked.' : ''}`; break;
        case 'branch': how = `Compare with ${ALUN[v.alu_op_e]}: ${op}, zero = ${v.zero}. ${v.taken ? `Taken → ${hex(v.pc_target)}; the two younger instructions are flushed.` : 'Not taken; fetch continues at pc+4.'}`; break;
        case 'jal': case 'jalr': how = `${E.k}: target = ${E.k === 'jalr' ? 'rs1' : 'pc_e'} ${hex(v.target_base)} + ${hex(v.imm_e)} → ${hex(v.pc_target)}. Link value pc+4 = ${hex(v.pc_plus4_e)} goes to rd.`; break;
        case 'csr': case 'csri': { const a = v.imm_e & 0xfff; how = `CSR ${CSRNAME[a] || hex(a, 3)}: old value ${hex(v.rdata)} → rd. ${v.csr_we ? `Writes with op ${['', 'write', 'set', 'clear'][v.funct3_e & 3]} using ${hex(v.csr_src)}.` : 'No write (rs1/uimm = 0 for set/clear).'}`; break; }
        case 'mret': how = v.take_irq ? 'mret, but an interrupt wins this cycle.' : `mret: PC ← mepc ${hex(v.mepc)}, MIE ← MPIE.`; break;
        case 'ecall': how = v.take_irq ? 'ecall, but an interrupt wins this cycle; the ecall re-runs after mret.' : `ecall: trap to mtvec ${hex(v.mtvec)}. mepc ← ${hex(v.pc_e)} (the ecall itself), mcause ← 0x0000000b, MIE ← 0.`; break;
        case 'wfi': how = 'wfi: control_unit decodes it as a nop; nothing waits.'; break;
        default: how = 'Illegal instruction; it writes nothing and does not trap.';
      }
      how += fa + fb;
      if (v.take_irq) how += ` ${v.irq_cause === 'external' ? 'External' : 'Timer'} interrupt taken: this instruction is cancelled, mepc ← ${hex(v.pc_e)}, mcause ← ${v.irq_cause === 'external' ? '0x8000000b' : '0x80000007'}, PC ← mtvec ${hex(v.mtvec)}.`;
    }
    r('forward_a_e', `${fmtVal('forward_a_e', v.forward_a_e)} ${FWD[v.forward_a_e]}`); r('forward_b_e', `${fmtVal('forward_b_e', v.forward_b_e)} ${FWD[v.forward_b_e]}`);
    r('src_a'); r('mux_y'); r('alu_op_e', `${fmtVal('alu_op_e', v.alu_op_e)} ${ALUN[v.alu_op_e] || ''}`); r('alu_result_e'); r('zero');
    r('pc_target'); r('result_src_e', `${fmtVal('result_src_e', v.result_src_e)} ${s.vE ? RSN[v.result_src_e] || '' : ''}`); r('ex_result_e'); r('take_irq'); r('ecall');
  } else if (key === 'MEM') {
    const M = s.M, a = v.alu_result_m, rg = region(a), d = ioDec(a);
    if (!s.vM) how = 'Bubble or cancelled instruction.';
    else if (M.k === 'load') how = v.mem_read || !s.M.mem ? `Load ${LDN[v.funct3_m]} at ${hex(a)} (${rg}). The address goes to RAM port B, ROM port B and MMIO; the selected word is registered at this edge and comes back in WB.${v.io_re ? (d.dev === 2 && d.reg === 2 ? ' io_re = 1 and this is UART RXDATA, so rx_valid clears at the edge.' : ' io_re = 1 (read strobe; only the UART uses it).') : ''}` : 'Load masked (misaligned or cancelled): mem_read and reg_write are 0.';
    else if (M.k === 'store') how = !v.mem_write ? 'Store masked (misaligned or cancelled by an interrupt).' : !(a >>> 31) && ((a >>> 30) & 1) ? `Store to the boot ROM range ${hex(a)}: is_ram = 0, so ram_we stays 0 and nothing is written.` : `Store ${['sb', 'sh', 'sw'][v.funct3_m & 3]} to ${rg} ${hex(a)}: lanes ${hex(v.wd_out)}, be = ${v.be.toString(2).padStart(4, '0')}.${(a >>> 31) && d.dev === 2 && d.reg === 0 ? (s.io.u.busy ? ' The UART is busy, so this TXDATA write is dropped.' : ' Starts a UART frame.') : ''}`;
    else how = M.wr ? `No memory access. Passes ex_result_m = ${hex(v.ex_result_m)} on to WB.` : 'No memory access and no register write.';
    r('alu_result_m'); r('mem_write'); r('mem_read'); r('be', v.be.toString(2).padStart(4, '0')); r('wd_out'); r('io_rd'); r('ex_result_m'); r('rd_m');
  } else {
    const W = s.W;
    if (!s.vW) how = 'Bubble.';
    else if (W.k === 'load') how = `Load data from ${v.is_io_w ? 'MMIO (io_rd_w)' : v.is_rom_w ? 'the boot ROM (rom_rd)' : 'RAM (ram_rd)'}: word ${hex(v.read_data)} → load_ext (${LDN[v.funct3_w]}, a[1:0] = ${v.addr_lo_w.toString(2).padStart(2, '0')}) → ${hex(v.load_data)}. ${v.reg_write_w && v.rd_w ? `Writes x${v.rd_w} on the falling edge.` : 'Nothing written (masked or rd = x0).'}`;
    else how = v.reg_write_w && v.rd_w ? `Writes x${v.rd_w} ← ${hex(v.result_w)} (${v.result_w | 0}) on the falling edge.` : 'Nothing to write (stores, branches, rd = x0, or masked).';
    r('reg_write_w'); r('rd_w'); r('load_w'); r('read_data'); r('load_data'); r('ex_result_w'); r('result_w');
  }
  const col = inst ? colorOf(inst) : 'var(--rule)';
  return `<div class="stage" style="--sc:${col}"><div class="hd"><span class="nm">${key}</span><span class="in">${inst ? esc(inst.text) : (s ? '—' : '')}</span></div><p class="how">${esc(how)}</p>${s ? `<dl>${rows.map(([n, val]) => `<dt data-go="${esc(n)}">${esc(n)}</dt><dd>${esc(val)}</dd>`).join('')}</dl>` : ''}</div>`;
}
function renderStages() {
  const s = cur(), h = ['IF', 'ID', 'EX', 'MEM', 'WB'].map(k => stageCard(k, s)).join('');
  $('#stages').innerHTML = h;
  if (curTab === 'stg') $('#stgv').innerHTML = h;
}
for (const id of ['#stages', '#stgv']) {
  $(id).addEventListener('click', e => { const d = e.target.closest('[data-go]'); if (d && mainNet(d.dataset.go)) { pin('net', d.dataset.go, {keepTab: id === '#stgv'}); if (id === '#stages') svg.scrollIntoView({block:'nearest', behavior:'smooth'}); } });
  $(id).addEventListener('pointerover', e => { const d = e.target.closest('[data-go]'); if (d && mainNet(d.dataset.go)) hlNet(d.dataset.go); });
  $(id).addEventListener('pointerout', e => { if (e.target.closest('[data-go]')) restorePin(); });
}

const RXST = ['idle', 'start', 'data', 'stop'];
const shown = t => t ? JSON.stringify(t) : '—';
// 7-segment digit from a raw segment byte (bit 0 = a ... bit 6 = g, bit 7 = dp)
function seg7(b) {
  const S = [[2,0,10,2],[12,2,2,10],[12,14,2,10],[2,24,10,2],[0,14,2,10],[0,2,2,10],[2,12,10,2]];
  return `<svg width="18" height="30" viewBox="-1 -1 18 29">${S.map((r, i) => `<rect x="${r[0]}" y="${r[1]}" width="${r[2]}" height="${r[3]}" rx="1" class="${(b >> i) & 1 ? 'on' : 'off'}"/>`).join('')}<circle cx="16" cy="26" r="1.3" class="${b & 128 ? 'on' : 'off'}"/></svg>`;
}
function renderState() {
  const s = cur();
  $('#regs').innerHTML = Array.from({length:32}, (_, i) => {
    const val = s ? s.rf[i] : 0, w = s && s.wrote === i;
    const name = Object.keys(ABI).find(k => ABI[k] === i && k !== 'fp');
    return `<div class="${w ? 'w' : ''}" title="${w ? 'written by WB this cycle: ' + hex(s.v.result_w) : ''}"><span class="rn">x${i}<small> ${name}</small></span><span>${hex(w ? s.v.result_w : val)}</span></div>`;
  }).join('');
  $('#rfnote').textContent = s ? 'after this cycle\'s falling-edge write (highlighted)' : '';
  const c = s ? s.csr : {mie:0, mpie:0, meie:0, mtie:0, mtvec:0, mepc:0, mcause:0};
  const vE = s && s.vE;
  $('#csrs').innerHTML = [['mstatus', `MIE=${c.mie} MPIE=${c.mpie}`], ['mie', `MEIE=${c.meie} MTIE=${c.mtie}`], ['mtvec', hex(c.mtvec)], ['mepc', hex(c.mepc)], ['mcause', hex(c.mcause)], ['mip', `MEIP=${s && s.v.irq && vE ? 1 : 0} MTIP=${s && s.v.mtip && vE ? 1 : 0}`]].map(([a, b]) => `<span>${a}</span><span>${b}</span>`).join('');
  const io = s ? s.io : null;
  if (!io) { $('#mmio').innerHTML = '<span>—</span><span>run a program</span>'; $('#board').innerHTML = ''; return; }
  const u = io.u;
  const digits = [io.hexHi >>> 8 & 255, io.hexHi & 255, io.hexLo >>> 24, io.hexLo >>> 16 & 255, io.hexLo >>> 8 & 255, io.hexLo & 255];
  $('#board').innerHTML = `<span title="HEX5..HEX0">${digits.map(seg7).join('')}</span><span class="leds" title="LEDR9..0 = ODR[9:0]">${Array.from({length:10}, (_, i) => `<i class="${(io.odr >>> (9 - i)) & 1 ? 'on' : ''}"></i>`).join('')}</span>`;
  const b10 = v => v.toString(2).padStart(10, '0');
  $('#mmio').innerHTML = [
    ['IDR', `${hex(io.gin)}  SW=${b10((io.gin >>> 10) & 0x3ff)} KEY1=${(io.gin >>> 20) & 1}`], ['ODR / DIR', `${hex(io.odr)} / ${hex(io.dir)}`],
    ['IMR', hex(io.imr)], ['RTSR / FTSR', `${hex(io.rtsr)} / ${hex(io.ftsr)}`], ['PR', hex(io.pr)],
    ['HEX', `${hex(io.hexHi, 4)}_${hex(io.hexLo).slice(2)}`],
    ['irqc', `pending=${irqPending(io).toString(2).padStart(3, '0')} enable=${io.en.toString(2).padStart(3, '0')} soft=${io.soft} → irq ${irqOf(io)}`],
    ['mtime', `${hex(io.mtHi)}_${hex(io.mtLo).slice(2)}`], ['mtimecmp', `${hex(io.cmpHi)}_${hex(io.cmpLo).slice(2)}`], ['mtip', s.v.mtip],
    ['UART div', u.div], ['STATUS', `${uartStatus(u).toString(2).padStart(4, '0')} (ferr ovr rxv busy)`],
    ['TX', u.busy ? `bit ${u.nbit} of 10, cnt ${u.cnt}, line ${u.shreg & 1}` : 'idle, line 1'], ['TX sent', shown(io.txLog)],
    ['RX', `${RXST[u.rstate]}${u.rstate === 2 ? ' bit ' + u.rbit : ''}, line ${s.v.uart_rx}`], ['RXDATA', u.rxv ? `${hex(u.rxdata, 2)} ${chr(u.rxdata)}` : `${hex(u.rxdata, 2)} (not valid)`], ['RX got', shown(io.rxLog)],
  ].map(([a, b]) => `<span>${a}</span><span>${esc(b)}</span>`).join('');
}
function renderChart() {
  const el = $('#chart');
  if (!SIM) { el.innerHTML = '<p class="help" style="padding:10px">Run a program to fill this chart.</p>'; return; }
  const N = SIM.snaps.length, rows = SIM.insts.slice(0, 120);
  let h = '<table><thead><tr><th class="ins">instruction</th>';
  for (let c = 0; c < N; c++) h += `<th data-c="${c}" class="${c === ci ? 'cur' : ''}">${c}</th>`;
  h += '</tr></thead><tbody>';
  for (const ins of rows) {
    const col = colorOf(ins);
    h += `<tr><th class="ins"><span class="sw" style="background:${col}"></span>${esc(ins.text)}</th>`;
    let prev = null;
    for (let c = 0; c < N; c++) {
      const st = ins.cells[c]; const curc = c === ci ? ' cur' : '';
      if (st) { h += `<td data-c="${c}" class="s${st === prev ? ' stall' : ''}${curc}" style="background:${col}" title="${esc(ins.text)} in ${st === prev ? 'stall, still ' : ''}${{F:'IF', D:'ID', E:'EX', M:'MEM', W:'WB'}[st]}${ins.mis ? ' (misaligned)' : ''}">${st}</td>`; prev = st; }
      else if (ins.kill && c === ins.kill.c + 1) h += `<td data-c="${c}" class="kill${curc}" title="${esc(ins.kill.why)}">×</td>`;
      else h += `<td data-c="${c}" class="${curc.trim()}"></td>`;
    }
    h += '</tr>';
  }
  h += '</tbody></table>';
  el.innerHTML = h;
  const th = el.querySelector('thead th.cur'); if (th) { const r = el.getBoundingClientRect(), t = th.getBoundingClientRect(); if (t.left < r.left + 180 || t.right > r.right) el.scrollLeft += t.left - r.left - 200; }
}
$('#chart').addEventListener('click', e => { const d = e.target.closest('[data-c]'); if (d) setCycle(+d.dataset.c); });

function setCycle(c) {
  if (!SIM) return; ci = Math.max(0, Math.min(SIM.snaps.length - 1, c));
  $('#cyc').value = ci;
  $('#cyclabel').textContent = `cycle ${ci} / ${SIM.snaps.length - 1}`;
  $('#events').innerHTML = events(cur()).map(([k, t]) => `<span class="ev ${k}">${esc(t)}</span>`).join('') || '<span class="ev ok" style="opacity:.6">no hazards</span>';
  applySim(); renderStages(); renderState(); renderChart(); if (curTab === 'insp') renderInsp();
}
$('#cyc').addEventListener('input', e => setCycle(+e.target.value));
$('#first').onclick = () => setCycle(0); $('#last').onclick = () => SIM && setCycle(SIM.snaps.length - 1);
$('#prev').onclick = () => setCycle(ci - 1); $('#next').onclick = () => setCycle(ci + 1);
$('#play').onclick = () => {
  if (timer) { clearInterval(timer); timer = null; $('#play').textContent = '▶ Play'; return; }
  if (!SIM) return; if (ci >= SIM.snaps.length - 1) setCycle(0);
  $('#play').textContent = '❚❚ Pause';
  timer = setInterval(() => { if (ci >= SIM.snaps.length - 1) { $('#play').click(); return; } setCycle(ci + 1); }, 900);
};
document.addEventListener('keydown', e => {
  if (e.target.closest('textarea,input,select') || e.ctrlKey || e.metaKey || e.altKey) { if (e.key === 'Escape') e.target.blur?.(); return; }
  if (e.key === 'ArrowRight') { setCycle(ci + 1); e.preventDefault(); }
  else if (e.key === 'ArrowLeft') { setCycle(ci - 1); e.preventDefault(); }
  else if (e.key === 'f' || e.key === 'F') { setFull(!document.body.classList.contains('full')); e.preventDefault(); }
  else if (e.key === 'Escape') { if (document.body.classList.contains('full')) setFull(false); }
  else if (e.key === '/') { $('#find').focus(); $('#find').select(); e.preventDefault(); }
  else if (e.key === ' ') { $('#play').click(); e.preventDefault(); }
  else if (/^[1-5]$/.test(e.key)) setTab(TABS[+e.key - 1]);
  else if (e.key === '0') $('#zfit').click();
  else if (e.key === '+' || e.key === '=') $('#zin').click();
  else if (e.key === '-') $('#zout').click();
});

/* ===================== PROGRAM ===================== */
$('#sample').innerHTML = Object.keys(SAMPLES).map(k => `<option>${esc(k)}</option>`).join('');
function loadSample(k) {
  const s = SAMPLES[k]; $('#prog').value = s.src; $('#irqat').value = s.irq ?? '';
  $('#org').value = String(s.org || 0); $('#div').value = s.div || 4; $('#rxtext').value = s.rx || ''; $('#rxat').value = s.rxAt ?? 10;
  $('#swin').value = hex(s.sw || 0, 3);
}
$('#sample').addEventListener('change', e => { loadSample(e.target.value); run(); });
function run() {
  if (timer) $('#play').click();
  const org = +$('#org').value >>> 0;
  const r = assemble($('#prog').value, org);
  if (r.errs.length) { $('#err').textContent = r.errs.join('\n'); return; }
  if (!r.words.length) { $('#err').textContent = 'The program is empty. Type at least one instruction.'; return; }
  const num0 = id => $(id).value === '' ? null : +$(id).value;
  const div = Math.min(65535, Math.max(2, num0('#div') ?? 4));
  let sw = 0; try { sw = num($('#swin').value || '0') & 0x3ff; } catch { $('#err').textContent = 'SW must be a number, e.g. 0x2a5 or 0b1010'; return; }
  SIM = simulate(r.words, r.meta, {org, irqAt:num0('#irqat'), div, sw, rx:$('#rxtext').value, rxAt:num0('#rxat') ?? 0});
  $('#err').textContent = '';
  $('#cyc').max = SIM.snaps.length - 1;
  $('#cyclabel').title = SIM.endReason;
  setCycle(Math.min(4, SIM.snaps.length - 1));
}
$('#run').onclick = run;
$('#prog').addEventListener('keydown', e => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { run(); e.preventDefault(); } });
$('#clear').onclick = () => { if (timer) $('#play').click(); SIM = null; ci = 0; $('#cyc').max = 0; $('#cyclabel').textContent = 'no program'; $('#events').innerHTML = ''; applySim(); renderStages(); renderState(); renderChart(); renderInsp(); };
