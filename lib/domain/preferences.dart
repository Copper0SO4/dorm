import 'dart:convert';

import 'ledger.dart';
import 'party_tools.dart';

const double minUiScale = 0.75;
const double maxUiScale = 1.50;
const double uiScaleStep = 0.05;

double clampUiScale(double value) {
  if (!value.isFinite) return 1.0;
  final rounded = (value * 20).round() / 20;
  return rounded.clamp(minUiScale, maxUiScale).toDouble();
}

enum StartupPage {
  ai('AI 助手'),
  ledger('公共账本'),
  chores('卫生排班'),
  supplies('公共物资'),
  matters('寝室事务'),
  tools('寝室工具箱');

  const StartupPage(this.label);
  final String label;
}

enum LedgerFilter {
  all('全部账单'),
  outstanding('仅待结清'),
  currentMonth('仅本月');

  const LedgerFilter(this.label);
  final String label;
}

enum MatterView {
  board('全部状态'),
  open('待处理'),
  doing('进行中'),
  done('已完成');

  const MatterView(this.label);
  final String label;
}

enum ThemePalette {
  pine('松林绿', 0xff326454, 0xfff5f7f2, 0xff151e1a),
  ocean('海盐蓝', 0xff255e8a, 0xfff3f7fb, 0xff131b24),
  amber('暖橘棕', 0xff9a5824, 0xfffbf7f2, 0xff211a14),
  plum('暮色紫', 0xff624b8a, 0xfff7f5fb, 0xff1b1724),
  crimson('枫叶红', 0xff983b3b, 0xfffbf5f5, 0xff231616),
  slate('石墨灰', 0xff455a64, 0xfff5f7f8, 0xff171b1e);

  const ThemePalette(
    this.label,
    this.seedColor,
    this.lightSurface,
    this.darkSurface,
  );
  final String label;
  final int seedColor;
  final int lightSurface;
  final int darkSurface;
}

const maxStockQuantity = 999999;
const defaultLanPort = 8765;

class DrawPreset {
  const DrawPreset({required this.name, required this.entries});

  final String name;
  final List<String> entries;
}

class DormPreferences {
  const DormPreferences({
    this.startupPage = StartupPage.ledger,
    this.ledgerFilter = LedgerFilter.all,
    this.selectAllParticipants = false,
    this.monthlyBudget = 0,
    this.stockAlerts = true,
    this.stockThreshold = 1,
    this.matterView = MatterView.board,
    this.lanPort = defaultLanPort,
    this.themePalette = ThemePalette.pine,
    this.einkMode = false,
    this.uiScale = 1.0,
    this.penaltyOptions = penaltyPresets,
    this.drawPresets = const [],
    this.botApiEnabled = false,
    this.botProvider = 'deepseek',
    this.botApiBase = '',
    this.botApiModel = '',
    this.botEffort = 'low',
    this.botApiKey = '',
    this.botModelMetadata = '',
    this.botProviderConfigs = '',
  });

  factory DormPreferences.fromValues(Map<String, String> values) {
    final penalties = parsePenaltyOptions(values['penaltyOptions'] ?? '');
    return DormPreferences(
      startupPage: _readEnum(
        StartupPage.values,
        values['startupPage'],
        StartupPage.ledger,
      ),
      ledgerFilter: _readEnum(
        LedgerFilter.values,
        values['ledgerFilter'],
        LedgerFilter.all,
      ),
      selectAllParticipants: values['selectAllParticipants'] == 'true',
      monthlyBudget: _readInt(values['monthlyBudget'], maxAmountCents, 0),
      stockAlerts: values['stockAlerts'] != 'false',
      stockThreshold: _readInt(values['stockThreshold'], maxStockQuantity, 1),
      lanPort: _readInt(values['lanPort'], 65535, defaultLanPort, minimum: 1),
      matterView: _readEnum(
        MatterView.values,
        values['matterView'],
        MatterView.board,
      ),
      themePalette: _readEnum(
        ThemePalette.values,
        values['themePalette'],
        ThemePalette.pine,
      ),
      einkMode: values['einkMode'] == 'true',
      uiScale: clampUiScale(double.tryParse(values['uiScale'] ?? '') ?? 1.0),
      penaltyOptions: penalties.isEmpty ? penaltyPresets : penalties,
      drawPresets: _readDrawPresets(values['drawPresets']),
      botApiEnabled: values['botApiEnabled'] == 'true',
      botProvider: _botToken(values['botProvider'], 'deepseek'),
      botApiBase: _botToken(values['botApiBase'], ''),
      botApiModel: _botToken(values['botApiModel'], ''),
      botEffort: _botToken(values['botEffort'], 'low'),
      botApiKey: _botToken(values['botApiKey'], ''),
      botModelMetadata: values['botModelMetadata'] ?? '',
      botProviderConfigs: values['botProviderConfigs'] ?? '',
    );
  }

  final StartupPage startupPage;
  final LedgerFilter ledgerFilter;
  final bool selectAllParticipants;
  final int monthlyBudget;
  final bool stockAlerts;
  final int stockThreshold;
  final MatterView matterView;
  final int lanPort;
  final ThemePalette themePalette;
  final bool einkMode;
  final double uiScale;
  final List<String> penaltyOptions;
  final List<DrawPreset> drawPresets;
  final bool botApiEnabled;
  final String botProvider;
  final String botApiBase;
  final String botApiModel;
  final String botEffort;
  final String botApiKey;
  final String botModelMetadata;
  final String botProviderConfigs;

  Map<String, Map<String, String>> decodedProviderConfigs() {
    if (botProviderConfigs.trim().isEmpty) return {};
    try {
      final raw = jsonDecode(botProviderConfigs);
      if (raw is! Map) return {};
      final result = <String, Map<String, String>>{};
      for (final entry in raw.entries) {
        if (entry.key is! String || entry.value is! Map) continue;
        final inner = <String, String>{};
        for (final kv in (entry.value as Map).entries) {
          if (kv.key is String && kv.value is String) {
            inner[kv.key as String] = kv.value as String;
          }
        }
        result[entry.key as String] = inner;
      }
      return result;
    } on FormatException {
      return {};
    }
  }

  static String encodeProviderConfigs(
    Map<String, Map<String, String>> configs,
  ) => jsonEncode(configs);

  DormPreferences copyWith({
    StartupPage? startupPage,
    LedgerFilter? ledgerFilter,
    bool? selectAllParticipants,
    int? monthlyBudget,
    bool? stockAlerts,
    int? stockThreshold,
    MatterView? matterView,
    int? lanPort,
    ThemePalette? themePalette,
    bool? einkMode,
    double? uiScale,
    List<String>? penaltyOptions,
    List<DrawPreset>? drawPresets,
    bool? botApiEnabled,
    String? botProvider,
    String? botApiBase,
    String? botApiModel,
    String? botEffort,
    String? botApiKey,
    String? botModelMetadata,
    String? botProviderConfigs,
  }) => DormPreferences(
    startupPage: startupPage ?? this.startupPage,
    ledgerFilter: ledgerFilter ?? this.ledgerFilter,
    selectAllParticipants: selectAllParticipants ?? this.selectAllParticipants,
    monthlyBudget: monthlyBudget ?? this.monthlyBudget,
    stockAlerts: stockAlerts ?? this.stockAlerts,
    stockThreshold: stockThreshold ?? this.stockThreshold,
    matterView: matterView ?? this.matterView,
    lanPort: lanPort ?? this.lanPort,
    themePalette: themePalette ?? this.themePalette,
    einkMode: einkMode ?? this.einkMode,
    uiScale: uiScale == null ? this.uiScale : clampUiScale(uiScale),
    penaltyOptions: penaltyOptions ?? this.penaltyOptions,
    drawPresets: drawPresets ?? this.drawPresets,
    botApiEnabled: botApiEnabled ?? this.botApiEnabled,
    botProvider: botProvider ?? this.botProvider,
    botApiBase: botApiBase ?? this.botApiBase,
    botApiModel: botApiModel ?? this.botApiModel,
    botEffort: botEffort ?? this.botEffort,
    botApiKey: botApiKey ?? this.botApiKey,
    botModelMetadata: botModelMetadata ?? this.botModelMetadata,
    botProviderConfigs: botProviderConfigs ?? this.botProviderConfigs,
  );

  Map<String, String> toValues() => {
    'startupPage': startupPage.name,
    'ledgerFilter': ledgerFilter.name,
    'selectAllParticipants': selectAllParticipants.toString(),
    'monthlyBudget': monthlyBudget.toString(),
    'stockAlerts': stockAlerts.toString(),
    'stockThreshold': stockThreshold.toString(),
    'matterView': matterView.name,
    'lanPort': lanPort.toString(),
    'themePalette': themePalette.name,
    'einkMode': einkMode.toString(),
    'uiScale': clampUiScale(uiScale).toStringAsFixed(2),
    'penaltyOptions': penaltyOptions.join('\n'),
    'drawPresets': jsonEncode([
      for (final preset in drawPresets)
        {'name': preset.name, 'entries': preset.entries},
    ]),
    'botApiEnabled': botApiEnabled.toString(),
    'botProvider': botProvider,
    'botApiBase': botApiBase,
    'botApiModel': botApiModel,
    'botEffort': botEffort,
    'botApiKey': botApiKey,
    'botModelMetadata': botModelMetadata,
    'botProviderConfigs': botProviderConfigs,
  };
}

String _botToken(String? value, String fallback) {
  final text = value?.trim() ?? '';
  if (text.length > 400 || text.contains('\n') || text.contains('\r')) {
    return fallback;
  }
  return text;
}

T _readEnum<T extends Enum>(List<T> values, String? value, T fallback) =>
    values.firstWhere((item) => item.name == value, orElse: () => fallback);

int _readInt(String? text, int maximum, int fallback, {int minimum = 0}) {
  final value = int.tryParse(text ?? '');
  return value != null && value >= minimum && value <= maximum
      ? value
      : fallback;
}

List<DrawPreset> _readDrawPresets(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final presets = <DrawPreset>[];
    final seenNames = <String>{};
    for (final item in decoded) {
      if (item is! Map) continue;
      final name = '${item['name'] ?? ''}'.trim();
      final rawEntries = item['entries'];
      if (name.isEmpty || !seenNames.add(name) || rawEntries is! List) {
        continue;
      }
      final entries = <String>[];
      final seenEntries = <String>{};
      for (final entry in rawEntries) {
        final text = '$entry'.trim();
        if (text.isNotEmpty && seenEntries.add(text)) {
          entries.add(text);
        }
        if (entries.length >= 100) break;
      }
      if (entries.isNotEmpty) {
        presets.add(DrawPreset(name: name, entries: entries));
      }
      if (presets.length >= 50) break;
    }
    return presets;
  } on FormatException {
    return const [];
  }
}
