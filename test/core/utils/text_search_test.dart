import 'package:evasion/core/utils/text_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('names are searched without case nor accents', () {
    expect(foldForSearch('  Noé '), 'noe');
    expect(foldForSearch('ÉLODIE'), 'elodie');
    expect(foldForSearch('Zoë'), 'zoe');
    expect(foldForSearch('François'), 'francois');
    expect(foldForSearch('Chloé-Anaïs'), 'chloe-anais');
  });

  test('a part of the name is enough', () {
    expect(matchesSearch('Noé', 'noe'), isTrue);
    expect(matchesSearch('Léa', 'LE'), isTrue);
    expect(matchesSearch('François', 'cois'), isTrue);
    expect(matchesSearch('Noé', 'lea'), isFalse);
    expect(matchesSearch('Noé', ''), isTrue);
  });

  test('accents do not change the alphabetical order', () {
    final names = ['Hugo', 'zoé', 'Élodie', 'Anaïs', 'emma']
      ..sort(compareNames);

    expect(names, ['Anaïs', 'Élodie', 'emma', 'Hugo', 'zoé']);
  });
}
