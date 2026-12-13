import 'models.dart';

const _maxFieldLength = 40;

const _categoryNouns = <String, String>{
  'top': 'Capo da sopra',
  'bottom': 'Capo da sotto',
  'dress': 'Abito',
  'outerwear': 'Capospalla',
  'shoes': 'Scarpe',
  'accessory': 'Accessorio',
  'bag': 'Borsa',
};

/// Spazi ai bordi tolti, spazi interni ridotti a uno, al massimo 40 caratteri.
String _clean(String v) {
  final t = v.trim().replaceAll(RegExp(r'\s+'), ' ');
  // Si conta per rune, non per unità UTF-16: un emoji non va mai spezzato a metà.
  final runes = t.runes.toList();
  if (runes.length <= _maxFieldLength) return t;
  return String.fromCharCodes(runes.take(_maxFieldLength)).trimRight();
}

String _lowerFirst(String v) => v.isEmpty ? v : v[0].toLowerCase() + v.substring(1);

String _upperFirst(String v) => v.isEmpty ? v : v[0].toUpperCase() + v.substring(1);

/// Descrizione della foto di un capo per TalkBack, costruita solo dai dati del capo (tipo, nome, colori,
/// materiale, fantasia); non usa tag né descrizione libera. Esempio: «Maglione blu: maglione blu e bianco
/// di lana, tinta unita».
String itemPhotoDescription(Item item) {
  final name = _clean(item.name);
  final type = _clean(item.subcategory);
  final head = type.isNotEmpty
      ? type
      : name.isNotEmpty
          ? name
          : (_categoryNouns[item.category] ?? 'Capo');

  final colors = <String>[
    for (final c in item.colors)
      if (_clean(c).isNotEmpty) _clean(c).toLowerCase(),
  ].take(3).toList();
  final colorText = switch (colors.length) {
    0 => '',
    1 => colors[0],
    _ => '${colors.sublist(0, colors.length - 1).join(', ')} e ${colors.last}',
  };

  final material = _clean(item.material);
  final pattern = _clean(item.pattern);
  final text = StringBuffer(_lowerFirst(head));
  if (colorText.isNotEmpty) text.write(' $colorText');
  if (material.isNotEmpty) text.write(' di ${material.toLowerCase()}');
  if (pattern.isNotEmpty) text.write(', ${pattern.toLowerCase()}');
  var body = text.toString();

  // Il nome va davanti solo se dice qualcosa in più del tipo (o del sostantivo che lo sostituisce).
  if (name.isNotEmpty && !head.toLowerCase().contains(name.toLowerCase())) {
    body = '$name: $body';
  }
  return _upperFirst(body);
}
