@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/crypto/envelope.dart';
import 'package:secrets_portal/crypto/web_envelope.dart';
import 'package:web/web.dart' as web;

/// `tests/cases/envelope.json`, handed over by `scripts/ci_local.sh`: a page
/// cannot read files.
const String _case = String.fromEnvironment('ENVELOPE_CASE');

JSArray<JSString> _usages(List<String> names) =>
    <JSString>[for (final String name in names) name.toJS].toJS;

Uint8List _bytes(JSAny? buffer) =>
    (buffer! as JSArrayBuffer).toDart.asUint8List();

Future<JSObject> _keyPair(web.SubtleCrypto subtle, {int bits = 3072}) async =>
    (await subtle
            .generateKey(
              webAlgorithm(<String, Object>{
                'name': 'RSA-OAEP',
                'modulusLength': bits,
                'publicExponent': Uint8List.fromList(<int>[1, 0, 1]).toJS,
                'hash': 'SHA-256',
              }),
              false,
              _usages(<String>['wrapKey', 'unwrapKey']),
            )
            .toDart)!
        as JSObject;

Future<String> _spki(web.SubtleCrypto subtle, JSObject pair) async =>
    base64Encode(
      _bytes(
        await subtle
            .exportKey(
              'spki',
              pair.getProperty<web.CryptoKey>('publicKey'.toJS),
            )
            .toDart,
      ),
    );

Future<web.CryptoKey> _unwrap(
  web.SubtleCrypto subtle,
  JSObject pair,
  Envelope sealed, {
  bool extractable = false,
}) => subtle
    .unwrapKey(
      'raw',
      base64Decode(sealed.wrappedKey).toJS,
      pair.getProperty<web.CryptoKey>('privateKey'.toJS),
      webAlgorithm(<String, Object>{'name': 'RSA-OAEP'}),
      webAlgorithm(<String, Object>{'name': 'AES-GCM'}),
      extractable,
      _usages(<String>['decrypt']),
    )
    .toDart;

void main() {
  final web.SubtleCrypto subtle = web.window.crypto.subtle;

  test('the shared case gives the same ciphertext', () async {
    final Map<String, Object?> c =
        jsonDecode(utf8.decode(base64Decode(_case))) as Map<String, Object?>;
    final web.CryptoKey key = await subtle
        .importKey(
          'raw',
          base64Decode(c['fake_aes_key_base64']! as String).toJS,
          webAlgorithm(<String, Object>{'name': 'AES-GCM'}),
          false,
          _usages(<String>['encrypt']),
        )
        .toDart;

    final Uint8List encrypted = await encryptAesGcm(
      subtle,
      key: key,
      iv: base64Decode(c['iv']! as String),
      additionalData: utf8.encode(c['context']! as String),
      data: utf8.encode(c['plaintext']! as String),
    );

    expect(base64Encode(encrypted), c['ciphertext']);
  });

  test('the private key opens what was sealed', () async {
    final JSObject pair = await _keyPair(subtle);
    final String publicKey = await _spki(subtle, pair);
    const String context = '{"reason":"Fake change, café"}';

    final Envelope sealed = await sealChange(
      context: context,
      value: 'FAKE-value-é',
      publicKey: publicKey,
    );

    final web.CryptoKey key = await _unwrap(subtle, pair, sealed);
    final Uint8List opened = _bytes(
      await subtle
          .decrypt(
            webAlgorithm(<String, Object>{
              'name': 'AES-GCM',
              'iv': base64Decode(sealed.iv).toJS,
              'additionalData': utf8.encode(context).toJS,
              'tagLength': 128,
            }),
            key,
            base64Decode(sealed.ciphertext).toJS,
          )
          .toDart,
    );
    expect(utf8.decode(opened), 'FAKE-value-é');
    expect(sealed.context, context);
    expect(base64Decode(sealed.wrappedKey), hasLength(384));
    expect(base64Decode(sealed.iv), hasLength(12));
  });

  test('without the browser API there is nothing to send', () async {
    // With a key that would do.
    final String publicKey = await _spki(subtle, await _keyPair(subtle));
    await expectLater(
      sealChange(
        context: '{}',
        value: 'FAKE-value',
        publicKey: publicKey,
        scope: JSObject(),
      ),
      throwsA(isA<CannotEncrypt>()),
    );
  });

  test('only an RSA key of 3072 bits is used', () async {
    final String short = await _spki(
      subtle,
      await _keyPair(subtle, bits: 2048),
    );
    final JSObject curve =
        (await subtle
                .generateKey(
                  webAlgorithm(<String, Object>{
                    'name': 'ECDSA',
                    'namedCurve': 'P-256',
                  }),
                  false,
                  _usages(<String>['sign']),
                )
                .toDart)!
            as JSObject;
    for (final String publicKey in <String>[
      '',
      'not base64',
      base64Encode(utf8.encode('not a key')),
      await _spki(subtle, curve),
      short,
    ]) {
      await expectLater(
        sealChange(context: '{}', value: 'FAKE-value', publicKey: publicKey),
        throwsA(isA<CannotEncrypt>()),
      );
    }
  });

  test('two envelopes share neither the IV nor the AES key', () async {
    final JSObject pair = await _keyPair(subtle);
    final String publicKey = await _spki(subtle, pair);
    final List<String> ivs = <String>[];
    final List<String> keys = <String>[];
    for (int i = 0; i < 2; i++) {
      final Envelope sealed = await sealChange(
        context: '{}',
        value: 'FAKE-value',
        publicKey: publicKey,
      );
      ivs.add(sealed.iv);
      // Extractable only here, to compare the bytes of the keys.
      final web.CryptoKey key = await _unwrap(
        subtle,
        pair,
        sealed,
        extractable: true,
      );
      keys.add(base64Encode(_bytes(await subtle.exportKey('raw', key).toDart)));
    }

    expect(ivs[0], isNot(ivs[1]));
    expect(keys[0], isNot(keys[1]));
  });
}
