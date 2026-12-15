import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/draw.dart';
import '../../domain/ledger.dart';
import '../../domain/preferences.dart';
import '../common.dart';
import 'draw_ceremony.dart';
import 'group_board.dart';
import 'group_scene.dart';

class DrawCard extends StatefulWidget {
  const DrawCard({
    super.key,
    required this.mode,
    required this.members,
    required this.panelWidth,
    this.controller,
  });

  final DrawMode mode;
  final List<String> members;
  final double panelWidth;
  final DormController? controller;

  @override
  State<DrawCard> createState() => _DrawCardState();
}

class _DrawCardState extends State<DrawCard>
    with SingleTickerProviderStateMixin {
  final _random = Random.secure();
  final _stageKey = GlobalKey();
  late final _motion = AnimationController(vsync: this)
    ..addStatusListener(_finish);
  late var _requested = _teams ? 2 : 1;
  List<String>? _custom;
  String? _activePresetName;
  List<List<String>>? _pending;
  List<List<String>>? _result;
  bool _showCeremony = false;
  GroupScenePlan? _groupScene;
  List<int> _pickedSlots = const [];
  String? _error;

  bool get _teams => widget.mode == DrawMode.teams;
  List<String> get _roster => _custom ?? widget.members;

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  void _finish(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    setState(() {
      _result = _pending;
      _pending = null;
    });
  }

  void _setOptions({
    required List<String>? roster,
    required int count,
    String? presetName,
  }) {
    setState(() {
      _custom = roster;
      _activePresetName = roster == null ? null : presetName;
      _requested = count;
      if (_teams) {
        _result = null;
        _groupScene = null;
      }
      _error = null;
    });
  }

  Future<void> _savePreset() async {
    final controller = widget.controller;
    final entries = _custom;
    if (controller == null || entries == null || entries.isEmpty) return;
    var draft = _activePresetName ?? '';
    String? savedName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => EditorDialog(
        title: '保存抽签名单',
        action: '保存',
        fields: TextFormField(
          initialValue: draft,
          autofocus: true,
          maxLength: 24,
          decoration: const InputDecoration(
            labelText: '预设名称',
            hintText: '例如：谁拿外卖、周末去哪玩',
            helperText: '保存在本机，下次可直接点选复用',
          ),
          onChanged: (text) => draft = text,
        ),
        onSave: () {
          final name = draft.trim();
          if (name.isEmpty) throw const InputException('请输入预设名称');
          savedName = name;
        },
      ),
    );
    if (confirmed != true || savedName == null || !mounted) return;
    final name = savedName!;
    final snapshot = List<String>.unmodifiable(entries);
    controller.updatePreferences((prefs) {
      final next = [
        for (final preset in prefs.drawPresets)
          if (preset.name != name) preset,
        DrawPreset(name: name, entries: snapshot),
      ];
      return prefs.copyWith(drawPresets: next);
    });
    setState(() => _activePresetName = name);
    notify(context, '已保存「$name」');
  }

  void _deletePreset(String name) {
    final controller = widget.controller;
    if (controller == null) return;
    controller.updatePreferences((prefs) {
      final next = [
        for (final preset in prefs.drawPresets)
          if (preset.name != name) preset,
      ];
      return prefs.copyWith(drawPresets: next);
    });
    if (_activePresetName == name) {
      setState(() => _activePresetName = null);
    }
    notify(context, '已删除「$name」');
  }

  Future<void> _edit() async {
    var draft = _roster.join('\n');
    List<String>? applied;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => EditorDialog(
        title: _teams ? '编辑分组名单' : '编辑抽签名单',
        action: '使用名单',
        fields: TextFormField(
          initialValue: draft,
          minLines: 4,
          maxLines: 8,
          maxLength: 6200,
          decoration: const InputDecoration(
            labelText: '候选名单',
            helperText: '每行一个名字或选项，重复项会合并',
          ),
          onChanged: (text) => draft = text,
        ),
        onSave: () => applied = validateDrawEntries(drawEntries(draft)),
      ),
    );
    if (save == true && mounted) {
      _setOptions(roster: applied, count: _requested);
    }
  }

  void _run(int count) {
    if (_pending != null) return;
    try {
      final result = makeDraw(_roster, count, widget.mode, _random);
      final animate = !MediaQuery.disableAnimationsOf(context);
      setState(() {
        _error = null;
        _result = animate ? null : result;
        _pending = animate ? result : null;
        _showCeremony = !_teams && animate;
        _groupScene = _teams && animate
            ? GroupScenePlan(result, _roster)
            : null;
        if (_showCeremony) {
          final visible = min(
            result.single.length,
            DrawCeremony.maxDisplayedTickets,
          );
          const tickets = DrawCeremony.ticketCount;
          final first = _random.nextInt(tickets);
          _pickedSlots = [
            for (var index = 0; index < visible; index++)
              (first + index * tickets ~/ visible) % tickets,
          ];
        }
      });
      if (animate) {
        _motion.duration = Duration(
          milliseconds: _teams
              ? 2200 + min(360, (_groupScene?.packetCount ?? 0) * 16)
              : 2400 + (_pickedSlots.length - 1) * 150,
        );
        _motion.forward(from: 0);
      }
      if (animate && MediaQuery.sizeOf(context).width < 740) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_stageKey.currentContext case final stage?) {
            Scrollable.ensureVisible(
              stage,
              alignment: .15,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOut,
            );
          }
        });
      }
    } on InputException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _copy(List<List<String>> result) async {
    final text = _teams
        ? result.indexed
              .map((group) => '第 ${group.$1 + 1} 组  ${group.$2.join('、')}')
              .join('\n')
        : result.single.join('、');
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) notify(context, '已复制结果');
    } catch (error) {
      if (mounted) notify(context, errorText(error, fallback: '无法复制结果'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final roster = _roster;
    final savedPresets =
        widget.controller?.repository.preferences.drawPresets ??
        const <DrawPreset>[];
    final busy = _pending != null;
    final minimum = _teams ? 2 : 1;
    final limit = min(100, roster.length);
    final count = _requested.clamp(minimum, max(minimum, limit)).toInt();
    final valid = roster.length >= minimum && roster.length <= 100;
    final lower = roster.length ~/ count;
    final upper = lower + (roster.length % count == 0 ? 0 : 1);
    final controls = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _custom == null
                      ? '寝室成员 · ${roster.length} 人'
                      : '${_activePresetName ?? '自定义名单'} · ${roster.length} 项',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (widget.controller != null &&
                        _custom != null &&
                        _custom!.isNotEmpty)
                      TextButton.icon(
                        onPressed: busy ? null : _savePreset,
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: const Text('保存'),
                      ),
                    TextButton.icon(
                      onPressed: busy ? null : _edit,
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(roster.isEmpty ? '添加名单' : '编辑名单'),
                    ),
                  ],
                ),
              ],
            ),
            if (roster.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (final name in roster.take(8)) _label(name, colors),
                  if (roster.length > 8)
                    _label('+ ${roster.length - 8}', colors),
                ],
              ),
            if (_custom != null || !_teams || savedPresets.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (_custom != null)
                    ActionChip(
                      label: const Text('恢复室友名单'),
                      onPressed: busy
                          ? null
                          : () => _setOptions(roster: null, count: count),
                    ),
                  if (!_teams &&
                      !savedPresets.any((preset) => preset.name == '今晚吃什么'))
                    ActionChip(
                      label: const Text('今晚吃什么'),
                      onPressed: busy
                          ? null
                          : () => _setOptions(
                              roster: ['食堂', '麻辣烫', '饺子', '煲仔饭', '火锅'],
                              count: 1,
                              presetName: '今晚吃什么',
                            ),
                    ),
                  for (final preset in savedPresets)
                    InputChip(
                      label: Text(preset.name),
                      selected:
                          _custom != null && _activePresetName == preset.name,
                      onPressed: busy
                          ? null
                          : () => _setOptions(
                              roster: preset.entries,
                              count: count,
                              presetName: preset.name,
                            ),
                      onDeleted: busy ? null : () => _deletePreset(preset.name),
                      deleteButtonTooltipMessage: '删除预设',
                    ),
                ],
              ),
            const Divider(height: 1),
            if (valid)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_teams ? '组数' : '抽取数量'),
                  IconButton.outlined(
                    tooltip: _teams ? '减少组数' : '减少抽取数量',
                    onPressed: busy || count <= minimum
                        ? null
                        : () => _setOptions(roster: _custom, count: count - 1),
                    icon: const Icon(Icons.remove),
                  ),
                  Semantics(
                    label: _teams ? '$count 组' : '抽取 $count 项',
                    excludeSemantics: true,
                    child: SizedBox(
                      width: 24,
                      child: Text('$count', textAlign: TextAlign.center),
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: _teams ? '增加组数' : '增加抽取数量',
                    onPressed: busy || count >= limit
                        ? null
                        : () => _setOptions(roster: _custom, count: count + 1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            if (_teams && valid)
              Text(lower == upper ? '每组 $lower 人' : '每组 $lower 至 $upper 人'),
            if (!valid)
              Text(
                roster.length > 100
                    ? '名单最多支持 100 项'
                    : _teams
                    ? '至少需要 2 名成员，可以编辑名单添加。'
                    : '添加一份名单即可抽签。',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            FilledButton.icon(
              onPressed: busy || !valid ? null : () => _run(count),
              icon: Icon(
                _teams ? Icons.group_work_outlined : Icons.style_outlined,
              ),
              label: Text(
                busy
                    ? (_teams ? '分组中…' : '抽签中…')
                    : _result == null
                    ? (_teams ? '开始分组' : '开始抽签')
                    : (_teams ? '重新分组' : '再抽一次'),
              ),
            ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(error, style: TextStyle(color: colors.error)),
              ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final content = _output(context);
        final form = SizedBox(
          width: min(widget.panelWidth, constraints.maxWidth),
          child: controls,
        );
        if (content == null) {
          return Align(alignment: Alignment.topLeft, child: form);
        }
        if (constraints.maxWidth >= widget.panelWidth + panelGap + 300) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: panelGap,
            children: [
              form,
              Expanded(child: content),
            ],
          );
        }
        return Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.panelWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: panelGap,
              children: [form, content],
            ),
          ),
        );
      },
    );
  }

  Widget? _output(BuildContext context) {
    final draw = _pending ?? _result;
    if (draw == null) return null;

    if (_teams) {
      final running = _pending != null;
      return GroupBoard(
        key: _stageKey,
        groups: draw,
        animation: _motion,
        scene: _groupScene,
        onSkip: running ? () => _motion.value = 1 : null,
        onCopy: running ? null : () => _copy(draw),
      );
    }

    return Card(
      key: _stageKey,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_showCeremony)
            AnimatedBuilder(
              animation: _motion,
              builder: (context, _) => DrawCeremony(
                progress: _pending == null ? 1 : _motion.value,
                results: draw.single,
                pickedSlots: _pickedSlots,
              ),
            ),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '抽签结果',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final name in draw.single)
                        Chip(
                          label: Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _copy(draw),
                      icon: const Icon(Icons.copy_outlined),
                      label: const Text('复制结果'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _label(String name, ColorScheme colors) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}
