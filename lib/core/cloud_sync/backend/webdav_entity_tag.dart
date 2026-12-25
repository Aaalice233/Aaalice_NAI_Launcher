final _quotedTag = RegExp(r'^"[^"\r\n]*"$');
final _bareTag = RegExp(r'^[^\s"]+$');

/// [value] if it is a strong entity tag, which conditional requests need.
String? strongEntityTag(String? value) {
  final tag = value?.trim();
  return tag != null && _quotedTag.hasMatch(tag) ? tag : null;
}

/// Also accepts a tag without its quotes, as Nutstore sends them in headers and
/// listings alike. Good for comparisons only, because such a server refuses the
/// completed tag in a condition.
String? comparableEntityTag(String? value) {
  final tag = value?.trim();
  return tag != null && _bareTag.hasMatch(tag) && !tag.startsWith('W/')
      ? '"$tag"'
      : strongEntityTag(tag);
}
