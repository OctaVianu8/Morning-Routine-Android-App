/// Pure helpers to label, filter and sort the voices flutter_tts reports on
/// Android (maps with name, locale, quality, latency, network_required,
/// features). The platform does not expose gender, so none is guessed.
class TtsVoice {
  const TtsVoice({
    required this.name,
    required this.locale,
    this.quality = 'unknown',
    this.networkRequired = false,
    this.notInstalled = false,
  });

  final String name;

  /// Language tag as reported by the platform (what setVoice expects).
  final String locale;
  final String quality;
  final bool networkRequired;

  /// The voice data is listed but not downloaded yet.
  final bool notInstalled;

  /// Returns null for maps without a usable name/locale.
  static TtsVoice? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name']?.toString() ?? '';
    final locale = raw['locale']?.toString() ?? '';
    if (name.isEmpty || locale.isEmpty) return null;
    final features = (raw['features']?.toString() ?? '').split('\t');
    return TtsVoice(
      name: name,
      locale: locale,
      quality: raw['quality']?.toString() ?? 'unknown',
      networkRequired: raw['network_required']?.toString() == '1' ||
          name.toLowerCase().endsWith('-network'),
      notInstalled: features.contains('notInstalled'),
    );
  }

  String get normalizedLocale => normalizeLocale(locale);
  String get label => voiceLabel(name, locale);

  /// Offline voices are preferred: the alarm may ring without network.
  bool get offline => !networkRequired;
}

String normalizeLocale(String l) => l.replaceAll('_', '-');

bool isEnglish(String locale) {
  final l = normalizeLocale(locale).toLowerCase();
  return l == 'en' || l.startsWith('en-');
}

const _localeNames = {
  'en-US': 'US English',
  'en-GB': 'British English',
  'en-AU': 'Australian English',
  'en-IN': 'Indian English',
  'en-CA': 'Canadian English',
  'en-IE': 'Irish English',
  'en-ZA': 'South African English',
  'en-NZ': 'New Zealand English',
  'en-NG': 'Nigerian English',
  'en-SG': 'Singapore English',
};

String localeName(String locale) {
  final n = normalizeLocale(locale);
  final known = _localeNames[n] ??
      _localeNames.entries
          .where((e) => e.key.toLowerCase() == n.toLowerCase())
          .map((e) => e.value)
          .firstOrNull;
  if (known != null) return known;
  final parts = n.split('-');
  if (parts.length > 1) return 'English (${parts.sublist(1).join('-').toUpperCase()})';
  return 'English';
}

/// "en-us-x-iom-local" -> "US English · iom";
/// "en-US-SMTf00" -> "US English · SMTf00".
String voiceLabel(String name, String locale) {
  var id = name.trim();
  final google = RegExp(r'^[a-zA-Z]{2,3}[-_][a-zA-Z0-9]{2,4}-x-([a-zA-Z0-9]+)',
          caseSensitive: false)
      .firstMatch(id);
  if (google != null) {
    id = google.group(1)!;
  } else {
    final n = normalizeLocale(locale);
    final prefix = RegExp('^${RegExp.escape(n)}[-_]?', caseSensitive: false);
    id = id.replaceFirst(prefix, '');
    id = id.replaceFirst(RegExp(r'[-_](local|network)$', caseSensitive: false), '');
    id = id.replaceAll('_', ' ').trim();
  }
  final base = localeName(locale);
  return id.isEmpty ? base : '$base · $id';
}

int _qualityRank(String q) => switch (q) {
      'very high' => 5,
      'high' => 4,
      'normal' => 3,
      'low' => 2,
      'very low' => 1,
      _ => 0,
    };

/// Locale group order: en-US, en-GB, then alphabetical.
int _localeOrder(String l) => switch (l.toLowerCase()) {
      'en-us' => 0,
      'en-gb' => 1,
      _ => 2,
    };

class VoiceGroup {
  const VoiceGroup(this.locale, this.voices);
  final String locale;
  final List<TtsVoice> voices;
  String get title => localeName(locale);
}

/// English voices only, grouped by locale (en-US first). Within a group:
/// installed offline voices first, then higher quality, then by name.
List<VoiceGroup> groupEnglishVoices(Iterable<Object?> raw) {
  final seen = <String>{};
  final byLocale = <String, List<TtsVoice>>{};
  for (final r in raw) {
    final v = TtsVoice.fromMap(r);
    if (v == null || !isEnglish(v.locale)) continue;
    if (!seen.add('${v.name}|${v.locale}')) continue;
    byLocale.putIfAbsent(v.normalizedLocale, () => []).add(v);
  }
  int cmp(TtsVoice a, TtsVoice b) {
    final o = (a.networkRequired ? 1 : 0).compareTo(b.networkRequired ? 1 : 0);
    if (o != 0) return o;
    final i = (a.notInstalled ? 1 : 0).compareTo(b.notInstalled ? 1 : 0);
    if (i != 0) return i;
    final q = _qualityRank(b.quality).compareTo(_qualityRank(a.quality));
    if (q != 0) return q;
    return a.name.compareTo(b.name);
  }

  final keys = byLocale.keys.toList()
    ..sort((a, b) {
      final o = _localeOrder(a).compareTo(_localeOrder(b));
      return o != 0 ? o : a.compareTo(b);
    });
  return [
    for (final k in keys) VoiceGroup(k, byLocale[k]!..sort(cmp)),
  ];
}

/// Friendly names for well-known engine packages.
String engineLabel(String pkg) => switch (pkg) {
      'com.google.android.tts' => 'Speech Services by Google',
      'com.samsung.SMT' => 'Samsung text-to-speech',
      _ => pkg,
    };
