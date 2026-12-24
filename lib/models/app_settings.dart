class AppSettings {
  const AppSettings({
    this.pushupTarget = 20,
    this.fallbackEnabled = true,
    this.fallbackDelaySec = 60,
    this.mathProblems = 5,
    this.voiceEnabled = true,
    this.countAloud = true,
    this.speakHabitsAfterAlarm = true,
    this.alarmVolume = 1.0,
    this.vibrate = true,
    this.briefingEnabled = true,
    this.userName = '',
    this.briefingWeather = true,
    this.briefingCalendar = true,
    this.city = '',
    this.cityLat,
    this.cityLon,
    this.cityLabel = '',
    this.smartWakeDryRun = true,
    this.eveningReminderEnabled = true,
    this.eveningReminderMinutes = 21 * 60,
    this.alarmCheckEnabled = true,
    this.alarmCheckMinutes = 23 * 60,
    this.bedtimeEnabled = true,
    this.sleepMinutes = 8 * 60,
    this.bedtimeLeadMinutes = 30,
    this.weeklyReviewEnabled = true,
    this.weeklyReviewMinutes = 19 * 60,
    this.ttsEngine,
    this.ttsVoiceName,
    this.ttsVoiceLocale,
    this.ttsRate = defaultTtsRate,
    this.ttsPitch = 1.0,
  });

  /// Speech rate TtsService has always used.
  static const double defaultTtsRate = 0.5;

  /// Pushups needed to stop an alarm (1..100).
  final int pushupTarget;

  /// Whether the math-problem escape hatch is offered at all.
  final bool fallbackEnabled;

  /// Seconds of ringing before the escape hatch unlocks.
  final int fallbackDelaySec;

  /// Number of math problems to solve in the escape hatch.
  final int mathProblems;

  /// Master switch for text-to-speech.
  final bool voiceEnabled;

  /// Speak the rep count after each pushup.
  final bool countAloud;

  /// After the alarm is dismissed, read out the remaining habits.
  final bool speakHabitsAfterAlarm;

  /// 0.0..1.0, enforced while the alarm rings.
  final double alarmVolume;
  final bool vibrate;

  /// Speak the morning briefing after the alarm / on demand.
  final bool briefingEnabled;
  final String userName;
  final bool briefingWeather;
  final bool briefingCalendar;

  /// City typed by the user; coordinates and label come from geocoding.
  final String city;
  final double? cityLat;
  final double? cityLon;
  final String cityLabel;

  /// Smart watch only records when it would have woken you; the alarm rings
  /// at the normal time.
  final bool smartWakeDryRun;

  /// Evening nudge, only on days when not every habit is ticked.
  final bool eveningReminderEnabled;

  /// Minutes after midnight for the evening nudge.
  final int eveningReminderMinutes;

  /// Nightly notification that shows the next alarm.
  final bool alarmCheckEnabled;
  final int alarmCheckMinutes;

  /// Notification before the time to be in bed for [sleepMinutes] of sleep.
  final bool bedtimeEnabled;
  final int sleepMinutes;

  /// How long before that time it comes.
  final int bedtimeLeadMinutes;

  /// Sunday notification that opens the weekly review.
  final bool weeklyReviewEnabled;
  final int weeklyReviewMinutes;

  /// Text-to-speech engine package (null = system default).
  final String? ttsEngine;

  /// Chosen voice (null = engine default). Kept even when the voice is
  /// currently not installed, so it recovers once the voice data is back.
  final String? ttsVoiceName;
  final String? ttsVoiceLocale;

  /// Speech rate (flutter_tts scale, 0.5 = normal) and pitch (1.0 = normal).
  final double ttsRate;
  final double ttsPitch;

  bool get hasCity => cityLat != null && cityLon != null;

  AppSettings copyWith({
    int? pushupTarget,
    bool? fallbackEnabled,
    int? fallbackDelaySec,
    int? mathProblems,
    bool? voiceEnabled,
    bool? countAloud,
    bool? speakHabitsAfterAlarm,
    double? alarmVolume,
    bool? vibrate,
    bool? briefingEnabled,
    String? userName,
    bool? briefingWeather,
    bool? briefingCalendar,
    String? city,
    double? cityLat,
    double? cityLon,
    String? cityLabel,
    bool? smartWakeDryRun,
    bool? eveningReminderEnabled,
    int? eveningReminderMinutes,
    bool? alarmCheckEnabled,
    int? alarmCheckMinutes,
    bool? bedtimeEnabled,
    int? sleepMinutes,
    int? bedtimeLeadMinutes,
    bool? weeklyReviewEnabled,
    int? weeklyReviewMinutes,
    String? ttsEngine,
    String? ttsVoiceName,
    String? ttsVoiceLocale,
    double? ttsRate,
    double? ttsPitch,
    bool clearCity = false,
    bool clearTtsEngine = false,
    bool clearTtsVoice = false,
  }) =>
      AppSettings(
        pushupTarget: pushupTarget ?? this.pushupTarget,
        fallbackEnabled: fallbackEnabled ?? this.fallbackEnabled,
        fallbackDelaySec: fallbackDelaySec ?? this.fallbackDelaySec,
        mathProblems: mathProblems ?? this.mathProblems,
        voiceEnabled: voiceEnabled ?? this.voiceEnabled,
        countAloud: countAloud ?? this.countAloud,
        speakHabitsAfterAlarm: speakHabitsAfterAlarm ?? this.speakHabitsAfterAlarm,
        alarmVolume: alarmVolume ?? this.alarmVolume,
        vibrate: vibrate ?? this.vibrate,
        briefingEnabled: briefingEnabled ?? this.briefingEnabled,
        userName: userName ?? this.userName,
        briefingWeather: briefingWeather ?? this.briefingWeather,
        briefingCalendar: briefingCalendar ?? this.briefingCalendar,
        city: clearCity ? '' : (city ?? this.city),
        cityLat: clearCity ? null : (cityLat ?? this.cityLat),
        cityLon: clearCity ? null : (cityLon ?? this.cityLon),
        cityLabel: clearCity ? '' : (cityLabel ?? this.cityLabel),
        smartWakeDryRun: smartWakeDryRun ?? this.smartWakeDryRun,
        eveningReminderEnabled: eveningReminderEnabled ?? this.eveningReminderEnabled,
        eveningReminderMinutes: eveningReminderMinutes ?? this.eveningReminderMinutes,
        alarmCheckEnabled: alarmCheckEnabled ?? this.alarmCheckEnabled,
        alarmCheckMinutes: alarmCheckMinutes ?? this.alarmCheckMinutes,
        bedtimeEnabled: bedtimeEnabled ?? this.bedtimeEnabled,
        sleepMinutes: sleepMinutes ?? this.sleepMinutes,
        bedtimeLeadMinutes: bedtimeLeadMinutes ?? this.bedtimeLeadMinutes,
        weeklyReviewEnabled: weeklyReviewEnabled ?? this.weeklyReviewEnabled,
        weeklyReviewMinutes: weeklyReviewMinutes ?? this.weeklyReviewMinutes,
        ttsEngine: clearTtsEngine ? null : (ttsEngine ?? this.ttsEngine),
        ttsVoiceName: clearTtsVoice ? null : (ttsVoiceName ?? this.ttsVoiceName),
        ttsVoiceLocale:
            clearTtsVoice ? null : (ttsVoiceLocale ?? this.ttsVoiceLocale),
        ttsRate: ttsRate ?? this.ttsRate,
        ttsPitch: ttsPitch ?? this.ttsPitch,
      );

  Map<String, dynamic> toJson() => {
        'pushupTarget': pushupTarget,
        'fallbackEnabled': fallbackEnabled,
        'fallbackDelaySec': fallbackDelaySec,
        'mathProblems': mathProblems,
        'voiceEnabled': voiceEnabled,
        'countAloud': countAloud,
        'speakHabitsAfterAlarm': speakHabitsAfterAlarm,
        'alarmVolume': alarmVolume,
        'vibrate': vibrate,
        'briefingEnabled': briefingEnabled,
        'userName': userName,
        'briefingWeather': briefingWeather,
        'briefingCalendar': briefingCalendar,
        'city': city,
        'cityLat': cityLat,
        'cityLon': cityLon,
        'cityLabel': cityLabel,
        'smartWakeDryRun': smartWakeDryRun,
        'eveningReminderEnabled': eveningReminderEnabled,
        'eveningReminderMinutes': eveningReminderMinutes,
        'alarmCheckEnabled': alarmCheckEnabled,
        'alarmCheckMinutes': alarmCheckMinutes,
        'bedtimeEnabled': bedtimeEnabled,
        'sleepMinutes': sleepMinutes,
        'bedtimeLeadMinutes': bedtimeLeadMinutes,
        'weeklyReviewEnabled': weeklyReviewEnabled,
        'weeklyReviewMinutes': weeklyReviewMinutes,
        'ttsEngine': ttsEngine,
        'ttsVoiceName': ttsVoiceName,
        'ttsVoiceLocale': ttsVoiceLocale,
        'ttsRate': ttsRate,
        'ttsPitch': ttsPitch,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        pushupTarget: j['pushupTarget'] as int? ?? 20,
        fallbackEnabled: j['fallbackEnabled'] as bool? ?? true,
        fallbackDelaySec: j['fallbackDelaySec'] as int? ?? 60,
        mathProblems: j['mathProblems'] as int? ?? 5,
        voiceEnabled: j['voiceEnabled'] as bool? ?? true,
        countAloud: j['countAloud'] as bool? ?? true,
        speakHabitsAfterAlarm: j['speakHabitsAfterAlarm'] as bool? ?? true,
        alarmVolume: (j['alarmVolume'] as num?)?.toDouble() ?? 1.0,
        vibrate: j['vibrate'] as bool? ?? true,
        briefingEnabled: j['briefingEnabled'] as bool? ?? true,
        userName: j['userName'] as String? ?? '',
        briefingWeather: j['briefingWeather'] as bool? ?? true,
        briefingCalendar: j['briefingCalendar'] as bool? ?? true,
        city: j['city'] as String? ?? '',
        cityLat: (j['cityLat'] as num?)?.toDouble(),
        cityLon: (j['cityLon'] as num?)?.toDouble(),
        cityLabel: j['cityLabel'] as String? ?? '',
        smartWakeDryRun: j['smartWakeDryRun'] as bool? ?? true,
        eveningReminderEnabled: j['eveningReminderEnabled'] as bool? ?? true,
        eveningReminderMinutes: j['eveningReminderMinutes'] as int? ?? 21 * 60,
        alarmCheckEnabled: j['alarmCheckEnabled'] as bool? ?? true,
        alarmCheckMinutes: j['alarmCheckMinutes'] as int? ?? 23 * 60,
        bedtimeEnabled: j['bedtimeEnabled'] as bool? ?? true,
        sleepMinutes: j['sleepMinutes'] as int? ?? 8 * 60,
        bedtimeLeadMinutes: j['bedtimeLeadMinutes'] as int? ?? 30,
        weeklyReviewEnabled: j['weeklyReviewEnabled'] as bool? ?? true,
        weeklyReviewMinutes: j['weeklyReviewMinutes'] as int? ?? 19 * 60,
        ttsEngine: j['ttsEngine'] as String?,
        ttsVoiceName: j['ttsVoiceName'] as String?,
        ttsVoiceLocale: j['ttsVoiceLocale'] as String?,
        ttsRate: (j['ttsRate'] as num?)?.toDouble() ?? defaultTtsRate,
        ttsPitch: (j['ttsPitch'] as num?)?.toDouble() ?? 1.0,
      );
}
