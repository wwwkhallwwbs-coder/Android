#!/usr/bin/env node
/* اختبار مولّد التفعيل في المتصفح (tools/activation_generator.html) مقابل بايثون.
 *
 * يستخرج نواة التشفير من الصفحة ويشغّلها في Node، ثم يقارن:
 *   - SHA-512 مع مكتبة Node.
 *   - المفتاح العام والتوقيع مع مكتبة cryptography في بايثون (Ed25519 حتمي، فيجب أن يتطابقا بالبايت).
 *   - رمز صدر من الصفحة يقبله tools/activation.py، ورمز صدر من بايثون تقبله الصفحة.
 * التشغيل: node tools/verify_activation_web.js   (يحتاج python3 مع cryptography)
 */
'use strict';

const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const html = fs.readFileSync(path.join(__dirname, 'activation_generator.html'), 'utf8');
const match = html.match(/<script id="mkz-core">([\s\S]*?)<\/script>/);
assert(match, 'لم أجد نواة التشفير في الصفحة');
const MKZ = new Function(match[1] + '\nreturn MKZ;')();

const hex = (b) => Buffer.from(b).toString('hex');
const py = (args, input) => {
  const r = spawnSync('python3', ['-I', path.join(__dirname, 'activation.py'), ...args], { encoding: 'utf8', input });
  return r;
};

/* 1) SHA-512 */
{
  const lengths = [0, 1, 3, 55, 56, 111, 112, 113, 127, 128, 129, 200, 255, 256, 300];
  for (const n of lengths) {
    const data = crypto.randomBytes(n);
    assert.strictEqual(hex(MKZ.sha512(data)), crypto.createHash('sha512').update(data).digest('hex'), `sha512 length ${n}`);
  }
  assert.strictEqual(
    hex(MKZ.sha512(new TextEncoder().encode('abc'))).slice(0, 32),
    'ddaf35a193617abacc417349ae204131',
    'sha512 abc',
  );
}

/* 2) متجه RFC 8032 (الاختبار 1: بذرة صفرية الشكل ورسالة فارغة) */
{
  const seed = Buffer.from('9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60', 'hex');
  const pub = MKZ.publicFromSeed(seed);
  assert.strictEqual(hex(pub), 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a', 'RFC8032 pub');
  const sig = MKZ.sign(seed, new Uint8Array(0));
  assert.strictEqual(
    hex(sig),
    'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b',
    'RFC8032 sig',
  );
  assert(MKZ.verify(pub, new Uint8Array(0), sig), 'RFC8032 verify');
}

/* 3) مقابل بايثون: نفس المفتاح العام ونفس التوقيع بالبايت */
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'mkz-'));
try {
  for (let i = 0; i < 6; i++) {
    const seed = crypto.randomBytes(32);
    const msg = crypto.randomBytes(1 + i * 17);
    const script = [
      'import sys, base64',
      'from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey',
      'from cryptography.hazmat.primitives import serialization',
      'seed = bytes.fromhex(sys.argv[1]); msg = bytes.fromhex(sys.argv[2])',
      'k = Ed25519PrivateKey.from_private_bytes(seed)',
      'pub = k.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)',
      'print(pub.hex()); print(k.sign(msg).hex())',
    ].join('\n');
    const r = spawnSync('python3', ['-I', '-c', script, hex(seed), hex(msg)], { encoding: 'utf8' });
    assert.strictEqual(r.status, 0, r.stderr);
    const [pubHex, sigHex] = r.stdout.trim().split('\n');
    assert.strictEqual(hex(MKZ.publicFromSeed(seed)), pubHex, 'المفتاح العام يطابق بايثون');
    assert.strictEqual(hex(MKZ.sign(seed, msg)), sigHex, 'التوقيع يطابق بايثون');
  }

  /* 4) رمز من الصفحة يقبله tools/activation.py */
  const seed = crypto.randomBytes(32);
  const pubB64 = MKZ.toB64(MKZ.publicFromSeed(seed));
  const device = 'K7QZ2MWD4A';
  for (const role of ['agent', 'owner']) {
    const code = MKZ.makeCode(seed, role, 'k7qz2-mwd4a', '20261202', '20270101');
    assert(code.startsWith('MKZ1-'), code);
    const r = py(['verify', '--code', code, '--device', 'K7QZ2-MWD4A', '--pubkey', pubB64]);
    assert.strictEqual(r.status, 0, r.stderr);
    assert(
      r.stdout.includes(role) && r.stdout.includes(device) && r.stdout.includes('20261202') && r.stdout.includes('20270101'),
      r.stdout,
    );
    const other = py(['verify', '--code', code, '--device', 'K7QZ2MWD4B', '--pubkey', pubB64]);
    assert.notStrictEqual(other.status, 0, 'جهاز آخر يجب أن يُرفض');
  }

  /* 5) رمز من بايثون (بمفتاح PEM مصدّر من الصفحة) تقبله الصفحة */
  const pemPath = path.join(tmp, 'key.pem');
  fs.writeFileSync(pemPath, MKZ.toPem(seed), { mode: 0o600 });
  assert.deepStrictEqual(Array.from(MKZ.parsePrivate(MKZ.toPem(seed))), Array.from(seed), 'PEM يُقرأ');
  assert.deepStrictEqual(Array.from(MKZ.parsePrivate(MKZ.toB64(seed))), Array.from(seed), 'Base64 يُقرأ');
  const pubFromPy = py(['--key', pemPath, 'pubkey']);
  assert.strictEqual(pubFromPy.status, 0, pubFromPy.stderr);
  assert.strictEqual(pubFromPy.stdout.trim(), pubB64, 'بايثون يقرأ PEM الصفحة ويستخرج المفتاح نفسه');
  const signed = py(['--key', pemPath, 'sign', '--device', device, '--role', 'agent', '--issued', '20261202', '--until', '20270201']);
  assert.strictEqual(signed.status, 0, signed.stderr);
  const info = MKZ.verifyCode(MKZ.fromB64(pubB64), signed.stdout.trim(), device);
  assert.deepStrictEqual(info, { role: 'agent', device, issued: '20261202', until: '20270201' });
  // الرمز نفسه من الصفحة مطابق بالبايت لرمز بايثون (التوقيع حتمي)
  assert.strictEqual(MKZ.makeCode(seed, 'agent', device, '20261202', '20270201'), signed.stdout.trim(), 'رمز الصفحة = رمز بايثون');

  /* --days في بايثون = addDays في الصفحة (عبر الأشهر والسنة الكبيسة) */
  for (const [issued, days] of [['20261202', 30], ['20271231', 1], ['20280228', 2], ['20270131', 365], ['20261231', 7]]) {
    const byDays = py(['--key', pemPath, 'sign', '--device', device, '--issued', issued, '--days', String(days)]);
    assert.strictEqual(byDays.status, 0, byDays.stderr);
    assert.strictEqual(
      MKZ.makeCode(seed, 'agent', device, issued, MKZ.addDays(issued, days)),
      byDays.stdout.trim(),
      `addDays ${issued} + ${days}`,
    );
  }

  /* رمز قديم بلا انتهاء (4 حقول) تقبله الصفحة ويرجع until = null */
  const legacy = MKZ.makeCode(seed, 'agent', device, '20261202');
  assert.deepStrictEqual(MKZ.verifyCode(MKZ.fromB64(pubB64), legacy, device), {
    role: 'agent', device, issued: '20261202', until: null,
  });
  assert.strictEqual(py(['verify', '--code', legacy, '--device', device, '--pubkey', pubB64]).status, 0);

  /* تواريخ الانتهاء الخاطئة تُرفض في الصفحة */
  assert.throws(() => MKZ.makeCode(seed, 'agent', device, '20261202', '20261201'), /قبل تاريخ الإصدار/);
  assert.throws(() => MKZ.makeCode(seed, 'agent', device, '20261202', '20270230'), /ليس تاريخاً حقيقياً/);
  assert.throws(() => MKZ.makeCode(seed, 'agent', device, '20261202', '2027-01-01'), /YYYYMMDD/);
  assert.throws(() => MKZ.makeCode(seed, 'agent', device, '20261302', '20270101'), /ليس تاريخاً حقيقياً/);

  /* 6) الرفض */
  const pub = MKZ.fromB64(pubB64);
  const good = MKZ.makeCode(seed, 'agent', device, '20261202', '20270101');
  assert.throws(() => MKZ.verifyCode(pub, good, 'K7QZ2MWD4B'), /جهاز آخر/);
  assert.throws(() => MKZ.verifyCode(MKZ.publicFromSeed(crypto.randomBytes(32)), good, device), /التوقيع/);
  const compact = good.replace(/-/g, '');
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const pos = 30;
  const swapped = compact.slice(0, pos) + (compact[pos] === 'A' ? 'B' : 'A') + compact.slice(pos + 1);
  assert.throws(() => MKZ.verifyCode(pub, swapped, device));
  assert.throws(() => MKZ.verifyCode(pub, 'MKZ1-AAAA', device));
  assert.throws(() => MKZ.normalizeDevice('SHORT'), /10 أحرف/);
  assert.throws(() => MKZ.parsePrivate('not a key'));
  void alphabet;
} finally {
  fs.rmSync(tmp, { recursive: true, force: true });
}

console.log('OK: مولّد التفعيل في المتصفح يطابق بايثون');
