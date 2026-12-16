import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/license/ed25519.dart';
import 'package:shoppilot/core/license/license.dart';

List<int> hex(String s) => [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];

void main() {
  // RFC 8032, section 7.1, test 1 (empty message) and test 2 (one byte).
  const pub1 = 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
  const sig1 = 'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b';
  const pub2 = '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c';
  const sig2 = '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00';

  test('official test vectors verify, and changed data does not', () {
    expect(ed25519Verify(hex(pub1), [], hex(sig1)), isTrue);
    expect(ed25519Verify(hex(pub2), [0x72], hex(sig2)), isTrue);
    expect(ed25519Verify(hex(pub2), [0x73], hex(sig2)), isFalse);
    expect(ed25519Verify(hex(pub1), [], hex(sig2)), isFalse);
    final bad = hex(sig1)..[10] ^= 1;
    expect(ed25519Verify(hex(pub1), [], bad), isFalse);
  });

  // Made by the server's own signing code.
  const key = 'SP1.eyJ2IjoxLCJpZCI6ImxpYy0xIiwiYml6IjoiYml6LTEiLCJwbGFuIjoic3RhbmRhcmQiLCJkZXYiOjIsInVzciI6NSwiYnJuIjoxLCJpYXQiOjF9.sIbbrcHv7wLC9CMbYkIkuTk-WLi4AQNo9BjthsR11XImzGwR-nUvN4dI9hnfEUEKIVQ6eNATduEtxiYzm_6LDA';
  const pub = 'DSoUbz13pbtIUJDwPoUE6-QsKBSaLLGR4qhWQXo8n2g';

  test('a key signed by the server reads back, and tampering is refused', () {
    final c = readLicenseKey(key, publicKey: pub)!;
    expect([c.businessId, c.plan, c.devices, c.users], ['biz-1', 'standard', 2, 5]);
    expect(readLicenseKey(key.replaceFirst('.', '.A'), publicKey: pub), isNull);
    expect(readLicenseKey('${key.substring(0, key.length - 3)}AAA', publicKey: pub), isNull);
    expect(readLicenseKey(key), isNull); // not our key
    expect(readLicenseKey('SP1.abc'), isNull);
  });
}
