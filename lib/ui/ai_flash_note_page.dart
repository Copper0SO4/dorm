import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/ai_flash_note.dart';
import '../domain/clipboard_image.dart';
import '../domain/ledger.dart';
import '../domain/models.dart';
import '../domain/schedule.dart';
import '../game/bot_api.dart';
import '../game/bot_profile.dart';
import 'bot_api_dialog.dart';
import 'common.dart';
import 'members_dialog.dart';

class AiFlashNotePage extends StatefulWidget {
  const AiFlashNotePage({super.key, required this.controller});

  final DormController controller;

  @override
  State<AiFlashNotePage> createState() => _AiFlashNotePageState();
}

class _AiFlashNotePageState extends State<AiFlashNotePage> {
  final _clipboardImage = const ClipboardImageService();
  final _aiService = const AiFlashNoteService();

  final _inputCtrl = TextEditingController();
  late final _inputFocus = FocusNode(onKeyEvent: _handleInputKeyEvent);
  final _followUpCtrl = TextEditingController();

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) return KeyEventResult.ignored;
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final composing = _inputCtrl.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (!_aiBusy) {
      _runParse();
    }
    return KeyEventResult.handled;
  }

  Uint8List? _attachedImageBytes;
  String _attachedImageMime = 'image/png';
  String? _attachedImageName;
  bool _pasteBusy = false;
  bool _aiBusy = false;
  String? _statusError;

  FlashNoteResult? _result;
  List<FlashBillDraft> _billDrafts = [];
  List<FlashBillPaymentDraft> _paymentDrafts = [];
  List<FlashSettlementDraft> _settlementDrafts = [];
  List<FlashBillDeleteDraft> _billDeleteDrafts = [];
  List<FlashMatterDraft> _matterDrafts = [];
  List<FlashMatterUpdateDraft> _matterUpdateDrafts = [];
  List<FlashChoreActionDraft> _choreDrafts = [];
  List<FlashSupplyActionDraft> _supplyDrafts = [];

  final Map<String, int> _unknownMappings = {};
  final Map<int, String> _clarificationSelections = {};
  final Set<int> _followUpParticipants = {};
  int? _followUpPayerId;

  @override
  void initState() {
    super.initState();
    _inputFocus.addListener(() {
      if (mounted) setState(() {});
    });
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

  Future<void> _runParse({String? followUpAnswer}) async {
    final text = _inputCtrl.text.trim();
    final hasImage = _attachedImageBytes != null;
    if (text.isEmpty && !hasImage) {
      setState(() => _statusError = '请先输入内容或 Ctrl+V 粘贴截图');
      return;
    }
    final members = _activeMembers;
    if (members.isEmpty) {
      setState(() => _statusError = '请先添加寝室成员');
      return;
    }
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
    setState(() {
      _aiBusy = true;
      _statusError = null;
    });
    try {
      final activeProfile = BotProfile.fromPreferences(
        widget.controller.repository.preferences,
      );
      final aiContext = DormAiContext.fromRepository(
        widget.controller.repository,
      );
      final prevQuestions = <String>[
        ...?_result?.clarifications.map((c) => c.question),
        ...?_result?.followUpQuestions,
      ];
      final parsed = await _aiService.parseWithAi(
        profile: activeProfile,
        input: text,
        members: members,
        context: aiContext,
        imageBytes: hasImage ? _attachedImageBytes : null,
        imageMimeType: _attachedImageMime,
        previousQuestions: prevQuestions,
        followUpAnswer: followUpAnswer,
      );
      if (!mounted) return;
      setState(() {
        _result = parsed;
        _billDrafts = List.of(parsed.bills);
        _paymentDrafts = List.of(parsed.billPayments);
        _settlementDrafts = List.of(parsed.settlements);
        _billDeleteDrafts = List.of(parsed.billDeletes);
        _matterDrafts = List.of(parsed.matters);
        _matterUpdateDrafts = List.of(parsed.matterUpdates);
        _choreDrafts = List.of(parsed.choreActions);
        _supplyDrafts = List.of(parsed.supplyActions);
        _unknownMappings.clear();
        _clarificationSelections.clear();
        _followUpParticipants.clear();
        _followUpPayerId = null;
        _followUpCtrl.clear();
      });
    } on BotHttpException catch (e) {
      if (mounted) setState(() => _statusError = e.message);
    } catch (e) {
      if (mounted) {
        setState(() => _statusError = errorText(e, fallback: 'AI 解析失败，请重试'));
      }
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  int get _selectedActionCount =>
      _billDrafts.where((b) => b.selected).length +
      _paymentDrafts.where((p) => p.selected).length +
      _settlementDrafts.where((s) => s.selected).length +
      _billDeleteDrafts.where((d) => d.selected).length +
      _matterDrafts.where((m) => m.selected).length +
      _matterUpdateDrafts.where((m) => m.selected).length +
      _choreDrafts.where((c) => c.selected).length +
      _supplyDrafts.where((s) => s.selected).length;

  void _commitParsedDrafts() {
    final billsToAdd = _billDrafts.where((b) => b.selected).toList();
    final paymentsToRecord = _paymentDrafts.where((p) => p.selected).toList();
    final settlementsToRun =
        _settlementDrafts.where((s) => s.selected).toList();
    final billsToDelete = _billDeleteDrafts.where((d) => d.selected).toList();
    final mattersToAdd = _matterDrafts.where((m) => m.selected).toList();
    final mattersToUpdate =
        _matterUpdateDrafts.where((m) => m.selected).toList();
    final choresToRun = _choreDrafts.where((c) => c.selected).toList();
    final suppliesToRun = _supplyDrafts.where((s) => s.selected).toList();

    if (billsToAdd.isEmpty &&
        paymentsToRecord.isEmpty &&
        settlementsToRun.isEmpty &&
        billsToDelete.isEmpty &&
        mattersToAdd.isEmpty &&
        mattersToUpdate.isEmpty &&
        choresToRun.isEmpty &&
        suppliesToRun.isEmpty) {
      notify(context, '请至少勾选一条要执行的操作');
      return;
    }
    if (billsToAdd.any(
      (b) => b.effectiveSharedCents > 0 && b.participantIds.isEmpty,
    )) {
      notify(context, '有公共账单尚未选择参与平摊成员，请先确认');
      return;
    }

    final repo = widget.controller.repository;
    try {
      widget.controller.write(() {
        for (final bill in billsToAdd) {
          repo.addBill(bill.toBillDraft());
        }
        for (final payment in paymentsToRecord) {
          repo.recordTransfer(
            payment.billId,
            payment.memberId,
            payment.amountCents,
          );
        }
        for (final settlement in settlementsToRun) {
          repo.recordSettlement(
            settlement.debtorId,
            settlement.payerId,
            settlement.expectedByBill,
            settlement.amountCents,
          );
        }
        for (final del in billsToDelete) {
          repo.deleteBill(del.billId);
        }
        for (final matter in mattersToAdd) {
          repo.saveMatter(matter.toMatterDraft());
        }
        for (final update in mattersToUpdate) {
          if (update.targetStatus != null) {
            repo.setMatterStatus(update.matterId, update.targetStatus!);
          }
          if (update.archive) {
            repo.archiveMatter(update.matterId, true);
          }
        }
        for (final chore in choresToRun) {
          switch (chore.type) {
            case FlashChoreActionType.completeShift:
              if (chore.shiftId != null) {
                repo.completeShift(chore.shiftId!);
              }
            case FlashChoreActionType.reassignShift:
              if (chore.shiftId != null && chore.toMemberId != null) {
                repo.reassignShift(chore.shiftId!, chore.toMemberId!);
              }
            case FlashChoreActionType.swapShifts:
              if (chore.shiftId != null && chore.secondShiftId != null) {
                repo.swapShifts(chore.shiftId!, chore.secondShiftId!);
              }
            case FlashChoreActionType.addChore:
              repo.addChore(
                chore.title,
                chore.cadence ?? Cadence.weekly,
                chore.startDate ?? today(),
              );
            case FlashChoreActionType.renameChore:
              if (chore.choreId != null && chore.newTitle != null) {
                repo.renameChore(chore.choreId!, chore.newTitle!);
              }
            case FlashChoreActionType.archiveChore:
              if (chore.choreId != null) {
                repo.archiveChore(chore.choreId!, today());
              }
          }
        }
        for (final supply in suppliesToRun) {
          switch (supply.type) {
            case FlashSupplyActionType.addSupply:
              repo.saveSupply(supply.toSupplyDraft());
            case FlashSupplyActionType.updateSupply:
              if (supply.supplyId != null) {
                repo.saveSupply(supply.toSupplyDraft(), id: supply.supplyId);
              }
            case FlashSupplyActionType.markOrdered:
              if (supply.supplyId != null) {
                repo.markSupplyOrdered(supply.supplyId!);
              }
            case FlashSupplyActionType.receiveSupply:
              if (supply.supplyId != null) {
                repo.receiveSupply(supply.supplyId!, supply.receiveUnits);
              }
            case FlashSupplyActionType.deleteSupply:
              if (supply.supplyId != null) {
                repo.deleteSupply(supply.supplyId!);
              }
          }
        }
      });
      notify(
        context,
        _buildCommitMessage(
          bills: billsToAdd.length,
          payments: paymentsToRecord.length,
          settlements: settlementsToRun.length,
          billDeletes: billsToDelete.length,
          matters: mattersToAdd.length,
          matterUpdates: mattersToUpdate.length,
          chores: choresToRun.length,
          supplies: suppliesToRun.length,
        ),
      );
      if (mounted) {
        setState(() {
          _result = null;
          _billDrafts = [];
          _paymentDrafts = [];
          _settlementDrafts = [];
          _billDeleteDrafts = [];
          _matterDrafts = [];
          _matterUpdateDrafts = [];
          _choreDrafts = [];
          _supplyDrafts = [];
          _inputCtrl.clear();
          _attachedImageBytes = null;
          _attachedImageName = null;
        });
      }
    } catch (error) {
      notify(context, errorText(error));
    }
  }

  String _buildCommitMessage({
    required int bills,
    required int payments,
    required int settlements,
    required int billDeletes,
    required int matters,
    required int matterUpdates,
    required int chores,
    required int supplies,
  }) {
    final parts = <String>[
      if (bills > 0) '$bills 笔新账单',
      if (payments > 0) '$payments 笔付款确认',
      if (settlements > 0) '$settlements 笔合并结算',
      if (billDeletes > 0) '$billDeletes 笔账单删除',
      if (matters > 0) '$matters 条新待办',
      if (matterUpdates > 0) '$matterUpdates 条待办更新',
      if (chores > 0) '$chores 项卫生排班',
      if (supplies > 0) '$supplies 项物资变更',
    ];
    return '已执行：${parts.join('、')}';
  }

  int _parseYuanField(TextEditingController controller) {
    final cleaned = controller.text.trim().replaceAll(RegExp(r'[^0-9.]'), '');
    final value = double.tryParse(cleaned);
    if (value == null || value < 0) return 0;
    return (value * 100).round();
  }

  String _formatDateTime(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Future<void> _editBillDraft(
    BuildContext context,
    int index,
    List<Member> members,
  ) async {
    final draft = _billDrafts[index];
    final titleCtrl = TextEditingController(text: draft.title);
    final sharedCtrl = TextEditingController(
      text: (draft.effectiveSharedCents / 100).toStringAsFixed(2),
    );
    final selectedIds = draft.participantIds.toSet();
    var billTime = draft.createdAt ?? DateTime.now();
    var timeEdited = draft.createdAt != null;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setModalState) => AlertDialog(
          title: const Text('调整账单草稿'),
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
                    decoration: const InputDecoration(labelText: '账单名称'),
                  ),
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
                      const Icon(Icons.schedule_outlined, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          timeEdited ? _formatDateTime(billTime) : '当前时间',
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: dialogContext,
                            initialDate: billTime,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (picked != null) {
                            setModalState(() {
                              billTime = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                billTime.hour,
                                billTime.minute,
                              );
                              timeEdited = true;
                            });
                          }
                        },
                        child: const Text('日期'),
                      ),
                      TextButton(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: dialogContext,
                            initialTime: TimeOfDay.fromDateTime(billTime),
                          );
                          if (picked != null) {
                            setModalState(() {
                              billTime = DateTime(
                                billTime.year,
                                billTime.month,
                                billTime.day,
                                picked.hour,
                                picked.minute,
                              );
                              timeEdited = true;
                            });
                          }
                        },
                        child: const Text('时间'),
                      ),
                    ],
                  ),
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
                            } else {
                              selectedIds.remove(m.id);
                            }
                          }),
                        ),
                    ],
                  ),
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
              child: const Text('应用'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      final newTitle = titleCtrl.text.trim().isEmpty
          ? draft.title
          : titleCtrl.text.trim();
      final newShared = _parseYuanField(sharedCtrl);
      final personalSum = draft.personalAmounts.values.fold<int>(
        0,
        (a, b) => a + b,
      );
      setState(() {
        _billDrafts[index] = draft.copyWith(
          title: newTitle,
          sharedCents: newShared,
          totalCents: newShared + personalSum,
          participantIds: selectedIds.toList(),
          participantsUnknown: newShared > 0 && selectedIds.isEmpty,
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
        final members = _activeMembers;
        final profile = BotProfile.fromPreferences(
          widget.controller.repository.preferences,
        );
        return PageBody(
          storageKey: 'ai_assistant',
          children: [
            PageHeading(
              'AI 助手',
              '用一句话或截图管理账单、结算、排班、物资与待办。',
              actions: [
                OutlinedButton.icon(
                  onPressed: () => showBotApiDialog(context, widget.controller),
                  icon: Icon(
                    profile.usable
                        ? Icons.bolt_rounded
                        : Icons.tune_outlined,
                    size: 18,
                  ),
                  label: Text(
                    profile.usable
                        ? '${profile.displayLabel} · ${profile.model}'
                        : '配置 AI 模型',
                  ),
                ),
              ],
            ),
            if (members.isEmpty)
              EmptyPanel(
                icon: Icons.group_add_outlined,
                title: '还没有寝室成员',
                detail: '先添加室友，AI 助手才能识别成员并管理账单、待办和排班。',
                action: FilledButton.icon(
                  onPressed: () => showMembers(context, widget.controller),
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('添加室友'),
                ),
              )
            else
              _buildAssistantBody(context, profile, members),
          ],
        );
      },
    );
  }

  Widget _buildAssistantBody(
    BuildContext context,
    BotProfile profile,
    List<Member> members,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
                  Container(
                    decoration: BoxDecoration(
                      color: colors.surface,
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
                                        '图片附件 · 点击缩略图可查看大图',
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
                            minLines: _attachedImageBytes != null ? 2 : 3,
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
                                  : '输入指令、提问或 Ctrl+V 粘贴截图，例如：张三还有多少钱没付 / 昨天的疯狂星期四张三给过钱了 / 抽纸没了标待采购',
                              suffixIcon: _inputCtrl.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '清空',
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
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pasteBusy ? null : _pickImage,
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 18,
                            ),
                            label: const Text('选图'),
                          ),
                          if (_clipboardImage.supportsClipboardImage)
                            OutlinedButton.icon(
                              onPressed:
                                  _pasteBusy ? null : _pasteClipboardImage,
                              icon: const Icon(
                                Icons.content_paste_go_outlined,
                                size: 18,
                              ),
                              label: const Text('粘贴截图'),
                            ),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: _aiBusy ? null : () => _runParse(),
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
                                size: 18,
                              ),
                        label: Text(
                          _aiBusy
                              ? '解析中…'
                              : profile.usable
                              ? 'AI 解析'
                              : '配置 AI 并解析',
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
            if (_result!.needsConfirmation)
              _buildFollowUpCard(context, members, _result!),
            Card(
              color: colors.secondaryContainer.withValues(alpha: 0.45),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: colors.onSecondaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SelectableText(
                        _result!.commentary,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSecondaryContainer,
                          fontWeight: _result!.hasActions
                              ? FontWeight.w600
                              : FontWeight.w500,
                          height: 1.45,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '复制回复',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: colors.onSecondaryContainer,
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: _result!.commentary),
                        );
                        notify(context, '已复制回复');
                      },
                      icon: const Icon(Icons.copy_rounded),
                    ),
                  ],
                ),
              ),
            ),
            for (var i = 0; i < _paymentDrafts.length; i++)
              _buildPaymentDraftCard(context, i, _paymentDrafts[i]),
            for (var i = 0; i < _settlementDrafts.length; i++)
              _buildSettlementDraftCard(context, i, _settlementDrafts[i]),
            for (var i = 0; i < _billDrafts.length; i++)
              _buildBillDraftCard(context, i, _billDrafts[i], members),
            for (var i = 0; i < _billDeleteDrafts.length; i++)
              _buildBillDeleteCard(context, i, _billDeleteDrafts[i]),
            for (var i = 0; i < _choreDrafts.length; i++)
              _buildChoreDraftCard(context, i, _choreDrafts[i]),
            for (var i = 0; i < _supplyDrafts.length; i++)
              _buildSupplyDraftCard(context, i, _supplyDrafts[i]),
            for (var i = 0; i < _matterUpdateDrafts.length; i++)
              _buildMatterUpdateCard(context, i, _matterUpdateDrafts[i]),
            for (var i = 0; i < _matterDrafts.length; i++)
              _buildMatterDraftCard(context, i, _matterDrafts[i]),
            if (_result!.hasActions)
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _selectedActionCount == 0
                      ? null
                      : _commitParsedDrafts,
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text('一键执行（$_selectedActionCount 项）'),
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
    FlashNoteResult result,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final clarifications = result.clarifications;
    final questions = result.followUpQuestions;
    final unknownMembers = result.unknownMembers;
    final hasUnknown = unknownMembers.isNotEmpty;
    final askPayer = _billDrafts.any((b) => b.payerUnknown);
    final askParticipants = _billDrafts.any((b) => b.participantsUnknown);

    final singleQuickClarification =
        clarifications.length == 1 &&
        !hasUnknown &&
        !askPayer &&
        !askParticipants &&
        questions.isEmpty;
    final multiConfirm =
        hasUnknown ||
        askParticipants ||
        clarifications.length > 1 ||
        (clarifications.isNotEmpty && !singleQuickClarification);
    final canSubmitMulti =
        _unknownMappings.isNotEmpty ||
        _clarificationSelections.isNotEmpty ||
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
            for (var idx = 0; idx < clarifications.length; idx++) ...[
              Text(
                '• ${clarifications[idx].question}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onTertiaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (clarifications[idx].options.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final opt in clarifications[idx].options)
                      if (singleQuickClarification)
                        ActionChip(
                          avatar: const Icon(Icons.schedule_outlined, size: 16),
                          label: Text(opt.label),
                          onPressed: _aiBusy
                              ? null
                              : () => _runParse(followUpAnswer: opt.answer),
                        )
                      else
                        ChoiceChip(
                          label: Text(opt.label),
                          selected: _clarificationSelections[idx] == opt.answer,
                          onSelected: (selected) => setState(() {
                            if (selected) {
                              _clarificationSelections[idx] = opt.answer;
                            } else {
                              _clarificationSelections.remove(idx);
                            }
                          }),
                        ),
                  ],
                ),
            ],
            for (final q in questions)
              Text(
                '• $q',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onTertiaryContainer,
                ),
              ),
            if (hasUnknown)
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
                          for (final ans in _clarificationSelections.values) {
                            parts.add(ans);
                          }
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
                          _runParse(followUpAnswer: parts.join('；'));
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
                          : () => _runParse(followUpAnswer: '付款人是${m.name}'),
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
                        _runParse(followUpAnswer: v.trim());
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
                            _runParse(followUpAnswer: ans);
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

  Widget _buildPaymentDraftCard(
    BuildContext context,
    int index,
    FlashBillPaymentDraft draft,
  ) {
    final theme = Theme.of(context);
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () => _paymentDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        secondary: const Icon(Icons.payments_outlined),
        title: Text(
          '【标记已付款】${draft.memberName} → ${draft.payerName} ${formatCents(draft.amountCents)}',
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Text(
          '账单：${draft.billTitle}（${draft.billTimeLabel}）· 原待付 ${formatCents(draft.remainingCents)}',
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
    final memberMap = {for (final m in members) m.id: m.name};
    final timeLabel = draft.createdAt == null
        ? '当前时间'
        : _formatDateTime(draft.createdAt!);
    final participantText = draft.participantIds.isEmpty
        ? '待选择参与人'
        : draft.participantIds.map((id) => memberMap[id] ?? '').join('、');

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
                        '【新建账单】${draft.title}',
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
                    setState(() {
                      _billDrafts[index] = draft.copyWith(
                        payerId: m.id,
                        payerName: m.name,
                        payerUnknown: false,
                      );
                    });
                  },
                ),
                IconButton(
                  tooltip: '编辑草稿',
                  onPressed: () => _editBillDraft(context, index, members),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 44),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (draft.effectiveSharedCents > 0)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '公共平摊 ${formatCents(draft.effectiveSharedCents)}（$participantText）',
                      ),
                    ),
                  for (final entry in draft.personalAmounts.entries)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${memberMap[entry.key] ?? '成员'} 专属 ${formatCents(entry.value)}',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettlementDraftCard(
    BuildContext context,
    int index,
    FlashSettlementDraft draft,
  ) {
    final theme = Theme.of(context);
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () => _settlementDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        secondary: const Icon(Icons.swap_horiz),
        title: Text(
          '【合并结算】${draft.debtorName} → ${draft.payerName} ${formatCents(draft.amountCents)}',
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Text(
          '涉及 ${draft.expectedByBill.length} 笔账单 · 合计原待付 ${formatCents(draft.totalOwedCents)}',
        ),
      ),
    );
  }

  Widget _buildBillDeleteCard(
    BuildContext context,
    int index,
    FlashBillDeleteDraft draft,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () => _billDeleteDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        secondary: Icon(Icons.delete_outline, color: colors.error),
        title: Text(
          '【删除账单】${draft.billTitle}',
          style: theme.textTheme.titleMedium?.copyWith(color: colors.error),
        ),
        subtitle: Text(
          '${draft.billTimeLabel} · 总额 ${formatCents(draft.totalCents)}',
        ),
      ),
    );
  }

  Widget _buildChoreDraftCard(
    BuildContext context,
    int index,
    FlashChoreActionDraft draft,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDelete = draft.type == FlashChoreActionType.archiveChore;
    final (tag, detail) = switch (draft.type) {
      FlashChoreActionType.completeShift => (
        '卫生打卡',
        '标记 ${draft.day ?? ''}「${draft.title}」（${draft.memberName ?? ''}）已完成',
      ),
      FlashChoreActionType.reassignShift => (
        '卫生改派',
        '${draft.day ?? ''}「${draft.title}」由 ${draft.memberName ?? ''} 改派给 ${draft.toMemberName ?? ''}',
      ),
      FlashChoreActionType.swapShifts => (
        '互换值日',
        '${draft.day ?? ''} ${draft.memberName ?? ''} 与 ${draft.secondDay ?? ''} ${draft.toMemberName ?? ''} 互换值日',
      ),
      FlashChoreActionType.addChore => (
        '新增排班',
        '添加卫生任务「${draft.title}」（${(draft.cadence ?? Cadence.weekly).label}）',
      ),
      FlashChoreActionType.renameChore => (
        '重命名排班',
        '将「${draft.title}」重命名为「${draft.newTitle ?? ''}」',
      ),
      FlashChoreActionType.archiveChore => (
        '删除排班',
        '停用卫生任务「${draft.title}」（${(draft.cadence ?? Cadence.weekly).label}）并清理未完成排班',
      ),
    };
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () => _choreDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        secondary: Icon(
          isDelete ? Icons.delete_outline : Icons.cleaning_services_outlined,
          color: isDelete ? colors.error : null,
        ),
        title: Text(
          '【$tag】${draft.title}',
          style: theme.textTheme.titleMedium?.copyWith(
            color: isDelete ? colors.error : null,
          ),
        ),
        subtitle: Text(detail),
      ),
    );
  }

  Widget _buildSupplyDraftCard(
    BuildContext context,
    int index,
    FlashSupplyActionDraft draft,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDelete = draft.type == FlashSupplyActionType.deleteSupply;
    final (tag, detail) = switch (draft.type) {
      FlashSupplyActionType.addSupply => (
        '新增物资',
        '${draft.category} · 数量 ${draft.quantity} · ${draft.status.label}'
            '${draft.location.isEmpty ? '' : ' · ${draft.location}'}',
      ),
      FlashSupplyActionType.updateSupply => (
        '更新物资',
        '库存 ${draft.quantity} · ${draft.status.label}'
            '${draft.location.isEmpty ? '' : ' · ${draft.location}'}',
      ),
      FlashSupplyActionType.markOrdered => ('标记采购中', '状态更新为采购中'),
      FlashSupplyActionType.receiveSupply => (
        '补货入库',
        '入库 +${draft.receiveUnits}',
      ),
      FlashSupplyActionType.deleteSupply => ('删除物资', '从公共物资清单中移除'),
    };
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () => _supplyDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        secondary: Icon(
          isDelete ? Icons.delete_outline : Icons.inventory_2_outlined,
          color: isDelete ? colors.error : null,
        ),
        title: Text(
          '【$tag】${draft.name}',
          style: theme.textTheme.titleMedium?.copyWith(
            color: isDelete ? colors.error : null,
          ),
        ),
        subtitle: Text(detail),
      ),
    );
  }

  Widget _buildMatterUpdateCard(
    BuildContext context,
    int index,
    FlashMatterUpdateDraft draft,
  ) {
    final theme = Theme.of(context);
    final changes = <String>[
      if (draft.targetStatus != null)
        '${draft.currentStatus.label} → ${draft.targetStatus!.label}',
      if (draft.archive) '归档',
    ];
    return Card(
      child: CheckboxListTile(
        value: draft.selected,
        onChanged: (v) => setState(
          () =>
              _matterUpdateDrafts[index] = draft.copyWith(selected: v ?? true),
        ),
        secondary: const Icon(Icons.task_alt_outlined),
        title: Text(
          '【更新待办】${draft.matterTitle}',
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Text(changes.join(' · ')),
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
        secondary: Icon(
          draft.urgent ? Icons.priority_high_rounded : Icons.event_note_outlined,
        ),
        title: Text(
          '【新建待办】${draft.title}',
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Text(
          '负责人：${draft.ownerName ?? '未指定'} · $dueText'
          '${draft.note.isEmpty ? '' : ' · ${draft.note}'}',
        ),
      ),
    );
  }
}
