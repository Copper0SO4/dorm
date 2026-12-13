import 'dart:io';

import 'package:dormos/domain/cloud.dart';
import 'package:dormos/domain/draw.dart';

import 'package:dormos/data/local_directory.dart';
import 'package:dormos/data/sqlite_repository.dart';
import 'package:dormos/domain/models.dart';
import 'package:dormos/domain/preferences.dart';
import 'package:dormos/domain/matters.dart';
import 'package:dormos/ui/app.dart';
import 'package:dormos/ui/common.dart';
import 'package:dormos/ui/member_identity.dart';
import 'package:dormos/ui/tools/dice_scene.dart';
import 'package:dormos/ui/tools/draw_card.dart';
import 'package:dormos/ui/tools/draw_ceremony.dart';
import 'package:dormos/ui/tools/group_board.dart';
import 'package:dormos/ui/tools/group_scene.dart';
import 'package:dormos/ui/tools_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late SqliteDormRepository repo;
  late DormController controller;

  setUp(() {
    repo = SqliteDormRepository.open(':memory:');
    controller = DormController(repo);
  });

  tearDown(() {
    controller.dispose();
    repo.close();
  });

  test(
    'renamed Windows application still resolves the old data directory',
    () async {
      final roaming = Platform.environment['APPDATA']!;
      final expected = [
        roaming,
        'org.dormos',
        'dormos',
        'dormos',
      ].join(Platform.pathSeparator);
      expect((await dormDataDirectory()).path, expected);
    },
    skip: !Platform.isWindows,
  );

  testWidgets('tools use dorm members for draws and quick rolls', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('甲');
    repo.saveMember('乙');
    repo.saveMember('丙');
    repo.saveMember('丁');
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('寝室工具箱'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始抽签'));
    await tester.pump();
    expect(find.text('抽签中…'), findsOneWidget);
    expect(find.text('洗签中'), findsOneWidget);
    expect(find.text('抽签结果'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.text('抽出签牌'), findsOneWidget);
    expect(find.text('复制结果'), findsNothing);
    await tester.pump(const Duration(milliseconds: 620));
    expect(find.text('揭晓结果'), findsOneWidget);
    expect(find.text('抽签结果'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    final edit = find.ancestor(
      of: find.text('编辑名单'),
      matching: find.byWidgetPredicate((widget) => widget is TextButton),
    );
    expect(tester.widget<TextButton>(edit).onPressed, isNull);
    final stage = find.byType(DrawCeremony);
    final revealFrame = tester.widget<DrawCeremony>(stage);
    final winningLabel = revealFrame.results.single;
    expect(
      revealFrame.pickedSlots.single,
      inInclusiveRange(0, DrawCeremony.ticketCount - 1),
    );
    final stageElement = tester.element(stage);
    await tester.pumpAndSettle();
    expect(find.text('抽签结果'), findsOneWidget);
    expect(find.widgetWithText(Chip, winningLabel), findsOneWidget);
    expect(tester.widget<DrawCeremony>(stage).progress, 1);
    expect(tester.element(stage), same(stageElement));
    expect(
      tester.widget<DrawCeremony>(stage).pickedSlots.single,
      revealFrame.pickedSlots.single,
    );
    await tester.pump(const Duration(seconds: 5));
    expect(tester.widget<DrawCeremony>(stage).results.single, winningLabel);
    expect(find.text('复制结果'), findsOneWidget);
    await tester.tap(find.byTooltip('增加抽取数量'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Chip, winningLabel), findsOneWidget);
    await tester.tap(find.text('再抽一次'));
    await tester.pumpAndSettle();
    final picked = tester.widgetList<Chip>(find.byType(Chip)).toList();
    expect(picked, hasLength(2));
    final multiple = tester.widget<DrawCeremony>(stage);
    expect(multiple.results, [
      for (final chip in picked) (chip.label as Text).data,
    ]);
    expect(multiple.pickedSlots.toSet(), hasLength(2));
    expect(find.text('已揭晓 2 项'), findsOneWidget);
    await tester.tap(find.text('随机分组'));
    await tester.pumpAndSettle();
    expect(find.text('每组 2 人'), findsOneWidget);
    await tester.tap(find.text('开始分组'));
    await tester.pump();
    expect(find.byType(DrawCeremony), findsNothing);
    expect(find.text('正在分配成员'), findsOneWidget);
    final sceneElement = tester.element(find.byType(GroupScene));
    expect(find.text('已入组 0 / 4 人'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1380));
    final partial = tester.widget<GroupBoard>(find.byType(GroupBoard));
    expect(partial.progress, inExclusiveRange(0, 1));
    expect(find.text('复制分组'), findsNothing);
    final names = find.descendant(
      of: find.byType(GroupBoard),
      matching: find.byWidgetPredicate(
        (item) => item is Text && ['甲', '乙', '丙', '丁'].contains(item.data),
      ),
    );
    expect(names.evaluate(), isEmpty);
    expect(find.text('已入组 1 / 4 人'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('第 1 组'), findsOneWidget);
    expect(find.text('第 2 组'), findsOneWidget);
    expect(names.evaluate().length, 4);
    expect(find.text('复制分组'), findsOneWidget);
    expect(tester.element(find.byType(GroupScene)), same(sceneElement));
    expect(
      tester.widget<GroupBoard>(find.byType(GroupBoard)).groups,
      partial.groups,
    );
    final tools = find.byType(ToolsPage);
    final tabs = tester.getRect(
      find.descendant(
        of: tools,
        matching: find.byWidgetPredicate((widget) => widget is SegmentedButton),
      ),
    );
    final controls = tester.getRect(
      find
          .descendant(of: find.byType(DrawCard), matching: find.byType(Card))
          .first,
    );
    final board = tester.getRect(find.byType(GroupBoard));
    expect(controls.left, tabs.left);
    expect(tabs.right, lessThanOrEqualTo(controls.right));
    expect(controls.top - tabs.bottom, greaterThanOrEqualTo(panelGap));
    expect(board.top, controls.top);
    expect(board.left - controls.right, panelGap);
    await tester.tap(find.text('骰子与硬币'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('掷骰子'));
    await tester.pump();
    expect(find.text('骰子滚动中…'), findsOneWidget);
    final points = find.textContaining(RegExp(r'^[1-6] 点$'));
    expect(points, findsNothing);
    final coin = find.ancestor(
      of: find.text('抛硬币'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    expect(tester.widget<FilledButton>(coin).onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 320));
    final rolling = tester.widget<DiceScene>(find.byType(DiceScene));
    expect(rolling.progress, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(points, findsOneWidget);
    final settled = tester.widget<DiceScene>(find.byType(DiceScene));
    expect(settled.progress, 1);
    expect(settled.points, rolling.points);
    expect(tester.widget<Text>(points).data, '${settled.points} 点');
    await tester.tap(find.text('抛硬币'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^(正面|反面)$')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('multiple labels share each ticket in draw order', () {
    for (final (count, sizes) in [
      (5, [2, 1, 1, 1]),
      (100, [25, 25, 25, 25]),
    ]) {
      final results = List.generate(count, (index) => '选项${index + 1}');
      final scene = DrawCeremony(
        progress: 1,
        results: results,
        pickedSlots: const [0, 2, 4, 6],
      );
      final groups = scene.ticketGroups;
      expect(groups.map((group) => group.length), sizes);
      expect(groups.expand((group) => group), results);
    }
  });

  testWidgets('large draws keep four visual slots and all results on a phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final members = List.generate(7, (index) => '选项${index + 1}');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DrawCard(
              mode: DrawMode.draw,
              members: members,
              panelWidth: 416,
            ),
          ),
        ),
      ),
    );
    for (var index = 1; index < members.length; index++) {
      await tester.tap(find.byTooltip('增加抽取数量'));
      await tester.pump();
    }
    await tester.tap(find.text('开始抽签'));
    await tester.pumpAndSettle();

    final scene = tester.widget<DrawCeremony>(find.byType(DrawCeremony));
    expect(scene.results, unorderedEquals(members));
    expect(
      scene.pickedSlots.toSet(),
      hasLength(DrawCeremony.maxDisplayedTickets),
    );
    expect(find.text('已揭晓 7 项 · 分在 4 张签上'), findsOneWidget);
    expect(scene.ticketGroups.map((group) => group.length), [2, 2, 2, 1]);
    expect(scene.ticketGroups.expand((group) => group), scene.results);
    final chips = tester.widgetList<Chip>(find.byType(Chip));
    expect([
      for (final chip in chips) (chip.label as Text).data,
    ], scene.results);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact tools keep results and honor reduced animation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 770));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('甲');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(body: ToolsPage(controller: controller)),
      ),
    );
    await tester.tap(find.text('随机分组'));
    await tester.pump();
    expect(find.text('至少需要 2 名成员，可以编辑名单添加。'), findsOneWidget);
    await tester.tap(find.text('编辑名单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '甲\n乙\n乙');
    await tester.tap(find.text('使用名单'));
    await tester.pumpAndSettle();
    expect(find.text('每组 1 人'), findsOneWidget);
    await tester.tap(find.text('开始分组'));
    await tester.pump();
    expect(find.text('分组结果'), findsOneWidget);
    expect(find.text('正在分配成员'), findsNothing);
    expect(find.byType(GroupScene), findsNothing);
    await tester.tap(find.text('抽签'));
    await tester.pump();
    await tester.tap(find.text('开始抽签'));
    await tester.pump();
    expect(find.text('抽签结果'), findsOneWidget);
    expect(find.text('抽签中…'), findsNothing);
    expect(find.byType(DrawCeremony), findsNothing);

    await tester.tap(find.text('骰子与硬币'));
    await tester.pump();
    await tester.tap(find.text('掷骰子'));
    await tester.pump();
    final points = find.textContaining(RegExp(r'^[1-6] 点$'));
    expect(points, findsOneWidget);
    final recorded = tester.widget<Text>(points).data!;
    expect(find.text('骰子滚动中…'), findsNothing);
    await tester.tap(find.text('抽签'));
    await tester.pump();
    expect(find.text('抽签结果'), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpAndSettle();
    expect(find.text('抽签结果'), findsOneWidget);
    await tester.tap(find.text('骰子与硬币'));
    await tester.pumpAndSettle();
    expect(find.text(recorded), findsOneWidget);
    await tester.tap(find.text('随机分组'));
    await tester.pumpAndSettle();
    expect(find.text('分组结果'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('large grouping scenes batch the members and preserve the total', () {
    final roster = List.generate(100, (i) => '成员${i + 1}');
    final groups = [
      for (final name in roster.reversed) [name],
    ];
    final plan = GroupScenePlan(groups, roster);
    expect(plan.markerCount, 8);
    expect(plan.packetCount, lessThanOrEqualTo(24));
    expect(plan.assignedAt(.25), 0);
    expect(plan.assignedAt(.7), inExclusiveRange(0, 100));
    expect(plan.assignedAt(1), 100);
  });

  testWidgets('skipping a 3D group scene reveals the same split on a phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 770));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final roster = List.generate(7, (i) => '成员${i + 1}');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DrawCard(
              mode: DrawMode.teams,
              members: roster,
              panelWidth: 416,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('开始分组'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final preview = tester.widget<GroupBoard>(find.byType(GroupBoard));
    expect(preview.progress, inExclusiveRange(0, 1));
    expect(preview.groups.map((group) => group.length), [4, 3]);
    expect(preview.groups.expand((group) => group), unorderedEquals(roster));
    final stage = tester.getRect(find.byType(GroupScene));
    expect(stage.width, lessThan(360));
    expect(stage.height, greaterThanOrEqualTo(200));
    await tester.ensureVisible(find.text('跳过动画'));
    await tester.tap(find.text('跳过动画'));
    await tester.pumpAndSettle();
    final result = tester.widget<GroupBoard>(find.byType(GroupBoard));
    expect(result.groups, preview.groups);
    expect(
      tester.getRect(find.byType(GroupScene)).height,
      lessThan(stage.height),
    );
    expect(find.text('复制分组'), findsOneWidget);
    expect(find.text('跳过动画'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ledger heading leaves room for actions at all widths', (
    tester,
  ) async {
    repo.saveMember('小林');
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(DormApp(controller: controller));
    for (final width in [360.0, 980.0, 1280.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpAndSettle();
      final title = tester.getRect(
        find.descendant(
          of: find.byType(PageHeading),
          matching: find.text('公共账本'),
        ),
      );
      final description = tester.getRect(find.text('查看公共费用、个人费用和转账进度。'));
      final button = tester.getRect(find.widgetWithText(FilledButton, '新建账单'));
      expect(title.left, description.left);
      expect(description.top - title.bottom, 4);
      expect(button.right, lessThan(width));
      if (width < 1000) {
        expect(button.top, greaterThanOrEqualTo(description.bottom + 12));
      } else {
        expect(button.left, greaterThan(description.right));
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('first bill continues directly after adding a roommate', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加室友并记账'));
    await tester.pumpAndSettle();
    expect(find.text('继续记账'), findsNothing);
    await tester.tap(find.text('添加成员'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '姓名'), '小林');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续记账'));
    await tester.pumpAndSettle();
    expect(find.text('写入总账'), findsOneWidget);
    expect(repo.members().single.name, '小林');
    expect(tester.takeException(), isNull);
  });

  testWidgets('claim my identity, edit a bill and read its device history', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('张小林');
    repo.saveMember('王小周');
    final bill = repo.addBill(
      const BillDraft(
        title: '公共洗衣液',
        sharedAmount: 751,
        payerId: 1,
        participantIds: [1, 2],
      ),
    );
    final snapshot = repo.cloud.snapshot();
    final imported = CloudSnapshot({
      ...snapshot.tables,
      'shares': {
        for (final entry in snapshot.tables['shares']!.entries)
          entry.key: {
            ...entry.value,
            'amount': 751 - (entry.value['amount'] as int),
          },
      },
    });
    repo.cloud.accept(imported, imported);
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我'));
    await tester.pumpAndSettle();
    expect(find.text('认领寝室身份'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, '张小林'),
        matching: find.widgetWithText(FilledButton, '认领'),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.identity.memberId, 1);
    expect(find.text('编辑我的资料'), findsOneWidget);
    expect(
      tester.widget<DeviceCode>(find.byType(DeviceCode)).code,
      repo.identity.deviceCode,
    );
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('公共洗衣液'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑账单'));
    await tester.pumpAndSettle();
    final label = find.widgetWithText(TextFormField, '账单名称');
    final amount = find.widgetWithText(TextFormField, '公共费用（元）');
    expect(tester.widget<TextFormField>(amount).initialValue, '7.51');
    expect(find.text('王小周承担 ¥3.76 · 转给 张小林'), findsOneWidget);
    await tester.enterText(label, '洗衣液补货');
    await tester.tap(find.text('保存账单修改'));
    await tester.pumpAndSettle();
    expect(repo.billDetail(bill).bill.title, '洗衣液补货');
    expect(
      repo
          .billDetail(bill)
          .shares
          .singleWhere((share) => share.memberId == 2)
          .amount,
      376,
    );
    expect(find.text('账单修改记录'), findsOneWidget);
    expect(find.text('编辑 · 操作设备'), findsOneWidget);
    expect(
      tester.widget<DeviceCode>(find.byType(DeviceCode).first).code,
      repo.identity.deviceCode,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop creates and settles a bill through dialogs', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 810));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('小李');
    repo.saveMember('小周');
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Dorm'), findsOneWidget);
    expect(find.text('DormOS'), findsNothing);
    expect(find.text("Dorm Organizes Roomates' Matters"), findsOneWidget);
    await tester.tap(find.text('新建账单'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '宿舍饮用水');
    await tester.enterText(fields.at(1), '10.01');
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('写入总账'));
    await tester.pumpAndSettle();
    expect(repo.bills().single.outstanding, 500);
    await tester.tap(find.text('宿舍饮用水'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('登记转账'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认登记'));
    await tester.pumpAndSettle();
    expect(repo.bills().single.outstanding, 0);
    expect(find.text('小周 → 小李'), findsOneWidget);
    await tester.tap(find.text('删除账单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(repo.bills(), hasLength(1));
    await tester.tap(find.text('删除账单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(repo.bills(), isEmpty);
    expect(find.text('宿舍饮用水'), findsNothing);
    expect(find.text('已删除账单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bill previews and saves one member personal expense', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final name in ['甲', '乙', '丙']) {
      repo.saveMember(name);
    }
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建账单'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '聚餐与饮料');
    await tester.enterText(find.byType(TextFormField).at(1), '30');
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('丙').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    final addPersonal = find.text('添加个人费用');
    await tester.ensureVisible(addPersonal);
    await tester.tap(addPersonal);
    await tester.pumpAndSettle();
    final person = find.byKey(const ValueKey('personal-member-1'));
    await tester.ensureVisible(person);
    await tester.tap(person);
    await tester.pumpAndSettle();
    final amount = find.byKey(const ValueKey('personal-amount-1'));
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '8');
    await tester.pumpAndSettle();
    expect(find.text('甲承担 ¥18.00 · 转给 丙'), findsOneWidget);
    expect(find.text('公共分摊 ¥10.00 · 个人费用 ¥8.00'), findsOneWidget);
    await tester.tap(find.text('写入总账'));
    await tester.pumpAndSettle();
    expect(repo.bills().single.outstanding, 2800);
    await tester.tap(find.text('聚餐与饮料'));
    await tester.pumpAndSettle();
    expect(find.text('待转给 丙 ¥18.00'), findsOneWidget);
    expect(find.text('公共分摊 ¥10.00 · 个人费用 ¥8.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters bills by keyword and outstanding balance', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('阿青');
    repo.saveMember('小林');
    repo.addBill(
      const BillDraft(
        title: '外卖',
        sharedAmount: 2000,
        payerId: 1,
        participantIds: [2],
      ),
    );
    final settled = repo.addBill(
      const BillDraft(
        title: '卫生纸',
        sharedAmount: 800,
        payerId: 2,
        participantIds: [1],
      ),
    );
    repo.recordTransfer(settled, 1, 800);
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('外卖'), findsOneWidget);
    expect(find.text('卫生纸'), findsOneWidget);
    await tester.tap(find.text('仅待结清'));
    await tester.pumpAndSettle();
    expect(find.text('外卖'), findsOneWidget);
    expect(find.text('卫生纸'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, '搜索账单'), '小林');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的账单'), findsOneWidget);
    await tester.tap(find.text('仅待结清'));
    await tester.pumpAndSettle();
    expect(find.text('卫生纸'), findsOneWidget);
    expect(find.text('外卖'), findsNothing);
  });

  testWidgets('opens the matters board and completes an assigned matter', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('小黎');
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('寝室事务'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建事务'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '事务标题'), '报告漏水');
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小黎').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.matters().single.owner, '小黎');
    await tester.tap(find.text('报告漏水'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<MatterStatus>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已完成').last);
    await tester.pumpAndSettle();
    expect(repo.matters().single.status, MatterStatus.done);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('已完成 · 1'));
    await tester.pumpAndSettle();
    expect(find.text('报告漏水'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('records and displays one transfer for two bills', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('小周');
    repo.saveMember('小林');
    for (final title in ['纸巾', '豆浆']) {
      repo.addBill(
        BillDraft(
          title: title,
          sharedAmount: 500,
          payerId: 1,
          participantIds: [2],
        ),
      );
    }
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.text('结算中心'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小林 → 小周'));
    await tester.pumpAndSettle();
    expect(find.text('登记 ¥10.00'), findsOneWidget);
    await tester.tap(find.text('确认登记'));
    await tester.pumpAndSettle();
    expect(repo.bills().every((bill) => bill.outstanding == 0), isTrue);
    await tester.tap(find.text('结算记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小林 → 小周 · ¥10.00'));
    await tester.pumpAndSettle();
    expect(find.text('纸巾'), findsOneWidget);
    expect(find.text('豆浆'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved budget compares against public spending in the report', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.saveMember('阿青');
    repo.saveMember('小林');
    repo.addBill(
      const BillDraft(
        title: '餐费',
        sharedAmount: 3200,
        personalAmounts: {2: 700},
        payerId: 1,
        participantIds: [1, 2],
      ),
    );
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('账本偏好'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('月度公共预算'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, '月度公共预算（元）'),
      '30',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('月度分析'));
    await tester.pumpAndSettle();
    expect(find.text('已用 ¥32.00 / ¥30.00'), findsOneWidget);
    expect(find.text('已超出 ¥2.00'), findsOneWidget);
    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.text('这个月暂无垫付记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('procurement queue orders and receives a low stock item', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo.savePreferences(
      const DormPreferences(startupPage: StartupPage.supplies),
    );
    repo.saveSupply((
      name: '海绵',
      category: '清洁用品',
      quantity: 1,
      location: '',
      note: '',
      status: PurchaseStatus.stocked,
    ));
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('低库存'), findsOneWidget);
    await tester.tap(find.text('采购清单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标记采购中'));
    await tester.pumpAndSettle();
    expect(repo.supplies().single.status, PurchaseStatus.ordered);
    await tester.tap(find.text('补货入库'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '本次入库数量'), '4');
    await tester.tap(find.text('确认入库'));
    await tester.pumpAndSettle();
    expect(repo.supplies().single.quantity, 5);
    expect(find.text('暂无待采购物资'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow screen uses bottom navigation and toggles dark theme', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
    expect(find.text('任务设置'), findsOneWidget);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('寝室管理'), findsOneWidget);
    expect(find.text('本机数据'), findsOneWidget);
    expect(find.text('寝室成员'), findsNothing);
    expect(find.byType(DropdownButtonFormField<AppearanceMode>), findsNothing);
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<AppearanceMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色').last);
    await tester.pumpAndSettle();
    expect(repo.appearanceMode, AppearanceMode.dark);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('寝室管理'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('任务设置'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('公共物资'));
    await tester.pumpAndSettle();
    expect(find.text('新增物资'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'members dialog deletes unused members and explains blocked deletes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      repo.saveMember('甲');
      repo.saveMember('乙');
      repo.addBill(
        const BillDraft(
          title: '电费',
          sharedAmount: 200,
          payerId: 1,
          participantIds: [1],
        ),
      );
      await tester.pumpWidget(DormApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('寝室管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('寝室成员'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('成员操作').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除成员'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(repo.members().map((member) => member.name), ['甲']);

      await tester.tap(find.byTooltip('成员操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除成员'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(find.text('无法删除成员'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '关闭').last);
      await tester.pumpAndSettle();
      expect(repo.members().map((member) => member.name), ['甲']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'data settings factory reset clears business data and appearance',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      repo.saveMember('室友甲');
      repo.addBill(
        const BillDraft(
          title: '水费',
          sharedAmount: 1000,
          payerId: 1,
          participantIds: [1],
        ),
      );
      repo.saveAppearanceMode(AppearanceMode.dark);
      await tester.pumpWidget(DormApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本机数据'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空数据与恢复出厂设置'));
      await tester.pumpAndSettle();
      expect(find.textContaining('尚未配置 GitHub 仓库'), findsOneWidget);
      for (final label in ['保留仓库配置', '清空远程仓库的 Dorm 数据']) {
        final option = tester.widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, label),
        );
        expect(option.onChanged, isNull);
        expect(option.value, isFalse);
      }
      await tester.tap(find.widgetWithText(FilledButton, '确认清空'));
      await tester.pumpAndSettle();

      expect(repo.members(), isEmpty);
      expect(repo.bills(), isEmpty);
      expect(repo.appearanceMode, AppearanceMode.system);
      expect(find.text('已清空本机数据并恢复出厂设置'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tools page opens number bomb after removing the decision wheel',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      repo.saveMember('室友甲');
      repo.saveMember('室友乙');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ToolsPage(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('决策盲盒'), findsNothing);
      expect(find.text('开始抽签'), findsOneWidget);

      await tester.tap(find.text('数字炸弹'));
      await tester.pumpAndSettle();
      expect(find.text('当前安全区间'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '50');
      await tester.tap(find.widgetWithText(FilledButton, '报数'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('appearance settings switch palette and e-ink mode live', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();

    final initialPrimary = Theme.of(tester.element(find.text('公共账本').first))
        .colorScheme
        .primary;

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('海盐蓝'));
    await tester.pumpAndSettle();
    expect(repo.preferences.themePalette, ThemePalette.ocean);
    final oceanPrimary = Theme.of(tester.element(find.text('海盐蓝')))
        .colorScheme
        .primary;
    expect(oceanPrimary, isNot(initialPrimary));

    await tester.tap(find.text('墨水屏模式'));
    await tester.pumpAndSettle();
    expect(repo.preferences.einkMode, isTrue);
    final einkContext = tester.element(find.text('墨水屏模式'));
    expect(Theme.of(einkContext).colorScheme.surface, const Color(0xffffffff));
    expect(Theme.of(einkContext).colorScheme.primary, const Color(0xff111111));
    expect(MediaQuery.disableAnimationsOf(einkContext), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ui scale updates via settings and Ctrl +/-/0 shortcuts', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(DormApp(controller: controller));
    await tester.pumpAndSettle();

    expect(
      DormPreferences.fromValues(const {'uiScale': '2.5'}).uiScale,
      maxUiScale,
    );
    expect(
      DormPreferences.fromValues(const {'uiScale': '0.4'}).uiScale,
      minUiScale,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.equal);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.equal);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(repo.preferences.uiScale, closeTo(1.05, 0.001));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.minus);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.minus);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.minus);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.minus);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(repo.preferences.uiScale, closeTo(0.95, 0.001));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit0);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(repo.preferences.uiScale, closeTo(1.0, 0.001));

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('放大界面'));
    await tester.pumpAndSettle();
    expect(repo.preferences.uiScale, closeTo(1.05, 0.001));
    expect(find.text('105%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
