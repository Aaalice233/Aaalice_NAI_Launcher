/// 转义 `LIKE ... ESCAPE '\'` 模式里的通配符，使 [text] 按字面匹配。
String escapeLikePattern(String text) =>
    text.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
