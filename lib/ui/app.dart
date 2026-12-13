import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../data/cloud_sync.dart';
import '../domain/models.dart';
import '../domain/preferences.dart';
import 'ai_flash_note_page.dart';
import 'chores_page.dart';
import 'common.dart';
import 'ledger_page.dart';
import 'me_page.dart';
import 'matters_page.dart';
import 'members_dialog.dart';
import 'settings_page.dart';
import 'supplies_page.dart';
import 'tools_page.dart';

class _NoTransitionsBuilder extends PageTransitionsBuilder {
  const _NoTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

ThemeData dormTheme(
  Brightness brightness, {
  ThemePalette palette = ThemePalette.pine,
  bool eink = false,
}) {
  final dark = brightness == Brightness.dark;
  final ColorScheme colors;
  if (eink) {
    colors = dark
        ? const ColorScheme.dark(
            primary: Color(0xfff5f5f5),
            onPrimary: Color(0xff000000),
            primaryContainer: Color(0xff262626),
            onPrimaryContainer: Color(0xfff5f5f5),
            secondary: Color(0xffcccccc),
            onSecondary: Color(0xff000000),
            secondaryContainer: Color(0xff2a2a2a),
            onSecondaryContainer: Color(0xfff5f5f5),
            surface: Color(0xff000000),
            onSurface: Color(0xfff5f5f5),
            surfaceContainerLow: Color(0xff0b0b0b),
            surfaceContainerHighest: Color(0xff1a1a1a),
            onSurfaceVariant: Color(0xffd4d4d4),
            outline: Color(0xffe5e5e5),
            outlineVariant: Color(0xff888888),
            error: Color(0xfff5f5f5),
            onError: Color(0xff000000),
          )
        : const ColorScheme.light(
            primary: Color(0xff111111),
            onPrimary: Color(0xffffffff),
            primaryContainer: Color(0xffe6e6e6),
            onPrimaryContainer: Color(0xff111111),
            secondary: Color(0xff333333),
            onSecondary: Color(0xffffffff),
            secondaryContainer: Color(0xffe8e8e8),
            onSecondaryContainer: Color(0xff111111),
            surface: Color(0xffffffff),
            onSurface: Color(0xff111111),
            surfaceContainerLow: Color(0xffffffff),
            surfaceContainerHighest: Color(0xfff0f0f0),
            onSurfaceVariant: Color(0xff333333),
            outline: Color(0xff111111),
            outlineVariant: Color(0xff444444),
            error: Color(0xff111111),
            onError: Color(0xffffffff),
          );
  } else {
    colors =
        ColorScheme.fromSeed(
          seedColor: Color(palette.seedColor),
          brightness: brightness,
        ).copyWith(
          surface: Color(dark ? palette.darkSurface : palette.lightSurface),
          surfaceContainerLow: dark
              ? Color.alphaBlend(
                  const Color(0x14ffffff),
                  Color(palette.darkSurface),
                )
              : const Color(0xfffdfefa),
        );
  }
  final base = ThemeData(
    useMaterial3: true,
    fontFamilyFallback: const ['NotoSansSC'],
    colorScheme: colors,
    brightness: brightness,
  );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(eink ? 14 : 20),
    side: BorderSide(
      width: eink ? 1.2 : 1,
      color: eink
          ? colors.outlineVariant
          : colors.outlineVariant.withValues(alpha: 0.55),
    ),
  );
  return base.copyWith(
    scaffoldBackgroundColor: colors.surface,
    splashFactory: eink ? NoSplash.splashFactory : null,
    highlightColor: eink ? Colors.transparent : null,
    pageTransitionsTheme: eink
        ? const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: _NoTransitionsBuilder(),
              TargetPlatform.windows: _NoTransitionsBuilder(),
              TargetPlatform.linux: _NoTransitionsBuilder(),
            },
          )
        : null,
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: shape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: eink
          ? colors.surface
          : colors.surfaceContainerHighest.withValues(alpha: 0.38),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

class DormApp extends StatefulWidget {
  const DormApp({super.key, required this.controller});

  final DormController controller;

  @override
  State<DormApp> createState() => _DormAppState();
}

class _DormAppState extends State<DormApp> with WidgetsBindingObserver {
  late final _mode = ValueNotifier(widget.controller.repository.appearanceMode);
  late var _palette = widget.controller.repository.preferences.themePalette;
  late var _eink = widget.controller.repository.preferences.einkMode;
  late var _uiScale = widget.controller.repository.preferences.uiScale;
  late StartupPage _selected =
      widget.controller.repository.preferences.startupPage;
  late StartupPage _dailyTab = _isDaily(_selected)
      ? _selected
      : StartupPage.chores;
  final _storage = PageStorageBucket();
  final _navigatorKey = GlobalKey<NavigatorState>();
  bool _exitDialogOpen = false;

  static bool _isDaily(StartupPage page) =>
      page == StartupPage.chores ||
      page == StartupPage.supplies ||
      page == StartupPage.matters;

  static const _destinations = [
    (
      id: 'ai',
      label: 'AI 助手',
      short: 'AI',
      icon: Icons.auto_awesome_outlined,
      selected: Icons.auto_awesome_rounded,
    ),
    (
      id: 'ledger',
      label: '公共账本',
      short: '账本',
      icon: Icons.receipt_long_outlined,
      selected: Icons.receipt_long_rounded,
    ),
    (
      id: 'daily',
      label: '寝室日常',
      short: '日常',
      icon: Icons.dashboard_outlined,
      selected: Icons.dashboard_rounded,
    ),
    (
      id: 'tools',
      label: '寝室工具箱',
      short: '工具',
      icon: Icons.casino_outlined,
      selected: Icons.casino_rounded,
    ),
  ];

  int get _selectedDestinationIndex => switch (_selected) {
    StartupPage.ai => 0,
    StartupPage.ledger => 1,
    StartupPage.chores || StartupPage.supplies || StartupPage.matters => 2,
    StartupPage.tools => 3,
  };

  void _selectDestination(int index) {
    setState(() {
      _selected = switch (index) {
        0 => StartupPage.ai,
        1 => StartupPage.ledger,
        2 => _dailyTab,
        _ => StartupPage.tools,
      };
    });
  }

  void _selectDailyTab(StartupPage tab) {
    setState(() {
      _dailyTab = tab;
      _selected = tab;
    });
  }

  void _showMe(BuildContext context) => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => MePage(controller: widget.controller)),
  );

  void _syncAppearance() {
    final mode = widget.controller.repository.appearanceMode;
    final prefs = widget.controller.repository.preferences;
    if (_mode.value != mode) _mode.value = mode;
    if (_palette != prefs.themePalette ||
        _eink != prefs.einkMode ||
        (_uiScale - prefs.uiScale).abs() > 0.001) {
      setState(() {
        _palette = prefs.themePalette;
        _eink = prefs.einkMode;
        _uiScale = prefs.uiScale;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_syncAppearance);
  }

  @override
  void didUpdateWidget(covariant DormApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncAppearance);
      widget.controller.addListener(_syncAppearance);
      _syncAppearance();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_syncAppearance);
    _mode.dispose();
    super.dispose();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    final cloud = widget.controller.cloud;
    if (cloud == null || !cloud.hasPendingWork) {
      return AppExitResponse.exit;
    }
    if (_exitDialogOpen) return AppExitResponse.cancel;
    final dialogContext = _navigatorKey.currentContext;
    if (dialogContext == null || !dialogContext.mounted) {
      return AppExitResponse.exit;
    }
    _exitDialogOpen = true;
    try {
      final decision = await showDialog<String>(
        context: dialogContext,
        barrierDismissible: false,
        builder: (context) => _ExitSyncDialog(cloud: cloud),
      );
      if (decision == 'exit') return AppExitResponse.exit;
      return AppExitResponse.cancel;
    } finally {
      _exitDialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppearanceMode>(
    valueListenable: _mode,
    builder: (context, mode, _) => MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: dormFullName,
      theme: dormTheme(Brightness.light, palette: _palette, eink: _eink),
      darkTheme: dormTheme(Brightness.dark, palette: _palette, eink: _eink),
      themeMode: switch (mode) {
        AppearanceMode.system => ThemeMode.system,
        AppearanceMode.light => ThemeMode.light,
        AppearanceMode.dark => ThemeMode.dark,
      },
      builder: (context, child) {
        final inner = child ?? const SizedBox.shrink();
        final mediaQuery = MediaQuery.of(context);
        final shortcuts = DormUiScaleScope(
          scale: _uiScale,
          onAdjust: widget.controller.adjustUiScale,
          onReset: widget.controller.resetUiScale,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.equal,
                control: true,
              ): () =>
                  widget.controller.adjustUiScale(1),
              const SingleActivator(
                LogicalKeyboardKey.equal,
                control: true,
                shift: true,
              ): () =>
                  widget.controller.adjustUiScale(1),
              const SingleActivator(
                LogicalKeyboardKey.add,
                control: true,
              ): () =>
                  widget.controller.adjustUiScale(1),
              const SingleActivator(
                LogicalKeyboardKey.numpadAdd,
                control: true,
              ): () =>
                  widget.controller.adjustUiScale(1),
              const SingleActivator(
                LogicalKeyboardKey.minus,
                control: true,
              ): () =>
                  widget.controller.adjustUiScale(-1),
              const SingleActivator(
                LogicalKeyboardKey.numpadSubtract,
                control: true,
              ): () =>
                  widget.controller.adjustUiScale(-1),
              const SingleActivator(
                LogicalKeyboardKey.digit0,
                control: true,
              ): () =>
                  widget.controller.resetUiScale(),
              const SingleActivator(
                LogicalKeyboardKey.numpad0,
                control: true,
              ): () =>
                  widget.controller.resetUiScale(),
            },
            child: inner,
          ),
        );
        final withAnimationMode = _eink
            ? MediaQuery(
                data: mediaQuery.copyWith(disableAnimations: true),
                child: shortcuts,
              )
            : shortcuts;
        if ((_uiScale - 1.0).abs() < 0.001) return withAnimationMode;
        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            if (!width.isFinite ||
                !height.isFinite ||
                width <= 0 ||
                height <= 0) {
              return withAnimationMode;
            }
            final scaledWidth = width / _uiScale;
            final scaledHeight = height / _uiScale;
            return SizedBox(
              width: width,
              height: height,
              child: FittedBox(
                fit: BoxFit.fill,
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: scaledWidth,
                  height: scaledHeight,
                  child: MediaQuery(
                    data: mediaQuery.copyWith(
                      size: Size(scaledWidth, scaledHeight),
                      padding: mediaQuery.padding / _uiScale,
                      viewPadding: mediaQuery.viewPadding / _uiScale,
                      viewInsets: mediaQuery.viewInsets / _uiScale,
                      systemGestureInsets:
                          mediaQuery.systemGestureInsets / _uiScale,
                      devicePixelRatio: mediaQuery.devicePixelRatio * _uiScale,
                      disableAnimations: _eink
                          ? true
                          : mediaQuery.disableAnimations,
                    ),
                    child: shortcuts,
                  ),
                ),
              ),
            );
          },
        );
      },
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 830;
          final theme = Theme.of(context);
          final page = PageStorage(
            bucket: _storage,
            child: switch (_selected) {
              StartupPage.ai => AiFlashNotePage(controller: widget.controller),
              StartupPage.ledger => LedgerPage(controller: widget.controller),
              StartupPage.chores ||
              StartupPage.supplies ||
              StartupPage.matters => _DailyHubPage(
                selected: _dailyTab,
                onSelected: _selectDailyTab,
                child: switch (_dailyTab) {
                  StartupPage.supplies => SuppliesPage(
                    controller: widget.controller,
                  ),
                  StartupPage.matters => MattersPage(
                    controller: widget.controller,
                  ),
                  _ => ChoresPage(controller: widget.controller),
                },
              ),
              StartupPage.tools => ToolsPage(controller: widget.controller),
            },
          );
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.digit1,
                control: true,
              ): () =>
                  _selectDestination(0),
              const SingleActivator(
                LogicalKeyboardKey.digit2,
                control: true,
              ): () =>
                  _selectDestination(1),
              const SingleActivator(
                LogicalKeyboardKey.digit3,
                control: true,
              ): () =>
                  _selectDestination(2),
              const SingleActivator(
                LogicalKeyboardKey.digit4,
                control: true,
              ): () =>
                  _selectDestination(3),
            },
            child: Scaffold(
              appBar: AppBar(
                title: Text(
                  desktop ? dormFullName : dormName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: desktop
                      ? null
                      : theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                ),
                actions: [
                  if (desktop)
                    TextButton.icon(
                      onPressed: () => showMembers(context, widget.controller),
                      icon: const Icon(Icons.groups_outlined),
                      label: const Text('成员'),
                    )
                  else
                    IconButton(
                      tooltip: '寝室成员',
                      icon: const Icon(Icons.groups_outlined),
                      onPressed: () => showMembers(context, widget.controller),
                    ),
                  if (desktop)
                    TextButton.icon(
                      onPressed: () => _showMe(context),
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('我'),
                    )
                  else
                    IconButton(
                      tooltip: '我',
                      icon: const Icon(Icons.account_circle_outlined),
                      onPressed: () => _showMe(context),
                    ),
                  SettingsAction(
                    controller: widget.controller,
                    themeMode: _mode,
                  ),
                  const SizedBox(width: 12),
                ],
              ),
              body: SafeArea(
                top: false,
                child: Row(
                  children: [
                    if (desktop) ...[
                      NavigationRail(
                        extended: true,
                        minExtendedWidth: 204,
                        backgroundColor: theme.colorScheme.surfaceContainerLow,
                        leading: const Padding(
                          padding: EdgeInsets.fromLTRB(12, 14, 12, 28),
                          child: _Brand(),
                        ),
                        trailing: Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: _LocalStatus(
                                controller: widget.controller,
                              ),
                            ),
                          ),
                        ),
                        destinations: [
                          for (final item in _destinations)
                            NavigationRailDestination(
                              icon: Icon(item.icon),
                              selectedIcon: Icon(item.selected),
                              label: Text(item.label),
                            ),
                        ],
                        selectedIndex: _selectedDestinationIndex,
                        onDestinationSelected: _selectDestination,
                      ),
                      const VerticalDivider(width: 1),
                    ],
                    Expanded(child: page),
                  ],
                ),
              ),
              bottomNavigationBar: desktop
                  ? null
                  : NavigationBar(
                      labelBehavior:
                          NavigationDestinationLabelBehavior.alwaysShow,
                      selectedIndex: _selectedDestinationIndex,
                      onDestinationSelected: _selectDestination,
                      destinations: [
                        for (final item in _destinations)
                          NavigationDestination(
                            icon: Icon(item.icon),
                            selectedIcon: Icon(item.selected),
                            label: item.short,
                          ),
                      ],
                    ),
            ),
          );
        },
      ),
    ),
  );
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            Icons.other_houses_rounded,
            color: theme.colorScheme.onPrimary,
            size: 22,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          dormName,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
            letterSpacing: -0.8,
          ),
        ),
      ],
    );
  }
}

class _ExitSyncDialog extends StatefulWidget {
  const _ExitSyncDialog({required this.cloud});

  final CloudSync cloud;

  @override
  State<_ExitSyncDialog> createState() => _ExitSyncDialogState();
}

class _ExitSyncDialogState extends State<_ExitSyncDialog> {
  bool _waiting = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.cloud,
      builder: (context, _) {
        final pending = widget.cloud.hasPendingWork;
        if (!pending && !_waiting) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) Navigator.of(context).pop('exit');
          });
        }
        return AlertDialog(
          title: const Text('云同步尚未完成'),
          content: Row(
            spacing: 12,
            children: [
              if (pending || _waiting)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              Expanded(
                child: Text(
                  _waiting
                      ? '正在等待云同步完成，完成后将自动退出…'
                      : '当前仍有数据正在同步到云端，直接退出可能导致本次修改未上传。',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: _waiting
                  ? null
                  : () => Navigator.of(context).pop('cancel'),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('exit'),
              child: const Text('仍要退出'),
            ),
            FilledButton(
              onPressed: _waiting
                  ? null
                  : () async {
                      setState(() => _waiting = true);
                      await widget.cloud.flush();
                      if (context.mounted) {
                        Navigator.of(context).pop('exit');
                      }
                    },
              child: Text(_waiting ? '同步中…' : '等待完成并退出'),
            ),
          ],
        );
      },
    );
  }
}

class _LocalStatus extends StatelessWidget {
  const _LocalStatus({required this.controller});

  final DormController controller;

  @override
  Widget build(BuildContext context) {
    final cloud = controller.cloud;
    return ListenableBuilder(
      listenable: cloud ?? controller,
      builder: (context, _) {
        final colors = Theme.of(context).colorScheme;
        final (icon, label, color) = switch (cloud) {
          final c? when c.busy => (
            Icons.sync_rounded,
            '正在云同步…',
            colors.primary,
          ),
          final c? when c.conflict != null => (
            Icons.warning_amber_rounded,
            '云同步有冲突',
            colors.error,
          ),
          final c? when c.error != null => (
            Icons.cloud_off_rounded,
            '云同步异常',
            colors.error,
          ),
          final c? when c.settings != null => (
            Icons.cloud_done_outlined,
            '已启用云同步',
            colors.primary,
          ),
          _ => (Icons.storage_rounded, '本机离线存储', colors.primary),
        };
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color == colors.error ? color : null),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DailyHubPage extends StatelessWidget {
  const _DailyHubPage({
    required this.selected,
    required this.onSelected,
    required this.child,
  });

  final StartupPage selected;
  final ValueChanged<StartupPage> onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 12 : 24,
            10,
            compact ? 12 : 24,
            10,
          ),
          child: Align(
            alignment: compact ? Alignment.center : Alignment.centerLeft,
            child: SegmentedButton<StartupPage>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: StartupPage.chores,
                  icon: Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text('卫生排班'),
                ),
                ButtonSegment(
                  value: StartupPage.supplies,
                  icon: Icon(Icons.inventory_2_outlined, size: 18),
                  label: Text('公共物资'),
                ),
                ButtonSegment(
                  value: StartupPage.matters,
                  icon: Icon(Icons.view_kanban_outlined, size: 18),
                  label: Text('寝室事务'),
                ),
              ],
              selected: {selected},
              onSelectionChanged: (choice) {
                if (choice.isNotEmpty) onSelected(choice.single);
              },
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(child: child),
      ],
    );
  }
}
