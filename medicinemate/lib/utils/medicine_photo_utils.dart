import 'dart:convert';
import 'dart:typed_data';

const maxPhotoBase64Length = 300000;

final Map<String, Uint8List> _decodedPhotoCache = {};

void clearDecodedPhotoCache() => _decodedPhotoCache.clear();

bool isPhotoBase64WithinLimit(String encoded) =>
    encoded.length <= maxPhotoBase64Length;

Uint8List? decodePhotoBase64(String? encoded) {
  if (encoded == null || encoded.isEmpty) return null;

  final cached = _decodedPhotoCache[encoded];
  if (cached != null) return cached;

  try {
    final bytes = base64Decode(encoded);
    if (_decodedPhotoCache.length >= 50) _decodedPhotoCache.clear();
    _decodedPhotoCache[encoded] = bytes;
    return bytes;
  } on FormatException {
    return null;
  }
}
