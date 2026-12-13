import 'package:dormos/domain/ai_flash_note.dart';
import 'package:dormos/domain/models.dart';
import 'package:dormos/domain/preferences.dart';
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

  group('Group order proportional split', () {
    test('splits discount and extra fees accurately to the exact cent', () {
      final breakdown = calculateGroupOrder(
        items: const [
          GroupOrderItem(
            memberId: 1,
            memberName: '张三',
            itemName: '黄焖鸡',
            originalCents: 2400,
          ),
          GroupOrderItem(
            memberId: 2,
            memberName: '李四',
            itemName: '盖浇饭',
            originalCents: 1900,
          ),
          GroupOrderItem(
            memberId: 3,
            memberName: '王五',
            itemName: '炒面',
            originalCents: 1700,
          ),
        ],
        discountCents: 1500,
        extraFeeCents: 600,
      );

      expect(breakdown.subtotalCents, 6000);
      expect(breakdown.finalTotalCents, 5100);
      final sum = breakdown.shares.fold<int>(0, (s, item) => s + item.finalCents);
      expect(sum, 5100);
      expect(breakdown.biggestSaver?.memberName, '张三');

      final bill = breakdown.toBillDraft(title: '中午外卖', payerId: 1);
      expect(bill.sharedAmount, 0);
      expect(bill.personalAmounts[1], 2040);
      expect(bill.personalAmounts[2], 1615);
      expect(bill.personalAmounts[3], 1445);
    });
  });

  group('AiFlashNoteService', () {
    const service = AiFlashNoteService();

    test('decodes structured JSON with group order and matter', () {
      const fakeReply = '''
<think>parsing</think>
```json
{
  "bills": [
    {
      "title": "黄焖鸡拼单",
      "payer": "张三",
      "amount_yuan": 51,
      "participants": ["张三", "李四", "王五"],
      "group_order": {
        "discount_yuan": 15,
        "extra_fee_yuan": 6,
        "items": [
          {"member": "张三", "item": "黄焖鸡", "original_yuan": 24},
          {"member": "李四", "item": "盖浇饭", "original_yuan": 19},
          {"member": "王五", "item": "炒面", "original_yuan": 17}
        ]
      }
    }
  ],
  "matters": [
    {
      "title": "倒垃圾并交电费",
      "owner": "李四",
      "due_date": "2026-12-14",
      "urgent": true,
      "note": "宿舍门后两袋"
    }
  ],
  "commentary": "张总大气垫付，其余两位记得赶紧转账！"
}
```
''';
      final result = service.decodeAiResponse(fakeReply, members);
      expect(result.usedAi, isTrue);
      expect(result.bills, hasLength(1));
      expect(result.bills.first.isGroupOrder, isTrue);
      expect(result.bills.first.totalCents, 5100);
      expect(result.matters, hasLength(1));
      expect(result.matters.first.ownerId, 2);
      expect(result.matters.first.urgent, isTrue);
      expect(result.commentary, contains('张总'));
    });

    test('parses simple bill and reminder offline', () {
      final result = service.parseLocally(
        input: '刚才张三垫付了36块买两桶水大家平摊，明天提醒李四倒垃圾',
        members: members,
        now: DateTime(2026, 12, 13),
      );
      expect(result.usedAi, isFalse);
      expect(result.bills, hasLength(1));
      expect(result.bills.first.payerId, 1);
      expect(result.bills.first.totalCents, 3600);
      expect(result.matters, hasLength(1));
      expect(result.matters.first.ownerId, 2);
      expect(result.matters.first.due, DateTime(2026, 12, 14));
    });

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

      final receipt = bill.toReceiptBreakdown(members);
      expect(receipt.finalTotalCents, 10500);
      expect(receipt.shares, hasLength(3));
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
  });
}
