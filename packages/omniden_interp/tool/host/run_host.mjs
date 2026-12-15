// Runs a wasm32 object built from a sketch and the host core, and prints
// what the sketch wrote to Serial. Usage: node run_host.mjs sketch.wasm
//
// The object is not linked, so nothing runs the C++ global constructors.
// This script reads their list from the object's "linking" section, adds
// them to the exports, and calls them before setup().
import fs from 'fs';

function leb(buf, pos) {
  let result = 0, shift = 0, b;
  do {
    b = buf[pos++];
    result |= (b & 0x7f) << shift;
    shift += 7;
  } while (b & 0x80);
  return [result >>> 0, pos];
}

function encLeb(v) {
  const out = [];
  do {
    let b = v & 0x7f;
    v >>>= 7;
    if (v) b |= 0x80;
    out.push(b);
  } while (v);
  return out;
}

function sections(buf) {
  const list = [];
  let pos = 8;
  while (pos < buf.length) {
    const id = buf[pos];
    const [size, start] = leb(buf, pos + 1);
    list.push({ id, start: pos, body: start, end: start + size });
    pos = start + size;
  }
  return list;
}

function initFunctions(buf, secs) {
  const result = [];
  for (const s of secs) {
    if (s.id !== 0) continue;
    let [nlen, p] = leb(buf, s.body);
    const name = Buffer.from(buf.slice(p, p + nlen)).toString();
    if (name !== 'linking') continue;
    p += nlen;
    [, p] = leb(buf, p);
    const symbols = [];
    const inits = [];
    while (p < s.end) {
      const type = buf[p++];
      let size;
      [size, p] = leb(buf, p);
      const end = p + size;
      if (type === 8) {
        let count, q = p;
        [count, q] = leb(buf, q);
        for (let k = 0; k < count; k++) {
          const kind = buf[q++];
          let flags;
          [flags, q] = leb(buf, q);
          if (kind === 0 || kind === 2 || kind === 4 || kind === 5) {
            let index;
            [index, q] = leb(buf, q);
            const undefined_ = (flags & 0x10) !== 0;
            const explicit = (flags & 0x40) !== 0;
            if (!undefined_ || explicit) {
              let l;
              [l, q] = leb(buf, q);
              q += l;
            }
            symbols.push({ kind, index });
          } else if (kind === 1) {
            let l;
            [l, q] = leb(buf, q);
            q += l;
            if ((flags & 0x10) === 0) {
              [, q] = leb(buf, q);
              [, q] = leb(buf, q);
              [, q] = leb(buf, q);
            }
            symbols.push({ kind });
          } else if (kind === 3) {
            [, q] = leb(buf, q);
            symbols.push({ kind });
          }
        }
      } else if (type === 6) {
        let count, q = p;
        [count, q] = leb(buf, q);
        for (let k = 0; k < count; k++) {
          let prio, sym;
          [prio, q] = leb(buf, q);
          [sym, q] = leb(buf, q);
          inits.push({ prio, sym });
        }
      }
      p = end;
    }
    inits.sort((a, b) => a.prio - b.prio);
    for (const i of inits) result.push(symbols[i.sym].index);
  }
  return result;
}

function withExports(buf, funcs) {
  if (!funcs.length) return buf;
  const secs = sections(buf);
  const exp = secs.find((s) => s.id === 7);
  let [count, p] = leb(buf, exp.body);
  const entries = Array.from(buf.slice(p, exp.end));
  funcs.forEach((f, k) => {
    const name = Buffer.from(`__ctor_${k}`);
    entries.push(...encLeb(name.length), ...name, 0, ...encLeb(f));
  });
  const body = [...encLeb(count + funcs.length), ...entries];
  const section = [7, ...encLeb(body.length), ...body];
  return Buffer.concat([buf.slice(0, exp.start), Buffer.from(section), buf.slice(exp.end)]);
}

let bytes = fs.readFileSync(process.argv[2]);
const ctors = initFunctions(bytes, sections(bytes));
bytes = withExports(bytes, ctors);
const mod = new WebAssembly.Module(bytes);
const memory = new WebAssembly.Memory({ initial: 64 });
const table = new WebAssembly.Table({ initial: 64, element: 'anyfunc' });
const out = [];
const math = [Math.pow, Math.sin, Math.cos, Math.atan2, Math.exp, Math.log, (a, b) => a % b];
const env = {
  __linear_memory: memory,
  __indirect_function_table: table,
  __stack_pointer: new WebAssembly.Global({ value: 'i32', mutable: true }, 64 * 65536 - 16),
  host_write: (c) => out.push(c & 0xff),
  host_math: (op, a, b) => math[op](a, b),
};
const needed = WebAssembly.Module.imports(mod).filter((i) => !(i.name in env));
if (needed.length) {
  console.error('missing imports: ' + needed.map((i) => i.name).join(', '));
  process.exit(2);
}
const inst = new WebAssembly.Instance(mod, { env });
ctors.forEach((_, k) => inst.exports[`__ctor_${k}`]());
inst.exports.run();
process.stdout.write(Buffer.from(out).toString('latin1'));
