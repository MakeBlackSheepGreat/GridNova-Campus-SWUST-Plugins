// 0.1.44 培养方案 PDF 真实解析（C-45~C-55）与换号隔离的静态 + 合成验证。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_44_plan_pdf_records.dart <插件版本目录>
//
// 全程使用合成 HTML、现场生成的合成 PDF 与合成存储，不访问网络、不读取真实教务数据。
//
// 覆盖：
//   1. 包校验与声明：hostRange 1.2.0、match_records / extract.optional / extract_links 参数、
//      登录前置与换号清理、plan 页绑定
//   2. 真实执行器：整条 loadPlanPdf 走宿主运算符，断言链接选择、课程记录、学位课、
//      学期分组字段、方案版本、总学分与头卡字段
//   3. 负例：未登录不发请求且不沿用缓存专业、其他专业候选被优先层排除后由兜底层保底、
//      无候选、无课程表、版本缺失、页数超限

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _flowId = 'loadPlanPdf';
const String _jwxt = 'https://jwxt.swust.edu.cn';
const String _sameMajorPdf = '$_jwxt/attachment/plan-sw-2024.pdf';
const String _titleOnlyPdf = '$_jwxt/attachment/plan-download.pdf';

const Map<String, String> _hostRanges = {
  '0.1.44': '>=1.2.0 <2.0.0',
  '0.1.45': '>=1.3.0 <2.0.0',
};
const String kMajor = '软件工程';
const String kGrade = '2024级';

const String _loginRequired = '未登录教务，请先完成统一身份认证';
const String _noCandidate = '教务页面未提供可识别的培养方案 PDF 链接';
const String _noCourseTable = '未识别到 PDF 中的课程表，请核对教务原文';
const String _tooManyPages = '培养方案页数过多，无法自动识别个人方案';
const String _majorMissing = '未获取到学籍专业，请重新全量同步';
const String _versionMissing = '版本未标注';

/// 4 页合成方案：第 1 页带「学位课」表头与 ★ 标记，第 2 页是普通课程，
/// 第 3 页含重复行与总学时不一致行，第 4 页是英文名行（必须被丢弃）。
const List<List<String>> _planPages = [
  [
    '2024级软件工程专业本科人才培养方案',
    '2024版',
    '学位课 课程号 课程名称 学分 总学时 理论 实践 开课学期',
    'CS123456 高等数学A[1] 5.0 80 64 16 1 ★',
    'CS223457 大学英语[1] 3.0 48 32 16 1',
  ],
  [
    '课程号 课程名称 学分 总学时 理论 实践 开课学期',
    'CS323458 数据结构 3.5 56 40 16 2',
    'CS423459 计算机网络 3.0 48 32 16 3',
  ],
  [
    'CS323458 数据结构 3.5 56 40 16 2',
    'CS523460 概率论与数理统计 3.0 48 32 8 4',
  ],
  [
    'CS623461 Programming 2.0 32 32 0 5',
  ],
];

const List<Map<String, Object?>> _expectedCourses = [
  {
    'code': 'CS123456',
    'name': '高等数学A[1]',
    'credit': 5.0,
    'hours': 80,
    'semester': 1,
    'label': '第1学期',
    'degree': true,
    'page': 0,
  },
  {
    'code': 'CS223457',
    'name': '大学英语[1]',
    'credit': 3.0,
    'hours': 48,
    'semester': 1,
    'label': '第1学期',
    'degree': false,
    'page': 0,
  },
  {
    'code': 'CS323458',
    'name': '数据结构',
    'credit': 3.5,
    'hours': 56,
    'semester': 2,
    'label': '第2学期',
    'degree': false,
    'page': 1,
  },
  {
    'code': 'CS423459',
    'name': '计算机网络',
    'credit': 3.0,
    'hours': 48,
    'semester': 3,
    'label': '第3学期',
    'degree': false,
    'page': 1,
  },
];

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'usage: verify_v2_0_1_44_plan_pdf_records.dart <version-dir>',
    );
    exitCode = 64;
    return;
  }
  try {
    await _verify(args.single);
  } catch (error) {
    stderr.writeln('FAIL $error');
    exitCode = 1;
  }
}

Future<void> _verify(String dirPath) async {
  final package = await PluginPackage.fromDirectory(Directory(dirPath));
  final version = package.version;
  final expectedRange = _hostRanges[version];
  if (expectedRange == null) {
    throw StateError('未登记该版本的 hostRange 期望：$version');
  }
  _expect(package.hostRange == expectedRange, 'hostRange = ${package.hostRange}');
  final document = (jsonDecode(package.files['flows.json']!) as Map)
      .cast<String, Object?>();
  final views = (jsonDecode(package.files['views.json']!) as Map)
      .cast<String, Object?>();
  final manifest = (jsonDecode(package.files['manifest.json']!) as Map)
      .cast<String, Object?>();
  _expect(manifest['version'] == version, 'manifest.version = ${manifest['version']}');
  _expect(manifest['hostRange'] == expectedRange, 'manifest.hostRange 与包不一致');
  _checkManifest(manifest);
  _checkDeclaration(document, views);
  stdout.writeln(
    'OK 声明（$version，hostRange $expectedRange）：登录前置、学籍只取当前会话、'
    '链接词表、match_records 与 extract.optional 参数齐备；plan_* 无读无写',
  );

  final flow = DeclarativeFlow.fromDocument(document, _flowId);
  final storage = MemoryPluginStorage();

  // 身份只认当前会话：存储里塞入别的账号残留，也必须被忽略。
  final ok = await _run(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      profileHtml: _profileHtml(major: '软件工程', grade: '2024级'),
    ),
    vars: const {'authenticated': '1', 'authPhoneMasked': '138****0000'},
    storageProbe: storage,
  );
  _expect(ok['planHeadMajor'] == kMajor, 'planHeadMajor = ${ok['planHeadMajor']}');
  _expect(ok['planHeadGrade'] == kGrade, 'planHeadGrade = ${ok['planHeadGrade']}');
  for (final key in const ['plan_major', 'plan_grade', 'plan_account']) {
    _expect(
      await storage.read(_pluginId, key) == null,
      '学籍缓存不该再落盘：$key',
    );
  }
  // 存储里预置别的账号残留：头卡必须仍显示当前会话的值。
  final residue = await _run(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
    ),
    vars: const {'authenticated': '1', 'authPhoneMasked': '138****0000'},
    storage: const {
      'plan_major': '计算机科学与技术',
      'plan_grade': '2022级',
      'plan_account': '138****0000',
    },
  );
  _expect(residue['planHeadMajor'] == kMajor, '残留缓存影响专业 = ${residue['planHeadMajor']}');
  _expect(residue['planHeadGrade'] == kGrade, '残留缓存影响年级 = ${residue['planHeadGrade']}');
  _expect(ok['planPdfLink'] == _sameMajorPdf, 'planPdfLink = ${ok['planPdfLink']}');
  _expect(ok['planPdfVersionLabel'] == '2024', 'version = ${ok['planPdfVersionLabel']}');
  final courses = (ok['planPdfCourses'] as List).cast<Map>();
  _expect(courses.length == _expectedCourses.length, 'courses = ${courses.length}');
  for (var index = 0; index < _expectedCourses.length; index++) {
    final expected = _expectedCourses[index];
    final actual = courses[index];
    _expect(actual['courseCode'] == expected['code'], '[$index].code = ${actual['courseCode']}');
    _expect(actual['courseName'] == expected['name'], '[$index].name = ${actual['courseName']}');
    _expect(actual['credit'] == expected['credit'], '[$index].credit = ${actual['credit']}');
    _expect(actual['hours'] == expected['hours'], '[$index].hours = ${actual['hours']}');
    _expect(actual['semester'] == expected['semester'], '[$index].semester = ${actual['semester']}');
    _expect(
      actual['semesterLabel'] == expected['label'],
      '[$index].semesterLabel = ${actual['semesterLabel']}',
    );
    _expect(
      actual['isDegree'] == expected['degree'],
      '[$index].isDegree = ${actual['isDegree']}',
    );
    _expect(actual['page'] == expected['page'], '[$index].page = ${actual['page']}');
  }
  final degree = (ok['planDegreeCourses'] as List).cast<Map>();
  _expect(degree.length == 1, 'planDegreeCourses = ${degree.length}');
  _expect(ok['planDegreeCount'] == 1, 'degreeCount = ${ok['planDegreeCount']}');
  _expect(ok['planPdfTotalCredits'] == 14.5, 'totalCredits = ${ok['planPdfTotalCredits']}');
  final card = ((ok['planPdfCards'] as List).single as Map).cast<String, Object?>();
  _expect(card['version'] == '2024', 'card.version = ${card['version']}');
  _expect(card['degreeCourses'] == 1, 'card.degreeCourses = ${card['degreeCourses']}');
  stdout.writeln(
    'OK 真实解析：忽略存储里的他账号学籍 · 4 条课程记录（第1/1/2/3学期）· '
    '学位课 1 门 · 总学分 14.5 · 版本 2024',
  );

  // 学籍页取不到 + 存储有值 → 直接失败，绝不把缓存当当前学籍。
  for (final masked in const ['138****0000', '']) {
    final refused = await _runExpectFailure(
      flow,
      transport: _SyntheticTransport(pageHtml: _planPageHtml),
      vars: {'authenticated': '1', 'authPhoneMasked': masked},
      storage: const {
        'plan_major': '软件工程',
        'plan_grade': '2024级',
        'plan_account': '138****0000',
      },
    );
    _expect(refused.message == _majorMissing, '拒用缓存文案 = ${refused.message}');
  }
  stdout.writeln(
    'OK 无可信身份：学籍页取不到专业时按「未获取到学籍专业」失败；掩码手机号相同或为空都不改变结论',
  );

  final loggedOut = await _runExpectFailure(
    flow,
    transport: _SyntheticTransport(pageHtml: _planPageHtml),
    vars: const {'authenticated': '', 'authPhoneMasked': ''},
    storage: const {'plan_major': '软件工程'},
  );
  _expect(loggedOut.code == 'FLOW_ASSERTION_FAILED', '未登录错误码 = ${loggedOut.code}');
  _expect(loggedOut.message == _loginRequired, '未登录文案 = ${loggedOut.message}');
  _expect(loggedOut.requests == 0, '未登录仍发起了 ${loggedOut.requests} 次请求');
  stdout.writeln('OK 未登录硬门：0 次网络请求直接拒绝，不读任何缓存学籍');

  final titleOnly = await _run(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _titleOnlyPageHtml,
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
    ),
    vars: const {'authenticated': '1'},
  );
  _expect(titleOnly['planPdfLink'] == _titleOnlyPdf, '兜底候选 = ${titleOnly['planPdfLink']}');
  _expect(titleOnly['planPdfCourseCount'] == 4, '兜底候选解析课程数异常');
  stdout.writeln('OK 兜底层：附件标签不含专业名时仍能发现候选，不会因专业过滤全部落空');

  final noVersion = await _run(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
      pdfBytes: _syntheticPdf(
        pages: [
          ['2024级软件工程专业本科人才培养方案', 'CS123456 高等数学A[1] 5.0 80 64 16 1'],
        ],
      ),
    ),
    vars: const {'authenticated': '1'},
  );
  _expect(
    noVersion['planPdfVersionLabel'] == _versionMissing,
    'version = ${noVersion['planPdfVersionLabel']}',
  );
  _expect(noVersion['planDegreeCount'] == 0, '无学位课表头时学位课应为 0');
  stdout.writeln('OK 可缺字段：PDF 没有「20xx版」时回退「$_versionMissing」，流程不中断');

  final switched = await _run(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      profileHtml: _profileHtml(major: '网络工程', grade: '2023级'),
    ),
    vars: const {'authenticated': '1'},
    storage: const {'plan_major': kMajor, 'plan_grade': kGrade},
  );
  _expect(switched['planHeadMajor'] == '网络工程', '换号后专业 = ${switched['planHeadMajor']}');
  _expect(switched['planHeadGrade'] == '2023级', '换号后年级 = ${switched['planHeadGrade']}');
  stdout.writeln('OK 换号：头卡显示当前会话的「网络工程 / 2023级」，与存储里的旧值无关');

  final otherMajorOnly = await _run(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _otherMajorOnlyPageHtml,
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
    ),
    vars: const {'authenticated': '1'},
  );
  _expect(
    otherMajorOnly['planPreferredCount'] == 0,
    '优先层计数 = ${otherMajorOnly['planPreferredCount']}',
  );
  _expect(
    otherMajorOnly['planPdfCourseCount'] == 4,
    '兜底层未接手其他专业页：${otherMajorOnly['planPdfCourseCount']}',
  );
  stdout.writeln(
    'OK 其他专业：优先层计数 0，兜底层接手；页面会显示「附件未按专业匹配，请核对原文」',
  );

  final noLinks = await _runExpectFailure(
    flow,
    transport: _SyntheticTransport(
      pageHtml: '<html><body><a href="/news/1.html">教务通知</a></body></html>',
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
    ),
    vars: const {'authenticated': '1'},
  );
  _expect(noLinks.message == _noCandidate, '无候选文案 = ${noLinks.message}');

  final noTable = await _runExpectFailure(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
      pdfBytes: _syntheticPdf(
        pages: [
          ['2024级软件工程专业本科人才培养方案', '2024版', '本页没有课程行'],
        ],
      ),
    ),
    vars: const {'authenticated': '1'},
  );
  _expect(noTable.message == _noCourseTable, '无课程表文案 = ${noTable.message}');

  final tooManyPages = await _runExpectFailure(
    flow,
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      profileHtml: _profileHtml(major: kMajor, grade: kGrade),
      pdfBytes: _syntheticPdf(
        pages: [
          for (var index = 0; index < 151; index++)
            ['2024级软件工程专业培养方案 CS123456 高等数学 5.0 80 64 16 1'],
        ],
      ),
    ),
    vars: const {'authenticated': '1'},
  );
  _expect(tooManyPages.message == _tooManyPages, '页数超限文案 = ${tooManyPages.message}');
  stdout.writeln('OK 失败分支：无候选 / 无课程表 / 页数超限 均保留 v5.1.1 原文');
}

void _checkManifest(Map<String, Object?> manifest) {
  final features = (manifest['features'] as List).cast<String>();
  for (final expected in const [
    '培养方案 PDF 课程表逐行解析（课程号/学分/学时/学期/学位课标记）',
    '培养方案附件发现：多来源链接、预览页解包与专业过滤',
    '培养方案按学期分组、学位课单列与总学分统计',
  ]) {
    _expect(features.contains(expected), 'manifest features 缺少「$expected」');
  }
  _expect(features.length <= 20, 'features 超过 20 项');
  final capabilities = {
    for (final entry in (manifest['permissions'] as List).cast<Map>())
      entry['capability'] as String,
  };
  _expect(
    capabilities.containsAll({
      'data.read',
      'data.write',
      'storage.plugin',
      'network.request',
    }),
    'permissions = $capabilities',
  );
}

void _checkDeclaration(
  Map<String, Object?> document,
  Map<String, Object?> views,
) {
  final flows = (document['flows'] as Map).cast<String, Object?>();
  List<Map<String, Object?>> steps(String id) => ((flows[id] as Map)['steps']
          as List)
      .cast<Map>()
      .map((step) => step.map((key, value) => MapEntry('$key', value)))
      .toList();

  Map<String, Object?> stepOf(String flowId, String stepId) =>
      steps(flowId).firstWhere(
        (entry) => entry['id'] == stepId,
        orElse: () => throw StateError('$flowId 缺少步骤 $stepId'),
      );

  // 学籍身份：只取当前会话，读不到就失败；不得读写任何 plan_* 缓存。
  for (final flowId in const [_flowId, 'loadAcademicPlan']) {
    final guard = stepOf(flowId, 'requireLogin');
    _expect(
      guard['op'] == 'assert' &&
          guard['input'] == 'authenticated' &&
          guard['equals'] == '1' &&
          guard['message'] == _loginRequired,
      '$flowId.requireLogin = $guard',
    );
    final flowSteps = steps(flowId);
    _expect(
      flowSteps.any(
        (step) =>
            step['op'] == 'request' &&
            '${step['url']}'.contains('xsgrxxwh_cxXsgrxx'),
      ),
      '$flowId 缺少学籍页请求',
    );
    for (final step in flowSteps) {
      final key = '${step['key'] ?? ''}';
      if (step['op'] == 'storage_read' || step['op'] == 'storage_write') {
        _expect(
          !key.startsWith('plan_'),
          '$flowId 仍在读写学籍缓存：${step['op']} $key',
        );
      }
    }
  }
  _expect(
    !steps(_flowId).any((step) => '${step['value'] ?? ''}'.contains('authPhoneMasked')),
    '把打码手机号写进了学籍身份',
  );
  _expect(
    !jsonEncode(flows).contains('plan_account'),
    '流程里仍有 plan_account（打码手机号不能当账号标识落盘）',
  );

  // 换号兜底：登录/退出清理旧版本残留的学籍缓存（本版不再写它们）。
  final loginIds = [for (final step in steps('loginWithSms')) step['id']];
  final loginRemoves = [
    for (final step in steps('loginWithSms').where(
      (entry) => entry['op'] == 'storage_remove',
    ))
      step['key'] as String,
  ];
  if (loginIds.contains('clearPlanMajorOnLogin')) {
    _expect(
      loginRemoves.toSet().containsAll({'plan_major', 'plan_grade'}),
      'loginWithSms 清理键 = $loginRemoves',
    );
  }
  final signOutRemoves = [
    for (final step in steps('signOut').where(
      (entry) => entry['op'] == 'storage_remove',
    ))
      step['key'] as String,
  ];
  _expect(
    signOutRemoves.toSet().containsAll({'plan_major', 'plan_grade'}),
    'signOut 清理键 = $signOutRemoves',
  );

  // 任何流程都不得把账号/手机号类标识写入插件存储。
  for (final entry in flows.entries) {
    for (final step in ((entry.value as Map)['steps'] as List).cast<Map>()) {
      if (step['op'] != 'storage_write') continue;
      final key = '${step['key']}'.toLowerCase();
      _expect(
        !key.contains('account') && !key.contains('phone') && !key.contains('token'),
        '${entry.key} 把标识类字段落盘：${step['key']}',
      );
    }
  }

  final preferred = stepOf(_flowId, 'linksPreferred');
  final fallback = stepOf(_flowId, 'linksAttachment');
  for (final step in [preferred, fallback]) {
    _expect(
      jsonEncode(step['sources']) ==
          jsonEncode([
            'a',
            'area',
            'iframe',
            'frame',
            'embed',
            'object',
            'objectParam',
          ]),
      'sources = ${step['sources']}',
    );
    _expect(step['pdfSignal'] == 'requireOrDownload', 'pdfSignal = ${step['pdfSignal']}');
    _expect(step['unwrapQueryParam'] == 'file', 'unwrapQueryParam 缺失');
    _expect(
      (step['labelFields'] as List).toSet().containsAll([
        'text',
        'title',
        'ariaLabel',
        'alt',
        'download',
      ]),
      'labelFields = ${step['labelFields']}',
    );
    _expect(
      (step['matchAny'] as List).toSet().containsAll(['培养方案', '培养计划']),
      'matchAny = ${step['matchAny']}',
    );
    _expect(
      (step['excludeTextAny'] as List).contains('通知'),
      'excludeTextAny = ${step['excludeTextAny']}',
    );
  }
  final majorFilter = (preferred['majorFilter'] as Map).cast<String, Object?>();
  _expect(
    majorFilter['major'] == '{{planMajorText}}',
    'majorFilter.major = ${majorFilter['major']}',
  );
  _expect(majorFilter['majorSuffix'] == '专业', 'majorFilter.majorSuffix 缺失');
  _expect(fallback.containsKey('majorFilter') == false, '兜底层不应带专业过滤');

  final detail = stepOf(_flowId, 'linksDetail');
  _expect(detail['pdfSignal'] == 'exclude', 'linksDetail.pdfSignal = ${detail['pdfSignal']}');
  _expect(
    '${detail['labelPattern']}'.contains('培养方案'),
    'linksDetail.labelPattern = ${detail['labelPattern']}',
  );

  final candidates = stepOf(_flowId, 'candidates');
  _expect(
    jsonEncode(candidates['inputs']) ==
        jsonEncode([
          'planPreferredLinks',
          'planAttachmentLinks',
          'planDetailLinks',
        ]),
    'candidates.inputs = ${candidates['inputs']}',
  );

  final records = stepOf(_flowId, 'records');
  _expect(records['op'] == 'match_records', 'records.op = ${records['op']}');
  _expect(records['input'] == 'planPdfPages', 'records.input = ${records['input']}');
  _expect(records['itemPath'] == 'text', 'records.itemPath = ${records['itemPath']}');
  final pattern = records['pattern'] as String;
  for (final group in const [
    'code',
    'name',
    'credit',
    'hours',
    'theory',
    'practice',
    'semester',
    'degree',
  ]) {
    _expect(pattern.contains('(?<$group>'), 'pattern 缺少命名组 $group');
  }
  _expect(
    pattern.contains(r'[\u4e00-\u9fff]'),
    'pattern 必须自带汉字约束（运算符不做语义过滤）',
  );
  _expect(records['allowEmpty'] == true, 'records.allowEmpty 应为 true');
  final where = (records['where'] as List).cast<Map>();
  _expect(where.length == 2, 'records.where = ${where.length}');
  _expect(where.first.containsKey('groupSum'), 'records.where 缺少 groupSum');
  _expect(where.last.containsKey('groupNotEmpty'), 'records.where 缺少 groupNotEmpty');

  final version = stepOf(_flowId, 'version');
  _expect(
    version['op'] == 'extract' &&
        version['format'] == 'regex' &&
        version['optional'] == true &&
        version['default'] == '',
    'version = $version',
  );

  final decoded = jsonEncode({
    'loadPlanPdf': flows['loadPlanPdf'],
    'loadAcademicPlan': flows['loadAcademicPlan'],
  });
  for (final hardcoded in const ['软件工程', '计算机科学', '2024级', '2023级']) {
    _expect(!decoded.contains(hardcoded), '培养方案流程出现硬编码「$hardcoded」');
  }

  final pages = (views['pages'] as Map).cast<String, Object?>();
  final plan = (pages['plan'] as Map).cast<String, Object?>();
  final actions = (plan['actions'] as Map).cast<String, Object?>();
  _expect(actions['refreshPlanPdf'] == _flowId, 'refreshPlanPdf = ${actions['refreshPlanPdf']}');
  final portalRoutes = ((pages['jwPortal'] as Map)['routes'] as Map)
      .cast<String, Object?>();
  _expect(portalRoutes['openPlan'] == 'plan', 'jwPortal 缺少 openPlan 路由');
  final children = ((plan['root'] as Map)['children'] as List).cast<Map>();
  final bindings = {
    for (final node in children)
      if (node['bind'] != null) node['bind'] as String,
  };
  _expect(
    bindings.containsAll({'planPdfCards', 'planPdfCourses', 'planDegreeCourses'}),
    'plan 页绑定 = $bindings',
  );
  final grouped = children.firstWhere(
    (node) => node['bind'] == 'planPdfCourses',
  );
  final dimension =
      ((grouped['dimensions'] as List).first as Map).cast<String, Object?>();
  _expect(dimension['field'] == 'semesterLabel', 'dimension = ${dimension['field']}');
  _expect((dimension['order'] as List).length == 13, 'dimension.order 长度异常');
  final planPageJson = jsonEncode(plan);
  for (final hardcoded in const ['软件工程', '计算机科学']) {
    _expect(!planPageJson.contains(hardcoded), 'plan 页出现硬编码「$hardcoded」');
  }
}

class _Failure {
  const _Failure(this.code, this.message, this.requests);
  final String code;
  final String message;
  final int requests;
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required _SyntheticTransport transport,
  required Map<String, Object?> vars,
  Map<String, String> storage = const {},
  MemoryPluginStorage? storageProbe,
}) async {
  final broker = await _broker(transport, storage, storageProbe);
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return result.outputs;
}

Future<_Failure> _runExpectFailure(
  DeclarativeFlow flow, {
  required _SyntheticTransport transport,
  required Map<String, Object?> vars,
  Map<String, String> storage = const {},
}) async {
  try {
    await _run(flow, transport: transport, vars: vars, storage: storage);
  } on PluginFailure catch (failure) {
    return _Failure(failure.code, failure.message, transport.calls);
  }
  throw StateError('流程未按预期失败');
}

Future<HostBroker> _broker(
  _SyntheticTransport transport,
  Map<String, String> storage,
  MemoryPluginStorage? storageProbe,
) async {
  final pluginStorage = storageProbe ?? MemoryPluginStorage();
  for (final entry in storage.entries) {
    await pluginStorage.write(_pluginId, entry.key, entry.value);
  }
  return HostBroker(
    transport: transport,
    storage: pluginStorage,
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(
          capability: PluginCapability.networkRequest,
          origins: ['https://jwxt.swust.edu.cn'],
        ),
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
}

class _SyntheticTransport implements NetworkTransport {
  _SyntheticTransport({
    required this.pageHtml,
    Uint8List? pdfBytes,
    this.profileHtml = _emptyProfileHtml,
  }) : pdfBytes = pdfBytes ?? _syntheticPdf(pages: _planPages);

  final String pageHtml;
  final Uint8List pdfBytes;
  final String profileHtml;
  int calls = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    calls++;
    if (request.url.path.contains('xsgrxxwh_cxXsgrxx')) {
      return TransportResponse(
        status: 200,
        body: profileHtml,
        headers: const {'content-type': 'text/html; charset=utf-8'},
        finalUri: request.url,
      );
    }
    if (request.url.path.contains('xsxyqk_cxXsxyqkIndex')) {
      return TransportResponse(
        status: 200,
        body: pageHtml,
        headers: const {'content-type': 'text/html; charset=utf-8'},
        finalUri: request.url,
      );
    }
    if (request.url.path.endsWith('.pdf')) {
      return TransportResponse(
        status: 200,
        body: '',
        bodyBytes: pdfBytes,
        headers: const {'content-type': 'application/pdf'},
        finalUri: request.url,
      );
    }
    throw StateError('unexpected request ${request.url}');
  }
}

/// 页面上同时挂着别的专业方案（文档顺序在前）、本专业方案、iframe/object 内嵌、
/// 非 PDF 附件与通知链接：优先层必须选中本专业附件。
const String _planPageHtml = '''
<html><body>
  <a href="/attachment/plan-cs-2024.pdf">2024级计算机科学与技术专业培养方案</a>
  <a href="/attachment/plan-sw-2024.pdf">2024级软件工程专业培养方案</a>
  <a href="/attachment/plan-sw-2024.pdf">培养方案下载</a>
  <iframe title="2024级软件工程专业培养方案" src="/attachment/plan-frame.pdf"></iframe>
  <object data="/attachment/plan-object.pdf" type="application/pdf"
          title="2024级软件工程专业培养方案"></object>
  <a href="/attachment/plan-notice.docx" download>培养方案说明下载</a>
  <a href="/news/1.html">培养方案评审通知</a>
</body></html>
''';

/// 只有「培养方案下载」这类不带专业名的附件：优先层会全部过滤掉，兜底层负责发现。
const String _titleOnlyPageHtml = '''
<html><body>
  <a href="/viewer.html?file=%2Fattachment%2Fplan-download.pdf">培养方案下载</a>
</body></html>
''';

const String _otherMajorOnlyPageHtml = '''
<html><body>
  <a href="/attachment/plan-cs-2024.pdf">2024级计算机科学与技术专业培养方案</a>
</body></html>
''';

/// 学籍页合成夹具：只放插件实际读取的两个字段。
String _profileHtml({required String major, required String grade}) =>
    '''<html><body><form>
  <input id="zymc" name="zymc" value="$major">
  <input id="nj" name="nj" value="$grade">
</form></body></html>''';

/// 学籍页取不到内容（未登录/页面改版）时的合成夹具。
const String _emptyProfileHtml =
    '<html><body><div>统一身份认证</div></body></html>';

/// 现场生成含中文的合成 PDF（Type0 + ToUnicode，纯测试文本）。
Uint8List _syntheticPdf({
  List<List<String>> pages = const [
    ['培养方案 2024级 软件工程专业', 'CS123456 Software Engineering'],
  ],
}) {
  final buffer = StringBuffer('%PDF-1.7\n');
  final offsets = <MapEntry<int, int>>[];
  void writeObject(int number, String body) {
    offsets.add(MapEntry(number, buffer.length));
    buffer
      ..write('$number 0 obj\n')
      ..write(body)
      ..write('\nendobj\n');
  }

  final cids = <int, int>{};
  int cidFor(int rune) => cids.putIfAbsent(rune, () => cids.length + 1);

  final pageContents = <String>[];
  for (final lines in pages) {
    final content = StringBuffer();
    if (lines.isNotEmpty) {
      content.write('BT /F1 12 Tf 72 780 Td\n');
      for (final line in lines) {
        final hex = StringBuffer();
        for (final rune in line.runes) {
          hex.write(cidFor(rune).toRadixString(16).padLeft(4, '0'));
        }
        content.write('<${hex.toString().toUpperCase()}> Tj 0 -16 Td\n');
      }
      content.write('ET');
    }
    pageContents.add(content.toString());
  }

  writeObject(1, '<< /Type /Catalog /Pages 2 0 R >>');
  writeObject(
    3,
    '<< /Type /Font /Subtype /Type0 /BaseFont /SyntheticCJK '
    '/Encoding /Identity-H /DescendantFonts [4 0 R] /ToUnicode 5 0 R >>',
  );
  writeObject(
    4,
    '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /SyntheticCJK '
    '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
    '/Supplement 0 >> /FontDescriptor 6 0 R /DW 1000 >>',
  );
  writeObject(
    6,
    '<< /Type /FontDescriptor /FontName /SyntheticCJK /Flags 4 '
    '/FontBBox [0 -200 1000 900] /ItalicAngle 0 /Ascent 900 /Descent -200 '
    '/CapHeight 900 /StemV 80 >>',
  );

  final cmap = StringBuffer()
    ..write('/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n')
    ..write(
      '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) '
      '/Supplement 0 >> def\n',
    )
    ..write('/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n')
    ..write('1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n');
  final mappings = [
    for (final entry in cids.entries)
      '<${entry.value.toRadixString(16).padLeft(4, '0')}> '
          '<${_utf16Hex(entry.key)}>',
  ];
  for (var start = 0; start < mappings.length; start += 100) {
    final chunk = mappings.sublist(
      start,
      start + 100 > mappings.length ? mappings.length : start + 100,
    );
    cmap
      ..write('${chunk.length} beginbfchar\n')
      ..write(chunk.join('\n'))
      ..write('\nendbfchar\n');
  }
  cmap.write(
    'endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend',
  );
  writeObject(5, '<< /Length ${cmap.length} >>\nstream\n$cmap\nendstream');

  final kids = <String>[];
  for (var index = 0; index < pageContents.length; index++) {
    final pageNumber = 7 + index * 2;
    final contentNumber = pageNumber + 1;
    kids.add('$pageNumber 0 R');
    writeObject(
      pageNumber,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
      '/Resources << /Font << /F1 3 0 R >> >> '
      '/Contents $contentNumber 0 R >>',
    );
    final stream = pageContents[index];
    writeObject(
      contentNumber,
      '<< /Length ${stream.length} >>\nstream\n$stream\nendstream',
    );
  }
  writeObject(
    2,
    '<< /Type /Pages /Kids [${kids.join(' ')}] /Count ${pages.length} >>',
  );

  final xref = buffer.length;
  final total = 6 + pages.length * 2 + 1;
  buffer.write('xref\n0 $total\n0000000000 65535 f \n');
  for (final entry in offsets..sort((a, b) => a.key.compareTo(b.key))) {
    buffer.write('${entry.value.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
    'trailer\n<< /Size $total /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n',
  );
  return Uint8List.fromList(latin1.encode(buffer.toString()));
}

String _utf16Hex(int rune) {
  if (rune <= 0xFFFF) {
    return rune.toRadixString(16).padLeft(4, '0').toUpperCase();
  }
  final value = rune - 0x10000;
  final high = 0xD800 + (value >> 10);
  final low = 0xDC00 + (value & 0x3FF);
  final text =
      '${high.toRadixString(16).padLeft(4, '0')}'
      '${low.toRadixString(16).padLeft(4, '0')}';
  return text.toUpperCase();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
