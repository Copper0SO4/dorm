import 'package:dormos/domain/ai_flash_note.dart';
import 'package:dormos/domain/matters.dart';
import 'package:dormos/domain/models.dart';
import 'package:dormos/domain/preferences.dart';
import 'package:dormos/domain/schedule.dart';
import 'package:dormos/game/bot_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const members = <Member>[
    (
      id: 1,
      name: '张三',
      active: true,
      identityCode: 'm1',
      avatar: null,
      deviceCode: null,
      aliases: ['老张', '法外狂徒'],
    ),
    (
      id: 2,
      name: '李四',
      active: true,
      identityCode: 'm2',
      avatar: null,
      deviceCode: null,
      aliases: ['四哥'],
    ),
    (
      id: 3,
      name: '王五',
      active: true,
      identityCode: 'm3',
      avatar: null,
      deviceCode: null,
      aliases: [],
    ),
  ];

  group('Google AI Studio (Gemini) provider', () {
    test('has expected default endpoint and model', () {
      expect(BotProvider.gemini.label, 'Google AI Studio');
      expect(
        BotProvider.gemini.defaultBase,
        'https://generativelanguage.googleapis.com/v1beta/openai',
      );
      expect(BotProvider.gemini.defaultModel, 'gemini-2.5-flash');

      const profile = BotProfile(
        enabled: true,
        provider: BotProvider.gemini,
        baseUrl: 'https://generativelanguage.googleapis.com',
        model: 'gemini-2.5-flash',
        effort: BotEffort.low,
        apiKey: 'AIzaSyTestKey123',
      );
      expect(
        botEndpoint(profile).toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
      );
      expect(
        botModelsEndpoint(profile).toString(),
        'https://generativelanguage.googleapis.com/v1beta/openai/models',
      );
    });
  });

  group('AiFlashNoteService', () {
    const service = AiFlashNoteService();

    test('matches roommate nicknames like 老李 or 张总 when decoding AI JSON', () {
      const reply = '''
{
  "bills": [
    {"title": "买水", "payer": "张总", "amount_yuan": 24, "participants": ["老李", "王哥"]}
  ],
  "matters": [
    {"title": "倒垃圾", "owner": "小李", "due_date": "", "urgent": false}
  ],
  "commentary": "已记账"
}
''';
      final result = service.decodeAiResponse(reply, members);
      expect(result.bills.single.payerId, 1);
      expect(result.bills.single.participantIds, containsAll([2, 3]));
      expect(result.matters.single.ownerId, 2);
    });

    test('splits mixed shared + personal_items bill accurately', () {
      const reply = '''
{
  "bills": [
    {
      "title": "疯狂星期四",
      "payer": "张三",
      "amount_yuan": 105,
      "participants": ["张三", "李四", "王五"],
      "personal_items": [{"member": "张三", "amount_yuan": 3}]
    }
  ],
  "matters": [],
  "commentary": "V 我 50 吃疯狂星期四！"
}
''';
      final result = service.decodeAiResponse(reply, members);
      final bill = result.bills.single;
      expect(bill.totalCents, 10500);
      expect(bill.effectiveSharedCents, 10200);
      expect(bill.personalAmounts[1], 300);
      final draft = bill.toBillDraft();
      expect(draft.sharedAmount, 10200);
      expect(draft.personalAmounts[1], 300);
    });

    test('parses bill_time and generates follow-up when payer is missing', () {
      const reply = '''
{
  "bills": [
    {
      "title": "疯狂星期四",
      "payer": "",
      "amount_yuan": 105,
      "bill_time": "2026-12-12 19:30",
      "participants": ["张三", "李四", "王五"],
      "personal_items": [{"member": "张三", "amount_yuan": 3}]
    }
  ],
  "matters": [],
  "questions": ["请问这笔「疯狂星期四」是谁垫付的？"],
  "commentary": "差一点就记完了，告诉我谁付的钱！"
}
''';
      final result = service.decodeAiResponse(reply, members);
      expect(result.followUpQuestions, ['请问这笔「疯狂星期四」是谁垫付的？']);
      final bill = result.bills.single;
      expect(bill.payerUnknown, isTrue);
      expect(bill.createdAt, DateTime(2026, 12, 12, 19, 30));
      expect(bill.toBillDraft().createdAt, DateTime(2026, 12, 12, 19, 30));
    });

    test('stores per-provider AI configs independently without overwriting', () {
      final prefs = DormPreferences(
        botApiEnabled: true,
        botProvider: BotProvider.gemini.name,
        botProviderConfigs: DormPreferences.encodeProviderConfigs({
          'gemini': {
            'base': 'https://generativelanguage.googleapis.com/v1beta/openai',
            'model': 'gemini-2.5-flash',
            'key': 'AIzaGeminiKey',
            'effort': 'low',
            'metadata': '',
          },
          'deepseek': {
            'base': 'https://api.deepseek.com',
            'model': 'deepseek-flash',
            'key': 'sk-deepseek-key',
            'effort': 'high',
            'metadata': '',
          },
        }),
      );
      final gemini = BotProfile.forProvider(prefs, BotProvider.gemini);
      final deepseek = BotProfile.forProvider(prefs, BotProvider.deepseek);
      expect(gemini.apiKey, 'AIzaGeminiKey');
      expect(gemini.model, 'gemini-2.5-flash');
      expect(deepseek.apiKey, 'sk-deepseek-key');
      expect(deepseek.effort, BotEffort.high);
    });

    test('saves and loads multiple custom presets even for the same provider', () {
      const p1 = BotConfigPreset(
        id: 'p_flash',
        name: 'Gemini 日常',
        provider: BotProvider.gemini,
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
        model: 'gemini-2.5-flash',
        apiKey: 'AIzaFlashKey',
        effort: BotEffort.automatic,
      );
      const p2 = BotConfigPreset(
        id: 'p_pro',
        name: 'Gemini Pro 备用',
        provider: BotProvider.gemini,
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
        model: 'gemini-2.5-pro',
        apiKey: 'AIzaProKey',
        effort: BotEffort.high,
      );
      const p3 = BotConfigPreset(
        id: 'p_relay',
        name: '中转站 OpenAI',
        provider: BotProvider.openai,
        baseUrl: 'https://relay.example.com/v1',
        model: 'gpt-5',
        apiKey: 'sk-relay-key',
        effort: BotEffort.medium,
      );

      final encoded = BotProfile.encodePresets([p1, p2, p3], 'p_pro');
      final prefs = DormPreferences(
        botApiEnabled: true,
        botProvider: BotProvider.gemini.name,
        botProviderConfigs: encoded,
      );

      final (loaded, activeId) = BotProfile.loadPresets(prefs);
      expect(loaded, hasLength(3));
      expect(activeId, 'p_pro');
      expect(loaded[0].name, 'Gemini 日常');
      expect(loaded[1].model, 'gemini-2.5-pro');
      expect(loaded[2].baseUrl, 'https://relay.example.com/v1');

      final active = BotProfile.fromPreferences(prefs);
      expect(active.displayLabel, 'Gemini Pro 备用');
      expect(active.apiKey, 'AIzaProKey');
      expect(active.model, 'gemini-2.5-pro');
    });

    test('extracts unknown_members for structured member mapping follow-up', () {
      const reply = '''
{
  "bills": [],
  "matters": [],
  "unknown_members": ["小红", "小明", "张三"],
  "questions": ["小红、小明不在寝室名单里，分别对应哪位室友？"],
  "commentary": "先帮我确认一下人名对应关系哦"
}
''';
      final result = service.decodeAiResponse(reply, members);
      expect(result.unknownMembers, ['小红', '小明']);
      expect(result.followUpQuestions, isNotEmpty);
    });

    test('matches custom roommate aliases and asks when participants are empty', () {
      const reply = '''
{
  "bills": [
    {
      "title": "肯德基",
      "payer": "法外狂徒",
      "amount_yuan": 103,
      "participants": [],
      "personal_items": [{"member": "四哥", "amount_yuan": 3}]
    }
  ],
  "matters": [],
  "questions": [],
  "commentary": "肯德基吃得不错！"
}
''';
      final result = service.decodeAiResponse(reply, members);
      final bill = result.bills.single;
      expect(bill.payerId, 1);
      expect(bill.personalAmounts[2], 300);
      expect(bill.participantsUnknown, isTrue);
      expect(bill.participantIds, isEmpty);
      expect(
        result.followUpQuestions.any((q) => q.contains('参与平摊')),
        isTrue,
      );
    });

    test('decodes bill_payments, matter_updates, and chore_actions from context', () {
      final ctx = DormAiContext(
        recentBills: [
          DormBillSnapshot(
            bill: (
              id: 12,
              title: '疯狂星期四',
              total: 10500,
              payerId: 2,
              payer: '李四',
              createdAt: '2026-12-12T12:30:00',
              supplyName: null,
              outstanding: 7000,
              personalAmount: 0,
            ),
            shares: const [
              (memberId: 1, member: '张三', amount: 3500, personalAmount: 0, paid: 0),
              (memberId: 2, member: '李四', amount: 3500, personalAmount: 0, paid: 3500),
              (memberId: 3, member: '王五', amount: 3500, personalAmount: 0, paid: 0),
            ],
          ),
        ],
        settlements: const [
          (
            debtorId: 1,
            debtor: '张三',
            payerId: 2,
            payer: '李四',
            charges: [
              (
                billId: 12,
                title: '疯狂星期四',
                createdAt: '2026-12-12T12:30:00',
                amount: 3500,
              ),
            ],
          ),
        ],
        supplies: const [
          (
            id: 3,
            name: '抽纸',
            category: '日用品',
            quantity: 2,
            location: '书桌',
            note: '',
            status: PurchaseStatus.stocked,
          ),
        ],
        matters: const [
          (
            id: 5,
            title: '报修空调',
            note: '',
            ownerId: 1,
            owner: '张三',
            dueDay: '2026-12-14',
            urgent: false,
            status: MatterStatus.open,
            createdAt: '2026-12-12T10:00:00',
            completedAt: null,
            archived: false,
          ),
        ],
        chores: const [
          (id: 1, title: '倒垃圾', cadence: Cadence.daily, active: true),
          (id: 2, title: '扫地', cadence: Cadence.weekly, active: true),
        ],
        shifts: const [
          (
            id: 8,
            taskId: 1,
            title: '倒垃圾',
            day: '2026-12-13',
            memberId: 1,
            member: '张三',
            memberActive: true,
            completedAt: null,
          ),
          (
            id: 9,
            taskId: 2,
            title: '扫地',
            day: '2026-12-13',
            memberId: 2,
            member: '李四',
            memberActive: true,
            completedAt: null,
          ),
        ],
      );

      const reply = '''
{
  "bills": [],
  "bill_payments": [
    {"bill_id": 12, "member": "老张", "amount_yuan": 0}
  ],
  "settlements": [
    {"debtor": "张三", "payer": "李四", "amount_yuan": 0}
  ],
  "bill_deletes": [12],
  "matters": [],
  "matter_updates": [
    {"matter_id": 5, "status": "done", "archive": false}
  ],
  "chore_actions": [
    {"action": "complete_shift", "shift_id": 8},
    {"action": "reassign_shift", "shift_id": 9, "to_member": "王五"},
    {"action": "swap_shifts", "shift_id": 8, "second_shift_id": 9},
    {"action": "add_chore", "title": "拖地", "cadence": "weekly", "start_date": "2026-12-14"},
    {"action": "rename_chore", "chore_id": 1, "title": "清运垃圾"},
    {"action": "archive_chore", "chore_id": 1},
    {"action": "archive_chore", "chore_id": 2}
  ],
  "supply_actions": [
    {"action": "add_supply", "name": "矿泉水", "category": "饮水", "quantity": 24, "location": "阳台", "status": "stocked"},
    {"action": "update_supply", "supply_id": 3, "quantity": 0, "status": "needed"},
    {"action": "mark_ordered", "supply_id": 3},
    {"action": "receive_supply", "supply_id": 3, "units": 10},
    {"action": "delete_supply", "supply_id": 3}
  ],
  "commentary": "账单付款、待办和卫生全都安排好了！"
}
''';
      final result = service.decodeAiResponse(
        reply,
        members,
        context: ctx,
        now: DateTime(2026, 12, 13, 18, 0),
      );
      expect(result.billPayments, hasLength(1));
      expect(result.billPayments.single.billId, 12);
      expect(result.billPayments.single.memberId, 1);
      expect(result.billPayments.single.amountCents, 3500);

      expect(result.settlements, hasLength(1));
      expect(result.settlements.single.debtorId, 1);
      expect(result.settlements.single.payerId, 2);
      expect(result.settlements.single.amountCents, 3500);

      expect(result.billDeletes, hasLength(1));
      expect(result.billDeletes.single.billId, 12);

      expect(result.matterUpdates, hasLength(1));
      expect(result.matterUpdates.single.matterId, 5);
      expect(result.matterUpdates.single.targetStatus, MatterStatus.done);

      expect(result.choreActions, hasLength(7));
      expect(result.choreActions[0].type, FlashChoreActionType.completeShift);
      expect(result.choreActions[1].type, FlashChoreActionType.reassignShift);
      expect(result.choreActions[2].type, FlashChoreActionType.swapShifts);
      expect(result.choreActions[2].secondShiftId, 9);
      expect(result.choreActions[3].type, FlashChoreActionType.addChore);
      expect(result.choreActions[4].type, FlashChoreActionType.renameChore);
      expect(result.choreActions[4].newTitle, '清运垃圾');
      expect(result.choreActions[5].type, FlashChoreActionType.archiveChore);
      expect(result.choreActions[6].type, FlashChoreActionType.archiveChore);

      expect(result.supplyActions, hasLength(5));
      expect(result.supplyActions[0].type, FlashSupplyActionType.addSupply);
      expect(result.supplyActions[0].quantity, 24);
      expect(result.supplyActions[1].type, FlashSupplyActionType.updateSupply);
      expect(result.supplyActions[1].status, PurchaseStatus.needed);
      expect(result.supplyActions[2].type, FlashSupplyActionType.markOrdered);
      expect(result.supplyActions[3].type, FlashSupplyActionType.receiveSupply);
      expect(result.supplyActions[3].receiveUnits, 10);
      expect(result.supplyActions[4].type, FlashSupplyActionType.deleteSupply);
    });

    test('decodes structured clarifications with time-granularity options', () {
      const reply = '''
{
  "bills": [],
  "bill_payments": [],
  "matters": [],
  "clarifications": [
    {
      "question": "昨天有两笔「疯狂星期四」，请问张三给的是哪一笔的钱？",
      "options": [
        {
          "label": "昨天 中午 12:30 · 疯狂星期四 (¥105.00，张三待付 ¥35.00)",
          "answer": "指账单 #12（昨天中午 12:30 的疯狂星期四）"
        },
        {
          "label": "昨天 晚上 19:20 · 疯狂星期四 (¥88.00，张三待付 ¥44.00)",
          "answer": "指账单 #13（昨天晚上 19:20 的疯狂星期四）"
        }
      ]
    }
  ],
  "commentary": "昨天吃了两顿疯狂星期四，先选一下是中午还是晚上那笔吧！"
}
''';
      final result = service.decodeAiResponse(reply, members);
      expect(result.needsConfirmation, isTrue);
      expect(result.clarifications, hasLength(1));
      expect(result.clarifications.single.options, hasLength(2));
      expect(result.clarifications.single.options[0].label, contains('中午 12:30'));
      expect(result.clarifications.single.options[1].label, contains('晚上 19:20'));
    });

    test('formats friendly relative time spans for disambiguation', () {
      final now = DateTime(2026, 12, 13, 18, 0);
      expect(
        formatFriendlyTime(DateTime(2026, 12, 12, 12, 30), now),
        '昨天 中午 12:30',
      );
      expect(
        formatFriendlyTime(DateTime(2026, 12, 12, 15, 10), now),
        '昨天 下午 15:10',
      );
      expect(
        formatFriendlyTime(DateTime(2026, 12, 12, 17, 40), now),
        '昨天 下午 17:40',
      );
      expect(
        formatFriendlyTime(DateTime(2026, 12, 13, 20, 5), now),
        '今天 晚上 20:05',
      );
    });

    test('decodes pure query/summary response without generating write actions', () {
      const reply = '''
{
  "bills": [],
  "bill_payments": [],
  "settlements": [],
  "bill_deletes": [],
  "matters": [],
  "matter_updates": [],
  "chore_actions": [],
  "supply_actions": [],
  "commentary": "张三目前还有 ¥35.00 未付款：\\n- 欠李四 ¥35.00（1 笔：「疯狂星期四」35.00元）"
}
''';
      final result = service.decodeAiResponse(reply, members);
      expect(result.hasActions, isFalse);
      expect(result.needsConfirmation, isFalse);
      expect(result.commentary, contains('张三目前还有 ¥35.00 未付款'));
      expect(result.commentary, contains('疯狂星期四'));
    });
  });
}
