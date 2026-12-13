import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/ai_flash_note.dart';
import '../domain/clipboard_image.dart';
import '../domain/ledger.dart';
import '../domain/models.dart';
import '../game/bot_api.dart';
import '../game/bot_profile.dart';
import 'bot_api_dialog.dart';
import 'common.dart';
import 'members_dialog.dart';
import 'save_document.dart';

enum _FlashTab { flash, groupOrder }

class AiFlashNotePage extends StatefulWidget {
  const AiFlashNotePage({
    super.key,
    required this.controller,
    this.initialGroupOrder = false,
  });

  final DormController controller;
  final bool initialGroupOrder;

  @override
  State<AiFlashNotePage> createState() => _AiFlashNotePageState();
}

class _AiFlashNotePageState extends State<AiFlashNotePage> {
  final _clipboardImage = const ClipboardImageService();
  final _aiService = const AiFlashNoteService();

  late _FlashTab _tab = widget.initialGroupOrder
      ? _FlashTab.groupOrder
      : _FlashTab.flash;

  // Tab 1: AI Flash Note (Multimodal Vision + Follow-up)
  final _inputCtrl = TextEditingController();
  final _inputFocus = FocusNode();
  final _followUpCtrl = TextEditingController();
  Uint8List? _attachedImageBytes;
  String _attachedImageMime = 'image/png';
  String? _attachedImageName;
  bool _pasteBusy = false;
  bool _aiBusy = false;
  String? _statusError;
  FlashNoteResult? _result;
  List<FlashBillDraft> _billDrafts = [];
  List<FlashMatterDraft> _matterDrafts = [];
  final Map<String, int> _unknownMappings = {};
  final Set<int> _followUpParticipants = {};
  int? _followUpPayerId;

  // Tab 2: Group Order Calculator
  final _shopCtrl = TextEditingController(text: '外卖拼单');
  final _discountCtrl = TextEditingController(text: '15');
  final _extraFeeCtrl = TextEditingController(text: '5');
  int? _groupPayerId;
  DateTime _groupOrderTime = DateTime.now();
  final Map<int, TextEditingController> _priceCtrls = {};
  final Map<int, TextEditingController> _itemCtrls = {};

  @override
  void initState() {
    super.initState();
    _syncGroupMembers();
    _inputFocus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  void _syncGroupMembers() {
    final active = _activeMembers;
    if (active.isEmpty) return;
    _groupPayerId ??= active.first.id;
    if (!active.any((m) => m.id == _groupPayerId)) {
      _groupPayerId = active.first.id;
    }
    for (final m in active) {
      _priceCtrls.putIfAbsent(m.id, TextEditingController.new);
      _itemCtrls.putIfAbsent(m.id, TextEditingController.new);
    }
  }

  List<Member> get _activeMembers => widget.controller.repository
      .members()
      .where((m) => m.active)
      .toList(growable: false);

  @override
  void dispose() {
    _inputCtrl.dispose();
    _inputFocus.dispose();
    _followUpCtrl.dispose();
    _shopCtrl.dispose();
    _discountCtrl.dispose();
    _extraFeeCtrl.dispose();
    for (final c in _priceCtrls.values) {
      c.dispose();
    }
    for (final c in _itemCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _mimeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.bmp')) return 'image/bmp';
    return 'image/png';
  }

  void _attachImage(
    Uint8List bytes, {
    required String name,
    required String mime,
  }) {
    setState(() {
      _attachedImageBytes = bytes;
      _attachedImageName = name;
      _attachedImageMime = mime;
      _statusError = null;
    });
  }

  void _clearAttachment() {
    setState(() {
      _attachedImageBytes = null;
      _attachedImageName = null;
    });
  }

  Future<void> _pickImage() async {
    const group = XTypeGroup(
      label: '图片截图',
      extensions: ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
    );
    final picked = await openFile(acceptedTypeGroups: const [group]);
    if (picked == null) return;
    final bytes = await File(picked.path).readAsBytes();
    if (!mounted) return;
    _attachImage(bytes, name: picked.name, mime: _mimeFromPath(picked.path));
  }

  Future<void> _pasteClipboardImage() async {
    setState(() {
      _pasteBusy = true;
      _statusError = null;
    });
    try {
      final bytes = await _clipboardImage.readClipboardImageBytes();
      if (!mounted) return;
      _attachImage(bytes, name: '剪贴板截图.png', mime: 'image/png');
    } on ClipboardImageException catch (e) {
      if (mounted) setState(() => _statusError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _statusError = errorText(e, fallback: '读取剪贴板图片失败'));
      }
    } finally {
      if (mounted) setState(() => _pasteBusy = false);
    }
  }

  Future<void> _handlePasteShortcut() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text;
      if (text != null && text.isNotEmpty) {
        if (!mounted) return;
        final value = _inputCtrl.value;
        final sel = value.selection;
        final nextText = sel.isValid
            ? value.text.replaceRange(sel.start, sel.end, text)
            : '${value.text}$text';
        final offset = sel.isValid ? sel.start + text.length : nextText.length;
        setState(() {
          _inputCtrl.value = TextEditingValue(
            text: nextText,
            selection: TextSelection.collapsed(offset: offset),
          );
        });
        return;
      }
    } catch (_) {}

    if (_clipboardImage.supportsClipboardImage) {
      final bytes = await _clipboardImage.tryReadClipboardImageBytes();
      if (bytes != null && mounted) {
        _attachImage(bytes, name: '剪贴板截图.png', mime: 'image/png');
      }
    }
  }

  void _showAttachmentPreviewDialog() {
    final bytes = _attachedImageBytes;
    if (bytes == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _attachedImageName ?? '截图预览',
                        style: Theme.of(context).textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runParse({
    required bool useAi,
    String? followUpAnswer,
  }) async {
    final text = _inputCtrl.text.trim();
    final hasImage = _attachedImageBytes != null;
    if (text.isEmpty && !(useAi && hasImage)) {
      setState(() => _statusError = '请先输入文字或 Ctrl+V 粘贴截图');
      return;
    }
    final members = _activeMembers;
    if (members.isEmpty) {
      setState(() => _statusError = '请先添加寝室成员后再记账');
      return;
    }
    if (useAi) {
      final profile = BotProfile.fromPreferences(
        widget.controller.repository.preferences,
      );
      if (!profile.usable) {
        await showBotApiDialog(context, widget.controller);
        if (!mounted) return;
        final updated = BotProfile.fromPreferences(
          widget.controller.repository.preferences,
        );
        if (!updated.usable) return;
      }
    }
    setState(() {
      _aiBusy = true;
      _statusError = null;
    });
    try {
      final FlashNoteResult parsed;
      if (useAi) {
        final profile = BotProfile.fromPreferences(
          widget.controller.repository.preferences,
        );
        parsed = await _aiService.parseWithAi(
          profile: profile,
          input: text,
          members: members,
          imageBytes: hasImage ? _attachedImageBytes : null,
          imageMimeType: _attachedImageMime,
          previousQuestions: _result?.followUpQuestions ?? const [],
          followUpAnswer: followUpAnswer,
        );
      } else {
        parsed = _aiService.parseLocally(input: text, members: members);
      }
      if (!mounted) return;
      setState(() {
        _result = parsed;
        _billDrafts = List.of(parsed.bills);
        _matterDrafts = List.of(parsed.matters);
        _unknownMappings.clear();
        _followUpParticipants.clear();
        _followUpPayerId = null;
        if (followUpAnswer != null) _followUpCtrl.clear();
      });
    } on BotHttpException catch (e) {
      if (mounted) setState(() => _statusError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _statusError = errorText(e, fallback: '解析失败，请稍后重试'));
      }
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  void _commitParsedDrafts() {
    final selectedBills = _billDrafts.where((b) => b.selected).toList();
    final selectedMatters = _matterDrafts.where((m) => m.selected).toList();
    if (selectedBills.isEmpty && selectedMatters.isEmpty) {
      notify(context, '请至少勾选一条账单或事务');
      return;
    }
    if (selectedBills.any(
      (b) =>
          !b.isGroupOrder &&
          b.effectiveSharedCents > 0 &&
          b.participantIds.isEmpty,
    )) {
      notify(context, '请先确认账单参与平摊的成员后再写入');
      return;
    }
    try {
      widget.controller.write(() {
        for (final bill in selectedBills) {
          widget.controller.repository.addBill(bill.toBillDraft());
        }
        for (final matter in selectedMatters) {
          widget.controller.repository.saveMatter(matter.toMatterDraft());
        }
      });
      notify(
        context,
        '已一键入库：${selectedBills.length} 笔账单、${selectedMatters.length} 条事务',
      );
      setState(() {
        _result = null;
        _billDrafts = [];
        _matterDrafts = [];
        _followUpCtrl.clear();
      });
    } catch (e) {
      notify(context, errorText(e, fallback: '写入失败'));
    }
  }

  int _parseYuanField(TextEditingController ctrl) {
    final cleaned = ctrl.text.trim().replaceAll(RegExp(r'[^0-9.]'), '');
    final value = double.tryParse(cleaned);
    if (value == null || value <= 0) return 0;
    return (value * 100).round();
  }

  GroupOrderBreakdown _currentGroupBreakdown() {
    final active = _activeMembers;
    final items = <GroupOrderItem>[];
    for (final m in active) {
      final cents = _parseYuanField(_priceCtrls[m.id]!);
      if (cents > 0) {
        items.add(
          GroupOrderItem(
            memberId: m.id,
            memberName: m.name,
            originalCents: cents,
            itemName: _itemCtrls[m.id]!.text.trim(),
          ),
        );
      }
    }
    return calculateGroupOrder(
      items: items,
      discountCents: _parseYuanField(_discountCtrl),
      extraFeeCents: _parseYuanField(_extraFeeCtrl),
    );
  }

  void _saveGroupOrderToLedger() {
    final breakdown = _currentGroupBreakdown();
    final payerId = _groupPayerId;
    if (breakdown.shares.isEmpty || payerId == null) {
      notify(context, '请至少为一位室友填写菜品原价');
      return;
    }
    final title = _shopCtrl.text.trim().isEmpty ? '外卖拼单' : _shopCtrl.text.trim();
    try {
      widget.controller.write(() {
        widget.controller.repository.addBill(
          breakdown.toBillDraft(
            title: title,
            payerId: payerId,
            createdAt: _groupOrderTime,
          ),
        );
      });
      notify(context, '拼单账单「$title」已按比例精准入账');
    } catch (e) {
      notify(context, errorText(e, fallback: '记账失败'));
    }
  }

  void _fillSamplePrompt(String sample) {
    setState(() {
      _statusError = null;
      _inputCtrl.text = sample;
    });
  }

  String _formatDateTime(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  Future<DateTime?> _pickDateTime(DateTime initial) async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (pickedDate == null || !mounted) return null;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime?.hour ?? initial.hour,
      pickedTime?.minute ?? initial.minute,
    );
  }

  Future<void> _editBillDraftInline(int index, List<Member> members) async {
    final draft = _billDrafts[index];
    final titleCtrl = TextEditingController(text: draft.title);
    final sharedCtrl = TextEditingController(
      text: (draft.effectiveSharedCents / 100).toStringAsFixed(2),
    );
    final selectedIds = Set<int>.of(draft.participantIds);
    var billTime = draft.createdAt ?? DateTime.now();
    var timeEdited = draft.createdAt != null;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('微调账单草稿'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: '账单标题'),
                  ),
                  if (!draft.isGroupOrder)
                    TextField(
                      controller: sharedCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '公共平摊金额（元）',
                        prefixText: '¥ ',
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text('消费时间：${_formatDateTime(billTime)}'),
                      ),
                      TextButton(
                        onPressed: () async {
                          final next = await _pickDateTime(billTime);
                          if (next != null) {
                            setModalState(() {
                              billTime = next;
                              timeEdited = true;
                            });
                          }
                        },
                        child: const Text('修改时间'),
                      ),
                    ],
                  ),
                  if (!draft.isGroupOrder) ...[
                    const Text('参与平摊成员'),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in members)
                          FilterChip(
                            label: Text(m.name),
                            selected: selectedIds.contains(m.id),
                            onSelected: (v) => setModalState(() {
                              if (v) {
                                selectedIds.add(m.id);
                              } else if (selectedIds.length > 1) {
                                selectedIds.remove(m.id);
                              }
                            }),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('应用修改'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      final newTitle = titleCtrl.text.trim().isEmpty
          ? draft.title
          : titleCtrl.text.trim();
      final newShared = draft.isGroupOrder
          ? 0
          : _parseYuanField(sharedCtrl);
      final personalSum = draft.personalAmounts.values.fold<int>(
        0,
        (a, b) => a + b,
      );
      setState(() {
        _billDrafts[index] = draft.copyWith(
          title: newTitle,
          sharedCents: draft.isGroupOrder ? draft.sharedCents : newShared,
          totalCents: draft.isGroupOrder
              ? draft.totalCents
              : newShared + personalSum,
          participantIds: draft.isGroupOrder
              ? draft.participantIds
              : selectedIds.toList(),
          participantsUnknown: draft.isGroupOrder
              ? draft.participantsUnknown
              : selectedIds.isEmpty,
          createdAt: timeEdited ? billTime : null,
        );
      });
    }
    titleCtrl.dispose();
    sharedCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        _syncGroupMembers();
        final members = _activeMembers;
        final profile = BotProfile.fromPreferences(
          widget.controller.repository.preferences,
        );
        return Scaffold(
          appBar: AppBar(
            title: const Text('AI 闪记 & 外卖拼单'),
            actions: [
              TextButton.icon(
                onPressed: () => showBotApiDialog(context, widget.controller),
                icon: const Icon(Icons.tune_outlined),
                label: Text(
                  profile.usable ? '${profile.provider.label} · 设置' : '配置 AI',
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: PageBody(
            storageKey: 'ai_flash_note',
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: panelGap),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<_FlashTab>(
                    segments: const [
                      ButtonSegment(
                        value: _FlashTab.flash,
                        icon: Icon(Icons.auto_awesome_outlined),
                        label: Text('AI 闪记'),
                      ),
                      ButtonSegment(
                        value: _FlashTab.groupOrder,
                        icon: Icon(Icons.receipt_long_outlined),
                        label: Text('外卖拼单 & 复古小票'),
                      ),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.single),
                  ),
                ),
              ),
              if (members.isEmpty)
                EmptyPanel(
                  icon: Icons.group_add_outlined,
                  title: '还没有寝室成员',
                  detail: '先添加寝室成员，AI 闪记和拼单计算才能自动匹配付款人与分摊人。',
                  action: FilledButton.icon(
                    onPressed: () => showMembers(context, widget.controller),
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('添加室友'),
                  ),
                )
              else if (_tab == _FlashTab.flash)
                _buildFlashTab(context, profile, members)
              else
                _buildGroupOrderTab(context, members),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFlashTab(
    BuildContext context,
    BotProfile profile,
    List<Member> members,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sampleNames = members.map((m) => m.name).toList();
    final n1 = sampleNames.isNotEmpty ? sampleNames[0] : '室友A';
    final n2 = sampleNames.length > 1 ? sampleNames[1] : '室友B';
    final n3 = sampleNames.length > 2 ? sampleNames[2] : '室友C';

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyV, control: true):
            _handlePasteShortcut,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true):
            _handlePasteShortcut,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: panelGap,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Row(
                    children: [
                      Icon(
                        profile.usable
                            ? Icons.bolt_rounded
                            : Icons.key_off_outlined,
                        color: profile.usable ? colors.primary : colors.outline,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          profile.usable
                              ? '${profile.provider.label} · ${profile.model}'
                              : '未配置 AI 模型',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            showBotApiDialog(context, widget.controller),
                        child: Text(profile.usable ? '模型设置' : '去配置'),
                      ),
                    ],
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _inputFocus.hasFocus
                            ? colors.primary
                            : colors.outlineVariant,
                        width: _inputFocus.hasFocus ? 1.6 : 1.0,
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        if (_attachedImageBytes != null)
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest.withValues(
                                alpha: 0.55,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              spacing: 10,
                              children: [
                                InkWell(
                                  onTap: _showAttachmentPreviewDialog,
                                  borderRadius: BorderRadius.circular(6),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.memory(
                                      _attachedImageBytes!,
                                      width: 52,
                                      height: 52,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 2,
                                    children: [
                                      Text(
                                        _attachedImageName ?? '剪贴板截图.png',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '图片附件 · 解析时将由多模态模型直接识别',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(color: colors.primary),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: '移除附件',
                                  iconSize: 18,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _clearAttachment,
                                  icon: const Icon(Icons.close),
                                ),
                              ],
                            ),
                          ),
                        Actions(
                          actions: <Type, Action<Intent>>{
                            PasteTextIntent: CallbackAction<PasteTextIntent>(
                              onInvoke: (_) {
                                _handlePasteShortcut();
                                return null;
                              },
                            ),
                          },
                          child: TextField(
                            controller: _inputCtrl,
                            focusNode: _inputFocus,
                            minLines: _attachedImageBytes != null ? 2 : 4,
                            maxLines: 8,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 4,
                              ),
                              hintText: _attachedImageBytes != null
                                  ? '可补充说明（例如：张三付的、昨天晚上的）…'
                                  : '输入记账内容、粘贴聊天记录，或直接 Ctrl+V 粘贴截图\n例如：昨天三个人吃疯狂星期四花了105，其中3块是$n1单独的',
                              suffixIcon: _inputCtrl.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '清空文字',
                                      onPressed: () => setState(() {
                                        _inputCtrl.clear();
                                        _statusError = null;
                                      }),
                                      icon: const Icon(Icons.clear),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pasteBusy ? null : _pickImage,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: const Text('添加截图'),
                      ),
                      if (_clipboardImage.supportsClipboardImage)
                        OutlinedButton.icon(
                          onPressed: _pasteBusy ? null : _pasteClipboardImage,
                          icon: const Icon(Icons.content_paste_go_outlined),
                          label: const Text('粘贴截图'),
                        ),
                      FilledButton.icon(
                        onPressed: _aiBusy
                            ? null
                            : () => _runParse(useAi: true),
                        icon: _aiBusy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                profile.usable
                                    ? Icons.auto_awesome
                                    : Icons.tune_outlined,
                              ),
                        label: Text(
                          _aiBusy
                              ? 'AI 解析中…'
                              : profile.usable
                              ? 'AI 智能解析'
                              : '配置 AI 并解析',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _aiBusy
                            ? null
                            : () => _runParse(useAi: false),
                        icon: const Icon(Icons.offline_bolt_outlined),
                        label: const Text('离线规则解析'),
                      ),
                    ],
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('快速填入示例：', style: theme.textTheme.labelMedium),
                    ActionChip(
                      label: const Text('昨天聚餐 + 个人专属'),
                      onPressed: () => _fillSamplePrompt(
                        '昨天$n1、$n2、$n3出去吃疯狂星期四花了105，其中3块是$n1单独的',
                      ),
                    ),
                    ActionChip(
                      label: const Text('水费 + 倒垃圾提醒'),
                      onPressed: () => _fillSamplePrompt(
                        '刚才$n1垫付了36块买两桶水大家平摊，明天提醒$n2倒垃圾并交电费',
                      ),
                    ),
                    ActionChip(
                      label: const Text('外卖拼单满减'),
                      onPressed: () => _fillSamplePrompt(
                        '中午拼单黄焖鸡外卖，$n1付的钱：$n1点了24元，$n2点了19元，$n3点了17元，满50减15，配送加包装费一共6元',
                      ),
                    ),
                  ],
                ),
                if (_statusError != null)
                  Text(
                    _statusError!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_result != null) ...[
          if (_result!.followUpQuestions.isNotEmpty ||
              _result!.unknownMembers.isNotEmpty)
            _buildFollowUpCard(
              context,
              members,
              _result!.followUpQuestions,
              _result!.unknownMembers,
            ),
          Card(
            color: colors.secondaryContainer.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _result!.usedAi
                        ? Icons.chat_bubble_outline_rounded
                        : Icons.tips_and_updates_outlined,
                    color: colors.onSecondaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _result!.commentary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (var i = 0; i < _billDrafts.length; i++)
            _buildBillDraftCard(context, i, _billDrafts[i], members),
          for (var i = 0; i < _matterDrafts.length; i++)
            _buildMatterDraftCard(context, i, _matterDrafts[i]),
          if (_billDrafts.isNotEmpty || _matterDrafts.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _commitParsedDrafts,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('一键写入 Dorm'),
              ),
            ),
        ],
      ],
      ),
    );
  }

  Widget _buildFollowUpCard(
    BuildContext context,
    List<Member> members,
    List<String> questions,
    List<String> unknownMembers,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasUnknown = unknownMembers.isNotEmpty;
    final askPayer = _billDrafts.any((b) => b.payerUnknown);
    final askParticipants = _billDrafts.any((b) => b.participantsUnknown);
    final multiConfirm = hasUnknown || askParticipants;
    final canSubmitMulti =
        _unknownMappings.isNotEmpty ||
        _followUpParticipants.isNotEmpty ||
        _followUpPayerId != null;

    return Card(
      color: colors.tertiaryContainer.withValues(alpha: 0.55),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              children: [
                Icon(
                  Icons.help_outline_rounded,
                  color: colors.onTertiaryContainer,
                ),
                const SizedBox(width: 8),
                Text(
                  '需要确认',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onTertiaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            for (final q in questions)
              Text(
                '• $q',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onTertiaryContainer,
                ),
              ),
            if (hasUnknown) ...[
              for (final name in unknownMembers)
                Row(
                  spacing: 10,
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        '「$name」',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.onTertiaryContainer,
                        ),
                      ),
                    ),
                    const Icon(Icons.arrow_forward, size: 16),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _unknownMappings[name],
                        isDense: true,
                        decoration: const InputDecoration(
                          hintText: '选择对应的寝室成员',
                          isDense: true,
                        ),
                        items: [
                          for (final m in members)
                            DropdownMenuItem(value: m.id, child: Text(m.name)),
                        ],
                        onChanged: (id) {
                          if (id != null) {
                            setState(() => _unknownMappings[name] = id);
                          }
                        },
                      ),
                    ),
                  ],
                ),
            ],
            if (askParticipants)
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '参与平摊：',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                  for (final m in members)
                    FilterChip(
                      label: Text(m.name),
                      selected: _followUpParticipants.contains(m.id),
                      onSelected: (v) => setState(() {
                        if (v) {
                          _followUpParticipants.add(m.id);
                        } else {
                          _followUpParticipants.remove(m.id);
                        }
                      }),
                    ),
                  ActionChip(
                    label: Text(
                      _followUpParticipants.length == members.length
                          ? '清空'
                          : '全员参加',
                    ),
                    onPressed: () => setState(() {
                      if (_followUpParticipants.length == members.length) {
                        _followUpParticipants.clear();
                      } else {
                        _followUpParticipants
                          ..clear()
                          ..addAll(members.map((m) => m.id));
                      }
                    }),
                  ),
                ],
              ),
            if (multiConfirm && askPayer)
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '付款人：',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.onTertiaryContainer,
                    ),
                  ),
                  for (final m in members)
                    ChoiceChip(
                      label: Text(m.name),
                      selected: _followUpPayerId == m.id,
                      onSelected: (v) => setState(
                        () => _followUpPayerId = v ? m.id : null,
                      ),
                    ),
                ],
              ),
            if (multiConfirm)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _aiBusy || !canSubmitMulti
                      ? null
                      : () {
                          final parts = <String>[];
                          if (_unknownMappings.isNotEmpty) {
                            final pairs = [
                              for (final entry in _unknownMappings.entries)
                                '${entry.key}对应${members.firstWhere((m) => m.id == entry.value).name}',
                            ];
                            parts.add('成员对应关系：${pairs.join('，')}');
                          }
                          if (_followUpParticipants.isNotEmpty) {
                            final names = [
                              for (final m in members)
                                if (_followUpParticipants.contains(m.id))
                                  m.name,
                            ];
                            parts.add('参与平摊的室友：${names.join('、')}');
                          }
                          if (_followUpPayerId != null) {
                            final payer = members
                                .where((m) => m.id == _followUpPayerId)
                                .firstOrNull;
                            if (payer != null) {
                              parts.add('付款人：${payer.name}');
                            }
                          }
                          _runParse(
                            useAi: true,
                            followUpAnswer: parts.join('；'),
                          );
                        },
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('确认并重算'),
                ),
              )
            else if (askPayer)
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final m in members)
                    ActionChip(
                      avatar: const Icon(Icons.person_outline, size: 16),
                      label: Text('${m.name}付的'),
                      onPressed: _aiBusy
                          ? null
                          : () => _runParse(
                              useAi: true,
                              followUpAnswer: '付款人是${m.name}',
                            ),
                    ),
                ],
              ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _followUpCtrl,
                    decoration: const InputDecoration(
                      labelText: '或直接输入补充说明',
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      if (v.trim().isNotEmpty && !_aiBusy) {
                        _runParse(useAi: true, followUpAnswer: v.trim());
                      }
                    },
                  ),
                ),
                FilledButton(
                  onPressed: _aiBusy
                      ? null
                      : () {
                          final ans = _followUpCtrl.text.trim();
                          if (ans.isNotEmpty) {
                            _runParse(useAi: true, followUpAnswer: ans);
                          }
                        },
                  child: const Text('补充并重算'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBillDraftCard(
    BuildContext context,
    int index,
    FlashBillDraft draft,
    List<Member> members,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final timeLabel = draft.createdAt == null
        ? '当前时间'
        : _formatDateTime(draft.createdAt!);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Checkbox(
                  value: draft.selected,
                  onChanged: (v) => setState(
                    () => _billDrafts[index] = draft.copyWith(
                      selected: v ?? true,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${draft.isGroupOrder ? '【拼单账单】' : '【公共账单】'}${draft.title}',
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        '总额 ${formatCents(draft.totalCents)} · 付款人：${draft.payerName}'
                        '${draft.payerUnknown ? '（待确认）' : ''} · $timeLabel',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: draft.payerUnknown ? colors.error : null,
                        ),
                      ),
                    ],
                  ),
                ),
                DropdownButton<int>(
                  value: draft.payerId,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final m in members)
                      DropdownMenuItem(value: m.id, child: Text(m.name)),
                  ],
                  onChanged: (id) {
                    if (id == null) return;
                    final m = members.firstWhere((e) => e.id == id);
                    setState(
                      () => _billDrafts[index] = draft.copyWith(
                        payerId: m.id,
                        payerName: m.name,
                        payerUnknown: false,
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: '微调标题、金额、分摊人与时间',
                  onPressed: () => _editBillDraftInline(index, members),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ),
            if (!draft.isGroupOrder) ...[
              const Divider(height: 8),
              if (draft.participantsUnknown && draft.participantIds.isEmpty)
                Text(
                  '参与成员：待确认（请在上方勾选参与平摊的室友）',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Text(
                  '公共平摊 ${formatCents(draft.effectiveSharedCents)}（${[for (final m in members) if (draft.participantIds.contains(m.id)) m.name].join('、')}）',
                  style: theme.textTheme.bodySmall,
                ),
              for (final entry in draft.personalAmounts.entries)
                Text(
                  '个人专属：${members.where((m) => m.id == entry.key).firstOrNull?.name ?? '成员'} +${formatCents(entry.value)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
            if (draft.groupBreakdown != null) ...[
              const Divider(height: 8),
              for (final share in draft.groupBreakdown!.shares)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${share.memberName}${share.itemName.isEmpty ? '' : ' · ${share.itemName}'}',
                      ),
                    ),
                    Text(
                      '原价 ${formatCents(share.originalCents)} → 实付 ${formatCents(share.finalCents)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _showReceiptDialog(
                  context,
                  title: draft.title,
                  payerName: draft.payerName,
                  breakdown: draft.toReceiptBreakdown(members),
                  commentary: _result?.commentary,
                  billTime: draft.createdAt,
                ),
                icon: const Icon(Icons.receipt_outlined),
                label: const Text('生成复古小票'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatterDraftCard(
    BuildContext context,
    int index,
    FlashMatterDraft draft,
  ) {
    final theme = Theme.of(context);
    final dueText = draft.due == null
        ? '无截止日期'
        : '${draft.due!.year}-${draft.due!.month.toString().padLeft(2, '0')}-${draft.due!.day.toString().padLeft(2, '0')}';
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () => _matterDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        title: Text('【待办事务】${draft.title}'),
        subtitle: Text(
          '负责人：${draft.ownerName ?? '未指定'} · $dueText'
          '${draft.urgent ? ' · 紧急' : ''}'
          '${draft.note.isEmpty ? '' : ' · ${draft.note}'}',
          style: theme.textTheme.bodySmall,
        ),
      ),
    );
  }

  Widget _buildGroupOrderTab(BuildContext context, List<Member> members) {
    final theme = Theme.of(context);
    final breakdown = _currentGroupBreakdown();
    final payer = members.firstWhere(
      (m) => m.id == _groupPayerId,
      orElse: () => members.first,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: panelGap,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  '按菜品原价比例精准摊平满减红包与配送包装费（精确到分）',
                  style: theme.textTheme.bodySmall,
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _shopCtrl,
                        decoration: const InputDecoration(
                          labelText: '店名 / 拼单标题',
                          hintText: '例如：老乡鸡拼单',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<int>(
                        initialValue: payer.id,
                        decoration: const InputDecoration(labelText: '付款人'),
                        items: [
                          for (final m in members)
                            DropdownMenuItem(value: m.id, child: Text(m.name)),
                        ],
                        onChanged: (id) {
                          if (id != null) setState(() => _groupPayerId = id);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 160,
                      child: TextField(
                        controller: _discountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: '总满减 / 红包（元）',
                          prefixText: '-¥ ',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 160,
                      child: TextField(
                        controller: _extraFeeCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: '配送 + 包装费（元）',
                          prefixText: '+¥ ',
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.schedule_outlined, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '消费时间：${_formatDateTime(_groupOrderTime)}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          setState(() => _groupOrderTime = DateTime.now()),
                      child: const Text('现在'),
                    ),
                    TextButton(
                      onPressed: () async {
                        final next = await _pickDateTime(_groupOrderTime);
                        if (next != null) {
                          setState(() => _groupOrderTime = next);
                        }
                      },
                      child: const Text('修改时间'),
                    ),
                  ],
                ),
                const Divider(),
                for (final m in members)
                  Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text(
                          m.name,
                          style: theme.textTheme.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _itemCtrls[m.id],
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: '菜品（可选）',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _priceCtrls[m.id],
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: '原价（元）',
                            prefixText: '¥',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text('实时分摊结果', style: theme.textTheme.titleMedium),
                if (breakdown.shares.isEmpty)
                  Text(
                    '在上方填入参与拼单室友的菜品原价，系统将实时计算每人应付金额。',
                    style: theme.textTheme.bodySmall,
                  )
                else ...[
                  Text(
                    '原价合计 ${formatCents(breakdown.subtotalCents)}'
                    '  -  优惠 ${formatCents(breakdown.discountCents)}'
                    '  +  运费包装 ${formatCents(breakdown.extraFeeCents)}'
                    '  =  实付 ${formatCents(breakdown.finalTotalCents)}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Divider(height: 8),
                  for (final share in breakdown.shares)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${share.memberName}${share.itemName.isEmpty ? '' : '（${share.itemName}）'}',
                          ),
                        ),
                        Text(
                          '原价 ${formatCents(share.originalCents)}  →  ',
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          formatCents(share.finalCents),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _showReceiptDialog(
                          context,
                          title: _shopCtrl.text.trim().isEmpty
                              ? '外卖拼单'
                              : _shopCtrl.text.trim(),
                          payerName: payer.name,
                          breakdown: breakdown,
                          billTime: _groupOrderTime,
                        ),
                        icon: const Icon(Icons.receipt_outlined),
                        label: const Text('生成复古小票（发群）'),
                      ),
                      FilledButton.icon(
                        onPressed: _saveGroupOrderToLedger,
                        icon: const Icon(Icons.add_task_outlined),
                        label: const Text('一键记入账本'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showReceiptDialog(
    BuildContext context, {
    required String title,
    required String payerName,
    required GroupOrderBreakdown breakdown,
    String? commentary,
    DateTime? billTime,
  }) async {
    final boundaryKey = GlobalKey();
    const dormName = 'DORM 寝室';
    final now = billTime ?? DateTime.now();
    final stamp = _formatDateTime(now);
    final saver = breakdown.biggestSaver;
    final hasDiscountOrFee =
        breakdown.discountCents > 0 || breakdown.extraFeeCents > 0;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('寝室账单复古小票'),
        content: SingleChildScrollView(
          child: RepaintBoundary(
            key: boundaryKey,
            child: Container(
              width: 320,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFCF2),
                border: Border.all(color: const Color(0xFFD6CEB8)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: Color(0xFF222222),
                  fontSize: 13,
                  height: 1.45,
                  fontFamilyFallback: ['NotoSansSC'],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '$dormName · 消费小票',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$title  |  $stamp',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF666666),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '----------------------------------------',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(color: Color(0xFF999999)),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('垫付金主：$payerName'),
                        Text('共 ${breakdown.shares.length} 人分摊'),
                      ],
                    ),
                    const Text(
                      '----------------------------------------',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(color: Color(0xFF999999)),
                    ),
                    const SizedBox(height: 4),
                    for (final share in breakdown.shares)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '${share.memberName}${share.itemName.isEmpty ? '' : ' · ${share.itemName}'}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  formatCents(share.finalCents),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (share.originalCents != share.finalCents)
                                  Text(
                                    '原 ${formatCents(share.originalCents)}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF777777),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    const Text(
                      '----------------------------------------',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(color: Color(0xFF999999)),
                    ),
                    if (hasDiscountOrFee) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('原价总计'),
                          Text(formatCents(breakdown.subtotalCents)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('满减/红包优惠'),
                          Text('-${formatCents(breakdown.discountCents)}'),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('配送与包装费'),
                          Text('+${formatCents(breakdown.extraFeeCents)}'),
                        ],
                      ),
                      const SizedBox(height: 4),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '实付总额',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          formatCents(breakdown.finalTotalCents),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECD8),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (saver != null)
                            Text(
                              '★ 本单最会凑单奖：${saver.memberName}（狂省 ${formatCents(-saver.deltaCents)}）',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          Text(
                            commentary != null && commentary.isNotEmpty
                                ? commentary
                                : '温馨提示：吃饱喝足别忘给 $payerName 转账，寝室和平从按时结账开始！',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Powered by Dorm · 寝室账单清晰透明',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10, color: Color(0xFF888888)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
          FilledButton.icon(
            onPressed: () async {
              try {
                final boundary =
                    boundaryKey.currentContext?.findRenderObject()
                        as RenderRepaintBoundary?;
                if (boundary == null) return;
                final image = await boundary.toImage(pixelRatio: 3.0);
                final data = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                if (data == null) return;
                final bytes = data.buffer.asUint8List();
                final safeName =
                    'dorm_receipt_${now.millisecondsSinceEpoch}.png';
                final saved = await saveDocument(
                  XFile.fromData(bytes, name: safeName, mimeType: 'image/png'),
                  name: safeName,
                  extension: 'png',
                  label: 'PNG 图片',
                  mimeType: 'image/png',
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                if (context.mounted && saved) {
                  notify(context, '复古小票已保存为 PNG，可直接发微信群');
                }
              } catch (e) {
                if (context.mounted) {
                  notify(context, errorText(e, fallback: '保存小票图片失败'));
                }
              }
            },
            icon: const Icon(Icons.download_outlined),
            label: const Text('保存 PNG 发群'),
          ),
        ],
      ),
    );
  }
}
