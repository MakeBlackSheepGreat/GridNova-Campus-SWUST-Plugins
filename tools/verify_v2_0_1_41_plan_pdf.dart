// 0.1.41 培养方案 PDF 链接发现与文本提取流程的合成验证（C-45/C-46/C-47/C-48/C-52/C-54）。
//
// 用法：dart run third_party/swust_plugins_repo/tools/verify_v2_0_1_41_plan_pdf.dart <插件版本目录>
//
// 只使用合成 HTML 与现场生成的合成 PDF，不访问网络、不使用真实教务数据。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';

const String _flowId = 'loadPlanPdf';
const String _pdfUrl = 'https://jwxt.swust.edu.cn/attachment/plan-2026.pdf';
const String _downloadUrl = 'https://jwxt.swust.edu.cn/file/getfile?id=7';

const String _majorMissing = '未获取到学籍专业，请重新全量同步';
const String _noCandidate = '教务页面未提供可识别的培养方案 PDF 链接';
const String _tooManyPages = '培养方案页数过多，无法自动识别个人方案';
const String _majorMismatch = '无法确认 PDF 与当前专业匹配';
const String _noCourseTable = '未识别到 PDF 中的课程表，请核对教务原文';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: verify_v2_0_1_41_plan_pdf.dart <version-dir>');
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
  final dir = Directory(dirPath);
  final package = await PluginPackage.fromDirectory(dir);
  _expect(package.version == '0.1.41', 'version = ${package.version}');
  _expect(
    package.hostRange == '>=1.1.0 <2.0.0',
    'hostRange = ${package.hostRange}',
  );
  final document = (jsonDecode(package.files['flows.json']!) as Map)
      .cast<String, Object?>();
  final views = (jsonDecode(package.files['views.json']!) as Map)
      .cast<String, Object?>();
  _checkDeclaration(document, views);
  final flow = DeclarativeFlow.fromDocument(document, _flowId);
  stdout.writeln('OK 声明：$_flowId 步骤、失败文案与视图入口符合 C-45/C-46/C-47/C-48');

  final ok = await _run(
    flow,
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: _syntheticPdf(),
      pdfStatus: 200,
    ),
  );
  _expect(ok['planPdfLink'] == _pdfUrl, 'planPdfLink = ${ok['planPdfLink']}');
  _expect(ok['planPdfPageCount'] == 2, 'pageCount = ${ok['planPdfPageCount']}');
  _expect(ok['planPdfTruncated'] == false, 'truncated 应为 false');
  final text = ok['planPdfText'] as String? ?? '';
  _expect(text.contains('培养方案'), '提取文本缺少方案标题');
  _expect(text.contains('CS123456'), '提取文本缺少课程号');
  final cards = (ok['planPdfCards'] as List?) ?? const [];
  _expect(cards.length == 1, 'planPdfCards = ${cards.length}');
  final card = (cards.single as Map).cast<String, Object?>();
  _expect(card['pdfUrl'] == _pdfUrl, 'card.pdfUrl = ${card['pdfUrl']}');
  _expect(card['pages'] == 2, 'card.pages = ${card['pages']}');
  _expect(card['chars'] == ok['planPdfChars'], 'card.chars = ${card['chars']}');
  _expect((card['chars'] as num) > 0, 'card.chars 应为正数');
  stdout.writeln('OK 成功路径：link=$_pdfUrl pages=2 chars=${text.length} 预览页包裹已解包');

  final download = await _run(
    flow,
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml:
          '<html><body><a download href="/file/getfile?id=7">'
          '培养方案下载</a></body></html>',
    ),
  );
  _expect(
    download['planPdfLink'] == _downloadUrl,
    'download.link = ${download['planPdfLink']}',
  );
  stdout.writeln('OK 候选发现：无 .pdf 信号的 download/下载语义链接可作为候选');

  await _expectFailure(
    flow,
    '无专业',
    transport: _SyntheticTransport(pageHtml: _planPageHtml),
    code: 'FLOW_ASSERTION_FAILED',
    message: _majorMissing,
  );

  await _expectFailure(
    flow,
    '无候选链接',
    major: '软件工程',
    transport: _SyntheticTransport(pageHtml: '<a href="/x">通知</a>'),
    code: 'FLOW_ASSERTION_FAILED',
    message: _noCandidate,
  );

  await _expectFailure(
    flow,
    '非 PDF 附件',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml:
          '<html><body><a href="/file/attach/notice.doc">培养方案下载</a>'
          '</body></html>',
    ),
    code: 'FLOW_ASSERTION_FAILED',
    message: _noCandidate,
  );

  await _expectFailure(
    flow,
    '404 附件',
    major: '软件工程',
    transport: _SyntheticTransport(pageHtml: _planPageHtml, pdfStatus: 404),
    code: 'FLOW_HTTP_STATUS',
  );

  await _expectFailure(
    flow,
    '扫描版',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: _syntheticPdf(pages: [<String>[]]),
    ),
    code: 'PDF_TEXT_EMPTY',
  );

  await _expectFailure(
    flow,
    '损坏 PDF',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: Uint8List.fromList(utf8.encode('%PDF-1.7 broken')),
    ),
    code: 'PDF_PARSE_FAILED',
  );

  await _expectFailure(
    flow,
    '超限附件',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: Uint8List(2 * 1024 * 1024 + 1),
    ),
    code: 'FLOW_RESPONSE_TOO_LARGE',
  );

  await _expectFailure(
    flow,
    '页数超限',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: _syntheticPdf(
        pages: [
          for (var index = 0; index < 151; index++)
            ['培养方案 CS123456 Software Engineering'],
        ],
      ),
    ),
    code: 'FLOW_ASSERTION_FAILED',
    message: _tooManyPages,
  );

  await _expectFailure(
    flow,
    '非方案文本',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: _syntheticPdf(
        pages: [
          ['Course List CS123456 Software Engineering'],
        ],
      ),
    ),
    code: 'FLOW_ASSERTION_FAILED',
    message: _majorMismatch,
  );

  await _expectFailure(
    flow,
    '无课程表',
    major: '软件工程',
    transport: _SyntheticTransport(
      pageHtml: _planPageHtml,
      pdfBytes: _syntheticPdf(
        pages: [
          ['培养方案 软件工程专业', 'Curriculum Plan 2026'],
        ],
      ),
    ),
    code: 'FLOW_ASSERTION_FAILED',
    message: _noCourseTable,
  );
  stdout.writeln(
    'OK 失败分支：无专业 / 无候选 / 404 / 扫描版 / 损坏 / 超限 / 页数超限 / '
    '非方案文本 / 无课程表',
  );
}

void _checkDeclaration(
  Map<String, Object?> document,
  Map<String, Object?> views,
) {
  final flows = (document['flows'] as Map).cast<String, Object?>();
  final flow = (flows[_flowId] as Map).cast<String, Object?>();
  final steps = (flow['steps'] as List).cast<Map>().map((step) {
    return step.map((key, value) => MapEntry(key.toString(), value));
  }).toList();
  _expect(steps.length == 26, '步骤数 = ${steps.length}');

  Map<String, Object?> step(String id) => steps.firstWhere(
    (entry) => entry['id'] == id,
    orElse: () => throw StateError('缺少步骤 $id'),
  );

  final major = step('readMajor');
  _expect(major['op'] == 'storage_read', 'readMajor.op = ${major['op']}');
  _expect(major['key'] == 'plan_major', 'readMajor.key = ${major['key']}');
  final majorGuard = step('majorGuard');
  _expect(
    majorGuard['message'] == _majorMissing,
    'majorGuard.message = ${majorGuard['message']}',
  );

  final links = step('linksPdf');
  _expect(links['op'] == 'extract_links', 'linksPdf.op = ${links['op']}');
  _expect(
    jsonEncode(links['includeTextAny']) == jsonEncode(['培养方案', '培养计划']),
    'includeTextAny = ${links['includeTextAny']}',
  );
  _expect(links['unwrapQueryParam'] == 'file', 'unwrapQueryParam 缺失');
  _expect(links['pdfSignalsOnly'] == true, 'pdfSignalsOnly 缺失');
  _expect(links['max'] == 3, 'max = ${links['max']}');

  final downloadOne = step('linksDownload1');
  final downloadTwo = step('linksDownload2');
  _expect(
    '${downloadOne['selector']}'.contains('download'),
    'linksDownload1.selector = ${downloadOne['selector']}',
  );
  _expect(
    '${downloadTwo['selector']}'.contains('getfile') &&
        '${downloadTwo['selector']}'.contains('attach'),
    'linksDownload2.selector = ${downloadTwo['selector']}',
  );
  _expect(
    '${downloadTwo['excludeUrlContains']}'.contains('.doc'),
    'linksDownload2.excludeUrlContains 缺少非 PDF 扩展名',
  );
  final candidates = step('candidates');
  _expect(
    candidates['op'] == 'append_list',
    'candidates.op = ${candidates['op']}',
  );
  _expect(candidates['uniqueBy'] == 'url', 'candidates.uniqueBy 缺失');

  final linksGuard = step('linksGuard');
  _expect(
    linksGuard['message'] == _noCandidate,
    'linksGuard.message = ${linksGuard['message']}',
  );

  final bytes = step('bytes');
  _expect(bytes['op'] == 'request', 'bytes.op = ${bytes['op']}');
  _expect(bytes['responseType'] == 'base64', 'bytes.responseType 非 base64');
  _expect(bytes['urlVar'] == 'planPdfUrl', 'bytes.urlVar = ${bytes['urlVar']}');
  _expect(
    (bytes['headers'] as Map)['Accept'] == 'application/pdf',
    'bytes 缺少 Accept: application/pdf',
  );

  final text = step('text');
  _expect(text['op'] == 'pdf_text', 'text.op = ${text['op']}');
  _expect(text['input'] == 'planPdfBase64', 'text.input = ${text['input']}');
  _expect(text['maxPages'] == 150, 'text.maxPages = ${text['maxPages']}');
  _expect(text['maxChars'] == 400000, 'text.maxChars = ${text['maxChars']}');

  final limit = step('pageLimit');
  _expect(limit['value'] == 150, 'pageLimit.value = ${limit['value']}');
  final pageGuard = step('pageGuard');
  _expect(
    pageGuard['message'] == _tooManyPages,
    'pageGuard.message = ${pageGuard['message']}',
  );
  final planGuard = step('planGuard');
  _expect(
    planGuard['matches'] == r'培\s*养\s*(?:方\s*案|计\s*划)',
    'planGuard.matches = ${planGuard['matches']}',
  );
  _expect(
    planGuard['message'] == _majorMismatch,
    'planGuard.message = ${planGuard['message']}',
  );
  final courseGuard = step('courseGuard');
  _expect(
    courseGuard['matches'] == '[A-Z]{2,4}\\d{5,7}',
    'courseGuard.matches = ${courseGuard['matches']}',
  );
  _expect(
    courseGuard['message'] == _noCourseTable,
    'courseGuard.message = ${courseGuard['message']}',
  );

  final emits = {
    for (final entry in steps.where((entry) => entry['op'] == 'emit'))
      entry['saveAs'] as String,
  };
  _expect(
    emits.containsAll({
      'planPdfLink',
      'planPdfText',
      'planPdfPageCount',
      'planPdfChars',
      'planPdfTruncated',
      'planPdfCards',
    }),
    'emit 输出 = $emits',
  );

  final syncSteps = ((flows['syncJwglxtFull'] as Map)['steps'] as List)
      .cast<Map>()
      .map((step) => step.map((key, value) => MapEntry(key.toString(), value)))
      .toList();
  final savedMajor = syncSteps.firstWhere(
    (entry) => entry['id'] == 'savePlanMajor',
    orElse: () => throw StateError('全量同步缺少 savePlanMajor'),
  );
  _expect(
    savedMajor['op'] == 'storage_write' && savedMajor['key'] == 'plan_major',
    'savePlanMajor = $savedMajor',
  );

  final pages = (views['pages'] as Map).cast<String, Object?>();
  final portal = (pages['jwPortal'] as Map).cast<String, Object?>();
  final actions = (portal['actions'] as Map).cast<String, Object?>();
  _expect(actions['loadPlan'] == _flowId, 'loadPlan = ${actions['loadPlan']}');
  _expect(
    actions['loadPlanCourses'] == 'loadAcademicPlan',
    'loadPlanCourses = ${actions['loadPlanCourses']}',
  );
  final root = (portal['root'] as Map).cast<String, Object?>();
  final buttons = (root['children'] as List)
      .cast<Map>()
      .where((node) => node['type'] == 'button')
      .map((node) => node['action'])
      .toSet();
  _expect(buttons.contains('loadPlan'), '视图缺少 loadPlan 按钮');
  final collection = (root['children'] as List).cast<Map>().firstWhere(
    (node) => node['bind'] == 'planPdfCards',
    orElse: () => throw StateError('视图缺少 planPdfCards 结果卡片'),
  );
  _expect(collection['hideWhenEmpty'] == true, 'planPdfCards 缺少 hideWhenEmpty');
}

Future<Map<String, Object>> _run(
  DeclarativeFlow flow, {
  required _SyntheticTransport transport,
  String? major,
}) async {
  final storage = MemoryPluginStorage();
  if (major != null) {
    await storage.write('cn.swust.campus-v2', 'plan_major', major);
  }
  final broker = HostBroker(
    transport: transport,
    storage: storage,
    grants: {
      'cn.swust.campus-v2': PluginGrant.fromApprovedPermissions(const [
        PermissionRequest(
          capability: PluginCapability.networkRequest,
          origins: ['https://jwxt.swust.edu.cn'],
        ),
        PermissionRequest(capability: PluginCapability.storagePlugin),
      ]),
    },
  );
  final result = await flow.run(
    broker: broker,
    pluginId: 'cn.swust.campus-v2',
    prompts: (_) async => const <String, String>{},
  );
  return result.outputs;
}

Future<void> _expectFailure(
  DeclarativeFlow flow,
  String name, {
  required _SyntheticTransport transport,
  required String code,
  String? major,
  String? message,
}) async {
  try {
    await _run(flow, transport: transport, major: major);
  } on PluginFailure catch (failure) {
    _expect(failure.code == code, '$name 错误码 = ${failure.code}');
    if (message != null) {
      _expect(failure.message == message, '$name 文案 = ${failure.message}');
    }
    return;
  }
  throw StateError('$name 未失败');
}

class _SyntheticTransport implements NetworkTransport {
  _SyntheticTransport({
    required this.pageHtml,
    Uint8List? pdfBytes,
    this.pdfStatus = 200,
  }) : pdfBytes = pdfBytes ?? _syntheticPdf();

  final String pageHtml;
  final Uint8List pdfBytes;
  final int pdfStatus;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    if (request.url.path.contains('xsxyqk_cxXsxyqkIndex')) {
      return TransportResponse(
        status: 200,
        body: pageHtml,
        headers: const {'content-type': 'text/html; charset=utf-8'},
        finalUri: request.url,
      );
    }
    if (request.url.path.endsWith('.pdf') ||
        request.url.path.contains('getfile')) {
      if (pdfStatus != 200) {
        return TransportResponse(
          status: pdfStatus,
          body: '',
          finalUri: request.url,
        );
      }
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

const String _planPageHtml = '''
<html><body>
  <a href="/attachment/plan-2026.pdf">培养方案 PDF</a>
  <a href="/viewer.html?file=%2Fattachment%2Fplan-2026.pdf">查看培养方案</a>
  <a href="/attachment/notice.doc">培养方案说明</a>
  <a href="/news/1.html">培养方案新闻</a>
</body></html>
''';

/// 现场生成含中文的合成 PDF（Type0 + ToUnicode，纯测试文本）。
Uint8List _syntheticPdf({
  List<List<String>> pages = const [
    ['培养方案 2024级 软件工程专业', 'Curriculum Plan 2026'],
    ['CS123456 Software Engineering 4.0 64 48 16 1'],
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
