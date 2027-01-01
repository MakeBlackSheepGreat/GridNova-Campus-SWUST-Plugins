// 0.1.50 培养方案 PDF 校验：%PDF- 魔数断言 + C-49~C-55 链接发现参数形状。
//
// 用法：
//   dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_50_plan_pdf.dart <0.1.50-dir>

import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';

const String _pluginId = 'cn.swust.campus-v2';
const String _baseUrl = 'https://jw.example/xsxy/plan.html';

class _NoTransport implements NetworkTransport {
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    throw StateError('本轮验证不应发起网络请求');
  }
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required Map<String, Object?> vars,
}) async {
  final broker = HostBroker(
    transport: _NoTransport(),
    storage: MemoryPluginStorage(),
    grants: {
      _pluginId: PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final result = await flow.run(
    broker: broker,
    pluginId: _pluginId,
    prompts: (_) async => const <String, String>{},
    initialVars: vars,
  );
  return result.outputs;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: verify_v2_0_1_50_plan_pdf.dart <0.1.50-dir>');
    exitCode = 64;
    return;
  }
  final dir = Directory(args.first);
  final manifest = _readJson(dir, 'manifest.json');
  final flows = _readJson(dir, 'flows.json');

  _expect(manifest['version'] == '0.1.50', 'version = ${manifest['version']}');
  _expect(
    manifest['hostRange'] == '>=1.5.0 <2.0.0',
    'hostRange = ${manifest['hostRange']}',
  );
  stdout.writeln('OK 声明：版本 0.1.50、hostRange 1.5.0（继承 0.1.49）');

  final planSteps = ((flows['flows'] as Map)['loadPlanPdf'] as Map)['steps'] as List;
  final stepList = planSteps.cast<Map>();
  final magic = stepList.firstWhere(
    (step) => step['id'] == 'pdfMagicGuard',
    orElse: () => throw StateError('缺少 pdfMagicGuard'),
  );
  _expect(magic['op'] == 'assert', 'pdfMagicGuard.op = ${magic['op']}');
  _expect(magic['input'] == 'planPdfBase64', 'pdfMagicGuard.input = ${magic['input']}');
  // `%PDF-` 正好 5 字节 → base64 前 7 个字符（第 8 个是补齐位），所以
  // `^JVBERi0` 把 5 个字节全部钉死，不是只钉到 `%PDF` 的 4 个字节。
  final magicPrefix = base64Encode(utf8.encode('%PDF-')).replaceAll('=', '');
  _expect(magicPrefix == 'JVBERi0', 'base64(%PDF-) 前 7 字符 = $magicPrefix');
  _expect(
    magic['matches'] == '^$magicPrefix',
    'pdfMagicGuard.matches = ${magic['matches']}（须锁到第 5 字节 %PDF-）',
  );
  _expect(
    magic['message'] == '无法获取培养方案 PDF',
    'pdfMagicGuard.message = ${magic['message']}',
  );
  final magicIndex = stepList.indexWhere((step) => step['id'] == 'pdfMagicGuard');
  final bytesIndex = stepList.indexWhere((step) => step['id'] == 'bytes');
  final textIndex = stepList.indexWhere((step) => step['id'] == 'text');
  _expect(bytesIndex < magicIndex && magicIndex < textIndex, '魔数校验必须位于下载与解析之间');

  // C-49~C-55：三处链接发现必须带全参数，候选顺序 preferred→attachment→detail。
  final links = {
    for (final id in const ['linksPreferred', 'linksAttachment', 'linksDetail'])
      id: stepList.firstWhere((step) => step['id'] == id),
  };
  for (final entry in links.entries) {
    final step = entry.value;
    _expect(step['op'] == 'extract_links', '${entry.key}.op = ${step['op']}');
    final sources = (step['sources'] as List).cast<Object?>();
    _expect(
      sources.contains('a') && sources.contains('area') && sources.contains('object'),
      '${entry.key}.sources = ${step['sources']}',
    );
    _expect(
      (step['labelFields'] as List).contains('title'),
      '${entry.key}.labelFields = ${step['labelFields']}',
    );
    _expect(step['matchAny'] is List, '${entry.key} 缺少 matchAny');
    _expect(step['excludeTextAny'] is List, '${entry.key} 缺少 excludeTextAny');
  }
  _expect(
    links['linksPreferred']!['pdfSignal'] == 'requireOrDownload',
    'linksPreferred.pdfSignal = ${links['linksPreferred']!['pdfSignal']}',
  );
  _expect(
    links['linksPreferred']!['majorFilter'] is Map,
    'linksPreferred 缺少 majorFilter',
  );
  _expect(
    links['linksDetail']!['pdfSignal'] == 'exclude',
    'linksDetail.pdfSignal = ${links['linksDetail']!['pdfSignal']}',
  );
  _expect(
    links['linksDetail']!['labelPattern'] is String,
    'linksDetail 缺少 labelPattern',
  );
  final candidates = stepList.firstWhere((step) => step['id'] == 'candidates');
  _expect(
    (candidates['inputs'] as List).join(',') ==
        'planPreferredLinks,planAttachmentLinks,planDetailLinks',
    'candidates.inputs = ${candidates['inputs']}',
  );
  _expect(candidates['uniqueBy'] == 'url', 'candidates.uniqueBy = ${candidates['uniqueBy']}');
  stdout.writeln(
    'OK 形状：魔数断言夹在下载与解析之间；三处链接发现参数齐全，'
    '候选顺序 preferred→attachment→detail 且按 URL 去重',
  );

  // ── 执行器 1：魔数断言两态 ──
  final guardFlow = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'g': {'id': 'g', 'steps': [magic]},
    },
  }, 'g');
  await _run(guardFlow, vars: {'planPdfBase64': 'JVBERi0xLjQKJcOkw7zDtsOf'});
  PluginFailure? failure;
  try {
    await _run(guardFlow, vars: {'planPdfBase64': 'PGh0bWw+PGJvZHk+6ZSZ6K+v6aG1</body>'});
  } on PluginFailure catch (error) {
    failure = error;
  }
  _expect(
    failure?.message == '无法获取培养方案 PDF',
    'HTML 错误页应被魔数断言拦下：$failure',
  );
  stdout.writeln('OK C-46：PDF 头通过、HTML 错误页被「无法获取培养方案 PDF」拦截');

  // ── 执行器 1b：第 5 字节反例 ──
  // `%PDF-` 的第 5 字节是 `-`；`%PDF `、`%PDF.`、`%PDF/` 这几种坏头的 base64
  // 同样以 `JVBERi` 开头（只有第 7 个字符不同），旧的 `^JVBERi` 会把它们放过。
  final legacyMagic = RegExp(r'^JVBERi');
  final strictMagic = RegExp(magic['matches'] as String);
  // 旧 `^JVBERi` 只钉到第 5 字节高 4 位（0x2X 段），所以能骗过它的坏头
  // 必须在 0x20..0x2F：空格、点、斜杠、加号都算。
  for (final badHead in const ['%PDF ', '%PDF.', '%PDF/', '%PDF+']) {
    final encoded = base64Encode(utf8.encode('$badHead${'a' * 64}'));
    _expect(
      legacyMagic.hasMatch(encoded),
      '反例 $badHead 必须能骗过旧前缀 ^JVBERi，否则用例无效（base64=$encoded）',
    );
    _expect(
      !strictMagic.hasMatch(encoded),
      '反例 $badHead 必须被 $strictMagic 拒绝（base64=$encoded）',
    );
    PluginFailure? fifthByteFailure;
    try {
      await _run(guardFlow, vars: {'planPdfBase64': encoded});
    } on PluginFailure catch (error) {
      fifthByteFailure = error;
    }
    _expect(
      fifthByteFailure?.message == '无法获取培养方案 PDF',
      '第 5 字节反例 $badHead 应被拦下：$fifthByteFailure',
    );
  }
  // 换个字节（`%PDFX` 的 X 是 0x58、只有 4 字节的 `%PDF`、`%PDF0`）
  // 连旧前缀都骗不过，仍必须被新规则拒绝——这些用例只验严格规则本身。
  for (final otherHead in const ['%PDFX', '%PDF', '%PDF0']) {
    final encoded = base64Encode(utf8.encode('$otherHead${'a' * 64}'));
    _expect(
      !strictMagic.hasMatch(encoded),
      '非 %PDF- 头 $otherHead 必须被 $strictMagic 拒绝（base64=$encoded）',
    );
    PluginFailure? otherFailure;
    try {
      await _run(guardFlow, vars: {'planPdfBase64': encoded});
    } on PluginFailure catch (error) {
      otherFailure = error;
    }
    _expect(
      otherFailure?.message == '无法获取培养方案 PDF',
      '非 %PDF- 头 $otherHead 应被拦下：$otherFailure',
    );
  }
  final goodHead = base64Encode(utf8.encode('%PDF-1.7${'a' * 64}'));
  await _run(guardFlow, vars: {'planPdfBase64': goodHead});
  stdout.writeln(
    'OK C-46 第 5 字节：%PDF- 通过；%PDF空格/点/斜杠/加号 能骗过旧 ^JVBERi、'
    '被新 ^JVBERi0 按基准原文拒绝；%PDFX/4 字节 %PDF/%PDF0 一并被拒',
  );

  // ── 执行器 2：C-49~C-55 链接发现（合成页面） ──
  const page = '''
<html><body>
  <a href="/viewer.html?file=%2Fatt%2Fplan-main.pdf">查看培养方案</a>
  <a href="/att/plan-extra.pdf">培养方案.pdf</a>
  <a href="/att/plan-office.docx">培养方案下载</a>
  <a href="/att/notice-plan.pdf">培养方案通知</a>
  <a href="/att/plan-other.pdf">通信工程专业培养方案</a>
  <a href="/plan/detail.html">查看培养方案</a>
  <a href="https://other.example/plan.pdf">培养方案外站</a>
  <a href="/viewer.html?file=https://other.example/x.pdf">培养方案外站预览</a>
  <a href="javascript:void(0)">培养方案脚本</a>
</body></html>
''';
  final linkFlow = DeclarativeFlow.fromDocument({
    'schemaVersion': 2,
    'flows': {
      'l': {
        'id': 'l',
        'steps': [
          links['linksPreferred']!,
          links['linksAttachment']!,
          links['linksDetail']!,
          {
            'id': 'countPreferred',
            'op': 'count_list',
            'input': 'planPreferredLinks',
            'saveAs': 'planPreferredCount',
          },
          candidates,
          {'id': 'e1', 'op': 'emit', 'input': 'planPreferredLinks', 'saveAs': 'preferred'},
          {'id': 'e2', 'op': 'emit', 'input': 'planAttachmentLinks', 'saveAs': 'attachment'},
          {'id': 'e3', 'op': 'emit', 'input': 'planDetailLinks', 'saveAs': 'detail'},
          {'id': 'e4', 'op': 'emit', 'input': 'planCandidates', 'saveAs': 'candidates'},
        ],
      },
    },
  }, 'l');
  final linksRun = await _run(linkFlow, vars: {
    'planPage': page,
    'planMajorText': '软件工程',
  });
  final preferred = (linksRun['preferred'] as List)
      .cast<Map>()
      .map((row) => '${row['url']}')
      .toList();
  _expect(
    preferred.join('|') ==
        'https://jwxt.swust.edu.cn/att/plan-main.pdf|https://jwxt.swust.edu.cn/att/plan-extra.pdf',
    'preferred = ${preferred.join('|')}',
  );
  final detail = (linksRun['detail'] as List)
      .cast<Map>()
      .map((row) => '${row['url']}')
      .toList();
  _expect(
    detail.join('|') == 'https://jwxt.swust.edu.cn/plan/detail.html',
    'detail = ${detail.join('|')}',
  );
  final candidatesUrls = (linksRun['candidates'] as List)
      .cast<Map>()
      .map((row) => '${row['url']}')
      .toList();
  _expect(
    candidatesUrls.first == 'https://jwxt.swust.edu.cn/att/plan-main.pdf',
    '候选首项应为 preferred 第一条：${candidatesUrls.first}',
  );
  _expect(
    candidatesUrls.last == 'https://jwxt.swust.edu.cn/plan/detail.html',
    '候选末项应为详情页（回退层）：${candidatesUrls.last}',
  );
  stdout.writeln(
    'OK C-49~C-55：预览页解包、office/通知/其他专业/外站/脚本均被过滤，'
    '详情页作为回退层且候选顺序正确',
  );
}

Map<String, Object?> _readJson(Directory dir, String name) {
  final path = '${dir.path}${Platform.pathSeparator}$name';
  return (jsonDecode(File(path).readAsStringSync()) as Map).cast<String, Object?>();
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
