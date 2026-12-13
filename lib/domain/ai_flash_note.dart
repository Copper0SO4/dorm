import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../game/bot_api.dart';
import '../game/bot_profile.dart';
import 'matters.dart';
import 'models.dart';

class GroupOrderItem {
  const GroupOrderItem({
    required this.memberId,
    required this.memberName,
    required this.originalCents,
    this.itemName = '',
  });

  final int memberId;
  final String memberName;
  final int originalCents;
  final String itemName;
}

class GroupOrderShare {
  const GroupOrderShare({
    required this.memberId,
    required this.memberName,
    required this.itemName,
    required this.originalCents,
    required this.finalCents,
  });

  final int memberId;
  final String memberName;
  final String itemName;
  final int originalCents;
  final int finalCents;

  int get deltaCents => finalCents - originalCents;
}

class GroupOrderBreakdown {
  const GroupOrderBreakdown({
    required this.shares,
    required this.subtotalCents,
    required this.discountCents,
    required this.extraFeeCents,
    required this.finalTotalCents,
  });

  final List<GroupOrderShare> shares;
  final int subtotalCents;
  final int discountCents;
  final int extraFeeCents;
  final int finalTotalCents;

  int get netSavedCents => math.max(0, subtotalCents - finalTotalCents);

  GroupOrderShare? get biggestSaver {
    if (shares.isEmpty) return null;
    GroupOrderShare best = shares.first;
    for (final share in shares.skip(1)) {
      if (share.deltaCents < best.deltaCents) {
        best = share;
      }
    }
    return best.deltaCents < 0 ? best : null;
  }

  BillDraft toBillDraft({
    required String title,
    required int payerId,
    DateTime? createdAt,
  }) {
    final personal = <int, int>{};
    for (final share in shares) {
      if (share.finalCents > 0) {
        personal[share.memberId] =
            (personal[share.memberId] ?? 0) + share.finalCents;
      }
    }
    final participants = personal.keys.toList(growable: false);
    return BillDraft(
      title: title.trim().isEmpty ? '外卖拼单' : title.trim(),
      sharedAmount: 0,
      payerId: payerId,
      participantIds: participants.isEmpty ? [payerId] : participants,
      personalAmounts: personal,
      createdAt: createdAt,
    );
  }
}

/// Splits a group delivery order proportionally by each person's original item
/// price using the largest-remainder method so the sum of individual shares
/// matches [finalTotalCents] to the exact cent.
GroupOrderBreakdown calculateGroupOrder({
  required List<GroupOrderItem> items,
  int discountCents = 0,
  int extraFeeCents = 0,
}) {
  final valid = items.where((item) => item.originalCents > 0).toList();
  final safeDiscount = math.max(0, discountCents);
  final safeExtra = math.max(0, extraFeeCents);
  final subtotal = valid.fold<int>(0, (sum, item) => sum + item.originalCents);
  if (valid.isEmpty || subtotal <= 0) {
    return GroupOrderBreakdown(
      shares: const [],
      subtotalCents: 0,
      discountCents: safeDiscount,
      extraFeeCents: safeExtra,
      finalTotalCents: 0,
    );
  }
  final finalTotal = math.max(0, subtotal - safeDiscount + safeExtra);
  final exacts = [
    for (final item in valid) (item.originalCents * finalTotal) / subtotal,
  ];
  final floors = [for (final value in exacts) value.floor()];
  var remainder = finalTotal - floors.fold<int>(0, (sum, value) => sum + value);
  final order = List<int>.generate(valid.length, (index) => index)
    ..sort((a, b) {
      final fracA = exacts[a] - floors[a];
      final fracB = exacts[b] - floors[b];
      final cmp = fracB.compareTo(fracA);
      return cmp != 0 ? cmp : valid[b].originalCents.compareTo(valid[a].originalCents);
    });
  for (var i = 0; i < remainder && i < order.length; i++) {
    floors[order[i]] += 1;
  }
  final shares = [
    for (var i = 0; i < valid.length; i++)
      GroupOrderShare(
        memberId: valid[i].memberId,
        memberName: valid[i].memberName,
        itemName: valid[i].itemName,
        originalCents: valid[i].originalCents,
        finalCents: floors[i],
      ),
  ];
  return GroupOrderBreakdown(
    shares: shares,
    subtotalCents: subtotal,
    discountCents: safeDiscount,
    extraFeeCents: safeExtra,
    finalTotalCents: finalTotal,
  );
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
    this.groupBreakdown,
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
  final GroupOrderBreakdown? groupBreakdown;
  final DateTime? createdAt;
  final bool payerUnknown;
  final bool participantsUnknown;
  final bool selected;

  bool get isGroupOrder =>
      groupBreakdown != null && groupBreakdown!.shares.isNotEmpty;

  int get effectiveSharedCents {
    if (sharedCents != null) return sharedCents!;
    if (isGroupOrder) return 0;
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
    groupBreakdown: groupBreakdown,
    createdAt: createdAt ?? this.createdAt,
    payerUnknown: payerUnknown ?? this.payerUnknown,
    participantsUnknown: participantsUnknown ?? this.participantsUnknown,
    selected: selected ?? this.selected,
  );

  /// Builds a unified receipt breakdown for both group orders and standard /
  /// mixed bills so any bill can generate a shareable retro receipt PNG.
  GroupOrderBreakdown toReceiptBreakdown(List<Member> members) {
    if (groupBreakdown != null && groupBreakdown!.shares.isNotEmpty) {
      return groupBreakdown!;
    }
    final memberMap = {for (final m in members) m.id: m.name};
    final draft = toBillDraft();
    final allIds = {
      ...draft.participantIds,
      ...draft.personalAmounts.keys,
    }.toList()..sort();
    final shared = draft.sharedAmount;
    final sharedCount = draft.participantIds.length;
    final baseShare = sharedCount > 0 ? shared ~/ sharedCount : 0;
    var rem = sharedCount > 0 ? shared % sharedCount : 0;
    final sharedMap = <int, int>{};
    for (final id in draft.participantIds) {
      sharedMap[id] = baseShare + (rem-- > 0 ? 1 : 0);
    }
    final shares = <GroupOrderShare>[];
    for (final id in allIds) {
      final s = sharedMap[id] ?? 0;
      final p = draft.personalAmounts[id] ?? 0;
      final sum = s + p;
      if (sum <= 0) continue;
      final label = p > 0 && s > 0
          ? '含专属 ¥${(p / 100).toStringAsFixed(2)}'
          : p > 0
          ? '个人专属'
          : '公共平摊';
      shares.add(
        GroupOrderShare(
          memberId: id,
          memberName: memberMap[id] ?? '成员',
          itemName: label,
          originalCents: sum,
          finalCents: sum,
        ),
      );
    }
    final total = shares.fold<int>(0, (acc, item) => acc + item.finalCents);
    return GroupOrderBreakdown(
      shares: shares,
      subtotalCents: total,
      discountCents: 0,
      extraFeeCents: 0,
      finalTotalCents: total,
    );
  }

  BillDraft toBillDraft() {
    if (groupBreakdown != null && groupBreakdown!.shares.isNotEmpty) {
      return groupBreakdown!.toBillDraft(
        title: title,
        payerId: payerId,
        createdAt: createdAt,
      );
    }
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

class FlashNoteResult {
  const FlashNoteResult({
    required this.bills,
    required this.matters,
    required this.commentary,
    required this.usedAi,
    this.followUpQuestions = const [],
    this.unknownMembers = const [],
  });

  final List<FlashBillDraft> bills;
  final List<FlashMatterDraft> matters;
  final String commentary;
  final bool usedAi;
  final List<String> followUpQuestions;
  final List<String> unknownMembers;

  bool get isEmpty =>
      bills.isEmpty &&
      matters.isEmpty &&
      followUpQuestions.isEmpty &&
      unknownMembers.isEmpty;
}

class AiFlashNoteService {
  const AiFlashNoteService({this.api = const BotApiSettings()});

  final BotApiSettings api;

  Future<FlashNoteResult> parseWithAi({
    required BotProfile profile,
    required String input,
    required List<Member> members,
    Uint8List? imageBytes,
    String imageMimeType = 'image/png',
    List<String> previousQuestions = const [],
    String? followUpAnswer,
    DateTime? now,
  }) async {
    final trimmed = input.trim();
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    if (trimmed.isEmpty && !hasImage) {
      throw const BotHttpException('请先输入文字或上传图片');
    }
    final activeMembers = members.where((m) => m.active).toList();
    if (activeMembers.isEmpty) {
      throw const BotHttpException('请先在寝室成员中添加至少一位室友');
    }
    final clock = now ?? DateTime.now();
    final today =
        '${clock.year}-${clock.month.toString().padLeft(2, '0')}-${clock.day.toString().padLeft(2, '0')}';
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
你是 Dorm 寝室协作助手的「AI 闪记」解析引擎。
根据用户输入的口语、微信群聊天记录或订单/聊天截图，提取出结构化的寝室账单（含外卖拼单满减）与待办事务。
严格只输出一个 JSON 对象，不要输出 Markdown 代码块以外的解释：
{
  "bills": [
    {
      "title": "简短账单标题，如 疯狂星期四 / 奶茶拼单 / 桶装水",
      "payer": "付款人姓名（尽量匹配室友名单；若输入未明确谁付钱，填空字符串）",
      "amount_yuan": 105.0,
      "bill_time": "YYYY-MM-DD HH:mm（若输入提到昨天/前天/上周五/具体时间则换算填写；未提时间填空字符串）",
      "participants": ["明确参与平摊的室友姓名数组；仅当输入明确点名了参与人，或明确说了“大家/全员/宿舍/一起平摊/AA”时填写；如果输入完全没有提到谁参加，必须留空数组 []，切勿自作主张默认全员参加"],
      "personal_items": [
        {"member": "单独消费的室友姓名", "amount_yuan": 3.0}
      ],
      "group_order": {
        "discount_yuan": 0.0,
        "extra_fee_yuan": 0.0,
        "items": [
          {"member": "室友姓名", "item": "菜品名", "original_yuan": 22.0}
        ]
      }
    }
  ],
  "matters": [
    {
      "title": "待办或值日提醒标题",
      "owner": "负责人姓名（未提及填空字符串）",
      "due_date": "YYYY-MM-DD（未提及填空字符串）",
      "urgent": false,
      "note": "补充备注（可选）"
    }
  ],
  "unknown_members": ["输入中出现、但在活跃成员名单里找不到对应室友的陌生人名列表；全部匹配时返回 []"],
  "questions": ["仅当缺少关键信息（如陌生人名需确认对应哪位室友、未说明付款人、未说明哪些室友参与平摊、或金额缺失/矛盾）时提出 1~2 个简短反问；信息已足够时返回 []"],
  "commentary": "一句轻松幽默、带寝室烟火气的简短播报或吐槽（不超过 45 字）"
}
规则：
1. 若输入是普通均摊账单，group_order 设为 null；若其中包含“某人单独消费 X 元 / X块是我的可乐（其余部分由大家平摊）”，请把总金额填在 amount_yuan，并把个人专属金额填入 personal_items（程序会自动将 amount_yuan 减去个人专属部分作为公共平摊金额）。如果输入里出现“我 / 我的 / 本人”等第一人称且未明确说明对应哪位室友，切勿自行猜测，请把"我"加入 unknown_members，并在 questions 中反问“请问其中的「我」对应哪位室友？”，同时切勿忽略这笔个人专属费用。
2. 若输入未提及某人的私有账单或分摊比例，默认就是参与人平摊，无需在 questions 里反问平摊方式。但如果输入既没有点名参与人、也没有说“大家/全员/宿舍/都参加”，请务必将 participants 留空 []，并在 questions 里反问“请问这笔账有哪些室友参与平摊？”。
3. 缺少「谁是付款人」、「哪些人参与平摊」或「具体金额」等关键信息时，仍尽量先给出草稿（payer 留空、participants 留空），并在 questions 中用自然中文反问确认。
4. 若输入提到相对时间（如“昨天晚上”“前天”“上周五”），请基于今天日期准确换算为 YYYY-MM-DD HH:mm 填入 bill_time。
5. 若输入明显包含多人点不同价格菜品+满减/配送费，请填充 group_order.items（按每人原价），程序会精确按比例摊平。
6. 【人名与别名匹配（非常重要）】：用户输入可能来自语音输入、截图 OCR 或寝室日常称呼（别名/昵称、同音字、谐音错别字、姓氏简称如“老王”“小李”）。请务必优先对照「当前寝室活跃成员」及其括号中的「别名」，将匹配到的称呼统一输出为成员的标准姓名（不要输出别名或错别字）。
7. 金额单位均为元（数字）。只提取明确出现的信息，不要编造不存在的账单。
''';

    final followUpBlock =
        followUpAnswer != null && followUpAnswer.trim().isNotEmpty
        ? '''

你上一轮向用户提出的确认问题：
${previousQuestions.join('\n')}
用户最新补充回答：
${followUpAnswer.trim()}
请结合用户补充回答，重新输出完整的最终 JSON，并将已解决的问题从 questions 中移除。
'''
        : '';

    final user =
        '''
今天日期与当前时间：$today $nowTime
当前寝室活跃成员：$memberNames
用户输入内容：
${trimmed.isEmpty ? '（请直接识别附带图片中的订单或聊天账单信息）' : trimmed}$followUpBlock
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
    return decodeAiResponse(raw, activeMembers, now: clock);
  }

  FlashNoteResult decodeAiResponse(
    String rawText,
    List<Member> members, {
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

    final bills = <FlashBillDraft>[];
    final rawBills = decoded['bills'];
    if (rawBills is List) {
      for (final entry in rawBills.whereType<Map>()) {
        final title = _readString(entry['title']);
        if (title.isEmpty) continue;
        final rawPayerName = _readString(entry['payer']);
        final matchedPayer = _matchMember(rawPayerName, activeMembers);
        final payer = matchedPayer ?? fallbackMember;
        final payerUnknown = matchedPayer == null;
        final billTime = _parseDateTime(_readString(entry['bill_time']));
        final rawGroup = entry['group_order'];
        GroupOrderBreakdown? breakdown;
        if (rawGroup is Map && rawGroup['items'] is List) {
          final orderItems = <GroupOrderItem>[];
          final usedIds = <int>{};
          for (final item in (rawGroup['items'] as List).whereType<Map>()) {
            final origCents = _yuanToCents(item['original_yuan']);
            if (origCents <= 0) continue;
            final matched =
                _matchMember(_readString(item['member']), activeMembers) ??
                activeMembers.firstWhere(
                  (m) => !usedIds.contains(m.id),
                  orElse: () => fallbackMember,
                );
            usedIds.add(matched.id);
            orderItems.add(
              GroupOrderItem(
                memberId: matched.id,
                memberName: matched.name,
                itemName: _readString(item['item']),
                originalCents: origCents,
              ),
            );
          }
          if (orderItems.isNotEmpty) {
            breakdown = calculateGroupOrder(
              items: orderItems,
              discountCents: _yuanToCents(rawGroup['discount_yuan']),
              extraFeeCents: _yuanToCents(rawGroup['extra_fee_yuan']),
            );
          }
        }

        if (breakdown != null && breakdown.finalTotalCents > 0) {
          final personal = <int, int>{};
          for (final share in breakdown.shares) {
            personal[share.memberId] =
                (personal[share.memberId] ?? 0) + share.finalCents;
          }
          bills.add(
            FlashBillDraft(
              title: title,
              payerId: payer.id,
              payerName: payer.name,
              totalCents: breakdown.finalTotalCents,
              participantIds: personal.keys.toList(),
              personalAmounts: personal,
              groupBreakdown: breakdown,
              createdAt: billTime,
              payerUnknown: payerUnknown,
            ),
          );
        } else {
          final cents = _yuanToCents(entry['amount_yuan']);
          if (cents <= 0) continue;
          final rawParticipants = entry['participants'];
          final participantIds = <int>{};
          if (rawParticipants is List) {
            for (final name in rawParticipants) {
              final matched = _matchMember(_readString(name), activeMembers);
              if (matched != null) participantIds.add(matched.id);
            }
          }
          final personal = <int, int>{};
          final rawPersonal = entry['personal_items'];
          if (rawPersonal is List) {
            for (final item in rawPersonal.whereType<Map>()) {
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
          final totalCents = sharedCents + personalSum;
          final participantsUnknown =
              sharedCents > 0 && participantIds.isEmpty;
          bills.add(
            FlashBillDraft(
              title: title,
              payerId: payer.id,
              payerName: payer.name,
              totalCents: totalCents,
              sharedCents: sharedCents,
              participantIds: participantIds.toList(),
              personalAmounts: personal,
              createdAt: billTime,
              payerUnknown: payerUnknown,
              participantsUnknown: participantsUnknown,
            ),
          );
        }
      }
    }

    final matters = <FlashMatterDraft>[];
    final rawMatters = decoded['matters'];
    if (rawMatters is List) {
      for (final entry in rawMatters.whereType<Map>()) {
        final title = _readString(entry['title']);
        if (title.isEmpty) continue;
        final owner = _matchMember(_readString(entry['owner']), activeMembers);
        final due = _parseDate(_readString(entry['due_date']));
        matters.add(
          FlashMatterDraft(
            title: title,
            note: _readString(entry['note']),
            ownerId: owner?.id,
            ownerName: owner?.name,
            due: due,
            urgent: entry['urgent'] == true,
          ),
        );
      }
    }

    final unknownMembers = <String>[];
    final rawUnknown = decoded['unknown_members'];
    if (rawUnknown is List) {
      for (final item in rawUnknown) {
        final name = _readString(item);
        if (name.isNotEmpty &&
            _matchMember(name, activeMembers) == null &&
            !unknownMembers.contains(name)) {
          unknownMembers.add(name);
        }
      }
    }

    final questions = <String>[];
    final rawQuestions = decoded['questions'];
    if (rawQuestions is List) {
      for (final q in rawQuestions) {
        final text = _readString(q);
        if (text.isNotEmpty) questions.add(text);
      }
    }
    if (questions.isEmpty && unknownMembers.isNotEmpty) {
      questions.add('请指定「${unknownMembers.join('、')}」分别对应哪位室友：');
    } else if (unknownMembers.isEmpty) {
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
      commentary = _defaultCommentary(bills, matters);
    }

    return FlashNoteResult(
      bills: bills,
      matters: matters,
      commentary: commentary,
      usedAi: true,
      followUpQuestions: questions,
      unknownMembers: unknownMembers,
    );
  }

  /// Offline heuristic fallback when no API key is configured or offline.
  FlashNoteResult parseLocally({
    required String input,
    required List<Member> members,
    DateTime? now,
  }) {
    final activeMembers = members.where((m) => m.active).toList();
    if (activeMembers.isEmpty) {
      return const FlashNoteResult(
        bills: [],
        matters: [],
        commentary: '请先添加寝室成员后再记账。',
        usedAi: false,
      );
    }
    final clock = now ?? DateTime.now();
    final segments = input
        .split(RegExp(r'[\n，,。；;！!]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final bills = <FlashBillDraft>[];
    final matters = <FlashMatterDraft>[];
    final moneyPattern = RegExp(
      r'(?:¥|￥|RMB)?\s*(\d+(?:\.\d{1,2})?)\s*(?:元|块|块钱|¥|￥)?',
    );
    final reminderPattern = RegExp(r'(提醒|记得|值日|倒垃圾|打扫|交电费|交水费|买水|采购|取快递|拿外卖)');

    for (final seg in segments) {
      final matchedMembers = [
        for (final m in activeMembers)
          if (seg.contains(m.name) || m.aliases.any((a) => seg.contains(a))) m,
      ];
      final hasMoneyWord = RegExp(
        r'(\d+(?:\.\d{1,2})?\s*(?:元|块|块钱))|(?:¥|￥)\s*\d+(?:\.\d{1,2})?|花了|垫付|请喝|买了|拼单|AA|平摊',
      ).hasMatch(seg);
      final moneyMatch = hasMoneyWord ? moneyPattern.firstMatch(seg) : null;

      if (moneyMatch != null) {
        final yuan = double.tryParse(moneyMatch.group(1)!) ?? 0;
        final cents = (yuan * 100).round();
        if (cents > 0) {
          final payer = matchedMembers.isNotEmpty
              ? matchedMembers.first
              : activeMembers.first;
          DateTime? billTime;
          if (seg.contains('昨天') || seg.contains('昨晚')) {
            billTime = DateTime(
              clock.year,
              clock.month,
              clock.day - 1,
              seg.contains('昨晚') ? 20 : clock.hour,
              seg.contains('昨晚') ? 0 : clock.minute,
            );
          } else if (seg.contains('前天')) {
            billTime = DateTime(clock.year, clock.month, clock.day - 2, 12, 0);
          }
          final title = _cleanBillTitle(seg, payer.name, moneyMatch.group(0)!);
          bills.add(
            FlashBillDraft(
              title: title.isEmpty ? '寝室消费' : title,
              payerId: payer.id,
              payerName: payer.name,
              totalCents: cents,
              participantIds: activeMembers.map((m) => m.id).toList(),
              createdAt: billTime,
              payerUnknown: matchedMembers.isEmpty,
            ),
          );
          continue;
        }
      }

      if (reminderPattern.hasMatch(seg)) {
        final owner = matchedMembers.isNotEmpty ? matchedMembers.first : null;
        DateTime? due;
        if (seg.contains('明天')) {
          due = DateTime(clock.year, clock.month, clock.day + 1);
        } else if (seg.contains('后天')) {
          due = DateTime(clock.year, clock.month, clock.day + 2);
        } else if (seg.contains('今天') || seg.contains('今晚')) {
          due = DateTime(clock.year, clock.month, clock.day);
        }
        matters.add(
          FlashMatterDraft(
            title: seg.length > 32 ? '${seg.substring(0, 32)}…' : seg,
            ownerId: owner?.id,
            ownerName: owner?.name,
            due: due,
            urgent: seg.contains('紧急') || seg.contains('马上') || seg.contains('立刻'),
          ),
        );
      }
    }

    return FlashNoteResult(
      bills: bills,
      matters: matters,
      commentary: _defaultCommentary(bills, matters, offline: true),
      usedAi: false,
    );
  }
}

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
  // Handle common roommate nicknames like "老李", "小王", "阿张", "李总", "王哥".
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

String _cleanBillTitle(String seg, String payerName, String moneyText) {
  var text = seg
      .replaceFirst(payerName, '')
      .replaceFirst(moneyText, '')
      .replaceAll(
        RegExp(r'刚才|刚刚|今天|昨晚|垫付了?|买了|请喝|大家|平摊|AA|均摊|一共|总共|花了|块钱|元|块'),
        '',
      )
      .trim();
  if (text.length > 20) text = text.substring(0, 20);
  return text;
}

String _defaultCommentary(
  List<FlashBillDraft> bills,
  List<FlashMatterDraft> matters, {
  bool offline = false,
}) {
  if (bills.isEmpty && matters.isEmpty) {
    return offline
        ? '本地规则暂未识别到明确金额或提醒，配置 AI API 后可理解更复杂的截图和聊天记录。'
        : '这段内容里暂时没发现明确的账单或待办，可以补充金额或提醒事项再试试。';
  }
  final mode = offline ? '（离线规则解析）' : '';
  if (bills.isNotEmpty && matters.isNotEmpty) {
    return '已拆解 ${bills.length} 笔账单和 ${matters.length} 条事务$mode，核对无误后一键入库，寝室和平全靠它！';
  }
  if (bills.isNotEmpty) {
    final payer = bills.first.payerName;
    return '已识别 ${bills.length} 笔账单$mode！感谢 $payer 先行垫付，其余室友记得早日结清~';
  }
  return '已提炼 ${matters.length} 条寝室事务$mode，谁接单谁积功德！';
}
