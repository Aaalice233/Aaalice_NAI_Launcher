import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/alias_parser.dart';

void main() {
  List<String> expandable(String text) => [
    for (final reference in AliasParser.parseExpandable(text))
      reference.rawText,
  ];

  group('parseExpandable', () {
    test('只排除成对的提示词标记，标记里外的单独别名仍会展开', () {
      expect(expandable('<style>\n<画风>, flat color\n</style>, <光照>'), [
        '<画风>',
        '<光照>',
      ]);
    });

    test('同名标记成对之外再单独出现时按别名处理', () {
      expect(expandable('<style>flat</style>, <style>'), ['<style>']);
    });

    test('成对标记前面或中间单独出现的同名别名仍会展开', () {
      expect(expandable('<style>, 1girl, <style>flat</style>'), ['<style>']);
      expect(expandable('<style>a</style>, <style>, <style>b</style>'), [
        '<style>',
      ]);
    });

    test('收尾标记只和离它最近的开头配对', () {
      final references = AliasParser.parseExpandable(
        '<style>outer <style>inner</style>',
      );

      expect(references.map((reference) => reference.start), [0]);
    });

    test('两端大小写或空格不同也算成对', () {
      expect(expandable('<Style>flat</style>'), isEmpty);
      expect(expandable('<style>flat</style >'), isEmpty);
    });

    test('没有对应开头的 </名称> 不算标记', () {
      expect(expandable('</style>, 1girl'), ['</style>']);
    });
  });

  group('refersTo', () {
    test('名称不区分大小写，随机引用里的名称也算', () {
      expect(AliasParser.refersTo('<Style A>, 1girl', {'style a'}), isTrue);
      expect(AliasParser.refersTo('<random:光照,画风>', {'画风'}), isTrue);
    });

    test('与成对标记同名的单独别名仍算引用', () {
      expect(AliasParser.refersTo('<画风>, <画风>flat</画风>', {'画风'}), isTrue);
    });

    test('成对标记、普通文字和空名称都不算引用', () {
      expect(AliasParser.refersTo('<画风>flat</画风>', {'画风'}), isFalse);
      expect(AliasParser.refersTo('画风, 1girl', {'画风'}), isFalse);
      expect(AliasParser.refersTo('<画风>', {''}), isFalse);
    });
  });

  group('replaceReferences', () {
    test('只换指定条目的普通引用，其余原样保留', () {
      expect(
        AliasParser.replaceReferences('{<画风>}, <光照>, <random:画风,光照>, <画风>', {
          '画风',
        }, '<水彩>'),
        '{<水彩>}, <光照>, <random:画风,光照>, <水彩>',
      );
    });

    test('不改动与条目同名的成对标记', () {
      const markup = '<style>flat color</style>';

      expect(AliasParser.replaceReferences(markup, {'style'}, 'x'), markup);
    });
  });
}
