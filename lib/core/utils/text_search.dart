/// Letters with an accent, and the letter they are searched and sorted as.
const Map<String, String> _bases = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'æ': 'ae',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ę': 'e',
  'ė': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ñ': 'n',
  'ń': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'œ': 'oe',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'š': 's',
  'ś': 's',
  'ß': 'ss',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
  'ł': 'l',
};

/// Accents typed apart from their letter, as some keyboards and pastes do:
/// "é" as "e" followed by an accent.
final RegExp _separateAccents = RegExp('[\u0300-\u036f]');

/// [text] as it is searched and sorted: lower case, without accents, and
/// without blanks around it. "  Élodie " becomes "elodie".
String foldForSearch(String text) {
  final buffer = StringBuffer();
  for (final char in text.trim().toLowerCase().split('')) {
    buffer.write(_bases[char] ?? char);
  }
  return buffer.toString().replaceAll(_separateAccents, '');
}

/// Whether [name] contains [query], whatever their case and accents. An
/// empty query matches every name.
bool matchesSearch(String name, String query) =>
    foldForSearch(name).contains(foldForSearch(query));

/// Alphabetical order of names, whatever their case and accents: "Élodie"
/// comes before "Hugo". Names equal once folded keep a fixed order.
int compareNames(String a, String b) {
  final byFolded = foldForSearch(a).compareTo(foldForSearch(b));
  return byFolded != 0 ? byFolded : a.compareTo(b);
}
