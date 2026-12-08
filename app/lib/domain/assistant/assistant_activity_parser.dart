import '../models/provenance.dart';
import '../ports/safe_action_port.dart';
import 'assistant_models.dart';

/// Intent classification extracted by deterministic natural-language parsing.
enum ParsedIntentKind {
  activityPlanForecast,
  batteryStretchGoal,
  batteryLongevityQuery,
  batteryStatusQuery,
  recentTrendQuery,
  nextChargeForecast,
  planStarterPrompt,
  whatIfCompare,
  safeRecommendations,
  navigateRoute,
  updatePreference,
  openSettingsHandoff,
  historySummary,
  exportOrClearConfirmation,
  chatPrivacyInfo,
  stopBackgroundAppsQuestion,
  unsupportedDestructive,
  unknownOrAmbiguous,
}

class ParsedUserRequest {
  const ParsedUserRequest({
    required this.intentKind,
    this.items = const [],
    this.reserveSocPct,
    this.reserveOutOfRangeRaw,
    this.userReportedSocPct,
    this.networkAssumption,
    this.brightnessAssumption,
    this.videoQualityNote,
    this.thermalAssumption,
    this.horizonMin,
    this.isChargingMentioned = false,
    this.impossibleDurationReason,
    this.targetRoute,
    this.targetSettings,
    this.preferenceKey,
    this.preferenceValue,
    this.whatIfChangeCode,
    this.saveRequested = false,
  });

  final ParsedIntentKind intentKind;
  final List<ParsedActivityItem> items;
  final int? reserveSocPct;
  final int? reserveOutOfRangeRaw;
  final int? userReportedSocPct;
  final NetworkSignalTier? networkAssumption;
  final BrightnessTier? brightnessAssumption;
  final String? videoQualityNote;
  final ThermalAssumption? thermalAssumption;
  final int? horizonMin;
  final bool isChargingMentioned;
  final String? impossibleDurationReason;
  final AssistantAllowedRoute? targetRoute;
  final SettingsTarget? targetSettings;
  final AssistantPreferenceKey? preferenceKey;
  final Object? preferenceValue;
  final String? whatIfChangeCode;
  final bool saveRequested;
}

/// Pure deterministic rule-based parser mapping user prompts into typed
/// generic [ActivityArchetype] segments and supported intent targets.
///
/// Brand labels (e.g., "YouTube", "Maps") remain strictly user-entered labels,
/// never measured hardware or per-app energy data.
abstract final class AssistantActivityParser {
  static const Map<String, ActivityArchetype> _appAndTaskLexicon = {
    // Video streaming
    'video streaming': ActivityArchetype.streamingVideo,
    'youtube': ActivityArchetype.streamingVideo,
    'yt': ActivityArchetype.streamingVideo,
    'netflix': ActivityArchetype.streamingVideo,
    'prime video': ActivityArchetype.streamingVideo,
    'prime': ActivityArchetype.streamingVideo,
    'jiohotstar': ActivityArchetype.streamingVideo,
    'hotstar': ActivityArchetype.streamingVideo,
    'disney+': ActivityArchetype.streamingVideo,
    'disney': ActivityArchetype.streamingVideo,
    'twitch': ActivityArchetype.streamingVideo,
    'streaming': ActivityArchetype.streamingVideo,
    'stream': ActivityArchetype.streamingVideo,
    'stream video': ActivityArchetype.streamingVideo,
    'watch video': ActivityArchetype.streamingVideo,
    'watching video': ActivityArchetype.streamingVideo,
    'movie': ActivityArchetype.streamingVideo,
    'movies': ActivityArchetype.streamingVideo,
    'video': ActivityArchetype.streamingVideo,

    // Navigation
    'google maps': ActivityArchetype.navigation,
    'google map': ActivityArchetype.navigation,
    'apple maps': ActivityArchetype.navigation,
    'maps': ActivityArchetype.navigation,
    'waze': ActivityArchetype.navigation,
    'navigation': ActivityArchetype.navigation,
    'nav': ActivityArchetype.navigation,
    'gps': ActivityArchetype.navigation,
    'directions': ActivityArchetype.navigation,
    'commuting': ActivityArchetype.navigation,
    'commute': ActivityArchetype.navigation,
    'drive': ActivityArchetype.navigation,

    // Video call
    'whatsapp video call': ActivityArchetype.videoCall,
    'video call': ActivityArchetype.videoCall,
    'videocall': ActivityArchetype.videoCall,
    'zoom': ActivityArchetype.videoCall,
    'google meet': ActivityArchetype.videoCall,
    'meet': ActivityArchetype.videoCall,
    'teams': ActivityArchetype.videoCall,
    'facetime': ActivityArchetype.videoCall,
    'whatsapp video': ActivityArchetype.videoCall,
    'video meeting': ActivityArchetype.videoCall,
    'discord call': ActivityArchetype.videoCall,

    // Social / browsing / general active mobile use
    'use my mobile': ActivityArchetype.socialFeed,
    'use mobile': ActivityArchetype.socialFeed,
    'mobile use': ActivityArchetype.socialFeed,
    'use my phone': ActivityArchetype.socialFeed,
    'use phone': ActivityArchetype.socialFeed,
    'phone use': ActivityArchetype.socialFeed,
    'normal use': ActivityArchetype.socialFeed,
    'regular use': ActivityArchetype.socialFeed,
    'general use': ActivityArchetype.socialFeed,
    'mixed use': ActivityArchetype.socialFeed,
    'everyday use': ActivityArchetype.socialFeed,
    'daily use': ActivityArchetype.socialFeed,
    'smartphone': ActivityArchetype.socialFeed,
    'mobile': ActivityArchetype.socialFeed,
    'phone': ActivityArchetype.socialFeed,
    'instagram': ActivityArchetype.socialFeed,
    'insta': ActivityArchetype.socialFeed,
    'tiktok': ActivityArchetype.socialFeed,
    'reels': ActivityArchetype.socialFeed,
    'shorts': ActivityArchetype.socialFeed,
    'twitter': ActivityArchetype.socialFeed,
    'reddit': ActivityArchetype.socialFeed,
    'facebook': ActivityArchetype.socialFeed,
    'whatsapp': ActivityArchetype.socialFeed,
    'telegram': ActivityArchetype.socialFeed,
    'chrome': ActivityArchetype.socialFeed,
    'browser': ActivityArchetype.socialFeed,
    'browsing': ActivityArchetype.socialFeed,
    'scrolling': ActivityArchetype.socialFeed,
    'reading': ActivityArchetype.socialFeed,
    'studying': ActivityArchetype.socialFeed,
    'study': ActivityArchetype.socialFeed,
    'emails': ActivityArchetype.socialFeed,
    'email': ActivityArchetype.socialFeed,
    'social': ActivityArchetype.socialFeed,
    'social feed': ActivityArchetype.socialFeed,
    'chatting': ActivityArchetype.socialFeed,
    'messaging': ActivityArchetype.socialFeed,

    // Camera
    'camera': ActivityArchetype.camera,
    '4k recording': ActivityArchetype.camera,
    '4k video': ActivityArchetype.camera,
    'filming': ActivityArchetype.camera,
    'recording': ActivityArchetype.camera,
    'photos': ActivityArchetype.camera,
    'photo': ActivityArchetype.camera,

    // Audio / voice call
    'listening to music': ActivityArchetype.audio,
    'spotify': ActivityArchetype.audio,
    'apple music': ActivityArchetype.audio,
    'yt music': ActivityArchetype.audio,
    'music': ActivityArchetype.audio,
    'podcast': ActivityArchetype.audio,
    'podcasts': ActivityArchetype.audio,
    'audiobook': ActivityArchetype.audio,
    'audio': ActivityArchetype.audio,
    'voice call': ActivityArchetype.audio,
    'phone call': ActivityArchetype.audio,
    'calls': ActivityArchetype.audio,
    'call': ActivityArchetype.audio,

    // Heavy gaming
    'pubg': ActivityArchetype.game,
    'bgmi': ActivityArchetype.game,
    'genshin': ActivityArchetype.game,
    'codm': ActivityArchetype.game,
    'cod': ActivityArchetype.game,
    'free fire': ActivityArchetype.game,
    'fortnite': ActivityArchetype.game,
    'minecraft': ActivityArchetype.game,
    'gaming': ActivityArchetype.game,
    'game': ActivityArchetype.game,
    'games': ActivityArchetype.game,

    // Standby
    'background standby': ActivityArchetype.standby,
    'screen off': ActivityArchetype.standby,
    'standby': ActivityArchetype.standby,
    'idle': ActivityArchetype.standby,
    'sleep': ActivityArchetype.standby,
    'pocket': ActivityArchetype.standby,
  };

  static const Map<String, int> _wordNumbers = {
    'half': 30,
    'one': 1,
    'a': 1,
    'an': 1,
    'couple': 2,
    'few': 2,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'fifteen': 15,
    'twenty': 20,
    'thirty': 30,
    'forty': 40,
    'forty-five': 45,
    'fifty': 50,
    'sixty': 60,
    'ninety': 90,
  };

  static ParsedUserRequest parse(String rawInput) {
    final text = rawInput.trim();
    if (text.isEmpty) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.unknownOrAmbiguous,
      );
    }
    final normalized = _normalizeNaturalPhrasing(text);
    final lower = normalized.toLowerCase();

    // Reject dangerous / impossible action asks right at the boundary.
    if (lower.contains('force stop') ||
        lower.contains('force-stop') ||
        lower.contains('kill app') ||
        lower.contains('kill other app') ||
        lower.contains('kill background') ||
        lower.contains('stop unwanted apps') ||
        lower.contains('stop other apps') ||
        lower.contains('stop background apps') ||
        lower.contains('close other apps') ||
        lower.contains('close background apps') ||
        lower.contains('clean apps') ||
        lower.contains('clear ram')) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.stopBackgroundAppsQuestion,
      );
    }

    if (lower.contains('sql') ||
        lower.contains('drop table') ||
        lower.contains('shell command') ||
        lower.contains('adb ') ||
        lower.contains('grant permission') ||
        lower.contains('http://') ||
        lower.contains('https://')) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.unsupportedDestructive,
      );
    }

    // Export or clear-all requests require explicit user confirmation on History/Settings,
    // never silent execution from chat.
    if (lower.contains('wipe all') ||
        lower.contains('delete all data') ||
        lower.contains('clear all data') ||
        lower.contains('clear data') ||
        lower.contains('export data') ||
        lower.contains('export history') ||
        lower.contains('export json') ||
        lower.contains('export csv')) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.exportOrClearConfirmation,
        targetRoute: AssistantAllowedRoute.history,
      );
    }

    if (lower.contains('ephemeral') ||
        lower.contains('do not save chat') ||
        lower.contains('chat history')) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.chatPrivacyInfo,
      );
    }

    // Longevity query without a concrete duration ("How long will my battery last?").
    final totalMentionedDur = _extractDurationMinutes(lower);
    if (_matchesAny(lower, [
          'how long will my battery last',
          'how long will battery last',
          'how long does my battery last',
          'how long will my phone last',
          'how long can my battery last',
          'how much battery time',
          'how much time left',
          'how many hours left',
          'how long can i use my',
        ]) &&
        totalMentionedDur == null) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.batteryLongevityQuery,
      );
    }

    // Battery stretch / longevity goal WITH target duration
    // (e.g., "Is there a way I can use my present battery for six hours?",
    // "How can I make my mobile last 6 hours?").
    final isStretchAsk = _matchesAny(lower, [
      'is there a way',
      'any way i can',
      'any way to',
      'how can i make',
      'how do i make',
      'how to make my',
      'how can i stretch',
      'stretch my battery',
      'stretch my present battery',
      'stretch battery',
      'make my battery last',
      'make my present battery last',
      'make my phone last',
      'make my mobile last',
      'use my present battery for',
      'use my current battery for',
    ]);
    if (isStretchAsk) {
      final impossibleStretch = _detectImpossibleDuration(lower);
      final stretchReserve = _extractReserve(lower);
      final stretchNet = _extractNetworkTier(lower);
      final stretchBright = _extractBrightnessTier(lower);
      final stretchQuality = _extractVideoQuality(lower);
      final stretchTherm = _extractThermalAssumption(lower);
      if (impossibleStretch != null || totalMentionedDur != null) {
        final optionalItems = _parseSegments(
          normalized,
          defaultNet: stretchNet,
          defaultBright: stretchBright,
          defaultThermal: stretchTherm,
          qualityNote: stretchQuality,
        );
        return ParsedUserRequest(
          intentKind: ParsedIntentKind.batteryStretchGoal,
          items: optionalItems,
          horizonMin: totalMentionedDur,
          reserveSocPct: stretchReserve.$1,
          reserveOutOfRangeRaw: stretchReserve.$2,
          userReportedSocPct: _extractUserReportedSoc(lower),
          networkAssumption: stretchNet,
          brightnessAssumption: stretchBright,
          videoQualityNote: stretchQuality,
          thermalAssumption: stretchTherm,
          impossibleDurationReason: impossibleStretch,
        );
      }
    }

    // Read-only state / trend / history queries.
    if (_matchesAny(lower, [
          'what is my battery',
          'what is using battery',
          'what is using my battery',
          'using battery',
          'current battery',
          'battery status',
          'battery level',
          'live battery',
          'battery temperature',
        ]) &&
        !lower.contains('for ') &&
        !lower.contains('min') &&
        !lower.contains('hour')) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.batteryStatusQuery,
      );
    }

    if (_matchesAny(lower, [
      'will i make it',
      'make it to my next charge',
      'until next charge',
    ])) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.nextChargeForecast,
      );
    }

    if (_matchesAny(lower, [
      'plan these activities',
      'help me plan',
      'build a plan',
    ])) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.planStarterPrompt,
      );
    }

    if (_matchesAny(lower, [
      'recent drain',
      'battery trend',
      'drain rate',
      'how fast is my battery draining',
    ])) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.recentTrendQuery,
      );
    }

    if (_matchesAny(lower, [
      'history summary',
      'past forecasts',
      'forecast accuracy',
      'how many runs',
      'read history',
    ])) {
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.historySummary,
      );
    }

    // What-If & Safe policy recommendations.
    if (_matchesAny(lower, [
          'recommend',
          'recommendations',
          'what can i do',
          'how can i save battery',
          'how to stay above',
          'save battery',
          'ways to extend',
          'optimize',
        ]) &&
        !_looksLikeMultiActivityPlan(lower)) {
      if (lower.contains('brightness') ||
          lower.contains('1080p') ||
          lower.contains('4k') ||
          lower.contains('offline') ||
          lower.contains('wi-fi') ||
          lower.contains('wifi') ||
          lower.contains('what if') ||
          lower.contains('what-if')) {
        return ParsedUserRequest(
          intentKind: ParsedIntentKind.whatIfCompare,
          whatIfChangeCode: _extractWhatIfCode(lower),
        );
      }
      return const ParsedUserRequest(
        intentKind: ParsedIntentKind.safeRecommendations,
      );
    }

    if (_matchesAny(lower, ['what if', 'what-if', 'compare'])) {
      return ParsedUserRequest(
        intentKind: ParsedIntentKind.whatIfCompare,
        whatIfChangeCode: _extractWhatIfCode(lower),
      );
    }

    // OS Settings handoff intents (never silently mutates OS settings).
    if (_matchesAny(lower, [
      'open android settings',
      'open battery saver',
      'android battery saver',
      'system battery saver',
      'turn on battery saver',
      'enable battery saver',
      'display settings',
      'brightness settings',
      'location settings',
      'wifi settings',
      'wi-fi settings',
      'app battery usage',
      'battery optimization settings',
    ])) {
      return ParsedUserRequest(
        intentKind: ParsedIntentKind.openSettingsHandoff,
        targetSettings: _extractSettingsTarget(lower),
      );
    }

    // Preference updates via existing Settings / Alerts services.
    final prefHit = _extractPreferenceUpdate(lower);
    if (prefHit != null) {
      return ParsedUserRequest(
        intentKind: ParsedIntentKind.updatePreference,
        preferenceKey: prefHit.$1,
        preferenceValue: prefHit.$2,
      );
    }

    // Route navigation.
    if (_matchesAny(lower, [
      'open today',
      'go to today',
      'open plan',
      'go to plan',
      'open improve',
      'go to improve',
      'open history',
      'go to history',
      'open settings',
      'go to settings',
    ])) {
      return ParsedUserRequest(
        intentKind: ParsedIntentKind.navigateRoute,
        targetRoute: _extractRoute(lower),
      );
    }

    // Activity plan / forecast intent extraction.
    final reserveInfo = _extractReserve(lower);
    final reportedSoc = _extractUserReportedSoc(lower);
    final netTier = _extractNetworkTier(lower);
    final brightTier = _extractBrightnessTier(lower);
    final qualityNote = _extractVideoQuality(lower);
    final thermTier = _extractThermalAssumption(lower);
    final nextChargeHorizon = _extractNextChargeHorizonMinutes(lower);
    final chargingMentioned = _matchesAny(lower, [
      'while charging',
      'on charger',
      'plugged in',
      'while plugged',
    ]);
    final saveRequested = _matchesAny(lower, [
      'save this plan',
      'save the plan',
      'save plan',
      'save forecast',
    ]);

    final impossibleCheck = _detectImpossibleDuration(lower);
    if (impossibleCheck != null) {
      return ParsedUserRequest(
        intentKind: ParsedIntentKind.activityPlanForecast,
        reserveSocPct: reserveInfo.$1,
        reserveOutOfRangeRaw: reserveInfo.$2,
        userReportedSocPct: reportedSoc,
        networkAssumption: netTier,
        brightnessAssumption: brightTier,
        videoQualityNote: qualityNote,
        thermalAssumption: thermTier,
        horizonMin: nextChargeHorizon,
        isChargingMentioned: chargingMentioned,
        impossibleDurationReason: impossibleCheck,
        saveRequested: saveRequested,
      );
    }

    final parsedItems = _parseSegments(
      normalized,
      defaultNet: netTier,
      defaultBright: brightTier,
      defaultThermal: thermTier,
      qualityNote: qualityNote,
    );

    if (parsedItems.isNotEmpty ||
        reserveInfo.$1 != null ||
        reserveInfo.$2 != null ||
        chargingMentioned) {
      return ParsedUserRequest(
        intentKind: ParsedIntentKind.activityPlanForecast,
        items: parsedItems,
        reserveSocPct: reserveInfo.$1,
        reserveOutOfRangeRaw: reserveInfo.$2,
        userReportedSocPct: reportedSoc,
        networkAssumption: netTier,
        brightnessAssumption: brightTier,
        videoQualityNote: qualityNote,
        thermalAssumption: thermTier,
        horizonMin: nextChargeHorizon,
        isChargingMentioned: chargingMentioned,
        saveRequested: saveRequested,
      );
    }

    return const ParsedUserRequest(
      intentKind: ParsedIntentKind.unknownOrAmbiguous,
    );
  }

  static List<ParsedActivityItem> _parseSegments(
    String rawText, {
    required NetworkSignalTier? defaultNet,
    required BrightnessTier? defaultBright,
    required ThermalAssumption? defaultThermal,
    required String? qualityNote,
  }) {
    // Strip trailing reserve/horizon/condition clauses before splitting segments.
    String body = rawText.replaceAll(
      RegExp(
        r'(?:;|,|\band\b)?\s*(?:keep|stay|leave|reserve)\s+(?:at\s+least\s+|above\s+|over\s+|>=?\s*)?\d+\s*%.*$',
        caseSensitive: false,
      ),
      '',
    );
    body = body.replaceAll(
      RegExp(
        r'(?:;|,|\band\b)?\s*(?:until\s+)?(?:next\s+charge|charger|charging)\s+in\s+[^,;.!?]+',
        caseSensitive: false,
      ),
      '',
    );
    body = body.replaceAll(
      RegExp(
        r'\b(?:with\s+(?:the\s+)?(?:battery|charge)\s+(?:that\s+)?i\s+have(?:\s+presently|\s+right\s+now|\s+currently)?|with\s+my\s+(?:present|current)\s+battery|on\s+my\s+(?:present|current)\s+battery|from\s+my\s+(?:present|current)\s+battery|with\s+what\s+i\s+have(?:\s+left|\s+presently|\s+right\s+now)?|presently|currently|right\s+now)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    body = body.replaceAll(
      RegExp(
        r'^(?:will i have enough battery (?:to|for)\s+|do i have enough (?:battery|charge) (?:to|for)\s+|would i be able to\s+|can i\s+|could i\s+|will i be able to\s+|if i\s+|how can i\s+|watch\s+|run\s+|plan\s+)',
        caseSensitive: false,
      ),
      '',
    );

    final chunks = body
        .split(
          RegExp(
            r'\s*(?:[.,;!?]+|(?:\band\s+then\b)|(?:\bthen\b)|(?:\band\b))\s*',
            caseSensitive: false,
          ),
        )
        .map(
          (c) => c
              .replaceAll(
                RegExp(
                  r'^(?:will i have enough battery (?:to|for)\s+|do i have enough (?:battery|charge) (?:to|for)\s+|can i\s+|could i\s+|will i be able to\s+|will i\s+|would i\s+|if i\s+|i want to\s+|i plan to\s+|watch\s+|run\s+|open\s+|play\s+|plan\s+)',
                  caseSensitive: false,
                ),
                '',
              )
              .trim(),
        )
        .where((c) => c.isNotEmpty)
        .toList();

    final List<ParsedActivityItem> results = [];
    for (final chunk in chunks) {
      final chunkLower = chunk.toLowerCase();
      // Ignore standalone network / brightness / question filler fragments.
      if (_isFillerFragment(chunkLower)) continue;

      final dur = _extractDurationMinutes(chunkLower);
      final matched = _matchLexicon(chunkLower);
      final chunkNet = _extractNetworkTier(chunkLower) ?? defaultNet;
      final chunkBright = _extractBrightnessTier(chunkLower) ?? defaultBright;
      final chunkTherm =
          _extractThermalAssumption(chunkLower) ?? defaultThermal;

      if (matched != null) {
        final CameraTier? camOverride = _cameraTierFor(
          matched.$2,
          qualityNote: _extractVideoQuality(chunkLower) ?? qualityNote,
        );
        results.add(
          ParsedActivityItem(
            userLabel: matched.$1,
            archetype: matched.$2,
            durationMin: dur,
            networkSignalTier: chunkNet,
            brightnessTier: chunkBright,
            cameraTier: camOverride,
            thermalAssumption: chunkTherm,
            needsDurationClarification: dur == null,
          ),
        );
      } else {
        // Check if chunk contains an explicit activity + duration like "Figma for 1 hour"
        // or "MysteryApp for 40 min" -> mark unknown archetype for clarification!
        final unknownAppMatch = RegExp(
          r'^(?:use\s+|open\s+|run\s+|play\s+|on\s+)?([a-z0-9][a-z0-9\s\-]{1,28}?)\s+for\s+',
          caseSensitive: false,
        ).firstMatch(chunkLower);
        if (unknownAppMatch != null || dur != null) {
          final label =
              (unknownAppMatch?.group(1) ??
                      chunkLower.replaceAll(
                        RegExp(r'\b(for|about|around|another)\b.*$'),
                        '',
                      ))
                  .trim();
          if (label.isNotEmpty && !_isNonActivitySubject(label)) {
            results.add(
              ParsedActivityItem(
                userLabel: _titleCase(label),
                archetype: null,
                durationMin: dur,
                networkSignalTier: chunkNet,
                brightnessTier: chunkBright,
                thermalAssumption: chunkTherm,
                needsArchetypeClarification: true,
                needsDurationClarification: dur == null,
              ),
            );
          }
        } else {
          // Ambiguous phrasing like "video call later" without time.
          final maybeImplicit = _matchPartialArchetypeHint(chunkLower);
          if (maybeImplicit != null) {
            results.add(
              ParsedActivityItem(
                userLabel: maybeImplicit.$1,
                archetype: maybeImplicit.$2,
                durationMin: null,
                networkSignalTier: chunkNet,
                brightnessTier: chunkBright,
                thermalAssumption: chunkTherm,
                needsDurationClarification: true,
              ),
            );
          }
        }
      }
    }
    return results;
  }

  static (String, ActivityArchetype)? _matchLexicon(String chunkLower) {
    final keys = _appAndTaskLexicon.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final key in keys) {
      final escaped = RegExp.escape(key);
      if (RegExp('(^|\\b)$escaped(\\b|\$)').hasMatch(chunkLower)) {
        return (_titleCase(key), _appAndTaskLexicon[key]!);
      }
    }
    return null;
  }

  static (String, ActivityArchetype)? _matchPartialArchetypeHint(
    String chunkLower,
  ) {
    if (chunkLower.contains('youtube') || chunkLower.contains('video')) {
      return ('Video streaming', ActivityArchetype.streamingVideo);
    }
    if (chunkLower.contains('maps') || chunkLower.contains('navigate')) {
      return ('Maps / Navigation', ActivityArchetype.navigation);
    }
    return null;
  }

  static int? _extractDurationMinutes(String textLower) {
    if (textLower.contains('half an hour') || textLower.contains('half hour')) {
      return 30;
    }

    final decimalHr = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:hours?|hrs?|h)\b',
    ).firstMatch(textLower);
    if (decimalHr != null) {
      final val = double.tryParse(decimalHr.group(1)!);
      if (val != null) {
        final mins = (val * 60).round();
        if (mins >= 1 && mins <= 1440) return mins;
      }
    }

    final numericMin = RegExp(
      r'(\d+)\s*(?:minutes?|mins?|m)\b',
    ).firstMatch(textLower);
    if (numericMin != null) {
      final val = int.tryParse(numericMin.group(1)!);
      if (val != null && val >= 1 && val <= 1440) return val;
    }

    final wordHr = RegExp(
      r'\b(?:(?:another|next|more)\s+)?(one|a|an|couple|few|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\s+(?:more\s+)?(?:hours?|hrs?)\b',
    ).firstMatch(textLower);
    if (wordHr != null) {
      final count = _wordNumbers[wordHr.group(1)!];
      if (count != null) return count * 60;
    }

    final wordMin = RegExp(
      r'\b(?:(?:another|next|more)\s+)?(ten|fifteen|twenty|thirty|forty|forty-five|fifty|sixty|ninety)\s+(?:more\s+)?(?:minutes?|mins?)\b',
    ).firstMatch(textLower);
    if (wordMin != null) {
      return _wordNumbers[wordMin.group(1)!];
    }

    return null;
  }

  static String _normalizeNaturalPhrasing(String rawText) {
    var s = rawText.trim();
    // Collapse "an hour and a half" / "one and a half hours" -> "90 minutes".
    s = s.replaceAll(
      RegExp(
        r'\b(?:an|one|1)\s+hours?\s+and\s+(?:a\s+)?half\b|\b(?:one|1)\s+and\s+(?:a\s+)?half\s+hours?\b',
        caseSensitive: false,
      ),
      '90 minutes',
    );
    s = s.replaceAll(
      RegExp(
        r'\b(?:two|2)\s+hours?\s+and\s+(?:a\s+)?half\b|\b(?:two|2)\s+and\s+(?:a\s+)?half\s+hours?\b',
        caseSensitive: false,
      ),
      '150 minutes',
    );
    s = s.replaceAll(
      RegExp(r'\b(?:a\s+)?couple\s+(?:of\s+)?hours?\b', caseSensitive: false),
      '2 hours',
    );
    // Preserve compound durations like "1 hour and 30 minutes" BEFORE "and" splitting.
    s = s.replaceAllMapped(
      RegExp(
        r'\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\s+(?:hours?|hrs?)\s+and\s+(\d+)\s*(?:minutes?|mins?)\b',
        caseSensitive: false,
      ),
      (m) {
        final rawH = m.group(1)!.toLowerCase();
        final h = int.tryParse(rawH) ?? _wordNumbers[rawH] ?? 0;
        final mins = int.tryParse(m.group(2)!) ?? 0;
        final total = h * 60 + mins;
        if (total > 0 && total <= 1440) {
          return '$total minutes';
        }
        return m.group(0)!;
      },
    );
    return s;
  }

  static String? _detectImpossibleDuration(String lower) {
    final neg = RegExp(
      r'-\s*\d+\s*(?:minutes?|mins?|m|hours?|hrs?|h)\b',
    ).firstMatch(lower);
    if (neg != null) {
      return 'Duration cannot be negative (${neg.group(0)}). Please share a positive duration between 1 minute and 24 hours.';
    }
    final zero = RegExp(
      r'\b0+\s*(?:minutes?|mins?|hours?|hrs?)\b',
    ).firstMatch(lower);
    if (zero != null) {
      return 'Duration cannot be zero (${zero.group(0)}). Please share a positive duration.';
    }
    final tooLongHours = RegExp(
      r'\b(\d+)\s*(?:hours?|hrs?)\b',
    ).firstMatch(lower);
    if (tooLongHours != null) {
      final h = int.tryParse(tooLongHours.group(1)!);
      if (h != null && h > 24) {
        return 'Forecast window exceeds 24 hours (${h}h). Stay On supports plans up to 24 hours before next charge.';
      }
    }
    final tooLongMins = RegExp(
      r'\b(\d+)\s*(?:minutes?|mins?)\b',
    ).firstMatch(lower);
    if (tooLongMins != null) {
      final m = int.tryParse(tooLongMins.group(1)!);
      if (m != null && m > 1440) {
        return 'Duration (${m}m) exceeds Stay On\'s 24-hour (1440m) forecast horizon.';
      }
    }
    return null;
  }

  static (int?, int?) _extractReserve(String lower) {
    final match = RegExp(
      r'(?:keep|stay|leave|reserve|above|at\s+least)\s*(?:above|at\s+least|over|>=)?\s*(\d+)\s*%',
    ).firstMatch(lower);
    if (match == null) return (null, null);
    final val = int.tryParse(match.group(1)!);
    if (val == null) return (null, null);
    if (val < 5 || val > 50) return (null, val);
    return (val, null);
  }

  static NetworkSignalTier? _extractNetworkTier(String lower) {
    if (lower.contains('offline') || lower.contains('downloaded')) {
      return NetworkSignalTier.offline;
    }
    if (lower.contains('weak cellular') ||
        lower.contains('poor signal') ||
        lower.contains('weak signal') ||
        lower.contains('weak 5g')) {
      return NetworkSignalTier.cellularWeak;
    }
    if (lower.contains('5g')) return NetworkSignalTier.fiveGGood;
    if (lower.contains('4g') ||
        lower.contains('lte') ||
        lower.contains('mobile data') ||
        lower.contains('cellular')) {
      return NetworkSignalTier.fourGGood;
    }
    if (lower.contains('wi-fi') || lower.contains('wifi')) {
      return NetworkSignalTier.wifiGood;
    }
    return null;
  }

  static BrightnessTier? _extractBrightnessTier(String lower) {
    if (lower.contains('max brightness') ||
        lower.contains('high brightness') ||
        lower.contains('outdoors') ||
        lower.contains('sunlight')) {
      return BrightnessTier.high;
    }
    if (lower.contains('low brightness') || lower.contains('dim screen')) {
      return BrightnessTier.low;
    }
    if (lower.contains('medium brightness')) return BrightnessTier.medium;
    return null;
  }

  static ThermalAssumption? _extractThermalAssumption(String lower) {
    if (lower.contains('overheat') ||
        lower.contains('hot sun') ||
        lower.contains('throttl') ||
        lower.contains('very warm')) {
      return ThermalAssumption.hotThrottling;
    }
    if (lower.contains('warm') ||
        lower.contains('hot ') ||
        lower.contains('outside') ||
        lower.contains('outdoors')) {
      return ThermalAssumption.warmOutdoor;
    }
    return null;
  }

  static int? _extractNextChargeHorizonMinutes(String lower) {
    final match = RegExp(
      r'(?:next\s+charge|charger|charging)\s+in\s+([^,;.!?]+)',
    ).firstMatch(lower);
    if (match == null) return null;
    final mins = _extractDurationMinutes(match.group(1) ?? '');
    if (mins == null) return null;
    return mins.clamp(5, 1440);
  }

  static String? _extractVideoQuality(String lower) {
    if (lower.contains('4k') || lower.contains('2160p')) return '4K';
    if (lower.contains('1080p') || lower.contains('hd')) return '1080p';
    if (lower.contains('720p')) return '720p';
    if (lower.contains('480p')) return '480p';
    return null;
  }

  static CameraTier? _cameraTierFor(
    ActivityArchetype arch, {
    required String? qualityNote,
  }) {
    if (arch == ActivityArchetype.camera) {
      if (qualityNote == '4K') return CameraTier.video4k;
      return CameraTier.video1080p;
    }
    if (arch == ActivityArchetype.videoCall) return CameraTier.photoPreview;
    return arch.defaultCameraTier;
  }

  static String _extractWhatIfCode(String lower) {
    if (lower.contains('1080p') || lower.contains('4k')) {
      return 'video_4k_to_1080p';
    }
    if (lower.contains('brightness')) return 'cap_brightness';
    if (lower.contains('offline') ||
        lower.contains('wi-fi') ||
        lower.contains('wifi')) {
      return 'offline_wifi_prep';
    }
    if (lower.contains('defer') || lower.contains('skip')) {
      return 'defer_deferrable';
    }
    if (lower.contains('weak')) return 'weak_signal';
    return 'offline_wifi_prep';
  }

  static SettingsTarget _extractSettingsTarget(String lower) {
    if (lower.contains('display') || lower.contains('brightness')) {
      return SettingsTarget.display;
    }
    if (lower.contains('location') || lower.contains('gps')) {
      return SettingsTarget.location;
    }
    if (lower.contains('app battery') ||
        lower.contains('battery usage') ||
        lower.contains('optimization') ||
        lower.contains('background')) {
      return SettingsTarget.batteryOptimization;
    }
    if (lower.contains('usage access')) return SettingsTarget.usageAccess;
    if (lower.contains('wifi') || lower.contains('wi-fi')) {
      return SettingsTarget.wifiNetwork;
    }
    return SettingsTarget.batterySaver;
  }

  static (AssistantPreferenceKey, Object)? _extractPreferenceUpdate(
    String lower,
  ) {
    if (lower.contains('dark mode') || lower.contains('dark theme')) {
      return (AssistantPreferenceKey.themeMode, 'dark');
    }
    if (lower.contains('light mode') || lower.contains('light theme')) {
      return (AssistantPreferenceKey.themeMode, 'light');
    }
    if (lower.contains('system theme')) {
      return (AssistantPreferenceKey.themeMode, 'system');
    }
    if (lower.contains('reduced motion') ||
        lower.contains('reduce animations')) {
      final disable = lower.contains('off') || lower.contains('disable');
      return (AssistantPreferenceKey.reducedMotion, !disable);
    }
    if (lower.contains('stay on saver')) {
      final disable = lower.contains('off') || lower.contains('disable');
      return (AssistantPreferenceKey.stayOnSaver, !disable);
    }
    if (lower.contains('background check-in') ||
        lower.contains('background checkin') ||
        lower.contains('background monitoring')) {
      final enable =
          !lower.contains('off') &&
          !lower.contains('disable') &&
          !lower.contains('stop');
      return (AssistantPreferenceKey.backgroundCheckIn, enable);
    }
    if (lower.contains('low battery alert')) {
      final disable = lower.contains('off') || lower.contains('disable');
      return (AssistantPreferenceKey.lowBatteryAlert, !disable);
    }
    return null;
  }

  static AssistantAllowedRoute _extractRoute(String lower) {
    if (lower.contains('settings')) return AssistantAllowedRoute.settings;
    if (lower.contains('history')) return AssistantAllowedRoute.history;
    if (lower.contains('improve')) return AssistantAllowedRoute.improve;
    if (lower.contains('result') || lower.contains('forecast')) {
      return AssistantAllowedRoute.forecast;
    }
    if (lower.contains('plan')) return AssistantAllowedRoute.plan;
    return AssistantAllowedRoute.today;
  }

  static bool _looksLikeMultiActivityPlan(String lower) {
    return lower.contains('youtube') ||
        lower.contains('maps') ||
        lower.contains('video call') ||
        lower.contains('for ') &&
            (lower.contains('hour') || lower.contains('min'));
  }

  static bool _isFillerFragment(String chunkLower) {
    if (RegExp(
      r'^(?:i have|my battery is|battery is|currently|at)\s+\d+\s*%?(?:\s+battery|\s+charge|\s+left)?$',
    ).hasMatch(chunkLower)) {
      return true;
    }
    return chunkLower.isEmpty ||
        chunkLower == 'now' ||
        chunkLower == 'later' ||
        chunkLower == 'today' ||
        chunkLower == 'tonight' ||
        chunkLower == 'battery' ||
        chunkLower == 'present battery' ||
        chunkLower == 'current battery' ||
        chunkLower == 'my battery' ||
        chunkLower.startsWith('with the battery') ||
        chunkLower.startsWith('with my battery') ||
        chunkLower.startsWith('with present battery') ||
        chunkLower.startsWith('with current battery') ||
        chunkLower.startsWith('stay above') ||
        chunkLower.startsWith('keep ') ||
        chunkLower.startsWith('will i') ||
        chunkLower.startsWith('can i') ||
        chunkLower.startsWith('is it ok') ||
        chunkLower == 'on wifi' ||
        chunkLower == 'on wi-fi' ||
        chunkLower == 'on mobile data' ||
        chunkLower == 'on 5g' ||
        chunkLower == 'on 4g';
  }

  static int? _extractUserReportedSoc(String lower) {
    final m = RegExp(
      r'(?:i have|my battery is|battery is at|battery at)\s+(\d+)\s*%',
    ).firstMatch(lower);
    if (m == null) return null;
    final val = int.tryParse(m.group(1)!);
    if (val == null || val < 0 || val > 100) return null;
    return val;
  }

  static bool _isNonActivitySubject(String label) {
    return label == 'battery' ||
        label == 'present battery' ||
        label == 'current battery' ||
        label == 'my battery' ||
        label == 'it' ||
        label == 'this' ||
        label == 'that';
  }

  static bool _matchesAny(String lower, List<String> needles) {
    for (final n in needles) {
      if (lower.contains(n)) return true;
    }
    return false;
  }

  static String _titleCase(String raw) {
    final words = raw.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
  }
}
