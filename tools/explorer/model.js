"use strict";
/* Assembler and cycle model of the wren-rv32 cpu (core + ram + rom + mmio), written to follow the VHDL signal by signal. */

/* ===================== ASSEMBLER ===================== */
const ABI = {zero:0,ra:1,sp:2,gp:3,tp:4,t0:5,t1:6,t2:7,s0:8,fp:8,s1:9};
for (let i = 0; i < 8; i++) ABI['a' + i] = 10 + i;
for (let i = 2; i < 12; i++) ABI['s' + i] = 16 + i;
for (let i = 3; i < 7; i++) ABI['t' + i] = 25 + i;
const CSRN = {mstatus:0x300, mie:0x304, mtvec:0x305, mepc:0x341, mcause:0x342, mip:0x344};
const CSRNAME = Object.fromEntries(Object.entries(CSRN).map(([k, a]) => [a, k]));
const RAM_DEPTH = 8192, ROM_DEPTH = 256, ROM_BASE = 0x40000000;
const ECALL = 0x00000073, WFI = 0x10500073, MRET = 0x30200073;
function reg(t) { t = (t || '').trim().toLowerCase(); const m = /^x(\d+)$/.exec(t); if (m && +m[1] < 32) return +m[1]; if (t in ABI) return ABI[t]; throw `unknown register "${t}"`; }
function num(t, labels) {
  t = (t || '').trim(); if (labels && t in labels) return labels[t];
  const m = /^([-+]?)(0x[0-9a-f_]+|0b[01_]+|\d+)$/i.exec(t);
  if (!m) throw `"${t}" is not a number${labels ? ' or known label' : ''}`;
  const s = m[2].replace(/_/g, '').toLowerCase();
  const v = s.startsWith('0x') ? parseInt(s.slice(2), 16) : s.startsWith('0b') ? parseInt(s.slice(2), 2) : parseInt(s, 10);
  return m[1] === '-' ? -v : v;
}
function csrAddr(t) { t = t.trim().toLowerCase(); if (t in CSRN) return CSRN[t]; const v = num(t); if (v < 0 || v > 0xfff) throw `CSR address ${t} out of range`; return v; }
function memOp(t) { const m = /^(.*)\(\s*([\w]+)\s*\)$/.exec(t.trim()); if (!m) throw `expected offset(reg), got "${t}"`; return [m[1].trim() === '' ? 0 : m[1], reg(m[2])]; }
const fitsI = v => v >= -2048 && v <= 2047;
const encR = (f7, rs2, rs1, f3, rd, op) => ((f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op) >>> 0;
const encI = (imm, rs1, f3, rd, op) => (((imm & 0xfff) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op) >>> 0;
const encS = (imm, rs2, rs1, f3, op) => ((((imm >> 5) & 0x7f) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 0x1f) << 7) | op) >>> 0;
const encB = (imm, rs2, rs1, f3) => ((((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3f) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (((imm >> 1) & 0xf) << 8) | (((imm >> 11) & 1) << 7) | 0x63) >>> 0;
const encJ = (imm, rd) => ((((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3ff) << 21) | (((imm >> 11) & 1) << 20) | (((imm >> 12) & 0xff) << 12) | (rd << 7) | 0x6f) >>> 0;
const encU = (imm, rd, op) => (((imm & 0xfffff) << 12) | (rd << 7) | op) >>> 0;
const RT = {add:[0,0],sub:[0x20,0],sll:[0,1],slt:[0,2],sltu:[0,3],xor:[0,4],srl:[0,5],sra:[0x20,5],or:[0,6],and:[0,7]};
const IA = {addi:0,slti:2,sltiu:3,xori:4,ori:6,andi:7};
const SH = {slli:[0,1],srli:[0,5],srai:[0x20,5]};
const LD = {lb:0,lh:1,lw:2,lbu:4,lhu:5}, STO = {sb:0,sh:1,sw:2}, BR = {beq:0,bne:1,blt:4,bge:5,bltu:6,bgeu:7};
const CS = {csrrw:1,csrrs:2,csrrc:3,csrrwi:5,csrrsi:6,csrrci:7};
// li/la size is fixed in pass 1: a number decides by itself; a label is one word in RAM (addresses < 2 KiB) and two in the ROM
function liSize(ops, org) { try { const v = num(ops[1]); return fitsI(v | 0) ? 1 : 2; } catch { return org ? 2 : 1; } }
function assemble(src, org) {
  const items = [], labels = {}, errs = []; let pc = org;
  src.split('\n').forEach((raw, i) => {
    let line = raw.replace(/(#|\/\/).*$/, '').trim();
    while (true) { const m = /^([A-Za-z_.][\w.]*)\s*:\s*(.*)$/.exec(line); if (!m) break; labels[m[1]] = pc; line = m[2].trim(); }
    if (!line) return;
    const sp = line.search(/\s/); const mn = (sp < 0 ? line : line.slice(0, sp)).toLowerCase();
    const rest = sp < 0 ? '' : line.slice(sp).trim();
    const ops = rest ? rest.split(',').map(s => s.trim()) : [];
    const n = (mn === 'li' || mn === 'la') ? liSize(ops, org) : 1;
    items.push({line:i + 1, text:raw.replace(/(#|\/\/).*$/, '').trim().replace(/^([A-Za-z_.][\w.]*\s*:\s*)+/, ''), mn, ops, pc, n});
    pc = (pc + 4 * n) >>> 0;
  });
  const words = [], meta = [];
  for (const it of items) {
    try {
      const w = encode(it.mn, it.ops, it.pc, labels, it.n);
      if (w.length !== it.n) throw 'internal size mismatch';
      w.forEach((x, k) => { words.push(x); meta.push({text: it.n > 1 ? `${it.text} (${k + 1}/${it.n})` : it.text, line: it.line}); });
    } catch (e) { errs.push(`line ${it.line}: ${e}`); }
  }
  const depth = org ? ROM_DEPTH : RAM_DEPTH;
  if (words.length > depth) errs.push(`${words.length} words do not fit in the ${org ? 'boot ROM' : 'RAM'} (${depth} words)`);
  return {words, meta, errs, labels};
}
function need(ops, k, mn) { if (ops.length !== k) throw `${mn} takes ${k} operand${k > 1 ? 's' : ''}, got ${ops.length}`; }
function encode(mn, o, pc, L, n) {
  const off = t => { const v = (t.trim() in L) ? L[t.trim()] - pc : num(t); return v; };
  if (mn in RT) { need(o, 3, mn); const [f7, f3] = RT[mn]; return [encR(f7, reg(o[2]), reg(o[1]), f3, reg(o[0]), 0x33)]; }
  if (mn in IA) { need(o, 3, mn); const v = num(o[2], L); if (!fitsI(v)) throw `immediate ${v} does not fit in 12 bits`; return [encI(v, reg(o[1]), IA[mn], reg(o[0]), 0x13)]; }
  if (mn in SH) { need(o, 3, mn); const v = num(o[2]); if (v < 0 || v > 31) throw 'shift amount must be 0..31'; const [f7, f3] = SH[mn]; return [encI((f7 << 5) | v, reg(o[1]), f3, reg(o[0]), 0x13)]; }
  if (mn in LD) { need(o, 2, mn); const [im, rs] = memOp(o[1]); const v = num(String(im)); if (!fitsI(v)) throw 'offset out of range'; return [encI(v, rs, LD[mn], reg(o[0]), 0x03)]; }
  if (mn in STO) { need(o, 2, mn); const [im, rs] = memOp(o[1]); const v = num(String(im)); if (!fitsI(v)) throw 'offset out of range'; return [encS(v, reg(o[0]), rs, STO[mn], 0x23)]; }
  if (mn in BR) { need(o, 3, mn); const v = off(o[2]); if (v & 1 || v < -4096 || v > 4094) throw 'branch offset must be even and within ±4 KiB'; return [encB(v, reg(o[1]), reg(o[0]), BR[mn])]; }
  if (mn === 'beqz' || mn === 'bnez') { need(o, 2, mn); const v = off(o[1]); return [encB(v, 0, reg(o[0]), mn === 'beqz' ? 0 : 1)]; }
  if (mn === 'jal') { let rd = 1, t; if (o.length === 1) t = o[0]; else { need(o, 2, mn); rd = reg(o[0]); t = o[1]; } const v = t.trim() === '.' ? 0 : off(t); if (v & 1) throw 'jump offset must be even'; return [encJ(v, rd)]; }
  if (mn === 'j') { need(o, 1, mn); const v = o[0].trim() === '.' ? 0 : off(o[0]); return [encJ(v, 0)]; }
  if (mn === 'jalr') {
    if (o.length === 1) return [encI(0, reg(o[0]), 0, 1, 0x67)];
    if (o.length === 2) { const [im, rs] = memOp(o[1]); return [encI(num(String(im)), rs, 0, reg(o[0]), 0x67)]; }
    need(o, 3, mn); return [encI(num(o[2]), reg(o[1]), 0, reg(o[0]), 0x67)];
  }
  if (mn === 'jr') { need(o, 1, mn); return [encI(0, reg(o[0]), 0, 0, 0x67)]; }
  if (mn === 'ret') return [encI(0, 1, 0, 0, 0x67)];
  if (mn === 'lui' || mn === 'auipc') { need(o, 2, mn); const v = num(o[1]); if (v < -524288 || v > 0xfffff) throw 'upper immediate must fit in 20 bits'; return [encU(v, reg(o[0]), mn === 'lui' ? 0x37 : 0x17)]; }
  if (mn === 'nop') return [encI(0, 0, 0, 0, 0x13)];
  if (mn === 'mv') { need(o, 2, mn); return [encI(0, reg(o[1]), 0, reg(o[0]), 0x13)]; }
  if (mn === 'not') { need(o, 2, mn); return [encI(-1, reg(o[1]), 4, reg(o[0]), 0x13)]; }
  if (mn === 'neg') { need(o, 2, mn); return [encR(0x20, reg(o[1]), 0, 0, reg(o[0]), 0x33)]; }
  if (mn === 'li' || mn === 'la') {
    need(o, 2, mn); const rd = reg(o[0]); const v = num(o[1], L) | 0;
    if (n === 1) { if (!fitsI(v)) throw `value ${v} does not fit in 12 bits`; return [encI(v, 0, 0, rd, 0x13)]; }
    const lo = (v << 20) >> 20, hi = ((v - lo) >>> 12) & 0xfffff; return [encU(hi, rd, 0x37), encI(lo, rd, 0, rd, 0x13)];
  }
  if (mn in CS) { need(o, 3, mn); const a = csrAddr(o[1]); const s = mn.endsWith('i') ? num(o[2]) : reg(o[2]); if (mn.endsWith('i') && (s < 0 || s > 31)) throw 'CSR immediate must be 0..31'; return [encI(a, s, CS[mn], reg(o[0]), 0x73)]; }
  if (mn === 'csrr') { need(o, 2, mn); return [encI(csrAddr(o[1]), 0, 2, reg(o[0]), 0x73)]; }
  const cp = {csrw:1, csrs:2, csrc:3, csrwi:5, csrsi:6, csrci:7};
  if (mn in cp) { need(o, 2, mn); const im = mn.endsWith('i'); const s = im ? num(o[1]) : reg(o[1]); return [encI(csrAddr(o[0]), s, cp[mn], 0, 0x73)]; }
  if (mn === 'mret') return [MRET];
  if (mn === 'ecall') return [ECALL];
  if (mn === 'wfi') return [WFI];
  if (mn === 'ebreak') return [0x00100073];
  if (mn === '.word') { need(o, 1, mn); return [num(o[0]) >>> 0]; }
  throw `unknown instruction "${mn}"`;
}

/* ===================== RTL MODEL ===================== */
function cuDecode(ins) {
  const op = ins & 0x7f, f3 = (ins >>> 12) & 7, f7 = (ins >>> 25) & 0x7f;
  const c = {reg_write:0, alu_op:0, alu_src:0, illegal:0, imm_src:0, branch:0, mem_write:0, result_src:0, mem_access:0, jump:0, jalr:0, alu_src_a:0, csr_we:0, mret:0, ecall:0};
  switch (op) {
    case 0x33: if (f7 === 0) { c.reg_write = 1; c.alu_op = f3; } else if (f7 === 0x20 && (f3 === 0 || f3 === 5)) { c.reg_write = 1; c.alu_op = 8 | f3; } else c.illegal = 1; break;
    case 0x13:
      if ([0,2,3,4,6,7].includes(f3)) { c.alu_op = f3; c.reg_write = 1; c.alu_src = 1; }
      else if (f3 === 1) { if (f7 === 0) { c.alu_op = 1; c.reg_write = 1; c.alu_src = 1; } else c.illegal = 1; }
      else { if (f7 === 0 || f7 === 0x20) { c.reg_write = 1; c.alu_src = 1; c.alu_op = (((ins >>> 30) & 1) << 3) | f3; } else c.illegal = 1; }
      break;
    case 0x63: if (f3 < 2) { c.imm_src = 2; c.branch = 1; c.alu_op = 8; } else if (f3 === 4 || f3 === 5) { c.imm_src = 2; c.branch = 1; c.alu_op = 2; } else if (f3 >= 6) { c.imm_src = 2; c.branch = 1; c.alu_op = 3; } else c.illegal = 1; break;
    case 0x03: if ([0,1,2,4,5].includes(f3)) { c.reg_write = 1; c.alu_src = 1; c.result_src = 1; c.mem_access = 1; } else c.illegal = 1; break;
    case 0x23: if (f3 <= 2) { c.imm_src = 1; c.alu_src = 1; c.mem_write = 1; c.mem_access = 1; } else c.illegal = 1; break;
    case 0x6f: c.imm_src = 3; c.result_src = 2; c.jump = 1; c.reg_write = 1; break;
    case 0x67: if (f3 === 0) { c.jalr = 1; c.jump = 1; c.result_src = 2; c.alu_src = 1; c.reg_write = 1; } else c.illegal = 1; break;
    case 0x37: c.reg_write = 1; c.imm_src = 4; c.result_src = 3; break;
    case 0x17: c.reg_write = 1; c.imm_src = 4; c.alu_src = 1; c.alu_src_a = 1; break;
    case 0x73:
      if ([1,2,3,5,6,7].includes(f3)) { c.reg_write = 1; c.result_src = 4; if ((f3 & 3) === 1 || ((ins >>> 15) & 31) !== 0) c.csr_we = 1; }
      else if (f3 === 0) { const w = ins >>> 0; if (w === MRET) c.mret = 1; else if (w === WFI) {} else if (w === ECALL) c.ecall = 1; else c.illegal = 1; }
      else c.illegal = 1; break;
    default: c.illegal = 1;
  }
  return c;
}
function info(ins) {
  const c = cuDecode(ins), op = ins & 0x7f, f3 = (ins >>> 12) & 7, rd = (ins >>> 7) & 31;
  let k = {0x33:'R',0x13:'I',0x03:'load',0x23:'store',0x63:'branch',0x6f:'jal',0x67:'jalr',0x37:'lui',0x17:'auipc'}[op] || (op === 0x73 ? (f3 === 0 ? ({[MRET]:'mret',[ECALL]:'ecall',[WFI]:'wfi'}[ins >>> 0] || 'illegal') : (f3 & 4 ? 'csri' : 'csr')) : 'illegal');
  if (c.illegal) k = 'illegal';
  return {k, c, r1:['R','I','load','store','branch','jalr','csr'].includes(k), r2:['R','store','branch'].includes(k), wr:!!c.reg_write && rd !== 0,
    imm:['I','load','store','branch','jal','jalr','lui','auipc','csr','csri'].includes(k), alu:['R','I','load','store','branch','auipc'].includes(k), mem:k === 'load' || k === 'store'};
}
function extend(i, src) {
  const s = i >> 31;
  switch (src) {
    case 0: return (i >> 20) >>> 0;
    case 2: return ((s << 12) | (((i >>> 7) & 1) << 11) | (((i >>> 25) & 0x3f) << 5) | (((i >>> 8) & 0xf) << 1)) >>> 0;
    case 1: return (((i >> 25) << 5) | ((i >>> 7) & 0x1f)) >>> 0;
    case 3: return ((s << 20) | (((i >>> 12) & 0xff) << 12) | (((i >>> 20) & 1) << 11) | (((i >>> 21) & 0x3ff) << 1)) >>> 0;
    case 4: return (i & 0xfffff000) >>> 0;
    default: return 0;
  }
}
function disasm(w) {
  const op = w & 0x7f, rd = (w >>> 7) & 31, f3 = (w >>> 12) & 7, rs1 = (w >>> 15) & 31, rs2 = (w >>> 20) & 31, f7 = w >>> 25, iI = w >> 20, x = r => 'x' + r;
  const find = (T, f) => Object.keys(T).find(k => f(T[k]));
  switch (op) {
    case 0x33: { const n = find(RT, t => t[0] === f7 && t[1] === f3); return n ? `${n} ${x(rd)}, ${x(rs1)}, ${x(rs2)}` : null; }
    case 0x13: if (f3 === 1) return `slli ${x(rd)}, ${x(rs1)}, ${rs2}`; if (f3 === 5) return `${f7 ? 'srai' : 'srli'} ${x(rd)}, ${x(rs1)}, ${rs2}`; return `${find(IA, t => t === f3)} ${x(rd)}, ${x(rs1)}, ${iI}`;
    case 0x03: { const n = find(LD, t => t === f3); return n ? `${n} ${x(rd)}, ${iI}(${x(rs1)})` : null; }
    case 0x23: { const n = find(STO, t => t === f3); return n ? `${n} ${x(rs2)}, ${extend(w, 1) | 0}(${x(rs1)})` : null; }
    case 0x63: { const n = find(BR, t => t === f3); return n ? `${n} ${x(rs1)}, ${x(rs2)}, ${extend(w, 2) | 0}` : null; }
    case 0x6f: return (extend(w, 3) | 0) === 0 && rd === 0 ? 'j .' : `jal ${x(rd)}, ${extend(w, 3) | 0}`;
    case 0x67: return `jalr ${x(rd)}, ${iI}(${x(rs1)})`;
    case 0x37: return `lui ${x(rd)}, ${hex(w >>> 12, 5)}`;
    case 0x17: return `auipc ${x(rd)}, ${hex(w >>> 12, 5)}`;
    case 0x73: { const u = w >>> 0; if (u === MRET) return 'mret'; if (u === ECALL) return 'ecall'; if (u === WFI) return 'wfi'; const n = find(CS, t => t === f3), a = w >>> 20; return n ? `${n} ${x(rd)}, ${CSRNAME[a] || hex(a, 3)}, ${f3 & 4 ? rs1 : x(rs1)}` : null; }
  }
  return null;
}
const ALUN = {0:'ADD',8:'SUB',1:'SLL',2:'SLT',3:'SLTU',4:'XOR',5:'SRL',6:'OR',7:'AND',13:'SRA'};
const ALUS = {0:'+',8:'−',1:'<<',2:'<ₛ',3:'<ᵤ',4:'^',5:'>>',6:'|',7:'&',13:'>>>'};
function alu(a, b, op) {
  const sh = b & 31; let r;
  switch (op) { case 0: r = a + b; break; case 8: r = a - b; break; case 1: r = a << sh; break; case 2: r = (a | 0) < (b | 0) ? 1 : 0; break; case 3: r = (a >>> 0) < (b >>> 0) ? 1 : 0; break; case 4: r = a ^ b; break; case 5: r = a >>> sh; break; case 6: r = a | b; break; case 7: r = a & b; break; case 13: r = (a | 0) >> sh; break; default: r = 0; }
  r = r >>> 0; return [r, r === 0 ? 1 : 0];
}
function loadExt(f3, lo, rd) {
  const size = f3 & 3, u = f3 & 4, byte = (rd >>> (8 * lo)) & 0xff, half = (lo & 2) ? (rd >>> 16) : (rd & 0xffff);
  if (size === 0) return (!u && (byte & 0x80)) ? (byte | 0xffffff00) >>> 0 : byte;
  if (size === 1) return (!u && (half & 0x8000)) ? (half | 0xffff0000) >>> 0 : half;
  return rd >>> 0;
}
function storeAlign(size, lo, wd) {
  const out = size === 0 ? ((wd & 0xff) * 0x01010101) >>> 0 : size === 1 ? (((wd & 0xffff) << 16) | (wd & 0xffff)) >>> 0 : size === 2 ? wd >>> 0 : 0;
  const sb = size === 0, sh = size === 1 && !(lo & 1), sw = size === 2 && lo === 0; let be = 0;
  if (sw || (sb && lo === 0) || (sh && !(lo & 2))) be |= 1;
  if (sw || (sb && lo === 1) || (sh && !(lo & 2))) be |= 2;
  if (sw || (sb && lo === 2) || (sh && (lo & 2))) be |= 4;
  if (sw || (sb && lo === 3) || (sh && (lo & 2))) be |= 8;
  return [out, be];
}
/* ---- MMIO devices (mmio.vhd: in_range = addr[30:12] = 0, dev = addr[11:8], reg = addr[7:2]) ---- */
const DEVN = ['gpio', 'hex', 'uart', 'timer', 'irqc'], DEVBLK = ['gpio', 'hexd', 'uart', 'timer', 'irqc'];
const GPIO_REG = {0:'IDR',1:'ODR',2:'DIR',4:'SET',5:'CLR',6:'IMR',7:'RTSR',8:'FTSR',9:'PR'};
const ioDec = a => ({inr: ((a >>> 12) & 0x7ffff) === 0, dev: (a >>> 8) & 15, reg: (a >>> 2) & 63});
function region(a) { if (a >>> 31) { const d = ioDec(a); return d.inr && d.dev < 5 ? `MMIO ${DEVN[d.dev]}${d.dev === 0 && GPIO_REG[d.reg] ? ' ' + GPIO_REG[d.reg] : ''}` : 'MMIO (unmapped)'; } return (a >>> 30) & 1 ? 'boot ROM' : 'RAM'; }
const uartStatus = u => ((u.ferr << 3) | (u.ovr << 2) | (u.rxv << 1) | u.busy) >>> 0;
const gpioIrq = io => ((io.pr & io.imr) >>> 0) !== 0 ? 1 : 0;
const irqPending = io => ((io.soft << 2) | (io.u.rxv << 1) | gpioIrq(io)) & 7;
const irqOf = io => (irqPending(io) & io.en) !== 0 ? 1 : 0;
function ioRead(io, a) {
  const {inr, dev, reg} = ioDec(a); if (!inr) return 0; const u = io.u;
  switch (dev) {
    case 0: return ({0:io.gin, 1:io.odr, 2:io.dir, 6:io.imr, 7:io.rtsr, 8:io.ftsr, 9:io.pr}[reg] ?? 0) >>> 0;
    case 1: return reg === 0 ? io.hexLo : reg === 1 ? io.hexHi : 0;
    case 2: return reg === 1 ? uartStatus(u) : reg === 2 ? u.rxdata : reg === 3 ? u.div : 0;
    case 3: return reg < 4 ? [io.mtLo, io.mtHi, io.cmpLo, io.cmpHi][reg] : 0;
    case 4: return reg === 0 ? irqPending(io) : reg === 1 ? io.en : reg === 2 ? io.soft : 0;
    default: return 0;
  }
}
const mtipOf = io => (io.mtHi > io.cmpHi || (io.mtHi === io.cmpHi && io.mtLo >= io.cmpLo)) ? 1 : 0;
const laneMask = be => ((be & 1 ? 0xff : 0) | (be & 2 ? 0xff00 : 0) | (be & 4 ? 0xff0000 : 0) | (be & 8 ? 0xff000000 : 0)) >>> 0;
// one rising edge of every device; gin is this cycle's gpio_in; returns UART events for the cycle
function ioEdge(io, we, re, a, wd, be, gin, rx) {
  const {inr, dev, reg} = ioDec(a); const sel = d => inr && dev === d; const ev = {};
  const m = laneMask(be), merge = v => ((v & ~m) | (wd & m)) >>> 0;
  // gpio: every next value from the old ones
  const wrG = we && sel(0);
  const gev = ((gin & ~io.prev & io.rtsr) | (~gin & io.prev & io.ftsr)) >>> 0;
  let odr = io.odr, dir = io.dir, imr = io.imr, rtsr = io.rtsr, ftsr = io.ftsr;
  if (wrG) switch (reg) {
    case 1: odr = merge(odr); break; case 2: dir = merge(dir); break;
    case 4: odr = (odr | (wd & m)) >>> 0; break; case 5: odr = (odr & ~(wd & m)) >>> 0; break;
    case 6: imr = merge(imr); break; case 7: rtsr = merge(rtsr); break; case 8: ftsr = merge(ftsr); break;
  }
  const pr = wrG && reg === 9 ? (((io.pr & ~(wd & m)) | gev) >>> 0) : ((io.pr | gev) >>> 0);
  if (gev) ev.gpioEv = gev;
  if (wrG && reg === 9 && (io.pr & wd & m)) ev.prClr = io.pr & wd & m;
  Object.assign(io, {odr, dir, imr, rtsr, ftsr, pr, prev: gin >>> 0, gin: gin >>> 0});
  // hex
  if (we && sel(1) && reg === 0) io.hexLo = merge(io.hexLo);
  if (we && sel(1) && reg === 1) io.hexHi = merge(io.hexHi) & 0xffff;
  // irqc (be(0) only)
  if (we && sel(4) && (be & 1)) { if (reg === 1) io.en = wd & 7; else if (reg === 2) io.soft = wd & 1; }
  // timer
  const wrT = we && sel(3); let lo = io.mtLo, hi = io.mtHi;
  if (wrT && reg === 0) lo = merge(lo); else if (wrT && reg === 1) hi = merge(hi); else { lo = (lo + 1) >>> 0; if (lo === 0) hi = (hi + 1) >>> 0; }
  if (wrT && reg === 2) io.cmpLo = merge(io.cmpLo); else if (wrT && reg === 3) io.cmpHi = merge(io.cmpHi);
  io.mtLo = lo; io.mtHi = hi;
  // uart
  const u = io.u, o = {...u}, wrU = we && sel(2), D1 = (u.div - 1) & 0xffff, H1 = ((u.div >>> 1) - 1) & 0xffff;
  if (wrU && reg === 3) { if (be & 1) o.div = (o.div & 0xff00) | (wd & 0xff); if (be & 2) o.div = (o.div & 0xff) | (wd & 0xff00); }
  if (!u.busy) { if (wrU && reg === 0 && (be & 1)) { o.shreg = 0x200 | ((wd & 0xff) << 1); o.busy = 1; o.cnt = 0; o.nbit = 0; ev.tx = wd & 0xff; io.txLog += String.fromCharCode(wd & 0xff); } else if (wrU && reg === 0) ev.txDrop = 1; }
  else {
    if (wrU && reg === 0) ev.txDrop = 1;
    if (u.cnt === D1) { o.cnt = 0; if (u.nbit === 9) { o.busy = 0; o.shreg = 0x3ff; } else { o.nbit = u.nbit + 1; o.shreg = 0x200 | (u.shreg >>> 1); } }
    else o.cnt = (u.cnt + 1) & 0xffff;
  }
  o.rxm = rx; o.rxs = u.rxm; o.rxprev = u.rxs;
  const rdrx = re && sel(2) && reg === 2;
  if (rdrx) { o.rxv = 0; o.ovr = 0; o.ferr = 0; ev.rxRead = 1; }
  switch (u.rstate) {
    case 0: if (u.rxprev === 1 && u.rxs === 0) { o.rstate = 1; o.rcnt = 0; } break;
    case 1: if (u.rcnt === H1) { o.rcnt = 0; if (u.rxs === 0) { o.rstate = 2; o.rbit = 0; } else o.rstate = 0; } else o.rcnt = (u.rcnt + 1) & 0xffff; break;
    case 2: if (u.rcnt === D1) { o.rcnt = 0; o.rsh = (u.rxs << 7) | (u.rsh >>> 1); if (u.rbit === 7) o.rstate = 3; else o.rbit = u.rbit + 1; } else o.rcnt = (u.rcnt + 1) & 0xffff; break;
    case 3: if (u.rcnt === D1) { o.rcnt = 0; o.rstate = 0;
              if (u.rxs === 1) { if (u.rxv && !rdrx) { o.ovr = 1; ev.ovr = 1; } else { o.rxdata = u.rsh; o.rxv = 1; ev.rx = u.rsh; } } else { o.ferr = 1; ev.ferr = 1; } }
            else o.rcnt = (u.rcnt + 1) & 0xffff; break;
  }
  io.u = o;
  return ev;
}
// host transmitter on uart_rx: start, 8 data LSB first, stop, one idle bit per byte
function hostLine(opt) {
  const P = Math.max(2, opt.div | 0), t0 = opt.rxAt | 0, bytes = [...(opt.rx || '')].map(ch => ch.charCodeAt(0) & 0xff), F = 11 * P;
  return c => { if (!bytes.length || c < t0) return 1; const t = c - t0, k = Math.floor(t / F); if (k >= bytes.length) return 1; const b = Math.floor((t % F) / P); return b === 0 ? 0 : b <= 8 ? (bytes[k] >> (b - 1)) & 1 : 1; };
}
function csrRead(c, addr, irqIn, mtipIn) {
  switch (addr) {
    case 0x300: return (c.mie << 3) | (c.mpie << 7);
    case 0x304: return (c.meie << 11) | (c.mtie << 7);
    case 0x305: return c.mtvec; case 0x341: return c.mepc; case 0x342: return c.mcause;
    case 0x344: return (irqIn << 11) | (mtipIn << 7);
    default: return 0;
  }
}

const STAGES = ['F','D','E','M','W'];
const MAX = 600, KEY_PRESS = 20;
function simulate(words, meta, opt) {
  const org = opt.org >>> 0, irqAt = opt.irqAt;
  const ram = new Uint32Array(RAM_DEPTH), rom = new Uint32Array(ROM_DEPTH);
  words.forEach((w, i) => { if (org === ROM_BASE) rom[i] = w; else ram[i] = w; });
  const ramRead = a => (a >>> 2) < RAM_DEPTH ? ram[a >>> 2] : 0;
  const romRead = a => ((a & 0x3fffffff) >>> 2) < ROM_DEPTH ? rom[(a & 0x3fffffff) >>> 2] : 0; // rom: addr(29:10) = 0
  const fetchQ = a => ({ramA: ramRead(a), romA: romRead(a), isRomF: (a >>> 30) & 1});
  const progIdx = pc => { const d = (pc - org) >>> 0; return (d & 3) === 0 && (d >>> 2) < words.length ? d >>> 2 : -1; };
  const host = hostLine(opt);
  const swv = (opt.sw | 0) & 0x3ff;
  const keyDown = c => irqAt != null && c >= irqAt && c < irqAt + KEY_PRESS;
  const ginAt = c => ((swv << 10) | ((keyDown(c) ? 0 : 1) << 20)) >>> 0;   // GPIO(10:0) & KEY(1) & SW & "0000000000"
  const rf = new Uint32Array(32);
  const csr = {mie:0, mpie:0, meie:0, mtie:0, mtvec:0, mepc:0, mcause:0};
  const io = {gin:ginAt(0), prev:ginAt(0), odr:0, dir:0, imr:0, rtsr:0, ftsr:0, pr:0, hexLo:0, hexHi:0, en:0, soft:0,
    mtLo:0, mtHi:0, cmpLo:0xffffffff, cmpHi:0xffffffff, txLog:'', rxLog:'',
    u:{div:Math.max(1, opt.div | 0) & 0xffff, shreg:0x3ff, cnt:0, nbit:0, busy:0, rxm:1, rxs:1, rxprev:1, rstate:0, rcnt:0, rbit:0, rsh:0, rxdata:0, rxv:0, ovr:0, ferr:0}};
  const zc = () => ({...cuDecode(0), illegal:0, f3:0, valid:0});
  let st = {pc:org, ...fetchQ(org), iD:0, pcD:0, pc4D:0, vD:0, rd1E:0, rd2E:0, pcE:0, pc4E:0, immE:0, rs1E:0, rs2E:0, rdE:0, iE:0, ce:zc(),
    aluM:0, wdM:0, rdM:0, exM:0, rwM:0, mwM:0, mrM:0, f3M:0, rsM:0, iM:0,
    exW:0, loadW:0, f3W:0, aloW:0, ramRdW:0, romRdW:0, ioRdW:0, isIoW:0, isRomW:0, rdW:0, rwW:0, iW:0};
  let tags = {F:null, D:null, E:null, M:null, W:null};
  const insts = [], snaps = []; let haltAt = -1, endReason = '';
  for (let c = 0; c < MAX; c++) {
    const v = {};
    v.pc = st.pc; v.ram_instr = st.ramA; v.rom_instr = st.romA; v.is_rom_f = st.isRomF;
    v.instr_f = st.isRomF ? st.romA : st.ramA; v.pc_plus4 = (st.pc + 4) >>> 0;
    if (tags.F === null) {
      const pi = progIdx(st.pc);
      if (pi >= 0 || v.instr_f !== 0) { tags.F = insts.length; insts.push({id:insts.length, pi, pc:st.pc, text: pi >= 0 ? meta[pi].text : `${disasm(v.instr_f) || '.word ' + hex(v.instr_f)}  @${st.pc.toString(16)}`, cells:{}, kill:null}); }
    }
    // WB
    v.ram_rd = st.ramRdW; v.rom_rd = st.romRdW; v.io_rd_w = st.ioRdW; v.is_io_w = st.isIoW; v.is_rom_w = st.isRomW;
    v.read_data = st.isIoW ? st.ioRdW : st.isRomW ? st.romRdW : st.ramRdW;
    v.funct3_w = st.f3W; v.addr_lo_w = st.aloW; v.load_data = loadExt(st.f3W, st.aloW, v.read_data);
    v.ex_result_w = st.exW; v.load_w = st.loadW; v.result_w = st.loadW ? v.load_data : st.exW;
    v.rd_w = st.rdW; v.reg_write_w = st.rwW;
    // ID
    const iD = st.iD, cd = cuDecode(iD); v.instr_d = iD; v.valid_d = st.vD; v.pc_d = st.pcD; v.pc_plus4_d = st.pc4D;
    v.imm_src = cd.imm_src; v.imm_ext = extend(iD, cd.imm_src);
    const rs1 = (iD >>> 15) & 31, rs2 = (iD >>> 20) & 31, rdD = (iD >>> 7) & 31; v.rs1_d = rs1; v.rs2_d = rs2; v.rd_d = rdD;
    const rdReg = r => (st.rwW && st.rdW === r && r !== 0) ? v.result_w : rf[r];
    v.rd1 = rdReg(rs1); v.rd2 = rdReg(rs2);
    v.ctl_d = st.vD ? `rw=${cd.reg_write} alu=${ALUN[cd.alu_op] || cd.alu_op} src=${cd.alu_src} res=${cd.result_src} mw=${cd.mem_write}` : 'bubble';
    // MEM
    const a = st.aluM; v.alu_result_m = a; v.write_data_m = st.wdM; v.rd_m = st.rdM; v.ex_result_m = st.exM;
    v.reg_write_m = st.rwM; v.mem_write = st.mwM; v.mem_read = st.mrM; v.funct3_m = st.f3M; v.load_m = st.rsM === 1 ? 1 : 0;
    v.io_rd = ioRead(io, a);
    [v.wd_out, v.be] = storeAlign(st.f3M & 3, a & 3, st.wdM);
    const isIo = a >>> 31, isRom = !isIo && ((a >>> 30) & 1);
    v.ram_we = st.mwM && !isIo && !isRom ? 1 : 0; v.io_we = st.mwM && isIo ? 1 : 0; v.io_re = st.mrM && isIo ? 1 : 0;
    v.irq = irqOf(io); v.mtip = mtipOf(io); v.uart_tx = io.u.shreg & 1; v.uart_rx = host(c);
    v.gpio_in = io.gin; v.gpio_out = io.odr; v.gpio_oe = io.dir; v.hex_seg = `${hex(io.hexHi, 4)}_${hex(io.hexLo).slice(2)}`;
    v.key_edge = (io.gin ^ ginAt(c)) & (1 << 20) ? 1 : 0;
    // hazard forward
    const ce = st.ce;
    v.rs1_e = st.rs1E; v.rs2_e = st.rs2E; v.rd_e = st.rdE;
    v.forward_a_e = (st.rwM && st.rdM === st.rs1E && st.rs1E !== 0) ? 2 : (st.rwW && st.rdW === st.rs1E && st.rs1E !== 0) ? 1 : 0;
    v.forward_b_e = (st.rwM && st.rdM === st.rs2E && st.rs2E !== 0) ? 2 : (st.rwW && st.rdW === st.rs2E && st.rs2E !== 0) ? 1 : 0;
    // EX
    v.rd1_e = st.rd1E; v.rd2_e = st.rd2E; v.pc_e = st.pcE; v.pc_plus4_e = st.pc4E; v.imm_e = st.immE;
    const fsel = (s, r) => s === 2 ? st.exM : s === 1 ? v.result_w : s === 0 ? r : 0;
    v.fwd_a_e = fsel(v.forward_a_e, st.rd1E); v.fwd_b_e = fsel(v.forward_b_e, st.rd2E);
    v.src_a = ce.alu_src_a ? st.pcE : v.fwd_a_e; v.mux_y = ce.alu_src ? st.immE : v.fwd_b_e;
    [v.alu_result_e, v.zero] = alu(v.src_a, v.mux_y, ce.alu_op);
    v.target_base = ce.jalr ? v.fwd_a_e : st.pcE; v.target_sum = (v.target_base + st.immE) >>> 0; v.pc_target = (v.target_sum & ~1) >>> 0;
    const caddr = st.immE & 0xfff, irqIn = v.irq && ce.valid ? 1 : 0, mtipIn = v.mtip && ce.valid ? 1 : 0;
    const extR = irqIn && csr.meie, timR = mtipIn && csr.mtie;
    const rv = csrRead(csr, caddr, irqIn, mtipIn); v.rdata = rv;
    v.take_irq = csr.mie && (extR || timR) ? 1 : 0; v.irq_cause = extR ? 'external' : 'timer';
    v.ecall = ce.ecall && ce.valid && !v.take_irq ? 1 : 0;
    v.uimm = st.rs1E; v.csr_src = (ce.f3 & 4) ? st.rs1E : v.fwd_a_e; v.funct3_e = ce.f3;
    const rs = ce.result_src; v.result_src_e = rs;
    v.ex_result_e = rs === 0 ? v.alu_result_e : rs === 2 ? st.pc4E : rs === 3 ? st.immE : rs === 4 ? rv : 0;
    const size = ce.f3 & 3, alo = v.alu_result_e & 3;
    v.mis = ce.mem_access && ((size === 1 && (alo & 1)) || (size === 2 && alo !== 0)) ? 1 : 0;
    const taken = (ce.branch && (((ce.f3 >> 2) & 1) ^ v.zero ^ (ce.f3 & 1))) || ce.jump ? 1 : 0; v.taken = taken;
    v.pc_src = v.take_irq || v.ecall ? 2 : ce.mret ? 3 : taken ? 1 : 0;
    v.csr_we = ce.csr_we && !v.take_irq ? 1 : 0; v.mret = ce.mret && !v.take_irq ? 1 : 0; v.mret_e = ce.mret;
    v.branch_e = ce.branch; v.jump_e = ce.jump; v.alu_op_e = ce.alu_op; v.alu_src_e = ce.alu_src; v.alu_src_a_e = ce.alu_src_a; v.jalr_e = ce.jalr;
    v.load_e = rs === 1 ? 1 : 0; v.ctl_e = ce.valid ? `rw=${ce.reg_write} mw=${ce.mem_write} res=${rs} f3=${ce.f3}` : 'bubble';
    v.mtvec = csr.mtvec; v.mepc = csr.mepc;
    // hazard stall/flush
    const brf = v.pc_src !== 0 ? 1 : 0;
    const lw = v.load_e && (st.rdE === rs1 || st.rdE === rs2) && st.rdE !== 0 && !brf ? 1 : 0;
    v.lw_stall = lw; v.stall_f = lw; v.stall_d = lw; v.flush_d = brf; v.flush_e = brf || lw ? 1 : 0;
    v.pc_next = v.pc_src === 0 ? v.pc_plus4 : v.pc_src === 1 ? v.pc_target : v.pc_src === 2 ? csr.mtvec : csr.mepc;
    v.imem_addr = v.stall_f ? st.pc : v.pc_next;
    const snap = {c, v, tags:{...tags}, rf:Array.from(rf), csr:{...csr}, io:{...io, u:{...io.u}}, D:info(st.iD), E:info(st.iE), M:info(st.iM), W:info(st.iW),
      vD: !!st.vD, vE: !!ce.valid, vM: tags.M !== null, vW: tags.W !== null, wrote: (st.rwW && st.rdW) ? st.rdW : -1};
    snaps.push(snap);
    for (const k of STAGES) if (tags[k] !== null) insts[tags[k]].cells[c] = k;
    // ---- rising clock edge (the regfile write happened on the falling edge before it) ----
    if (st.rwW && st.rdW !== 0) rf[st.rdW] = v.result_w;
    const fq = fetchQ(v.imem_addr);
    const qb = {ramRdW: ramRead(a), romRdW: romRead(a), ioRdW: v.io_rd, isIoW: isIo, isRomW: isRom ? 1 : 0};
    if (v.ram_we && (a >>> 2) < RAM_DEPTH) { const m = laneMask(v.be); ram[a >>> 2] = ((ram[a >>> 2] & ~m) | (v.wd_out & m)) >>> 0; }
    const ev = ioEdge(io, v.io_we, v.io_re, a, v.wd_out, v.be, ginAt(c), v.uart_rx);
    v.uart_ev = ev; if (ev.rx !== undefined) io.rxLog += String.fromCharCode(ev.rx);
    if (v.take_irq) { csr.mepc = (st.pcE & ~3) >>> 0; csr.mcause = extR ? 0x8000000B : 0x80000007; csr.mpie = csr.mie; csr.mie = 0; }
    else if (v.ecall) { csr.mepc = (st.pcE & ~3) >>> 0; csr.mcause = 0x0000000B; csr.mpie = csr.mie; csr.mie = 0; }
    else if (v.mret) { csr.mie = csr.mpie; csr.mpie = 1; }
    else if (v.csr_we) {
      const op = ce.f3 & 3, src = v.csr_src; const nv = (op === 1 ? src : op === 2 ? (rv | src) : op === 3 ? (rv & ~src) : rv) >>> 0;
      if (caddr === 0x300) { csr.mie = (nv >>> 3) & 1; csr.mpie = (nv >>> 7) & 1; }
      else if (caddr === 0x304) { csr.meie = (nv >>> 11) & 1; csr.mtie = (nv >>> 7) & 1; }
      else if (caddr === 0x305) csr.mtvec = (nv & ~3) >>> 0; else if (caddr === 0x341) csr.mepc = (nv & ~3) >>> 0; else if (caddr === 0x342) csr.mcause = nv;
    }
    const n = {...st, ...fq, ...qb};
    n.pc = v.stall_f ? st.pc : v.pc_next;
    if (v.flush_d) { n.iD = 0; n.vD = 0; } else if (!v.stall_d) { n.iD = v.instr_f; n.vD = 1; }
    if (!v.stall_d) { n.pcD = st.pc; n.pc4D = v.pc_plus4; }
    n.rd1E = v.rd1; n.rd2E = v.rd2; n.pcE = st.pcD; n.pc4E = st.pc4D; n.immE = v.imm_ext; n.rs1E = rs1; n.rs2E = rs2; n.rdE = rdD;
    n.ce = v.flush_e ? zc() : {...cd, f3:(iD >>> 12) & 7, valid:st.vD};
    n.iE = v.flush_e ? 0 : iD;
    n.aluM = v.alu_result_e; n.wdM = v.fwd_b_e; n.rdM = st.rdE; n.exM = v.ex_result_e;
    n.rwM = ce.reg_write && !v.mis && !v.take_irq ? 1 : 0; n.mwM = ce.mem_write && !v.mis && !v.take_irq ? 1 : 0;
    n.mrM = rs === 1 && !v.mis && !v.take_irq ? 1 : 0; n.f3M = ce.f3; n.rsM = rs; n.iM = st.iE;
    n.exW = st.exM; n.loadW = v.load_m; n.f3W = st.f3M; n.aloW = a & 3; n.rdW = st.rdM; n.rwW = st.rwM; n.iW = st.iM;
    st = n;
    const kill = (t, why) => { if (t !== null && !insts[t].kill) insts[t].kill = {c, why}; };
    const why = v.take_irq ? 'flushed by interrupt' : v.ecall ? 'flushed by ecall' : 'flushed by redirect';
    const nt = {};
    nt.F = v.stall_f ? tags.F : null;
    if (v.flush_d) kill(tags.F, why);
    nt.D = v.flush_d ? null : v.stall_d ? tags.D : tags.F;
    if (brf) kill(tags.D, why);
    nt.E = v.flush_e ? null : tags.D;
    nt.M = tags.E;
    if (tags.E !== null && v.take_irq) { kill(tags.E, 'cancelled by interrupt (re-runs after mret)'); nt.M = null; }
    else if (tags.E !== null && v.mis) { insts[tags.E].mis = true; }
    nt.W = tags.M;
    tags = nt;
    const quiet = !irqOf(io) && (irqAt == null || c > irqAt + KEY_PRESS + 3);
    if (st.iE === 0x0000006f && haltAt < 0 && quiet) haltAt = c + 4;
    if (haltAt >= 0 && c >= haltAt) { endReason = 'stopped at j . (halt)'; break; }
    if (c > 0 && STAGES.every(k => tags[k] === null) && progIdx(st.pc) < 0 && (st.isRomF ? st.romA : st.ramA) === 0) { endReason = 'pipeline drained'; break; }
    if (c === MAX - 1) endReason = `stopped after ${MAX} cycles`;
  }
  return {snaps, insts, endReason};
}

/* ===================== SAMPLES ===================== */
const SAMPLES = {
 'Forwarding and load-use stall': {src:
`# Data hazards resolved by forwarding, and one load-use stall
addi x1, x0, 5
addi x2, x0, 7
add  x3, x1, x2      # x1 from WB, x2 from MEM
sub  x4, x3, x1      # x3 from MEM, x1 from the register file
sw   x4, 64(x0)      # store data forwarded on path B
lw   x5, 64(x0)      # RAM answers at the end of MEM; data in WB
add  x6, x5, x5      # needs x5 right after the load: 1-cycle stall
xori x7, x6, -1
j    .               # halt`},
 'Branch loop and flushes': {src:
`# A taken branch resolves in EX and flushes two instructions
        addi x5, x0, 3
loop:   addi x5, x5, -1
        addi x2, x2, 10
        bne  x5, x0, loop    # taken twice, then falls through
        jal  ra, sub         # call: link = pc+4
        addi x4, x3, 1
        j    .
sub:    addi x3, x2, 100
        ret                  # jalr x0, 0(ra)`},
 'GPIO, HEX and byte lanes': {sw:0x2a5, src:
`# GPIO ODR drives LEDR, IDR reads SW (field above) and KEY1;
# the hex device takes raw segments, one byte per digit.
li   x1, 0x80000000     # GPIO, device 0
lw   x3, 0(x1)          # IDR: SW at bits 19:10, KEY1 = 1 at bit 20
srli x3, x3, 10
andi x3, x3, 0x3ff
sw   x3, 4(x1)          # ODR = SW: LEDR copy the switches
li   x10, 0x393F5E79    # "C0dE": bytes are HEX3..HEX0
sw   x10, 0x100(x1)     # HEX_LO, device 1
addi x11, x0, 0x76
sw   x11, 0x104(x1)     # HEX_HI: HEX4 = "H"
li   x4, 0x11223384
sw   x4, 128(x0)
lb   x5, 128(x0)        # 0x84 sign-extended
lhu  x7, 130(x0)        # 0x1122
sb   x11, 131(x0)       # one lane, be = 1000
lw   x9, 130(x0)        # misaligned word: masked, x9 stays 0
j    .`},
 'KEY1 interrupt through GPIO and irqc': {irq:40, src:
`# KEY1 (gpio_in[20], active low) is pressed at cycle 40 (field above).
# FTSR catches the falling edge -> PR -> gpio irq -> irqc -> MEIP.
        li    x1, handler
        csrw  mtvec, x1
        li    x5, 0x80000000     # GPIO
        lui   x6, 0x100          # bit 20
        sw    x6, 0x20(x5)       # FTSR: falling edge on KEY1
        sw    x6, 0x18(x5)       # IMR: unmask bit 20
        li    x7, 0x80000400     # irqc
        addi  x2, x0, 1
        sw    x2, 4(x7)          # ENABLE: gpio source
        li    x2, 0x800
        csrw  mie, x2            # MEIE
        csrsi mstatus, 8         # MIE
wait:   beq   x10, x0, wait
        j     .
handler:
        csrr  x8, mcause         # 0x8000000b
        lw    x9, 0(x7)          # irqc PENDING: bit 0 = gpio
        sw    x6, 0x24(x5)       # PR: write 1 to clear bit 20
        addi  x10, x0, 1
        mret`},
 'ecall trap and wfi': {src:
`# ecall traps synchronously: mcause = 11, mepc = the ecall itself.
        li    x1, handler
        csrw  mtvec, x1
        addi  x10, x0, 7
        ecall
        addi  x11, x10, 1        # runs after the handler skips the ecall
        wfi                      # decoded as a nop
        j     .
handler:
        csrr  x7, mcause         # 0x0000000b
        csrr  x8, mepc
        addi  x8, x8, 4          # return past the ecall
        csrw  mepc, x8
        addi  x10, x10, 100
        mret`},
 'Timer interrupt': {src:
`# mtimecmp = 60, enable MTIE + MIE, spin until the handler runs
        li    x1, handler
        csrw  mtvec, x1
        li    x5, 0x80000300     # timer
        addi  x2, x0, 60
        sw    x2, 8(x5)          # mtimecmp low (high is still all ones)
        sw    x0, 12(x5)         # mtimecmp high = 0: compare is now 60
        addi  x2, x0, 0x80
        csrw  mie, x2            # MTIE
        csrsi mstatus, 8         # MIE
wait:   beq   x10, x0, wait
        j     .
handler:
        csrr  x7, mcause         # 0x80000007
        lw    x8, 0(x5)          # mtime low
        addi  x2, x0, -1
        sw    x2, 12(x5)         # mtimecmp high = all ones: mtip drops
        addi  x10, x0, 1
        mret`},
 'UART transmit': {div:4, src:
`# Send "Hi". Divisor 4 (field above): one frame = 40 cycles
        li    x5, 0x80000200     # UART
        addi  x1, x0, 72         # 'H'
        sw    x1, 0(x5)          # TXDATA: start, 8 data, stop
w1:     lw    x2, 4(x5)          # STATUS
        andi  x2, x2, 1          # busy
        bnez  x2, w1
        addi  x1, x0, 105        # 'i'
        sw    x1, 0(x5)
w2:     lw    x2, 4(x5)
        andi  x2, x2, 1
        bnez  x2, w2
        j     .`},
 'UART receive interrupt': {div:4, rx:'A', rxAt:30, src:
`# rx_irq = rx_valid is irqc pending bit 1. The handler reads RXDATA,
# which clears rx_valid and with it the interrupt, and echoes the byte.
        li    x1, handler
        csrw  mtvec, x1
        li    x5, 0x80000200     # UART
        li    x7, 0x80000400     # irqc
        addi  x2, x0, 2
        sw    x2, 4(x7)          # ENABLE: uart rx source
        li    x2, 0x800
        csrw  mie, x2            # MEIE
        csrsi mstatus, 8         # MIE
wait:   beq   x10, x0, wait
        j     .
handler:
        lw    x10, 8(x5)         # RXDATA: rx_valid -> 0, irq drops
        sw    x10, 0(x5)         # TXDATA: echo
        mret`},
 'Boot ROM to RAM': {org:ROM_BASE, src:
`# Runs from the boot ROM (RESET_PC = 0x4000_0000, as on the board).
# Like boot.c it writes a program into RAM and jumps to 0 with jr zero.
        lui   x4, 0x40000        # ROM base
        lw    x6, 0(x4)          # data read from ROM port B: this lui
        li    x1, 0x00100093     # addi x1, x0, 1
        sw    x1, 0(x0)
        li    x1, 0x0000006f     # j .
        sw    x1, 4(x0)
        sw    x1, 8(x4)          # store into the ROM range: dropped
        jr    zero               # fetch switches from ROM to RAM`},
};
