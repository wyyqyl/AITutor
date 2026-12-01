import 'dart:convert';

import 'package:ai_tutor/features/tasks/data/services/dictation_paper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Dictation PDF ignores punctuation, sizes the grid, and exports every page',
    () async {
      DictationPaper paper(
        List<String> words, {
        int columns = 8,
        int gray = 3,
        PdfPageFormat format = PdfPageFormat.a4,
        DictationGrid grid = DictationGrid.square,
      }) => DictationPaper(
        title: 'Dictation paper',
        words: words,
        columns: columns,
        grayCount: gray,
        format: format,
        grid: grid,
      );

      final words = List.filled(10, '春風');
      final punctuated = paper([...List.filled(10, '春，風！'), '。']);
      expect(punctuated.pageCount, 2);
      expect(paper(words, columns: 15).pageCount, 1);
      expect(paper(['。！']).pageCount, 0);
      expect(await punctuated.renderPage(0), await paper(words).renderPage(0));
      expect(
        await punctuated.renderPage(1),
        isNot(await paper(words, gray: 0).renderPage(1)),
      );

      final pdf = latin1.decode(await punctuated.export());
      expect(pdf, startsWith('%PDF-'));
      expect(pdf, contains('/DCTDecode'));
      expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf), hasLength(2));
      final a5 = paper(
        words,
        format: PdfPageFormat.a5,
        grid: DictationGrid.rice,
      );
      final nine = paper(
        words,
        format: PdfPageFormat.a5,
        grid: DictationGrid.nine,
      );
      expect(await a5.renderPage(0), isNot(await nine.renderPage(0)));
      final smaller = latin1.decode(await a5.export());
      expect(
        smaller,
        matches(r'/MediaBox\s*\[\s*0\s+0\s+419\.\d+\s+595\.\d+\s*\]'),
      );
    },
  );
}
