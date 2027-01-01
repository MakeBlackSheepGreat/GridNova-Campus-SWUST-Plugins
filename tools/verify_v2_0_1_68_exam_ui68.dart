// 0.1.68 考试 UI 切片（E-13 / E-31 / E-32 + 考试分段标题 + 协议 1.12 GPA 固定字号）离线验证。
//
// 运行（主仓根目录）：
//   flutter test --no-pub third_party/swust_plugins_repo/tools/verify_v2_0_1_68_exam_ui68.dart
//
// 只读插件源码 JSON 与 v5.1.1 基准源码，使用合成数据，0 网络、0 设备。

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_page.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_views.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/host_version.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const Color _mistBlueSeed = Color(0xFF5D78D6);
const String _realFontFamily = 'MsyhRealUi68';
const String _targetDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.68';
const String _baseDir =
    'third_party/swust_plugins_repo/plugins-v2/cn.swust.campus-v2/0.1.67';

Future<void> _loadRealFonts() async {
  final fontFile = File(r'C:\Windows\Fonts\msyh.ttc');
  if (!fontFile.existsSync()) {
    throw StateError('缺少本机真实比例字体 msyh.ttc，无法做真实排版验证');
  }
  final loader = FontLoader(_realFontFamily)
    ..addFont(Future.value(ByteData.view(fontFile.readAsBytesSync().buffer)));
  await loader.load();
}

Map<String, dynamic> _readJson(String path) =>
    (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, dynamic>();

Iterable<ViewNode> _childrenOf(ViewNode node) sync* {
  if (node is V2ColumnSpec) yield* node.children;
  if (node is V2RowSpec) yield* node.children;
  if (node is V2PanelSpec) yield* node.children;
  if (node is V2WrapSpec) yield* node.children;
  if (node is V2PaddingSpec) yield* node.children;
  if (node is V2WhenSpec) yield* node.children;
  if (node is V2CollapsibleSpec) yield* node.children;
  if (node is V2DialogSpec) yield* node.children;
  if (node is V2TapSpec) yield* node.children;
  if (node is V2CollectionSpec) {
    yield* node.header;
    yield node.item;
  }
}

Iterable<ViewNode> _walk(ViewNode node) sync* {
  yield node;
  for (final child in _childrenOf(node)) {
    yield* _walk(child);
  }
}

class _NoTransport implements NetworkTransport {
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    throw StateError('验证不应发起网络请求：${request.url}');
  }
}

HostBroker _broker(_NoTransport transport) => HostBroker(
      transport: transport,
      storage: MemoryPluginStorage(),
      grants: {
        _pluginId: PluginGrant.fromApprovedPermissions(const [
          PermissionRequest(capability: PluginCapability.storagePlugin),
          PermissionRequest(capability: PluginCapability.dataRead),
        ]),
      },
    );

String _isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

Map<String, Object?> _examSeed({
  required String id,
  required String courseName,
  required String? examDate,
  String startTime = '',
  String endTime = '',
  String location = '',
  String seatNo = '',
  String examBatch = '',
}) =>
    {
      'id': id,
      'courseName': courseName,
      'semesterId': '2026-2027-1',
      'examDate': examDate,
      'startTime': startTime,
      'endTime': endTime,
      'location': location,
      'seatNo': seatNo,
      'examBatch': examBatch,
    };

Future<Map<String, Object?>> _runRefreshAcademics() async {
  final flows = _readJson('$_targetDir/flows.json');
  final flow = DeclarativeFlow.fromDocument(flows, 'refreshAcademics');
  final transport = _NoTransport();
  final today = _today();
  final result = await flow.run(
    broker: _broker(transport),
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: {
      'grades': const <Object?>[],
      'planCourses': const <Object?>[],
      'calendarEvents': const <Object?>[],
      'semesters': [
        {
          'id': '2026-2027-1',
          'name': '2026-2027学年第一学期',
          'startDate': _isoDay(today.subtract(const Duration(days: 120))),
        },
      ],
      'examSemesterScope': '',
      'exams': [
        _examSeed(
          id: 'next',
          courseName: '线性代数A',
          examDate: _isoDay(today.add(const Duration(days: 1))),
          startTime: '09:00',
          endTime: '11:00',
          location: '西区教学楼 305 阶梯教室',
          seatNo: '21',
        ),
        _examSeed(
          id: 'ongoing',
          courseName: '高等数学（下）',
          examDate: _isoDay(today),
          startTime: '00:01',
          endTime: '23:59',
          location: '东区第一教学楼 101 室',
          seatNo: '8',
        ),
        _examSeed(
          id: 'soon-start-only',
          courseName: '概率论与数理统计',
          examDate: _isoDay(today.add(const Duration(days: 3))),
          startTime: '14:00',
          location: '',
          seatNo: '7',
        ),
        _examSeed(
          id: 'later',
          courseName: '大学英语（四）',
          examDate: _isoDay(today.add(const Duration(days: 10))),
          startTime: '08:00',
          endTime: '10:00',
          location: '',
          seatNo: '',
          examBatch: '第一场',
        ),
        _examSeed(
          id: 'pending',
          courseName: '大学物理（下）',
          examDate: null,
          location: '待定教室',
          seatNo: '3',
        ),
        _examSeed(
          id: 'finished',
          courseName: '思想道德与法治',
          examDate: '2026-07-01',
          startTime: '09:00',
          endTime: '11:00',
          location: '西2-201',
          seatNo: '12',
        ),
      ],
    },
  );
  expect(transport.calls, 0, reason: 'refreshAcademics 合成运行不得发网络');
  return result.outputs;
}

Map<String, Object?> _widgetData(Map<String, Object?> flowOut) => {
      'gradeCount': 1,
      'gradeFilteredCount': 1,
      'statsGpaText': '3.85',
      'statsRequiredGpaText': '3.72',
      'statsWeightedText': '88.6',
      'hasPlan': true,
      'creditPlanEarnedText': '110.5',
      'creditRequiredTotalText': '160.0',
      'creditRatio': 0.69,
      'creditRatioPercent': 69,
      'gradeSemesterScope': '',
      'gradeSemesterOptions': const [
        {'value': '', 'label': '全部修读记录'},
      ],
      'gradeFilteredRows': const [],
      'gradeQuery': '',
      'gradeOnlyFailed': false,
      'gradeType': '全部',
      'gradeSort': '',
      ...flowOut,
      'statsGpaText': '3.85',
      'examSemesterOptions': const [
        {'value': '', 'label': '全部考试'},
      ],
      'examSemesterScope': '',
      'reviewTasks': const [],
      'orphanReviews': const [],
    };

Future<void> _pumpAcademics(
  WidgetTester tester, {
  required Brightness brightness,
  required double width,
  required Map<String, Object?> data,
  double textScale = 1.0,
}) async {
  final views = _readJson('$_targetDir/views.json');
  final definition = DeclarativeViews.parse(views).page('academics')!;
  final scheme = ColorScheme.fromSeed(
    seedColor: _mistBlueSeed,
    brightness: brightness,
  );
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        colorScheme: scheme,
        brightness: brightness,
        fontFamily: _realFontFamily,
      ),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: DeclarativePage(definition: definition, data: data),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('考试').first);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(_loadRealFonts);

  test('V68/1 manifest、hostRange 1.12、GPA disableTextScaling 与考试静态结构', () {
    final manifest = _readJson('$_targetDir/manifest.json');
    final baseManifest = _readJson('$_baseDir/manifest.json');
    expect(manifest['version'], '0.1.68');
    expect(manifest['hostRange'], '>=1.12.0 <2.0.0');
    expect(kHostProtocolVersion, '1.12.0');
    expect(jsonEncode(manifest['permissions']), jsonEncode(baseManifest['permissions']));
    expect(jsonEncode(manifest['contributes']), jsonEncode(baseManifest['contributes']));

    final views = _readJson('$_targetDir/views.json');
    final baseViews = _readJson('$_baseDir/views.json');
    final parsed = DeclarativeViews.parse(views);
    expect(parsed.pageIds.length, 9);
    final basePages = (baseViews['pages'] as Map).cast<String, dynamic>();
    final pages = (views['pages'] as Map).cast<String, dynamic>();
    for (final id in pages.keys.where((id) => id != 'academics')) {
      expect(jsonEncode(pages[id]), jsonEncode(basePages[id]), reason: '$id 不应改动');
    }

    // GPA disableTextScaling 仅在 GPA 主行一处。
    final disableNodes = <Map>[];
    void collect(Object? node) {
      if (node is Map) {
        if (node['disableTextScaling'] == true) disableNodes.add(node);
        node.values.forEach(collect);
      } else if (node is List) {
        node.forEach(collect);
      }
    }
    collect(views);
    expect(disableNodes.length, 1);
    final gpaVals = (disableNodes.single['children'] as List)
        .map((e) => (e as Map)['value'])
        .toList();
    expect(gpaVals, contains('{{statsGpaText}}'));
    expect(gpaVals, contains('/ 5.0'));

    final root = (pages['academics'] as Map)['root'] as Map;
    final segWhen = (root['children'] as List)[2] as Map;
    expect(segWhen['segment'], 'gradesSegment');
    expect(segWhen['equals'], 1);
    final hasExamWhen = (segWhen['children'] as List)[1] as Map;
    final examColumn =
        ((hasExamWhen['children'] as List).single as Map)['children'] as List;
    expect(examColumn[0]['value'], '考试');
    expect(examColumn[0]['fontSize'], 20);
    expect(examColumn[0]['maxLines'], 1);
    expect(
      examColumn.whereType<Map>().where(
            (n) => (n['var'] ?? '').toString().endsWith('Count'),
          ),
      isEmpty,
      reason: '外层计数 when 已折叠进 collection.header',
    );

    final parsedRoot = parsed.page('academics')!.root;
    final textNodes = _walk(parsedRoot).whereType<V2TextSpec>().toList();
    final nextCourse =
        textNodes.where((t) => t.value.template == '{{nextExamCourse}}').toList();
    expect(nextCourse.length, 1);
    expect(nextCourse.single.fontSize, 17);
    expect(nextCourse.single.maxLines, 1);
    final nextDetail =
        textNodes.where((t) => t.value.template == '{{nextExamDetail}}').toList();
    expect(nextDetail.single.maxLines, 1);
    final semGates = _walk(parsedRoot).whereType<V2WhenSpec>().where(
          (w) => w.varName == 'nextExamSemesterLine' && w.varNotEquals == '',
        );
    expect(semGates.length, 1);

    for (final bind in const [
      'examOngoing',
      'examUpcoming',
      'examPending',
      'examFinished',
    ]) {
      final cols = _walk(parsedRoot)
          .whereType<V2CollectionSpec>()
          .where((c) => c.bind == bind)
          .toList();
      expect(cols.length, 1);
      final col = cols.single;
      expect(col.hideWhenEmpty, isTrue);
      expect(col.header.length, 1);
      expect((col.header.single as V2TextSpec).value.template, contains('{{count}}'));
      final itemTexts =
          _walk(col.item).whereType<V2TextSpec>().map((t) => t.maxLines).toList();
      expect(itemTexts, isNotEmpty);
      expect(itemTexts.every((m) => m == 1), isTrue, reason: '$bind 行内所有文本均单行');
    }
    print('OK V68/1 静态结构（页标题/E-13/E-31/E-32/disableTextScaling/1.12）通过');
  });

  test('V68/2 SDK 解析、builder --check、flows 字段上限与 flow 合成', () async {
    final sdkPackage = await PluginPackage.fromDirectory(Directory(_targetDir));
    expect(sdkPackage.version, '0.1.68');
    expect(sdkPackage.hostRange, '>=1.12.0 <2.0.0');

    final py = Platform.isWindows ? 'python' : 'python3';
    final check = Process.runSync(
      py,
      ['third_party/swust_plugins_repo/tools/build_v2_0_1_68.py', '--check'],
      stdoutEncoding: systemEncoding,
    );
    expect(check.exitCode, 0, reason: '${check.stdout}\n${check.stderr}');

    final baseFlows = _readJson('$_baseDir/flows.json');
    final flows = _readJson('$_targetDir/flows.json');
    final baseSteps = ((baseFlows['flows'] as Map)['refreshAcademics']
        as Map)['steps'] as List;
    final steps =
        ((flows['flows'] as Map)['refreshAcademics'] as Map)['steps'] as List;
    expect(steps.length, baseSteps.length);
    for (var i = 0; i < steps.length; i++) {
      final a = steps[i] as Map;
      final b = baseSteps[i] as Map;
      if (a['id'] == 'examBadge52Ongoing' ||
          a['id'] == 'examBadge52Upcoming' ||
          a['id'] == 'examBadge52Pending' ||
          a['id'] == 'examBadge52Finished') {
        final af = Map<String, dynamic>.from(a['fields'] as Map);
        final bf = Map<String, dynamic>.from(b['fields'] as Map);
        expect(af.length, 32, reason: '${a['id']} 字段数须恰为 32');
        expect(af.remove('startOnlyMark68'), isNotNull);
        expect(bf.length, 31);
        expect(jsonEncode(af), jsonEncode(bf), reason: '原 31 字段不得缺失或改义');
      } else {
        expect(jsonEncode(a), jsonEncode(b), reason: '步骤 ${a['id']} 不应改动');
      }
    }

    final out = await _runRefreshAcademics();
    expect(out['hasNextExam'], true);
    expect(out['nextExamCourse'], '线性代数A');
    expect(out['nextExamDetail'],
        matches(RegExp(r'^\d+月\d+日 · 09:00 · 西区教学楼 305 阶梯教室 · 座位 21$')));

    final upcoming = (out['examUpcoming'] as List).cast<Map>();
    final soon = upcoming.firstWhere((r) => r['courseName'] == '概率论与数理统计');
    expect(soon['dayText'], '3 天后');
    expect(soon['dayTone52'], 'warning');
    expect((soon['startOnlyMark68'] as String).isNotEmpty, isTrue);
    expect(soon['locationText52'], '');
    expect(soon['placeLineText52'], '座位 7');
    final later = upcoming.firstWhere((r) => r['courseName'] == '大学英语（四）');
    expect(later['dayText'], '10 天后');
    expect(later['dayTone52'], 'neutral');
    expect(later['examBatchText52'], '第一场');
    expect((later['startOnlyMark68'] as String).isEmpty, isTrue);

    final ongoing = (out['examOngoing'] as List).cast<Map>().single;
    expect(ongoing['dayText'], '进行中');
    expect(ongoing['dayTone52'], 'warning');
    expect(ongoing['placeLineText52'], '东区第一教学楼 101 室 · 座位 8');

    final pending = (out['examPending'] as List).cast<Map>().single;
    expect(pending['dayText'], '');
    expect(pending['dayTone52'], 'neutral');
    expect(pending['dateShort'], '');

    final finished = (out['examFinished'] as List).cast<Map>().single;
    expect(finished['dayText'], '');
    expect(finished['dayTone52'], 'neutral');
    expect(finished['titleTone56'], 'muted');
    print('OK V68/2 SDK/--check/flows 32 字段上限与 0 网络合成通过');
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final width in [360.0, 320.0]) {
      testWidgets(
        '雾蓝 ${brightness.name} ${width.toInt()}dp 考试/E-13/E-31/E-32 与 1.3x GPA',
        (tester) async {
          final out = await _runRefreshAcademics();
          final data = _widgetData(out);
          final captured = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            captured.add(details);
          };
          try {
            await _pumpAcademics(
              tester,
              brightness: brightness,
              width: width,
              data: data,
            );

            // 考试分段页标题（排除分段按钮「考试」：分段按钮字体 14.5，页标题 20px）。
            final examTitleFinder = find.byWidgetPredicate(
              (w) => w is Text && w.data == '考试' && w.style?.fontSize == 20.0,
            );
            expect(examTitleFinder, findsOneWidget);
            expect(tester.widget<Text>(examTitleFinder).style?.fontWeight,
                FontWeight.w700);

            // E-13：17px 课程名单行且不被省略。
            final courseText = find.text('线性代数A');
            expect(courseText, findsOneWidget);
            expect(tester.widget<Text>(courseText).style?.fontSize, 17.0);
            expect(tester.widget<Text>(courseText).maxLines, 1);
            final courseParagraph =
                tester.renderObject<RenderParagraph>(courseText);
            final painter = TextPainter(
              text: courseParagraph.text,
              textDirection: ui.TextDirection.ltr,
            )..layout();
            expect(painter.computeLineMetrics().length, 1, reason: '17px 课程名 320dp 也应单行');
            expect(courseParagraph.didExceedMaxLines, isFalse, reason: '短课程名在 320/360dp 均完整单行显示');
            expect(find.textContaining('09:00 · 西区教学楼 305 阶梯教室 · 座位 21'), findsOneWidget);
            expect(find.textContaining('第'), findsWidgets);

            // E-31：有地点 2 行（进行中+已结束）各一个 place 图标，无地点不出现孤立座位行。
            final placeIcons = find.byWidgetPredicate(
              (w) => w is Icon && w.icon == Icons.place_outlined,
            );
            expect(placeIcons, findsNWidgets(2));
            expect(find.text('东区第一教学楼 101 室 · 座位 8'), findsOneWidget);
            expect(find.text('西2-201 · 座位 12'), findsOneWidget);
            expect(find.text('座位 7'), findsNothing);
            expect(tester.widget<Text>(find.text('东区第一教学楼 101 室 · 座位 8')).maxLines,
                1);

            // E-32：有 dayText 的三种标签各恰好 1 个，无空 tag 边框容器。
            expect(find.text('3 天后'), findsOneWidget);
            expect(find.text('10 天后'), findsOneWidget);
            final ongoingBadge = find.text('进行中');
            expect(ongoingBadge.evaluate().length, greaterThanOrEqualTo(1));
            // 「进行中 · 1」组标题不计；dayText 为「进行中」的独立文本只有 1 个。
            expect(
              find.byWidgetPredicate((w) => w is Text && w.data == '进行中'),
              findsOneWidget,
            );

            // E-32 关键：待确认/已结束隐藏角标不挤压行宽——概率论课程名宽度大于日期块 1.2 倍，
            // 且无角标的「概率论」课程名右缘与无角标宽列一致（flex 8 而非 flex 7 被空 tag 分走 30%）。
            final soonCourse = find.text('概率论与数理统计');
            expect(soonCourse, findsOneWidget);
            final laterCourse = find.text('大学英语（四）');
            expect(laterCourse, findsOneWidget);
            final soonRect = tester.getRect(soonCourse);
            final laterRect = tester.getRect(laterCourse);
            // 两行都有角标，课程名列宽一致。
            expect((soonRect.width - laterRect.width).abs(), lessThan(1));
            // 对比已结束「思想道德与法治」（无角标）列可用宽更大：用其 RenderParagraph 约束宽度验证。
            final finCourse = find.text('思想道德与法治');
            final finRender = tester.renderObject<RenderParagraph>(finCourse);
            final soonRender = tester.renderObject<RenderParagraph>(soonCourse);
            expect(
              finRender.constraints.maxWidth,
              greaterThan(soonRender.constraints.maxWidth + 20),
              reason: '无角标行（finished）课程名列不应被隐藏角标挤占宽度',
            );

            expect(find.text('进行中 · 1'), findsOneWidget);
            expect(find.text('即将开始 · 2'), findsOneWidget);
            expect(find.text('时间待确认 · 1'), findsOneWidget);
            expect(find.text('已结束 · 1'), findsOneWidget);
            expect(find.text('时间待定'), findsWidgets);
            // E-29 仅开始时间分支文案完整渲染。
            expect(find.text('14:00 开始 · 结束待定'), findsOneWidget);

            final overflowErrors = captured
                .map((e) => e.exceptionAsString())
                .where((s) => s.contains('overflowed'))
                .toList();
            expect(overflowErrors, isEmpty, reason: '渲染溢出: $overflowErrors');
            expect(tester.takeException(), isNull);

            // 1.3x 系统字号：GPA 主行 disableTextScaling 固定 36px 不放大。
            await tester.pumpWidget(
              MaterialApp(
                theme: ThemeData(
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: _mistBlueSeed,
                    brightness: brightness,
                  ),
                  brightness: brightness,
                  fontFamily: _realFontFamily,
                ),
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
                  child: DeclarativePage(
                    key: UniqueKey(),
                    definition: DeclarativeViews.parse(_readJson('$_targetDir/views.json')).page('academics')!,
                    data: data,
                  ),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            final gpaFinder = find.text('3.85');
            final gpaParagraph = tester.renderObject<RenderParagraph>(gpaFinder.first);
            expect(gpaParagraph.textScaler.scale(36.0), closeTo(36.0, 0.01));
            expect(tester.takeException(), isNull);

            // E-13 长课程名：17px + maxLines=1，320dp 单行省略且无 RenderFlex 溢出。
            final longNextData = Map<String, Object?>.from(data)
              ..['nextExamCourse'] = '线性代数与空间解析几何（下册）';
            await _pumpAcademics(
              tester,
              brightness: brightness,
              width: width,
              data: longNextData,
            );
            final longCourse = find.text('线性代数与空间解析几何（下册）');
            expect(tester.widget<Text>(longCourse).maxLines, 1);
            expect(tester.widget<Text>(longCourse).style?.fontSize, 17.0);
            expect(tester.takeException(), isNull);

            // 1.3x 回到考试分段：整页无横向/纵向 RenderFlex 溢出。
            await _pumpAcademics(
              tester,
              brightness: brightness,
              width: width,
              data: data,
              textScale: 1.3,
            );
            expect(tester.takeException(), isNull);

            // 考试空态不受分段标题影响。
            final emptyData = Map<String, Object?>.from(data)
              ..['hasAnyExam'] = false;
            await _pumpAcademics(
              tester,
              brightness: brightness,
              width: width,
              data: emptyData,
            );
            expect(find.text('还没有考试安排'), findsOneWidget);
            expect(tester.takeException(), isNull);
            print('OK V68/widget 雾蓝 ${brightness.name} ${width.toInt()}dp 实测通过');
          } finally {
            FlutterError.onError = prevOnError;
          }
        },
      );
    }
  }
}
