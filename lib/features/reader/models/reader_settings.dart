import 'dart:io';

import 'package:flutter/services.dart';

enum ReaderScrollMode {
  paginated('paginated', 'Paginated'),
  verticalScroll('vertical', 'Vertical Scroll');

  const ReaderScrollMode(this.id, this.label);
  final String id;
  final String label;

  static ReaderScrollMode fromId(String? id) =>
      ReaderScrollMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => ReaderScrollMode.paginated,
      );
}

enum PageTurnAnimation {
  bookOpen('book_open', 'Book Open'),
  curl('curl', '3D Curl'),
  slide('slide', 'Slide'),
  shift('shift', 'Shift'),
  fade('fade', 'Fade'),
  flip('flip', '3D Flip'),
  none('none', 'None');

  const PageTurnAnimation(this.id, this.label);
  final String id;
  final String label;

  static PageTurnAnimation fromId(String? id) =>
      PageTurnAnimation.values.firstWhere(
        (a) => a.id == id,
        orElse: () => PageTurnAnimation.bookOpen,
      );
}

enum PageTurnSpeed {
  fast('fast', 'Fast', Duration(milliseconds: 180)),
  normal('normal', 'Normal', Duration(milliseconds: 300)),
  slow('slow', 'Slow', Duration(milliseconds: 460));

  const PageTurnSpeed(this.id, this.label, this.duration);
  final String id;
  final String label;
  final Duration duration;

  static PageTurnSpeed fromId(String? id) => PageTurnSpeed.values.firstWhere(
        (s) => s.id == id,
        orElse: () => PageTurnSpeed.normal,
      );
}

enum ReaderOrientationLock {
  auto('auto', 'Auto'),
  portrait('portrait', 'Portrait'),
  landscape('landscape', 'Landscape');

  const ReaderOrientationLock(this.id, this.label);
  final String id;
  final String label;

  static ReaderOrientationLock fromId(String? id) =>
      ReaderOrientationLock.values.firstWhere(
        (o) => o.id == id,
        orElse: () => ReaderOrientationLock.auto,
      );
}

enum ReaderTextAlignment {
  justify('justify', 'Justify', TextAlign.justify),
  left('left', 'Left', TextAlign.left),
  center('center', 'Center', TextAlign.center);

  const ReaderTextAlignment(this.id, this.label, this.flutterAlign);
  final String id;
  final String label;
  final TextAlign flutterAlign;

  static ReaderTextAlignment fromId(String? id) =>
      ReaderTextAlignment.values.firstWhere(
        (a) => a.id == id,
        orElse: () => ReaderTextAlignment.justify,
      );
}

enum PaperTextureType {
  none('none', 'Solid'),
  parchment('parchment', 'Parchment'),
  linen('linen', 'Linen'),
  warmGrain('warm_grain', 'Warm Grain'),
  classicPaper('classic_paper', 'Classic Paper');

  const PaperTextureType(this.id, this.label);
  final String id;
  final String label;

  static PaperTextureType fromId(String? id) =>
      PaperTextureType.values.firstWhere(
        (t) => t.id == id,
        orElse: () => PaperTextureType.none,
      );
}

enum MiniBarPosition {
  bottom('bottom', 'Bottom'),
  top('top', 'Top'),
  hidden('hidden', 'Hidden');

  const MiniBarPosition(this.id, this.label);
  final String id;
  final String label;

  static MiniBarPosition fromId(String? id) =>
      MiniBarPosition.values.firstWhere(
        (p) => p.id == id,
        orElse: () => MiniBarPosition.bottom,
      );
}

/// Complete Moon+ Reader visual, layout, typography, eye-care, and mini-bar settings.
class ReaderSettings {
  const ReaderSettings({
    this.scrollMode = ReaderScrollMode.paginated,
    this.dualPageInLandscape = true,
    this.pageTurnAnimation = PageTurnAnimation.bookOpen,
    this.pageTurnSpeed = PageTurnSpeed.normal,
    this.fontFamily = 'Serif',
    this.customFontPaths = const {},
    this.fontSize = 18.0,
    this.fontWeightIndex = 3, // FontWeight.w400
    this.italic = false,
    this.lineHeight = 1.55,
    this.paragraphSpacing = 12.0,
    this.firstLineIndent = 0.0,
    this.letterSpacing = 0.0,
    this.wordSpacing = 0.0,
    this.textAlign = ReaderTextAlignment.justify,
    this.hyphenation = false,
    this.marginLeft = 22.0,
    this.marginRight = 22.0,
    this.marginTop = 20.0,
    this.marginBottom = 20.0,
    this.immersiveFullscreen = false,
    this.orientationLock = ReaderOrientationLock.auto,
    this.activeThemeId = 'theme_warm_paper',
    this.lastDayThemeId = 'theme_warm_paper',
    this.lastNightThemeId = 'theme_night',
    this.blueLightFilter = 0.0,
    this.paperTexture = PaperTextureType.none,
    this.autoNightSchedule = false,
    this.nightStartHour = 21,
    this.nightEndHour = 7,
    this.miniBarPosition = MiniBarPosition.bottom,
    this.showClock = true,
    this.showChapterTitle = true,
    this.showBookPercent = true,
    this.showPageCount = true,
    this.showTimeLeft = true,
    this.showProgressBar = true,
  });

  static const String storageKey = 'reader_visual_settings_v1';

  static const List<String> builtInFontFamilies = [
    'Serif',
    'Sans-Serif',
    'Monospace',
    'System',
  ];

  final ReaderScrollMode scrollMode;
  final bool dualPageInLandscape;
  final PageTurnAnimation pageTurnAnimation;
  final PageTurnSpeed pageTurnSpeed;

  final String fontFamily;
  final Map<String, String> customFontPaths;
  final double fontSize;
  final int fontWeightIndex;
  final bool italic;
  final double lineHeight;
  final double paragraphSpacing;
  final double firstLineIndent;
  final double letterSpacing;
  final double wordSpacing;
  final ReaderTextAlignment textAlign;
  final bool hyphenation;

  final double marginLeft;
  final double marginRight;
  final double marginTop;
  final double marginBottom;
  final bool immersiveFullscreen;
  final ReaderOrientationLock orientationLock;

  final String activeThemeId;
  final String lastDayThemeId;
  final String lastNightThemeId;
  final double blueLightFilter;
  final PaperTextureType paperTexture;
  final bool autoNightSchedule;
  final int nightStartHour;
  final int nightEndHour;

  final MiniBarPosition miniBarPosition;
  final bool showClock;
  final bool showChapterTitle;
  final bool showBookPercent;
  final bool showPageCount;
  final bool showTimeLeft;
  final bool showProgressBar;

  FontWeight get fontWeight {
    const weights = [
      FontWeight.w200,
      FontWeight.w300,
      FontWeight.w300,
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ];
    return weights[fontWeightIndex.clamp(0, weights.length - 1)];
  }

  String? get effectiveFlutterFontFamily {
    return switch (fontFamily) {
      'Serif' => 'serif',
      'Sans-Serif' => 'sans-serif',
      'Monospace' => 'monospace',
      'System' => null,
      _ => fontFamily,
    };
  }

  List<String> get allAvailableFonts => [
        ...builtInFontFamilies,
        ...customFontPaths.keys,
      ];

  ReaderSettings copyWith({
    ReaderScrollMode? scrollMode,
    bool? dualPageInLandscape,
    PageTurnAnimation? pageTurnAnimation,
    PageTurnSpeed? pageTurnSpeed,
    String? fontFamily,
    Map<String, String>? customFontPaths,
    double? fontSize,
    int? fontWeightIndex,
    bool? italic,
    double? lineHeight,
    double? paragraphSpacing,
    double? firstLineIndent,
    double? letterSpacing,
    double? wordSpacing,
    ReaderTextAlignment? textAlign,
    bool? hyphenation,
    double? marginLeft,
    double? marginRight,
    double? marginTop,
    double? marginBottom,
    bool? immersiveFullscreen,
    ReaderOrientationLock? orientationLock,
    String? activeThemeId,
    String? lastDayThemeId,
    String? lastNightThemeId,
    double? blueLightFilter,
    PaperTextureType? paperTexture,
    bool? autoNightSchedule,
    int? nightStartHour,
    int? nightEndHour,
    MiniBarPosition? miniBarPosition,
    bool? showClock,
    bool? showChapterTitle,
    bool? showBookPercent,
    bool? showPageCount,
    bool? showTimeLeft,
    bool? showProgressBar,
  }) {
    return ReaderSettings(
      scrollMode: scrollMode ?? this.scrollMode,
      dualPageInLandscape: dualPageInLandscape ?? this.dualPageInLandscape,
      pageTurnAnimation: pageTurnAnimation ?? this.pageTurnAnimation,
      pageTurnSpeed: pageTurnSpeed ?? this.pageTurnSpeed,
      fontFamily: fontFamily ?? this.fontFamily,
      customFontPaths: customFontPaths ?? this.customFontPaths,
      fontSize: fontSize ?? this.fontSize,
      fontWeightIndex: fontWeightIndex ?? this.fontWeightIndex,
      italic: italic ?? this.italic,
      lineHeight: lineHeight ?? this.lineHeight,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      firstLineIndent: firstLineIndent ?? this.firstLineIndent,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      wordSpacing: wordSpacing ?? this.wordSpacing,
      textAlign: textAlign ?? this.textAlign,
      hyphenation: hyphenation ?? this.hyphenation,
      marginLeft: marginLeft ?? this.marginLeft,
      marginRight: marginRight ?? this.marginRight,
      marginTop: marginTop ?? this.marginTop,
      marginBottom: marginBottom ?? this.marginBottom,
      immersiveFullscreen: immersiveFullscreen ?? this.immersiveFullscreen,
      orientationLock: orientationLock ?? this.orientationLock,
      activeThemeId: activeThemeId ?? this.activeThemeId,
      lastDayThemeId: lastDayThemeId ?? this.lastDayThemeId,
      lastNightThemeId: lastNightThemeId ?? this.lastNightThemeId,
      blueLightFilter: blueLightFilter ?? this.blueLightFilter,
      paperTexture: paperTexture ?? this.paperTexture,
      autoNightSchedule: autoNightSchedule ?? this.autoNightSchedule,
      nightStartHour: nightStartHour ?? this.nightStartHour,
      nightEndHour: nightEndHour ?? this.nightEndHour,
      miniBarPosition: miniBarPosition ?? this.miniBarPosition,
      showClock: showClock ?? this.showClock,
      showChapterTitle: showChapterTitle ?? this.showChapterTitle,
      showBookPercent: showBookPercent ?? this.showBookPercent,
      showPageCount: showPageCount ?? this.showPageCount,
      showTimeLeft: showTimeLeft ?? this.showTimeLeft,
      showProgressBar: showProgressBar ?? this.showProgressBar,
    );
  }

  Map<String, Object?> toJson() => {
        'scrollMode': scrollMode.id,
        'dualPageInLandscape': dualPageInLandscape,
        'pageTurnAnimation': pageTurnAnimation.id,
        'pageTurnSpeed': pageTurnSpeed.id,
        'fontFamily': fontFamily,
        'customFontPaths': customFontPaths,
        'fontSize': fontSize,
        'fontWeightIndex': fontWeightIndex,
        'italic': italic,
        'lineHeight': lineHeight,
        'paragraphSpacing': paragraphSpacing,
        'firstLineIndent': firstLineIndent,
        'letterSpacing': letterSpacing,
        'wordSpacing': wordSpacing,
        'textAlign': textAlign.id,
        'hyphenation': hyphenation,
        'marginLeft': marginLeft,
        'marginRight': marginRight,
        'marginTop': marginTop,
        'marginBottom': marginBottom,
        'immersiveFullscreen': immersiveFullscreen,
        'orientationLock': orientationLock.id,
        'activeThemeId': activeThemeId,
        'lastDayThemeId': lastDayThemeId,
        'lastNightThemeId': lastNightThemeId,
        'blueLightFilter': blueLightFilter,
        'paperTexture': paperTexture.id,
        'autoNightSchedule': autoNightSchedule,
        'nightStartHour': nightStartHour,
        'nightEndHour': nightEndHour,
        'miniBarPosition': miniBarPosition.id,
        'showClock': showClock,
        'showChapterTitle': showChapterTitle,
        'showBookPercent': showBookPercent,
        'showPageCount': showPageCount,
        'showTimeLeft': showTimeLeft,
        'showProgressBar': showProgressBar,
      };

  factory ReaderSettings.fromJson(Map<String, Object?> json) {
    final rawFonts = json['customFontPaths'];
    final fontPaths = <String, String>{};
    if (rawFonts is Map) {
      rawFonts.forEach((k, v) {
        if (v is String) fontPaths[k.toString()] = v;
      });
    }

    return ReaderSettings(
      scrollMode: ReaderScrollMode.fromId(json['scrollMode'] as String?),
      dualPageInLandscape: (json['dualPageInLandscape'] as bool?) ?? true,
      pageTurnAnimation:
          PageTurnAnimation.fromId(json['pageTurnAnimation'] as String?),
      pageTurnSpeed: PageTurnSpeed.fromId(json['pageTurnSpeed'] as String?),
      fontFamily: (json['fontFamily'] as String?) ?? 'Serif',
      customFontPaths: fontPaths,
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 18.0,
      fontWeightIndex: (json['fontWeightIndex'] as int?) ?? 3,
      italic: (json['italic'] as bool?) ?? false,
      lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.55,
      paragraphSpacing: (json['paragraphSpacing'] as num?)?.toDouble() ?? 12.0,
      firstLineIndent: (json['firstLineIndent'] as num?)?.toDouble() ?? 0.0,
      letterSpacing: (json['letterSpacing'] as num?)?.toDouble() ?? 0.0,
      wordSpacing: (json['wordSpacing'] as num?)?.toDouble() ?? 0.0,
      textAlign: ReaderTextAlignment.fromId(json['textAlign'] as String?),
      hyphenation: (json['hyphenation'] as bool?) ?? false,
      marginLeft: (json['marginLeft'] as num?)?.toDouble() ?? 22.0,
      marginRight: (json['marginRight'] as num?)?.toDouble() ?? 22.0,
      marginTop: (json['marginTop'] as num?)?.toDouble() ?? 20.0,
      marginBottom: (json['marginBottom'] as num?)?.toDouble() ?? 20.0,
      immersiveFullscreen: (json['immersiveFullscreen'] as bool?) ?? false,
      orientationLock:
          ReaderOrientationLock.fromId(json['orientationLock'] as String?),
      activeThemeId: (json['activeThemeId'] as String?) ?? 'theme_warm_paper',
      lastDayThemeId: (json['lastDayThemeId'] as String?) ?? 'theme_warm_paper',
      lastNightThemeId: (json['lastNightThemeId'] as String?) ?? 'theme_night',
      blueLightFilter: (json['blueLightFilter'] as num?)?.toDouble() ?? 0.0,
      paperTexture: PaperTextureType.fromId(json['paperTexture'] as String?),
      autoNightSchedule: (json['autoNightSchedule'] as bool?) ?? false,
      nightStartHour: (json['nightStartHour'] as int?) ?? 21,
      nightEndHour: (json['nightEndHour'] as int?) ?? 7,
      miniBarPosition:
          MiniBarPosition.fromId(json['miniBarPosition'] as String?),
      showClock: (json['showClock'] as bool?) ?? true,
      showChapterTitle: (json['showChapterTitle'] as bool?) ?? true,
      showBookPercent: (json['showBookPercent'] as bool?) ?? true,
      showPageCount: (json['showPageCount'] as bool?) ?? true,
      showTimeLeft: (json['showTimeLeft'] as bool?) ?? true,
      showProgressBar: (json['showProgressBar'] as bool?) ?? true,
    );
  }
}

/// Registers user-imported `.ttf` / `.otf` fonts into Flutter's engine at runtime.
class CustomFontRegistry {
  static final Set<String> _loadedFamilies = <String>{};

  static Future<bool> registerFontFile({
    required String familyName,
    required String filePath,
  }) async {
    if (_loadedFamilies.contains(familyName)) return true;
    final file = File(filePath);
    if (!await file.exists()) return false;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(familyName)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _loadedFamilies.add(familyName);
    return true;
  }

  static Future<void> registerAll(Map<String, String> customFontPaths) async {
    for (final entry in customFontPaths.entries) {
      try {
        await registerFontFile(familyName: entry.key, filePath: entry.value);
      } catch (_) {}
    }
  }
}
