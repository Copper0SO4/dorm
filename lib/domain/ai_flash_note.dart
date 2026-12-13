import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../game/bot_api.dart';
import '../game/bot_profile.dart';
import 'matters.dart';
import 'models.dart';
import 'repository.dart';
import 'schedule.dart';
import 'settlement.dart';

class DormBillSnapshot {
  const DormBillSnapshot({required this.bill, required this.shares});

  final Bill bill;
  final List<Share> shares;
}

class DormAiContext {
  const DormAiContext({
    this.recentBills = const [],
    this.settlements = const [],
    this.matters = const [],
    this.chores = const [],
    this.shifts = const [],
    this.supplies = const [],
  });

  final List<DormBillSnapshot> recentBills;
  final List<SettlementPair> settlements;
  final List<Matter> matters;
  final List<Chore> chores;
  final List<Shift> shifts;
  final List<Supply> supplies;

  bool get isEmpty =>
      recentBills.isEmpty &&
      settlements.isEmpty &&
      matters.isEmpty &&
      chores.isEmpty &&
      shifts.isEmpty &&
      supplies.isEmpty;

  static DormAiContext fromRepository(
    DormRepository repository, {
    DateTime? now,
    int maxBills = 25,
  }) {
    final clock = now ?? DateTime.now();
    final startDay = DateTime.utc(clock.year, clock.month, clock.day - 7);
    final endDay = DateTime.utc(clock.year, clock.month, clock.day + 7);
    try {
      repository.generateShiftsThrough(endDay);
    } catch (_) {}

    final snapshots = <DormBillSnapshot>[];
    for (final bill in repository.bills().take(maxBills)) {
      try {
        final detail = repository.billDetail(bill.id);
        snapshots.add(
          DormBillSnapshot(bill: detail.bill, shares: detail.shares),
        );
      } catch (_) {}
    }

    return DormAiContext(
      recentBills: snapshots,
      settlements: repository.openSettlements(),
      matters: repository
          .matters()
          .where((m) => !m.archived)
          .take(30)
          .toList(growable: false),
      chores: repository
          .chores()
          .where((c) => c.active)
          .toList(growable: false),
      shifts: repository.shifts(startDay, endDay),
      supplies: repository.supplies().take(40).toList(growable: false),
    );
  }
}

class FlashClarificationOption {
  const FlashClarificationOption({required this.label, required this.answer});

  final String label;
  final String answer;
}

class FlashClarification {
  const FlashClarification({required this.question, this.options = const []});

  final String question;
  final List<FlashClarificationOption> options;
}

class FlashBillDraft {
  const FlashBillDraft({
    required this.title,
    required this.payerId,
    required this.payerName,
    required this.totalCents,
    required this.participantIds,
    this.sharedCents,
    this.personalAmounts = const {},
    this.createdAt,
    this.payerUnknown = false,
    this.participantsUnknown = false,
    this.selected = true,
  });

  final String title;
  final int payerId;
  final String payerName;
  final int totalCents;
  final List<int> participantIds;
  final int? sharedCents;
  final Map<int, int> personalAmounts;
  final DateTime? createdAt;
  final bool payerUnknown;
  final bool participantsUnknown;
  final bool selected;

  int get effectiveSharedCents {
    if (sharedCents != null) return sharedCents!;
    final personalSum = personalAmounts.values.fold<int>(0, (a, b) => a + b);
    return math.max(0, totalCents - personalSum);
  }

  FlashBillDraft copyWith({
    String? title,
    int? payerId,
    String? payerName,
    int? totalCents,
    int? sharedCents,
    List<int>? participantIds,
    Map<int, int>? personalAmounts,
    DateTime? createdAt,
    bool? payerUnknown,
    bool? participantsUnknown,
    bool? selected,
  }) => FlashBillDraft(
    title: title ?? this.title,
    payerId: payerId ?? this.payerId,
    payerName: payerName ?? this.payerName,
    totalCents: totalCents ?? this.totalCents,
    participantIds: participantIds ?? this.participantIds,
    sharedCents: sharedCents ?? this.sharedCents,
    personalAmounts: personalAmounts ?? this.personalAmounts,
    createdAt: createdAt ?? this.createdAt,
    payerUnknown: payerUnknown ?? this.payerUnknown,
    participantsUnknown: participantsUnknown ?? this.participantsUnknown,
    selected: selected ?? this.selected,
  );

  BillDraft toBillDraft() {
    final shared = effectiveSharedCents;
    final allParticipants = {
      ...participantIds,
      ...personalAmounts.keys,
    }.toList(growable: false);
    return BillDraft(
      title: title,
      sharedAmount: shared,
      payerId: payerId,
      participantIds: allParticipants.isEmpty ? [payerId] : allParticipants,
      personalAmounts: personalAmounts,
      createdAt: createdAt,
    );
  }
}

class FlashBillPaymentDraft {
  const FlashBillPaymentDraft({
    required this.billId,
    required this.billTitle,
    required this.billTimeLabel,
    required this.memberId,
    required this.memberName,
    required this.payerName,
    required this.amountCents,
    required this.remainingCents,
    this.selected = true,
  });

  final int billId;
  final String billTitle;
  final String billTimeLabel;
  final int memberId;
  final String memberName;
  final String payerName;
  final int amountCents;
  final int remainingCents;
  final bool selected;

  FlashBillPaymentDraft copyWith({int? amountCents, bool? selected}) =>
      FlashBillPaymentDraft(
        billId: billId,
        billTitle: billTitle,
        billTimeLabel: billTimeLabel,
        memberId: memberId,
        memberName: memberName,
        payerName: payerName,
        amountCents: amountCents ?? this.amountCents,
        remainingCents: remainingCents,
        selected: selected ?? this.selected,
      );
}

class FlashSettlementDraft {
  const FlashSettlementDraft({
    required this.debtorId,
    required this.debtorName,
    required this.payerId,
    required this.payerName,
    required this.amountCents,
    required this.totalOwedCents,
    required this.expectedByBill,
    this.selected = true,
  });

  final int debtorId;
  final String debtorName;
  final int payerId;
  final String payerName;
  final int amountCents;
  final int totalOwedCents;
  final Map<int, int> expectedByBill;
  final bool selected;

  FlashSettlementDraft copyWith({bool? selected}) => FlashSettlementDraft(
    debtorId: debtorId,
    debtorName: debtorName,
    payerId: payerId,
    payerName: payerName,
    amountCents: amountCents,
    totalOwedCents: totalOwedCents,
    expectedByBill: expectedByBill,
    selected: selected ?? this.selected,
  );
}

class FlashBillDeleteDraft {
  const FlashBillDeleteDraft({
    required this.billId,
    required this.billTitle,
    required this.billTimeLabel,
    required this.totalCents,
    this.selected = true,
  });

  final int billId;
  final String billTitle;
  final String billTimeLabel;
  final int totalCents;
  final bool selected;

  FlashBillDeleteDraft copyWith({bool? selected}) => FlashBillDeleteDraft(
    billId: billId,
    billTitle: billTitle,
    billTimeLabel: billTimeLabel,
    totalCents: totalCents,
    selected: selected ?? this.selected,
  );
}

class FlashMatterDraft {
  const FlashMatterDraft({
    required this.title,
    this.note = '',
    this.ownerId,
    this.ownerName,
    this.due,
    this.urgent = false,
    this.selected = true,
  });

  final String title;
  final String note;
  final int? ownerId;
  final String? ownerName;
  final DateTime? due;
  final bool urgent;
  final bool selected;

  FlashMatterDraft copyWith({bool? selected}) => FlashMatterDraft(
    title: title,
    note: note,
    ownerId: ownerId,
    ownerName: ownerName,
    due: due,
    urgent: urgent,
    selected: selected ?? this.selected,
  );

  MatterDraft toMatterDraft() => (
    title: title,
    note: note,
    ownerId: ownerId,
    due: due,
    urgent: urgent,
  );
}

class FlashMatterUpdateDraft {
  const FlashMatterUpdateDraft({
    required this.matterId,
    required this.matterTitle,
    required this.currentStatus,
    this.targetStatus,
    this.archive = false,
    this.selected = true,
  });

  final int matterId;
  final String matterTitle;
  final MatterStatus currentStatus;
  final MatterStatus? targetStatus;
  final bool archive;
  final bool selected;

  FlashMatterUpdateDraft copyWith({bool? selected}) => FlashMatterUpdateDraft(
    matterId: matterId,
    matterTitle: matterTitle,
    currentStatus: currentStatus,
    targetStatus: targetStatus,
    archive: archive,
    selected: selected ?? this.selected,
  );
}

enum FlashChoreActionType {
  completeShift,
  reassignShift,
  swapShifts,
  addChore,
  renameChore,
  archiveChore,
}

class FlashChoreActionDraft {
  const FlashChoreActionDraft({
    required this.type,
    this.shiftId,
    this.secondShiftId,
    this.choreId,
    required this.title,
    this.newTitle,
    this.day,
    this.secondDay,
    this.memberName,
    this.toMemberId,
    this.toMemberName,
    this.cadence,
    this.startDate,
    this.selected = true,
  });

  final FlashChoreActionType type;
  final int? shiftId;
  final int? secondShiftId;
  final int? choreId;
  final String title;
  final String? newTitle;
  final String? day;
  final String? secondDay;
  final String? memberName;
  final int? toMemberId;
  final String? toMemberName;
  final Cadence? cadence;
  final DateTime? startDate;
  final bool selected;

  FlashChoreActionDraft copyWith({bool? selected}) => FlashChoreActionDraft(
    type: type,
    shiftId: shiftId,
    secondShiftId: secondShiftId,
    choreId: choreId,
    title: title,
    newTitle: newTitle,
    day: day,
    secondDay: secondDay,
    memberName: memberName,
    toMemberId: toMemberId,
    toMemberName: toMemberName,
    cadence: cadence,
    startDate: startDate,
    selected: selected ?? this.selected,
  );
}

enum FlashSupplyActionType {
  addSupply,
  updateSupply,
  markOrdered,
  receiveSupply,
  deleteSupply,
}

class FlashSupplyActionDraft {
  const FlashSupplyActionDraft({
    required this.type,
    this.supplyId,
    required this.name,
    this.category = '日用品',
    this.quantity = 1,
    this.location = '',
    this.note = '',
    this.status = PurchaseStatus.stocked,
    this.receiveUnits = 1,
    this.selected = true,
  });

  final FlashSupplyActionType type;
  final int? supplyId;
  final String name;
  final String category;
  final int quantity;
  final String location;
  final String note;
  final PurchaseStatus status;
  final int receiveUnits;
  final bool selected;

  FlashSupplyActionDraft copyWith({bool? selected}) => FlashSupplyActionDraft(
    type: type,
    supplyId: supplyId,
    name: name,
    category: category,
    quantity: quantity,
    location: location,
    note: note,
    status: status,
    receiveUnits: receiveUnits,
    selected: selected ?? this.selected,
  );

  SupplyDraft toSupplyDraft() => (
    name: name,
    category: category,
    quantity: quantity,
    location: location,
    note: note,
    status: status,
  );
}

class FlashNoteResult {
  const FlashNoteResult({
    required this.bills,
    required this.matters,
    this.billPayments = const [],
    this.settlements = const [],
    this.billDeletes = const [],
    this.matterUpdates = const [],
    this.choreActions = const [],
    this.supplyActions = const [],
    required this.commentary,
    this.followUpQuestions = const [],
    this.clarifications = const [],
    this.unknownMembers = const [],
  });

  final List<FlashBillDraft> bills;
  final List<FlashMatterDraft> matters;
  final List<FlashBillPaymentDraft> billPayments;
  final List<FlashSettlementDraft> settlements;
  final List<FlashBillDeleteDraft> billDeletes;
  final List<FlashMatterUpdateDraft> matterUpdates;
  final List<FlashChoreActionDraft> choreActions;
  final List<FlashSupplyActionDraft> supplyActions;
  final String commentary;
  final List<String> followUpQuestions;
  final List<FlashClarification> clarifications;
  final List<String> unknownMembers;

  bool get hasActions =>
      bills.isNotEmpty ||
      billPayments.isNotEmpty ||
      settlements.isNotEmpty ||
      billDeletes.isNotEmpty ||
      matters.isNotEmpty ||
      matterUpdates.isNotEmpty ||
      choreActions.isNotEmpty ||
      supplyActions.isNotEmpty;

  bool get needsConfirmation =>
      followUpQuestions.isNotEmpty ||
      clarifications.isNotEmpty ||
      unknownMembers.isNotEmpty;

  bool get isEmpty => !hasActions && !needsConfirmation;
}

class AiFlashNoteService {
  const AiFlashNoteService({this.api = const BotApiSettings()});

  final BotApiSettings api;

  Future<FlashNoteResult> parseWithAi({
    required BotProfile profile,
    required String input,
    required List<Member> members,
    DormAiContext? context,
    Uint8List? imageBytes,
    String imageMimeType = 'image/png',
    List<String> previousQuestions = const [],
    String? followUpAnswer,
    DateTime? now,
  }) async {
    final trimmed = input.trim();
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    if (trimmed.isEmpty && !hasImage) {
      throw const BotHttpException('请先输入文字或粘贴截图');
    }
    final activeMembers = members.where((m) => m.active).toList();
    if (activeMembers.isEmpty) {
      throw const BotHttpException('请先在寝室成员中添加至少一位室友');
    }
    final clock = now ?? DateTime.now();
    final todayStr = _formatDate(clock);
    final nowTime =
        '${clock.hour.toString().padLeft(2, '0')}:${clock.minute.toString().padLeft(2, '0')}';
    final memberNames = activeMembers
        .map(
          (m) => m.aliases.isEmpty
              ? m.name
              : '${m.name}（别名：${formatAliases(m.aliases)}）',
        )
        .join('、');

    const system = '''
你是 Dorm 寝室协作助手的 AI 指令解析引擎。
根据用户输入（文字、聊天记录或截图）和当前寝室上下文，输出结构化操作 JSON。
严格只输出一个 JSON 对象，不要输出多余解释：
{
  "bills": [
    {
      "title": "简短账单标题",
      "payer": "付款人姓名（未明确填空字符串）",
      "amount_yuan": 105.0,
      "bill_time": "YYYY-MM-DD HH:mm（提到相对或具体时间时填写，否则空字符串）",
      "participants": ["明确参与平摊的室友姓名；未提及谁参加必须留空 []"],
      "personal_items": [{"member": "单独消费的室友姓名", "amount_yuan": 3.0}]
    }
  ],
  "bill_payments": [{"bill_id": 12, "member": "欠款室友", "amount_yuan": 0}],
  "settlements": [{"debtor": "还钱室友", "payer": "收钱室友", "amount_yuan": 0}],
  "bill_deletes": [12],
  "matters": [
    {"title": "新待办标题", "owner": "", "due_date": "YYYY-MM-DD", "urgent": false, "note": ""}
  ],
  "matter_updates": [
    {"matter_id": 5, "status": "open | doing | done | 空字符串", "archive": false}
  ],
  "chore_actions": [
    {
      "action": "complete_shift | reassign_shift | swap_shifts | add_chore | rename_chore | archive_chore",
      "shift_id": 8,
      "second_shift_id": 9,
      "chore_id": 2,
      "to_member": "改派目标室友",
      "title": "新卫生任务名或新标题",
      "cadence": "daily | weekly",
      "start_date": "YYYY-MM-DD"
    }
  ],
  "supply_actions": [
    {
      "action": "add_supply | update_supply | mark_ordered | receive_supply | delete_supply",
      "supply_id": 3,
      "name": "物资名",
      "category": "分类（如 日用品/清洁/饮水）",
      "quantity": 1,
      "location": "存放位置",
      "note": "备注",
      "status": "stocked | needed | ordered",
      "units": 1
    }
  ],
  "unknown_members": ["活跃成员名单里找不到的陌生人名或未明确指代的「我」"],
  "clarifications": [
    {
      "question": "存在多条相似候选记录时的追问",
      "options": [{"label": "带区分时间/金额的选项", "answer": "明确指代（含 ID）"}]
    }
  ],
  "questions": ["其他缺失关键信息的简短反问"],
  "commentary": "回答或播报：执行操作时用一句简洁播报；纯查询/总结时给出清晰准确的明细答复（可分点换行，不限 40 字）"
}
规则：
1. 【自动判断查询/总结 vs 执行操作】：
   - 如果用户在提问、查账或要求总结（如“张三还有多少钱没付款？”“帮我汇总目前的欠款方便发群里”“这周谁值日？”“现在缺什么物资？”），不要生成任何写入操作（所有操作数组留空 []），直接在 commentary 中根据上下文给出准确、条理清晰的回答（列出具体金额、欠谁、涉及账单或待办/排班明细；若无欠款或无记录则明确说明）。
   - 如果用户在记账、销账、删改排班/待办/物资，按下方规则输出对应操作数组，并用一句话在 commentary 中播报。
2. 【账单与结算】：
   - 指定某笔账单已付款 -> bill_payments（amount_yuan 填 0 表示全额结清该人待付）。
   - 跨账单结清两人全部或部分欠款（如“张三把欠李四的钱都还了”） -> settlements（匹配「待结算汇总」，amount_yuan 填 0 表示全部结清）。
   - 删除账单 -> bill_deletes（支持批量）。
   - 新建账单时，含个人专属费用的总金额填 amount_yuan、专属填 personal_items；未提参与人必须留空 participants=[] 并反问；出现未指明的“我/我的”加入 unknown_members 并反问。
3. 【多候选歧义消解】：匹配到 2 条及以上相似记录（如同日两笔同名账单、多个排班/待办/物资）时，不要猜测或全选，输出 clarifications 及全部候选 options。时间区分粒度：不同天标日期；同天不同时段标「中午 12:30 / 晚上 19:20」；同时段内精确到「15:10 / 17:40」。
4. 【卫生、待办与物资】：
   - 卫生排班：打卡用 complete_shift，改派用 reassign_shift，两人互换用 swap_shifts，新增用 add_chore，改名用 rename_chore，删除/停用用 archive_chore（“删掉所有卫生排班”输出全部活跃 chore_id）。
   - 待办：改状态用 matter_updates.status，删除/清空用 archive: true（支持批量）。
   - 物资：新增用 add_supply，改库存/位置/状态用 update_supply（如没了/缺货 -> status:"needed", quantity:0），已下单用 mark_ordered，补货到货用 receive_supply（填 units），删除用 delete_supply。
5. 【成员与别名】：对照「当前寝室活跃成员」及别名，统一输出标准姓名；切勿编造不存在的记录 ID 或虚构金额。
''';

    final contextBlock = _formatContext(context, clock);
    final followUpBlock =
        followUpAnswer != null && followUpAnswer.trim().isNotEmpty
        ? '''

上一轮确认问题：
${previousQuestions.join('\n')}
用户最新回答：
${followUpAnswer.trim()}
请结合回答重新输出完整 JSON，并移除已解决的 questions 与 clarifications。
'''
        : '';

    final user =
        '''
当前时间：$todayStr $nowTime
当前寝室活跃成员：$memberNames$contextBlock
用户输入：
${trimmed.isEmpty ? '（请直接识别附带图片中的信息）' : trimmed}$followUpBlock
''';

    final effort = profile.provider == BotProvider.gemini
        ? BotEffort.automatic
        : profile.effortOptions.contains(BotEffort.off)
        ? BotEffort.off
        : profile.effortOptions.contains(BotEffort.low)
        ? BotEffort.low
        : BotEffort.automatic;

    final raw = await api.completePrompt(
      profile,
      system: system,
      user: user,
      imageBytes: imageBytes,
      imageMimeType: imageMimeType,
      timeout: const Duration(seconds: 45),
      effort: effort,
    );
    return decodeAiResponse(raw, activeMembers, context: context, now: clock);
  }

  FlashNoteResult decodeAiResponse(
    String rawText,
    List<Member> members, {
    DormAiContext? context,
    DateTime? now,
  }) {
    final cleaned = rawText
        .replaceAll(
          RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
          '',
        )
        .trim();
    final decoded = _parseJsonObject(cleaned);
    final activeMembers = members.where((m) => m.active).toList();
    final fallbackMember = activeMembers.first;
    final clock = now ?? DateTime.now();

    final billMap = {
      for (final snap in context?.recentBills ?? const <DormBillSnapshot>[])
        snap.bill.id: snap,
    };
    final matterMap = {
      for (final m in context?.matters ?? const <Matter>[]) m.id: m,
    };
    final choreMap = {
      for (final c in context?.chores ?? const <Chore>[]) c.id: c,
    };
    final shiftMap = {
      for (final s in context?.shifts ?? const <Shift>[]) s.id: s,
    };
    final supplyMap = {
      for (final s in context?.supplies ?? const <Supply>[]) s.id: s,
    };

    // 1. New bills
    final bills = <FlashBillDraft>[];
    final rawBills = decoded['bills'];
    if (rawBills is List) {
      for (final entry in rawBills.whereType<Map>()) {
        final title = _readString(entry['title']);
        if (title.isEmpty) continue;
        final cents = _yuanToCents(entry['amount_yuan']);
        if (cents <= 0) continue;
        final matchedPayer = _matchMember(
          _readString(entry['payer']),
          activeMembers,
        );
        final payer = matchedPayer ?? fallbackMember;
        final billTime = _parseDateTime(_readString(entry['bill_time']));

        final participantIds = <int>{};
        if (entry['participants'] is List) {
          for (final name in entry['participants'] as List) {
            final matched = _matchMember(_readString(name), activeMembers);
            if (matched != null) participantIds.add(matched.id);
          }
        }
        final personal = <int, int>{};
        if (entry['personal_items'] is List) {
          for (final item in (entry['personal_items'] as List).whereType<Map>()) {
            final pCents = _yuanToCents(item['amount_yuan']);
            if (pCents <= 0) continue;
            final matched = _matchMember(
              _readString(item['member']),
              activeMembers,
            );
            if (matched != null) {
              personal[matched.id] = (personal[matched.id] ?? 0) + pCents;
            }
          }
        }
        final personalSum = personal.values.fold<int>(0, (a, b) => a + b);
        final sharedCents = math.max(0, cents - personalSum);
        bills.add(
          FlashBillDraft(
            title: title,
            payerId: payer.id,
            payerName: payer.name,
            totalCents: sharedCents + personalSum,
            sharedCents: sharedCents,
            participantIds: participantIds.toList(),
            personalAmounts: personal,
            createdAt: billTime,
            payerUnknown: matchedPayer == null,
            participantsUnknown: sharedCents > 0 && participantIds.isEmpty,
          ),
        );
      }
    }

    // 2. Bill payments
    final billPayments = <FlashBillPaymentDraft>[];
    if (decoded['bill_payments'] is List) {
      for (final entry in (decoded['bill_payments'] as List).whereType<Map>()) {
        final billId = _readInt(entry['bill_id']);
        final snap = billId == null ? null : billMap[billId];
        final member = _matchMember(
          _readString(entry['member']),
          activeMembers,
        );
        if (snap == null || member == null) continue;
        final share = snap.shares
            .where((s) => s.memberId == member.id)
            .firstOrNull;
        final remaining = share == null
            ? 0
            : math.max(0, share.amount - share.paid);
        if (remaining <= 0) continue;
        var amount = _yuanToCents(entry['amount_yuan']);
        if (amount <= 0 || amount > remaining) amount = remaining;
        final dt = DateTime.tryParse(snap.bill.createdAt)?.toLocal();
        billPayments.add(
          FlashBillPaymentDraft(
            billId: snap.bill.id,
            billTitle: snap.bill.title,
            billTimeLabel: dt == null
                ? snap.bill.createdAt
                : formatFriendlyTime(dt, clock),
            memberId: member.id,
            memberName: member.name,
            payerName: snap.bill.payer,
            amountCents: amount,
            remainingCents: remaining,
          ),
        );
      }
    }

    // 3. Cross-bill settlements
    final settlements = <FlashSettlementDraft>[];
    if (decoded['settlements'] is List) {
      final openPairs = context?.settlements ?? const <SettlementPair>[];
      for (final entry in (decoded['settlements'] as List).whereType<Map>()) {
        final debtor = _matchMember(
          _readString(entry['debtor']),
          activeMembers,
        );
        final payer = _matchMember(_readString(entry['payer']), activeMembers);
        if (debtor == null || payer == null || debtor.id == payer.id) continue;
        final pair = openPairs
            .where((p) => p.debtorId == debtor.id && p.payerId == payer.id)
            .firstOrNull;
        if (pair == null) continue;
        final pairTotal = pair.charges.fold<int>(0, (s, c) => s + c.amount);
        if (pairTotal <= 0) continue;
        var amount = _yuanToCents(entry['amount_yuan']);
        if (amount <= 0 || amount > pairTotal) amount = pairTotal;
        settlements.add(
          FlashSettlementDraft(
            debtorId: pair.debtorId,
            debtorName: pair.debtor,
            payerId: pair.payerId,
            payerName: pair.payer,
            amountCents: amount,
            totalOwedCents: pairTotal,
            expectedByBill: {
              for (final item in pair.charges) item.billId: item.amount,
            },
          ),
        );
      }
    }

    // 4. Bill deletes
    final billDeletes = <FlashBillDeleteDraft>[];
    final seenDeleteIds = <int>{};
    if (decoded['bill_deletes'] is List) {
      for (final item in decoded['bill_deletes'] as List) {
        final billId = item is Map ? _readInt(item['bill_id']) : _readInt(item);
        if (billId == null || !seenDeleteIds.add(billId)) continue;
        final snap = billMap[billId];
        if (snap == null) continue;
        final dt = DateTime.tryParse(snap.bill.createdAt)?.toLocal();
        billDeletes.add(
          FlashBillDeleteDraft(
            billId: snap.bill.id,
            billTitle: snap.bill.title,
            billTimeLabel: dt == null
                ? snap.bill.createdAt
                : formatFriendlyTime(dt, clock),
            totalCents: snap.bill.total,
          ),
        );
      }
    }

    // 5. New matters
    final matters = <FlashMatterDraft>[];
    if (decoded['matters'] is List) {
      for (final entry in (decoded['matters'] as List).whereType<Map>()) {
        final title = _readString(entry['title']);
        if (title.isEmpty) continue;
        final owner = _matchMember(_readString(entry['owner']), activeMembers);
        matters.add(
          FlashMatterDraft(
            title: title,
            note: _readString(entry['note']),
            ownerId: owner?.id,
            ownerName: owner?.name,
            due: _parseDate(_readString(entry['due_date'])),
            urgent: entry['urgent'] == true,
          ),
        );
      }
    }

    // 6. Matter updates
    final matterUpdates = <FlashMatterUpdateDraft>[];
    if (decoded['matter_updates'] is List) {
      for (final entry in (decoded['matter_updates'] as List).whereType<Map>()) {
        final matterId = _readInt(entry['matter_id']);
        final existing = matterId == null ? null : matterMap[matterId];
        if (existing == null) continue;
        final targetStatus = switch (_readString(entry['status']).toLowerCase()) {
          'open' => MatterStatus.open,
          'doing' => MatterStatus.doing,
          'done' => MatterStatus.done,
          _ => null,
        };
        final archive = entry['archive'] == true;
        if (targetStatus == null && !archive) continue;
        matterUpdates.add(
          FlashMatterUpdateDraft(
            matterId: existing.id,
            matterTitle: existing.title,
            currentStatus: existing.status,
            targetStatus: targetStatus,
            archive: archive,
          ),
        );
      }
    }

    // 7. Chore / shift actions
    final choreActions = <FlashChoreActionDraft>[];
    if (decoded['chore_actions'] is List) {
      for (final entry in (decoded['chore_actions'] as List).whereType<Map>()) {
        final action = _readString(entry['action']).toLowerCase();
        switch (action) {
          case 'complete_shift':
            final shift = shiftMap[_readInt(entry['shift_id'])];
            if (shift != null && shift.completedAt == null) {
              choreActions.add(
                FlashChoreActionDraft(
                  type: FlashChoreActionType.completeShift,
                  shiftId: shift.id,
                  title: shift.title,
                  day: shift.day,
                  memberName: shift.member,
                ),
              );
            }
          case 'reassign_shift':
            final shift = shiftMap[_readInt(entry['shift_id'])];
            final target = _matchMember(
              _readString(entry['to_member']),
              activeMembers,
            );
            if (shift != null && target != null) {
              choreActions.add(
                FlashChoreActionDraft(
                  type: FlashChoreActionType.reassignShift,
                  shiftId: shift.id,
                  title: shift.title,
                  day: shift.day,
                  memberName: shift.member,
                  toMemberId: target.id,
                  toMemberName: target.name,
                ),
              );
            }
          case 'swap_shifts':
            final first = shiftMap[_readInt(entry['shift_id'])];
            final second = shiftMap[_readInt(entry['second_shift_id'])];
            if (first != null && second != null && first.id != second.id) {
              choreActions.add(
                FlashChoreActionDraft(
                  type: FlashChoreActionType.swapShifts,
                  shiftId: first.id,
                  secondShiftId: second.id,
                  title: first.title,
                  day: first.day,
                  secondDay: second.day,
                  memberName: first.member,
                  toMemberName: second.member,
                ),
              );
            }
          case 'add_chore':
            final title = _readString(entry['title']);
            if (title.isNotEmpty) {
              choreActions.add(
                FlashChoreActionDraft(
                  type: FlashChoreActionType.addChore,
                  title: title,
                  cadence: _readString(entry['cadence']).toLowerCase() == 'daily'
                      ? Cadence.daily
                      : Cadence.weekly,
                  startDate: _parseDate(_readString(entry['start_date'])),
                ),
              );
            }
          case 'rename_chore':
            final chore = choreMap[_readInt(entry['chore_id'])];
            final newTitle = _readString(entry['title']);
            if (chore != null && newTitle.isNotEmpty) {
              choreActions.add(
                FlashChoreActionDraft(
                  type: FlashChoreActionType.renameChore,
                  choreId: chore.id,
                  title: chore.title,
                  newTitle: newTitle,
                ),
              );
            }
          case 'archive_chore':
            final chore = choreMap[_readInt(entry['chore_id'])];
            if (chore != null &&
                chore.active &&
                !choreActions.any(
                  (a) =>
                      a.type == FlashChoreActionType.archiveChore &&
                      a.choreId == chore.id,
                )) {
              choreActions.add(
                FlashChoreActionDraft(
                  type: FlashChoreActionType.archiveChore,
                  choreId: chore.id,
                  title: chore.title,
                  cadence: chore.cadence,
                ),
              );
            }
        }
      }
    }

    // 8. Supply actions
    final supplyActions = <FlashSupplyActionDraft>[];
    if (decoded['supply_actions'] is List) {
      for (final entry in (decoded['supply_actions'] as List).whereType<Map>()) {
        final action = _readString(entry['action']).toLowerCase();
        switch (action) {
          case 'add_supply':
            final name = _readString(entry['name']);
            if (name.isEmpty) continue;
            final category = _readString(entry['category']);
            supplyActions.add(
              FlashSupplyActionDraft(
                type: FlashSupplyActionType.addSupply,
                name: name,
                category: category.isEmpty ? '日用品' : category,
                quantity: math.max(0, _readInt(entry['quantity']) ?? 1),
                location: _readString(entry['location']),
                note: _readString(entry['note']),
                status: _parseSupplyStatus(entry['status']) ?? PurchaseStatus.stocked,
              ),
            );
          case 'update_supply':
            final existing = supplyMap[_readInt(entry['supply_id'])];
            if (existing == null) continue;
            final name = _readString(entry['name']);
            final category = _readString(entry['category']);
            final location = _readString(entry['location']);
            final note = _readString(entry['note']);
            supplyActions.add(
              FlashSupplyActionDraft(
                type: FlashSupplyActionType.updateSupply,
                supplyId: existing.id,
                name: name.isEmpty ? existing.name : name,
                category: category.isEmpty ? existing.category : category,
                quantity: math.max(
                  0,
                  _readInt(entry['quantity']) ?? existing.quantity,
                ),
                location: location.isEmpty ? existing.location : location,
                note: note.isEmpty ? existing.note : note,
                status: _parseSupplyStatus(entry['status']) ?? existing.status,
              ),
            );
          case 'mark_ordered':
            final existing = supplyMap[_readInt(entry['supply_id'])];
            if (existing != null) {
              supplyActions.add(
                FlashSupplyActionDraft(
                  type: FlashSupplyActionType.markOrdered,
                  supplyId: existing.id,
                  name: existing.name,
                ),
              );
            }
          case 'receive_supply':
            final existing = supplyMap[_readInt(entry['supply_id'])];
            if (existing != null) {
              supplyActions.add(
                FlashSupplyActionDraft(
                  type: FlashSupplyActionType.receiveSupply,
                  supplyId: existing.id,
                  name: existing.name,
                  receiveUnits: math.max(
                    1,
                    _readInt(entry['units']) ?? _readInt(entry['quantity']) ?? 1,
                  ),
                ),
              );
            }
          case 'delete_supply':
            final existing = supplyMap[_readInt(entry['supply_id'])];
            if (existing != null &&
                !supplyActions.any(
                  (a) =>
                      a.type == FlashSupplyActionType.deleteSupply &&
                      a.supplyId == existing.id,
                )) {
              supplyActions.add(
                FlashSupplyActionDraft(
                  type: FlashSupplyActionType.deleteSupply,
                  supplyId: existing.id,
                  name: existing.name,
                ),
              );
            }
        }
      }
    }

    // 9. Unknown members & clarifications & questions
    final unknownMembers = <String>[];
    if (decoded['unknown_members'] is List) {
      for (final item in decoded['unknown_members'] as List) {
        final name = _readString(item);
        if (name.isNotEmpty &&
            _matchMember(name, activeMembers) == null &&
            !unknownMembers.contains(name)) {
          unknownMembers.add(name);
        }
      }
    }

    final clarifications = <FlashClarification>[];
    if (decoded['clarifications'] is List) {
      for (final entry in (decoded['clarifications'] as List).whereType<Map>()) {
        final question = _readString(entry['question']);
        if (question.isEmpty) continue;
        final options = <FlashClarificationOption>[];
        if (entry['options'] is List) {
          for (final opt in (entry['options'] as List).whereType<Map>()) {
            final label = _readString(opt['label']);
            final answer = _readString(opt['answer']);
            if (label.isNotEmpty) {
              options.add(
                FlashClarificationOption(
                  label: label,
                  answer: answer.isEmpty ? label : answer,
                ),
              );
            }
          }
        }
        clarifications.add(
          FlashClarification(question: question, options: options),
        );
      }
    }

    final questions = <String>[];
    if (decoded['questions'] is List) {
      for (final q in decoded['questions'] as List) {
        final text = _readString(q);
        if (text.isNotEmpty && !clarifications.any((c) => c.question == text)) {
          questions.add(text);
        }
      }
    }
    if (questions.isEmpty &&
        clarifications.isEmpty &&
        unknownMembers.isNotEmpty) {
      questions.add('请指定「${unknownMembers.join('、')}」分别对应哪位室友：');
    } else if (unknownMembers.isEmpty && clarifications.isEmpty) {
      final unknownPayerBills = bills.where((b) => b.payerUnknown).toList();
      final unknownPartBills = bills
          .where((b) => b.participantsUnknown)
          .toList();
      if (unknownPayerBills.isNotEmpty &&
          !questions.any((q) => q.contains('付') || q.contains('垫'))) {
        questions.add('请问「${unknownPayerBills.first.title}」这笔账是谁垫付的？');
      }
      if (unknownPartBills.isNotEmpty &&
          !questions.any(
            (q) => q.contains('参与') || q.contains('参加') || q.contains('平摊'),
          )) {
        questions.add('请问「${unknownPartBills.first.title}」有哪些室友参与平摊？');
      }
    }

    var commentary = _readString(decoded['commentary']);
    if (commentary.isEmpty) {
      commentary = _defaultCommentary(
        bills: bills,
        billPayments: billPayments,
        settlements: settlements,
        billDeletes: billDeletes,
        matters: matters,
        matterUpdates: matterUpdates,
        choreActions: choreActions,
        supplyActions: supplyActions,
        hasClarifications: clarifications.isNotEmpty || questions.isNotEmpty,
      );
    }

    return FlashNoteResult(
      bills: bills,
      matters: matters,
      billPayments: billPayments,
      settlements: settlements,
      billDeletes: billDeletes,
      matterUpdates: matterUpdates,
      choreActions: choreActions,
      supplyActions: supplyActions,
      commentary: commentary,
      followUpQuestions: questions,
      clarifications: clarifications,
      unknownMembers: unknownMembers,
    );
  }
}

String formatFriendlyTime(DateTime target, DateTime now) {
  final targetDay = DateTime(target.year, target.month, target.day);
  final today = DateTime(now.year, now.month, now.day);
  final diffDays = today.difference(targetDay).inDays;
  final dayLabel = switch (diffDays) {
    0 => '今天',
    1 => '昨天',
    2 => '前天',
    -1 => '明天',
    _ => '${target.month}月${target.day}日',
  };
  final period = switch (target.hour) {
    < 6 => '凌晨',
    < 11 => '上午',
    < 14 => '中午',
    < 18 => '下午',
    _ => '晚上',
  };
  final hh = target.hour.toString().padLeft(2, '0');
  final mm = target.minute.toString().padLeft(2, '0');
  return '$dayLabel $period $hh:$mm';
}

String _formatContext(DormAiContext? context, DateTime clock) {
  if (context == null || context.isEmpty) return '';
  final buf = StringBuffer();
  if (context.recentBills.isNotEmpty) {
    buf.writeln('\n\n【近期账单】');
    for (final snap in context.recentBills) {
      final bill = snap.bill;
      final dt = DateTime.tryParse(bill.createdAt)?.toLocal();
      final timeStr = dt == null
          ? bill.createdAt
          : '${_formatDateTime(dt)}（${formatFriendlyTime(dt, clock)}）';
      final unpaid = [
        for (final s in snap.shares)
          if (s.amount > s.paid)
            '${s.member}待付${_centsYuan(s.amount - s.paid)}元',
      ];
      final status = unpaid.isEmpty ? '已结清' : '未结清：${unpaid.join('、')}';
      buf.writeln(
        '- bill_id #${bill.id}「${bill.title}」| $timeStr | 总额${_centsYuan(bill.total)}元 | 付款人:${bill.payer} | $status',
      );
    }
  }
  if (context.settlements.isNotEmpty) {
    final owedByMember = <String, int>{};
    final receivableByMember = <String, int>{};
    buf.writeln('\n【待结算汇总】');
    for (final p in context.settlements) {
      final total = p.charges.fold<int>(0, (s, c) => s + c.amount);
      owedByMember[p.debtor] = (owedByMember[p.debtor] ?? 0) + total;
      receivableByMember[p.payer] = (receivableByMember[p.payer] ?? 0) + total;
      final detail = p.charges
          .take(6)
          .map((c) => '「${c.title}」${_centsYuan(c.amount)}元')
          .join('、');
      final more = p.charges.length > 6 ? ' 等${p.charges.length}笔' : '';
      buf.writeln(
        '- ${p.debtor} 欠 ${p.payer} ${_centsYuan(total)}元（${p.charges.length} 笔：$detail$more）',
      );
    }
    buf.writeln('\n【各成员待付/待收合计】');
    final names = {...owedByMember.keys, ...receivableByMember.keys};
    for (final name in names) {
      final owed = owedByMember[name] ?? 0;
      final recv = receivableByMember[name] ?? 0;
      final parts = <String>[
        if (owed > 0) '合计待付 ${_centsYuan(owed)}元',
        if (recv > 0) '合计待收 ${_centsYuan(recv)}元',
      ];
      buf.writeln('- $name：${parts.join('，')}');
    }
  } else {
    buf.writeln('\n【待结算汇总】\n- 当前所有账单均已结清，无人欠款。');
  }
  if (context.matters.isNotEmpty) {
    buf.writeln('\n【当前待办】');
    for (final m in context.matters) {
      buf.writeln(
        '- matter_id #${m.id}「${m.title}」| 状态:${m.status.name}(${m.status.label}) | 负责人:${m.owner ?? '未指定'} | 截止:${m.dueDay ?? '无'}',
      );
    }
  }
  if (context.chores.isNotEmpty) {
    buf.writeln('\n【活跃卫生排班任务】');
    for (final c in context.chores) {
      buf.writeln('- chore_id #${c.id}「${c.title}」| 周期:${c.cadence.label}');
    }
  }
  if (context.shifts.isNotEmpty) {
    buf.writeln('\n【近期卫生排班记录】');
    for (final s in context.shifts) {
      buf.writeln(
        '- shift_id #${s.id}「${s.title}」| ${s.day} | 值日人:${s.member} | ${s.completedAt == null ? '未完成' : '已完成'}',
      );
    }
  }
  if (context.supplies.isNotEmpty) {
    buf.writeln('\n【公共物资库存】');
    for (final s in context.supplies) {
      buf.writeln(
        '- supply_id #${s.id}「${s.name}」| 分类:${s.category} | 库存:${s.quantity} | 状态:${s.status.name}(${s.status.label})${s.location.isEmpty ? '' : ' | 位置:${s.location}'}',
      );
    }
  }
  return buf.toString();
}

PurchaseStatus? _parseSupplyStatus(Object? raw) =>
    switch (_readString(raw).toLowerCase()) {
      'stocked' => PurchaseStatus.stocked,
      'needed' => PurchaseStatus.needed,
      'ordered' => PurchaseStatus.ordered,
      _ => null,
    };

String _centsYuan(int cents) => (cents / 100).toStringAsFixed(2);

String _formatDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _formatDateTime(DateTime d) =>
    '${_formatDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

Map<String, dynamic> _parseJsonObject(String text) {
  try {
    final direct = jsonDecode(text);
    if (direct is Map<String, dynamic>) return direct;
  } on FormatException {
    // Fall through to fence/brace extraction.
  }
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```').firstMatch(text);
  if (fence != null) {
    final inner = jsonDecode(fence.group(1)!.trim());
    if (inner is Map<String, dynamic>) return inner;
  }
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start >= 0 && end > start) {
    final slice = jsonDecode(text.substring(start, end + 1));
    if (slice is Map<String, dynamic>) return slice;
  }
  throw const BotHttpException('AI 返回的内容不是有效的结构化 JSON，请重试');
}

String _readString(Object? value) => value is String ? value.trim() : '';

int? _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

int _yuanToCents(Object? value) {
  if (value is num) return math.max(0, (value * 100).round());
  if (value is String) {
    final cleaned = value.replaceAll(RegExp(r'[^0-9.]'), '');
    final parsed = double.tryParse(cleaned);
    if (parsed != null) return math.max(0, (parsed * 100).round());
  }
  return 0;
}

Member? _matchMember(String name, List<Member> members) {
  final target = name.trim();
  if (target.isEmpty) return null;
  final lowerTarget = target.toLowerCase();
  for (final member in members) {
    if (member.name == target ||
        member.aliases.any((a) => a.toLowerCase() == lowerTarget)) {
      return member;
    }
  }
  for (final member in members) {
    if (member.name.contains(target) ||
        target.contains(member.name) ||
        member.aliases.any((a) {
          final la = a.toLowerCase();
          return la.contains(lowerTarget) || lowerTarget.contains(la);
        })) {
      return member;
    }
  }
  final stripped = target
      .replaceFirst(RegExp(r'^[老小阿大]'), '')
      .replaceFirst(RegExp(r'(?:总|哥|姐|弟|妹|同学|老板)$'), '')
      .trim();
  if (stripped.isNotEmpty) {
    final matches = [
      for (final member in members)
        if (member.name == stripped ||
            member.name.startsWith(stripped) ||
            member.name.endsWith(stripped))
          member,
    ];
    if (matches.length == 1) return matches.first;
  }
  return null;
}

DateTime? _parseDate(String value) {
  final match = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(value);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  return DateTime(year, month, day);
}

DateTime? _parseDateTime(String value) {
  final match = RegExp(
    r'(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{1,2}))?',
  ).firstMatch(value);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  final hour = int.tryParse(match.group(4) ?? '12') ?? 12;
  final minute = int.tryParse(match.group(5) ?? '0') ?? 0;
  if (year == null || month == null || day == null) return null;
  return DateTime(year, month, day, hour, minute);
}

String _defaultCommentary({
  List<FlashBillDraft> bills = const [],
  List<FlashBillPaymentDraft> billPayments = const [],
  List<FlashSettlementDraft> settlements = const [],
  List<FlashBillDeleteDraft> billDeletes = const [],
  List<FlashMatterDraft> matters = const [],
  List<FlashMatterUpdateDraft> matterUpdates = const [],
  List<FlashChoreActionDraft> choreActions = const [],
  List<FlashSupplyActionDraft> supplyActions = const [],
  bool hasClarifications = false,
}) {
  final total =
      bills.length +
      billPayments.length +
      settlements.length +
      billDeletes.length +
      matters.length +
      matterUpdates.length +
      choreActions.length +
      supplyActions.length;
  if (total == 0) {
    if (hasClarifications) return '有几条相似记录，先选一下具体是哪一条吧。';
    return '暂时没发现明确操作，可以补充具体事项再试试。';
  }
  final parts = <String>[
    if (bills.isNotEmpty) '${bills.length} 笔新账单',
    if (billPayments.isNotEmpty) '${billPayments.length} 笔付款确认',
    if (settlements.isNotEmpty) '${settlements.length} 笔合并结算',
    if (billDeletes.isNotEmpty) '${billDeletes.length} 笔账单删除',
    if (matters.isNotEmpty) '${matters.length} 条新待办',
    if (matterUpdates.isNotEmpty) '${matterUpdates.length} 条待办更新',
    if (choreActions.isNotEmpty) '${choreActions.length} 项卫生排班',
    if (supplyActions.isNotEmpty) '${supplyActions.length} 项物资变更',
  ];
  return '已识别 ${parts.join('、')}，确认后一键执行。';
}
