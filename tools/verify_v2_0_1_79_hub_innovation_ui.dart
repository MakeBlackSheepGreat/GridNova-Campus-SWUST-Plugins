// ignore_for_file: invalid_use_of_visible_for_testing_member
// 0.1.79 hub / innovation / innovationDetail 独立 UI 验证（协议 1.16.0）。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_79_hub_innovation_ui.dart
//
// 只读插件源码 JSON 与合成班级段落，使用雾蓝真实主题与真实中文字体；
// 0 网络、0 设备、0 正式签名、0 catalog 改动。

// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/ui/theme.dart';
import 'package:provider/provider.dart';
import 'package:gridnova_campus/ui/state/app_state.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.79';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.78';
const String _legacyHub =
    'third_party/swust_plugins_repo/sources/swust-legacy/campus_hub_page.dart';
const String _realFontFamily = 'MsyhRealUi79';

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc');
  }
  final loader = FontLoader(_realFontFamily)
    ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
  await loader.load();
}

class _FakeUrlLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final List<(String, PreferredLaunchMode)> launches = [];
  bool shouldSucceed = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launches.add((url, options.mode));
    return shouldSucceed;
  }
}

Iterable<ViewNode> _childrenOf(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2TapSpec) yield* node.children;
  if (node is V2ManagedSectionsSpec) {
    for (final item in node.items) {
      yield* item.children;
    }
  }
  if (node is V2CollectionSpec) {
    yield* node.header;
    yield node.item;
  }
}

List<Map<String, Object?>> _syntheticClasses() {
  final rows = <Map<String, Object?>>[];
  for (var i = 0; i < 25; i++) {
    rows.add({
      'name': '合成创新班 ${i + 1}',
      'host': i < 3 ? '信息与控制工程学院' : '计算机科学与技术学院',
      'summary': '合成摘要 ${i + 1}：面向智能硬件与交叉创新实践培养，强调项目驱动与团队协作。',
      'body': '一、班级简介 合成正文',
      'paragraphs': [
        {'title': '班级简介', 'text': '这是第 ${i + 1} 个合成班级的培养定位与项目方向介绍。'},
        {'title': '培养模式', 'text': '采用导师制与项目制相结合的方式，贯通课程学习、竞赛训练与企业实践。'},
        {'title': '师资保障', 'text': '依托学院重点实验室与校企联合导师团队，提供稳定的实践平台与课题资源。'},
        for (var p = 0; p < 12; p++)
          {
            'title': '培养环节 ${p + 1}',
            'text':
                '第 ${p + 1} 阶段围绕真实工程项目开展递进训练，覆盖需求分析、方案设计、系统实现、测试验证与成果答辩，配合阶段评审与复盘记录。',
          },
        {'title': '', 'text': '末段正文：用于验证详情页最末一段在滚动到底后完整露出，不被底部区域遮挡。'},
      ],
    });
  }
  return rows;
}

ThemeData _lightTheme() {
  activeMd3Theme = Md3Theme.defaultBlue;
  AppTheme.apply(Brightness.light);
  return AppTheme.light();
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required String pageId,
  required Map<String, Object?> data,
  Future<void> Function(String action, Map<String, Object?> seed)?
  onSeededAction,
  double height = 2400,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page(pageId)!;
  final appState = AppState();
  addTearDown(appState.dispose);
  tester.view.physicalSize = Size(400, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: MaterialApp(
        theme: _lightTheme(),
        home: DeclarativePage(
          definition: definition,
          data: data,
          onSeededAction: onSeededAction,
        ),
      ),
    ),
  );
  await tester.pump();
}

Color? _panelFill(WidgetTester tester, Finder textFinder) {
  final containers = find.ancestor(
    of: textFinder,
    matching: find.byType(Container),
  );
  for (final element in containers.evaluate()) {
    final container = element.widget as Container;
    final decoration = container.decoration;
    if (decoration is BoxDecoration && decoration.color != null) {
      return decoration.color;
    }
  }
  return null;
}

void main() {
  setUpAll(_loadRealFonts);

  test('V79/1 仅改四个专属页面，flows 与 0.1.78 验证码流程逐字节一致', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.79');
    expect(manifest['hostRange'], '>=1.16.0 <2.0.0');
    expect(
      jsonEncode(manifest['permissions']),
      jsonEncode(baseManifest['permissions']),
    );
    expect(
      jsonEncode(manifest['contributes']),
      jsonEncode(baseManifest['contributes']),
    );
    expect((manifest['features'] as List).length, 20);
    expect(manifest['features'].last, contains('招生简章卡'));

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    expect(pages.keys.toList(), basePages.keys.toList());
    final changedPages = pages.keys
        .where((id) => jsonEncode(pages[id]) != jsonEncode(basePages[id]))
        .toSet();
    expect(changedPages, {'hub', 'innovation', 'innovationDetail', 'auth'});

    final flows = File('$_targetDir/flows.json').readAsBytesSync();
    final baseFlows = File('$_baseDir/flows.json').readAsBytesSync();
    expect(flows, orderedEquals(baseFlows), reason: 'flows 与 .78 逐字节一致');

    final parsed = DeclarativeViews.parse(views);
    expect(parsed.page('hub'), isNotNull);
    expect(parsed.page('innovation'), isNotNull);
    expect(parsed.page('innovationDetail'), isNotNull);
    expect(parsed.page('auth'), isNotNull);
  });

  testWidgets('V79/2 H-03 横幅恢复 warning 色调、原文案与圆角 13', (tester) async {
    await _pumpPage(
      tester,
      pageId: 'hub',
      data: const {
        'hubOrder': [],
        'hubPinned': [],
        'hubHidden': ['jw'],
      },
    );
    expect(find.text('入口访问说明'), findsOneWidget);
    expect(find.text('校历和校园档案离线可用。教务系统需连接校园网或先登录 aTrust。'), findsOneWidget);
    expect(find.textContaining('右上角可切换外部浏览器'), findsNothing);

    final titleFinder = find.text('入口访问说明');
    final titleText = tester.widget<Text>(titleFinder);
    expect(
      titleText.style?.color,
      const Color(0xFF9A6400),
      reason: 'warning 橙文字',
    );
    final fill = _panelFill(tester, titleFinder);
    final expectedFill = const Color(0xFFD58A1F).withValues(alpha: 0.14);
    expect(fill, expectedFill, reason: 'warning 橙 14% 浅底');

    final container = find
        .ancestor(of: titleFinder, matching: find.byType(Container))
        .first;
    final box = tester.widget<Container>(container);
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(13));

    if (File(_legacyHub).existsSync()) {
      final legacy = File(_legacyHub).readAsStringSync();
      expect(legacy, contains('校历和校园档案离线可用。教务系统需连接校园网或先登录 aTrust。'));
    }
  });

  testWidgets('V79/3 H-19 校园服务 row flex [0,1]、浅色 card token 与对比实测', (
    tester,
  ) async {
    final views = _readJson('$_targetDir/views.json');
    final hubDef = DeclarativeViews.parse(views).page('hub')!;
    final rows = hubDef.root;
    final flexRows = <V2RowSpec>[];
    void collect(ViewNode node) {
      if (node is V2RowSpec && node.flex.length == 2) {
        flexRows.add(node);
      }
      for (final child in _childrenOf(node)) {
        collect(child);
      }
    }

    collect(rows);
    expect(flexRows, hasLength(4), reason: '四条校园服务行均为双列 flex');
    for (final row in flexRows) {
      expect(row.flex, [0, 1], reason: '名称自然宽、detail Expanded 最多两行');
      expect(row.alignment, 'center');
    }

    await _pumpPage(
      tester,
      pageId: 'hub',
      data: const {
        'hubOrder': [],
        'hubPinned': [],
        'hubHidden': ['jw'],
      },
    );
    final theme = _lightTheme();
    final cardPanels = find
        .byType(Container)
        .evaluate()
        .map((e) => e.widget as Container)
        .where((c) {
          final d = c.decoration;
          if (d is! BoxDecoration) return false;
          return d.borderRadius == BorderRadius.circular(14) &&
              d.border != null &&
              d.color != null;
        })
        .toList();
    expect(cardPanels, isNotEmpty, reason: '浅色主题下 hub 卡片容器存在');
    final fills = cardPanels
        .map((c) => (c.decoration as BoxDecoration).color!)
        .where((color) => color.a >= 0.9)
        .toList();
    expect(fills, isNotEmpty);
    for (final fill in fills) {
      expect(
        fill.computeLuminance(),
        greaterThan(theme.colorScheme.surface.computeLuminance()),
        reason: 'tone=surface 的浅色卡片底色（$fill）亮于页面底色',
      );
    }
    expect(find.text('这里的内容都是公开信息，不需要登录。校历数据内置在应用里，离线也能看。'), findsOneWidget);
    final poolDetail = find.text('工作日 18:00 – 19:30 · 周末 17:00 – 18:30');
    expect(
      tester.getSize(poolDetail).height,
      lessThan(40),
      reason: '最多两行，不被挤压成窄列',
    );

    for (final width in [320.0, 360.0, 400.0]) {
      tester.view.physicalSize = Size(width, 2400);
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: '${width}dp 宽度下校园服务行无 RenderFlex 溢出',
      );
    }
  });

  testWidgets('V79/4 I-01/I-04 列表恢复招生简章 accent 卡与静默外链跳转', (tester) async {
    final fake = _FakeUrlLauncher();
    final original = UrlLauncherPlatform.instance;
    UrlLauncherPlatform.instance = fake;
    addTearDown(() => UrlLauncherPlatform.instance = original);

    final opened = <String>[];
    await _pumpPage(
      tester,
      pageId: 'innovation',
      data: {'innovationClasses': _syntheticClasses()},
      onSeededAction: (action, seed) async => opened.add(action),
    );
    await tester.pump();

    expect(find.text('招生简章'), findsOneWidget);
    expect(find.text('历年招生简章在教务处网站，点击跳转'), findsOneWidget);
    expect(find.byIcon(Icons.description_outlined), findsOneWidget);
    expect(find.byIcon(Icons.open_in_new_rounded), findsWidgets);
    expect(find.text('25 个班 · 2 个依托单位'), findsOneWidget);
    expect(find.text('2026 年创新实践班招生简章'), findsNothing, reason: 'hub 长标题不在列表重复');

    final cardContainer = find
        .ancestor(of: find.text('招生简章'), matching: find.byType(Container))
        .first;
    final decoration =
        tester.widget<Container>(cardContainer).decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(13));
    final theme = _lightTheme();
    expect(
      decoration.color,
      theme.colorScheme.primary.withValues(alpha: 0.09),
      reason: '招生简章卡 accent 9% 底',
    );

    await tester.tap(find.text('招生简章'));
    await tester.pumpAndSettle();
    expect(fake.launches, hasLength(1));
    expect(
      fake.launches.single.$1,
      'https://jwc.swust.edu.cn/cxbzsjz/list.htm',
    );
    expect(fake.launches.single.$2, PreferredLaunchMode.externalApplication);
    expect(opened, isEmpty);

    fake.shouldSucceed = false;
    await tester.tap(find.text('招生简章'));
    await tester.pumpAndSettle();
    expect(fake.launches, hasLength(2));
    expect(
      find.text('无法打开链接'),
      findsNothing,
      reason: 'reportFailure:false 静默失败',
    );
  });

  testWidgets('V79/5 详情移除重复 hero，底栏预留让末段完整露出且长文可滚到底', (tester) async {
    final data = {
      'className': _syntheticClasses().first['name'],
      'classParagraphs': (_syntheticClasses().first['paragraphs'] as List)
          .cast<Map<String, Object?>>(),
    };
    await _pumpPage(
      tester,
      pageId: 'innovationDetail',
      data: data,
      height: 800,
    );

    expect(find.text('创新实践班介绍 · 分节速览'), findsNothing);
    expect(find.text('合成创新班 1'), findsOneWidget, reason: 'AppBar 标题保留班级名');
    expect(find.text('班级简介'), findsOneWidget);
    expect(find.textContaining('末段正文：'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.textContaining('末段正文：'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final scrollableState = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    scrollableState.position.jumpTo(scrollableState.position.maxScrollExtent);
    await tester.pumpAndSettle();

    final lastRect = tester.getRect(find.textContaining('末段正文：'));
    final bottomNavTop = 800 - 94; // kBottomNavHeight(78) + gap/16(16) 预留上界
    expect(lastRect.bottom, lessThan(bottomNavTop));
    expect(lastRect.bottom, greaterThan(600));
    final scrollView = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView),
    );
    final padding = scrollView.padding as EdgeInsets;
    expect(padding.bottom, greaterThanOrEqualTo(110));
  });

  testWidgets('V79/6 auth 保留验证码恢复块并对齐网络提示、旧系统分组与同步说明', (tester) async {
    final data = <String, Object?>{
      'authState': 'signedOut',
      'lastSuccessfulSyncText': '暂无成功同步记录',
      'sourceCountText': 2,
      'recommendedFull': false,
      'jwglxtEnabled': true,
      'aexpEnabled': true,
      'matrixEnabled': false,
      'matrixEffectiveCode': 'needsLogin',
      'matrixNeedCaptcha': true,
      'loginNeedCaptcha': true,
      'syncBusy': false,
    };
    await _pumpPage(tester, pageId: 'auth', data: data, height: 3000);

    expect(find.text('需要校园网环境'), findsOneWidget);
    final titleColor = tester.widget<Text>(find.text('需要校园网环境')).style?.color;
    expect(titleColor, const Color(0xFF9A6400));
    expect(find.textContaining('在移动数据 / 校外网络下会提示登录失效或同步超时。'), findsOneWidget);
    expect(find.text('2 / 3 已启用'), findsOneWidget);
    final enabledRect = tester.getRect(find.text('2 / 3 已启用'));
    expect(enabledRect.right, closeTo(384.0, 4.0), reason: '右侧计数右对齐到内容区右缘');

    expect(find.text('旧系统'), findsOneWidget);
    expect(find.text('不建议使用'), findsOneWidget);
    expect(find.textContaining('除非新教务取不到数据，否则不用开'), findsOneWidget);
    expect(find.text('轻量同步只更新本学期课表、考试和已启用的实验课。成绩可在成绩页下拉刷新。'), findsOneWidget);
    expect(find.text('验证码恢复登录'), findsWidgets, reason: '.78 验证码恢复 UI 保留');
    expect(find.textContaining('图形验证码拦下'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
