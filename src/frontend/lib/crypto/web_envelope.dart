import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'envelope.dart';

/// Encrypts [value] for the holder of the private half of [publicKey] (SPKI in
/// base64), with a new AES key that never leaves the browser API.
///
/// Throws [CannotEncrypt] when [scope] has no usable browser API.
Future<Envelope> sealChange({
  required String context,
  required String value,
  required String publicKey,
  JSObject? scope,
}) async {
  final web.Crypto? crypto = (scope ?? globalContext).getProperty<web.Crypto?>(
    'crypto'.toJS,
  );
  // Absent on a page that is not served over HTTPS.
  final web.SubtleCrypto? subtle = crypto?.getProperty<web.SubtleCrypto?>(
    'subtle'.toJS,
  );
  if (crypto == null || subtle == null) throw const CannotEncrypt();
  try {
    final web.CryptoKey wrapping = await subtle
        .importKey(
          'spki',
          base64Decode(publicKey).toJS,
          webAlgorithm(<String, Object>{'name': 'RSA-OAEP', 'hash': 'SHA-256'}),
          false,
          <JSString>['wrapKey'.toJS].toJS,
        )
        .toDart;
    final web.CryptoKey key =
        (await subtle
                .generateKey(
                  webAlgorithm(<String, Object>{
                    'name': 'AES-GCM',
                    'length': 256,
                  }),
                  // Extractable only so that it can be wrapped.
                  true,
                  <JSString>['encrypt'.toJS].toJS,
                )
                .toDart)
            as web.CryptoKey;
    final JSUint8Array random = JSUint8Array.withLength(12);
    crypto.getRandomValues(random);
    final Uint8List iv = random.toDart;
    final JSAny? wrapped = await subtle
        .wrapKey(
          'raw',
          key,
          wrapping,
          webAlgorithm(<String, Object>{'name': 'RSA-OAEP'}),
        )
        .toDart;
    final Uint8List wrappedKey = (wrapped! as JSArrayBuffer).toDart
        .asUint8List();
    // The portal's key is RSA 3072: a shorter one is not it.
    if (wrappedKey.length != 384) throw const CannotEncrypt();
    return Envelope(
      context: context,
      wrappedKey: base64Encode(wrappedKey),
      iv: base64Encode(iv),
      ciphertext: base64Encode(
        await encryptAesGcm(
          subtle,
          key: key,
          iv: iv,
          additionalData: utf8.encode(context),
          data: utf8.encode(value),
        ),
      ),
    );
  } on Object {
    // Nothing of the failure is kept: it could carry the value.
    throw const CannotEncrypt();
  }
}

/// AES-256-GCM with the tag of 128 bits at the end.
Future<Uint8List> encryptAesGcm(
  web.SubtleCrypto subtle, {
  required web.CryptoKey key,
  required Uint8List iv,
  required Uint8List additionalData,
  required Uint8List data,
}) async {
  final JSAny? encrypted = await subtle
      .encrypt(
        webAlgorithm(<String, Object>{
          'name': 'AES-GCM',
          'iv': iv.toJS,
          'additionalData': additionalData.toJS,
          'tagLength': 128,
        }),
        key,
        data.toJS,
      )
      .toDart;
  return (encrypted! as JSArrayBuffer).toDart.asUint8List();
}

/// An algorithm of the browser API, which takes a plain object.
JSObject webAlgorithm(Map<String, Object> fields) =>
    fields.jsify()! as JSObject;
