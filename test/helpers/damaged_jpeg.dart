import 'dart:typed_data';

/// [jpeg] with an intact head and end, but nonsense for a picture.
Uint8List damagedJpeg(Uint8List jpeg) {
  final damaged = Uint8List.fromList(jpeg);
  final scan = jpegMarker(jpeg, 0xDA);
  final start = scan + 2 + (jpeg[scan + 2] << 8 | jpeg[scan + 3]);
  for (var index = start; index < jpeg.length - 2; index++) {
    damaged[index] = index * 37 % 251;
  }
  return damaged;
}

/// Where the first segment with this [marker] begins.
int jpegMarker(Uint8List jpeg, int marker) {
  var offset = 2;
  while (jpeg[offset + 1] != marker) {
    offset += 2 + (jpeg[offset + 2] << 8 | jpeg[offset + 3]);
  }
  return offset;
}
