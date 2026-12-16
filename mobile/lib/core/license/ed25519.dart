import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Checks an Ed25519 signature (RFC 8032) without any plug-in, so a licence can
/// be verified with no connection. Only verifies: there is no secret in here.
final _p = (BigInt.one << 255) - BigInt.from(19);
final _l = (BigInt.one << 252) + BigInt.parse('27742317777372353535851937790883648493');
final _d = (BigInt.from(-121665) * _inv(BigInt.from(121666))) % _p;
final _sqrtM1 = BigInt.two.modPow((_p - BigInt.one) ~/ BigInt.from(4), _p);

BigInt _inv(BigInt a) => a.modPow(_p - BigInt.two, _p);

class _Point {
  final BigInt x, y, z, t;
  const _Point(this.x, this.y, this.z, this.t);

  static final zero = _Point(BigInt.zero, BigInt.one, BigInt.one, BigInt.zero);

  _Point operator +(_Point o) {
    final a = ((y - x) * (o.y - o.x)) % _p;
    final b = ((y + x) * (o.y + o.x)) % _p;
    final c = (t * BigInt.two * _d * o.t) % _p;
    final d = (z * BigInt.two * o.z) % _p;
    final e = b - a, f = d - c, g = d + c, h = b + a;
    return _Point((e * f) % _p, (g * h) % _p, (f * g) % _p, (e * h) % _p);
  }

  _Point times(BigInt k) {
    var result = _Point.zero;
    var addend = this;
    while (k > BigInt.zero) {
      if (k.isOdd) result = result + addend;
      addend = addend + addend;
      k >>= 1;
    }
    return result;
  }

  bool same(_Point o) => (x * o.z - o.x * z) % _p == BigInt.zero && (y * o.z - o.y * z) % _p == BigInt.zero;
}

BigInt _fromLittle(List<int> bytes) {
  var n = BigInt.zero;
  for (var i = bytes.length - 1; i >= 0; i--) {
    n = (n << 8) | BigInt.from(bytes[i]);
  }
  return n;
}

_Point? _decode(List<int> bytes) {
  if (bytes.length != 32) return null;
  final raw = _fromLittle(bytes);
  final sign = (raw >> 255).toInt();
  final y = raw & ((BigInt.one << 255) - BigInt.one);
  if (y >= _p) return null;
  final y2 = (y * y) % _p;
  final x2 = ((y2 - BigInt.one) * _inv(_d * y2 + BigInt.one)) % _p;
  var x = x2.modPow((_p + BigInt.from(3)) ~/ BigInt.from(8), _p);
  if ((x * x - x2) % _p != BigInt.zero) x = (x * _sqrtM1) % _p;
  if ((x * x - x2) % _p != BigInt.zero) return null;
  if (x == BigInt.zero && sign == 1) return null;
  if (x.isOdd != (sign == 1)) x = _p - x;
  return _Point(x, y, BigInt.one, (x * y) % _p);
}

final _base = _decode(_littleBytes((BigInt.from(4) * _inv(BigInt.from(5))) % _p))!;

List<int> _littleBytes(BigInt n) => [for (var i = 0; i < 32; i++) ((n >> (8 * i)) & BigInt.from(255)).toInt()];

/// True when [signature] (64 bytes) is [publicKey]'s signature of [message].
bool ed25519Verify(List<int> publicKey, List<int> message, List<int> signature) {
  if (publicKey.length != 32 || signature.length != 64) return false;
  final a = _decode(publicKey);
  final r = _decode(signature.sublist(0, 32));
  if (a == null || r == null) return false;
  final s = _fromLittle(signature.sublist(32));
  if (s >= _l) return false;
  final digest = sha512.convert(Uint8List.fromList([...signature.sublist(0, 32), ...publicKey, ...message])).bytes;
  final h = _fromLittle(digest) % _l;
  return _base.times(s).same(r + a.times(h));
}
