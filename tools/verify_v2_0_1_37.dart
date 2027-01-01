import 'dart:convert';
import 'dart:io';

import 'package:gridnova_campus/plugins/runtime/declarative_flow.dart';
import 'package:gridnova_campus/plugins/runtime/declarative_import.dart';
import 'package:gridnova_campus/plugins/runtime/external_plugin.dart';
import 'package:gridnova_campus/plugins/runtime/host_broker.dart';
import 'package:gridnova_campus/plugins/contracts/plugin_manifest.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_storage.dart';
import 'package:gridnova_campus/plugins/sdk/plugin_package.dart';
import 'package:gridnova_campus/plugins/runtime/plugin_package_bridge.dart';

const _pluginId = 'cn.swust.campus-v2';
const _phone = '13800138000';
const _masked = '138****8000';
const _code = '123456';
const _aexpOrigin = 'https://sjjx.dean.swust.edu.cn';
const _matrixOrigin = 'https://matrix.dean.swust.edu.cn';

class _FakeSessionBridge implements HostSessionBridge {
  String? masked;
  DateTime? activatedAt;
  bool pending = false;
  bool verifySucceeds = true;

  bool get signedIn => masked != null && !pending;

  @override
  Map<String, Object?> fieldsFor(String pluginId) => {
    'authState': masked == null
        ? 'signedOut'
        : (pending ? 'reauthRequired' : 'signedIn'),
    'authPhoneMasked': masked ?? '',
    'authLastAtText': signedIn ? '刚刚' : '',
    'authLastAtIso': activatedAt?.toIso8601String() ?? '',
    'needsReauth': pending,
    'sessionRestorePending': pending,
    'authenticated': signedIn ? '1' : '',
  };

  @override
  Map<String, Object?> activate(String pluginId, String identifier) {
    final digits = identifier.replaceAll(RegExp(r'[^0-9]'), '');
    masked = digits.length >= 7
        ? '${digits.substring(0, 3)}****'
              '${digits.substring(digits.length - 4)}'
        : '***';
    activatedAt = DateTime.now();
    pending = false;
    return fieldsFor(pluginId);
  }

  @override
  Map<String, Object?> verify(String pluginId) {
    if (masked != null && pending && verifySucceeds) {
      pending = false;
    }
    return fieldsFor(pluginId);
  }

  @override
  Future<Map<String, Object?>> logout(String pluginId) async {
    masked = null;
    activatedAt = null;
    pending = false;
    return fieldsFor(pluginId);
  }

  void markPending() {
    masked = _masked;
    activatedAt = DateTime.now();
    pending = true;
  }
}

class _ScriptedTransport implements NetworkTransport {
  _ScriptedTransport(this.handler);

  final Future<TransportResponse> Function(TransportRequest request) handler;
  final List<TransportRequest> requests = [];

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    requests.add(request);
    return handler(request);
  }
}

TransportResponse _html(String body, {Uri? finalUri, int status = 200}) =>
    TransportResponse(
      status: status,
      body: body,
      finalUri: finalUri,
      headers: const {'content-type': 'text/html; charset=utf-8'},
    );

TransportResponse _json(Object body, {Uri? finalUri, int status = 200}) =>
    TransportResponse(
      status: status,
      body: jsonEncode(body),
      finalUri: finalUri,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void _expect(bool condition, String message) {
  if (!condition) throw StateError('ASSERTION FAILED: $message');
}

HostBroker _broker(
  ExternalPlugin plugin,
  NetworkTransport transport,
  PluginStorage storage,
  HostSessionBridge session,
) => HostBroker(
  transport: transport,
  grants: {
    plugin.manifest.id: PluginGrant.fromManifestApproved(plugin.manifest),
  },
  storage: storage,
  session: session,
);

Map<String, Object?> _hostContext({
  String activeSemesterId = '2026-2027-1',
  String authState = 'signedOut',
  bool hasSyncResult = false,
  bool needsLogin = false,
  bool offline = false,
  String syncResultStatus = '',
}) => {
  'authState': authState,
  'authPhoneMasked': authState == 'signedOut' ? '' : _masked,
  'authLastAtText': authState == 'signedOut' ? '' : '刚刚',
  'authLastAtIso': authState == 'signedOut' ? '' : '2026-12-24T10:00:00.000',
  'needsReauth': false,
  'authenticated': authState == 'signedOut' ? '' : '1',
  'activeSemesterId': activeSemesterId,
  'activeSemesterName': activeSemesterId == '2026-2027-1'
      ? '2026-2027学年第一学期'
      : '',
  'activeSemesterStartDate': activeSemesterId == '2026-2027-1'
      ? '2026-08-31'
      : '',
  'activeSemesterTotalWeeks': 20,
  'recommendedFull': true,
  'hasSuccessfulSync': false,
  'lastSuccessfulSyncText': '暂无成功同步记录',
  'lastSuccessfulSyncAt': '',
  'syncBusy': false,
  'hasSyncResult': hasSyncResult,
  'syncResultSummary': hasSyncResult ? '最近一次同步摘要' : '',
  'syncResultChanges': hasSyncResult ? '课程 +1 · 时段 +1' : '',
  'syncResultNeedsLogin': needsLogin,
  'syncResultOffline': offline,
  'syncResultStatus':
      syncResultStatus ?? (hasSyncResult ? 'success' : ''),
};

Future<Map<String, Object>> _run(
  ExternalPlugin plugin,
  String flow,
  _ScriptedTransport transport,
  PluginStorage storage,
  HostSessionBridge session, {
  Map<String, Object?> initialVars = const {},
}) => plugin.runFlow(
  flow,
  broker: _broker(plugin, transport, storage, session),
  prompts: (_) async => throw StateError('flow $flow must not prompt'),
  maxRequests: 16,
  initialVars: initialVars,
);

Future<void> _expectFailure(
  ExternalPlugin plugin,
  String flow,
  _ScriptedTransport transport,
  PluginStorage storage,
  HostSessionBridge session,
  String expectedMessage, {
  Map<String, Object?> initialVars = const {},
  bool contains = false,
}) async {
  try {
    await _run(
      plugin,
      flow,
      transport,
      storage,
      session,
      initialVars: initialVars,
    );
    throw StateError('flow $flow should fail');
  } on PluginFailure catch (failure) {
    final matched = contains
        ? failure.message.contains(expectedMessage)
        : failure.message == expectedMessage;
    _expect(
      matched,
      'flow $flow message: ${failure.message} (expected $expectedMessage)',
    );
  }
}

String _jwPlanHtml({bool emptyData = false}) {
  String table(String courseName, String status) {
    const header =
        '<tr><th>修读状态</th><th>成绩学年</th><th>学期</th>'
        '<th>课程号</th><th></th><th>课程名称</th><th>学时</th>'
        '<th>课程性质</th><th>学分</th><th>课程类别</th>'
        '<th>最大成绩</th><th>绩点</th><th>成绩</th><th>补考</th>'
        '<th>重修</th><th>建议修读学年</th><th>学期</th>'
        '<th>课程重要性系数</th></tr>';
    final rows = emptyData
        ? ''
        : '<tr><td>$status</td><td>2026-2027</td><td>1</td>'
              '<td>C1</td><td></td><td>$courseName</td><td>32</td>'
              '<td>必修</td><td>2.0</td><td>通识必修</td><td></td>'
              '<td></td><td>90</td><td></td><td></td>'
              '<td>2026-2027</td><td>2</td><td>1</td></tr>';
    return '<table class="table text-center"><thead>$header</thead>'
        '<tbody>$rows</tbody></table>';
  }

  final requirements = emptyData
      ? ''
      : '<div xfyqjd_id="202531105zx1wfx" data-content="必修">'
            '<p yxxf="14.0" yqzdxf="30.0" sftg="0">必修 14.0</p></div>'
            '<div xfyqjd_id="202531105zx2wfx">'
            '<p yxxf="6.0" yqzdxf="10.0" sftg="1">选修 6.0</p></div>';
  return '$requirements${table('必修合成课程', '已修完')}'
      '${table('限选合成课程', '在修')}'
      '${table('其他合成课程', '1')}';
}

String _profileHtml({bool emptyData = false}) {
  if (emptyData) return '<html><body><div>暂无学籍字段</div></body></html>';
  return '<html><body>'
      '<span id="xh_id">20260001</span>'
      '<input id="xm" name="xm" value="合成学生">'
      '<span id="dwmc">信息工程学院</span>'
      '<input name="zy_id" value="软件工程">'
      '<span id="bj_id">软件2401</span>'
      '<span id="nj">2024</span>'
      '<input id="xz" value="本科">'
      '</body></html>';
}

_ScriptedTransport _jwTransport({
  bool menuHasMarkers = true,
  bool sessionExpired = false,
  bool missingLists = false,
  bool includePlan = true,
  bool standardRows = false,
  bool emptyPlanData = false,
}) {
  return _ScriptedTransport((request) async {
    final path = request.url.path;
    if (path.endsWith('/xbsy/xbsy_cxJsxsMenuList.html')) {
      return _json(
        sessionExpired
            ? '<html><input name="login_slogin"></html>'
            : menuHasMarkers
            ? {'data': [{'gnmkmc': '学生评价', 'gnmkdm': 'N401605'}]}
            : {'data': []},
        finalUri: request.url,
      );
    }
    if (path.endsWith('/xskbcx_cxXsKb.html')) {
      if (missingLists) return _json({}, finalUri: request.url);
      if (standardRows) {
        return _json({
          'kbList': [
            {
              'kch': 'C1',
              'kcmc': '合成课程',
              'xm': '合成教师',
              'xf': '2.0',
              'zhxs': '32',
              'kcxzmc': '必修',
              'xqj': '1',
              'jc': '1-2',
              'zcd': '1-16周',
              'cdmc': '合成教室',
            },
          ],
        }, finalUri: request.url);
      }
      return _json({
        'kbList': [
          {
            'kch': 'C1',
            'kcmc': '合成课程',
            'xm': '合成教师',
            'xf': '2.0',
            'zhxs': '32',
            'kcxzmc': '必修',
            'xqj': '1',
            'jc': '1-2',
            'zcd': '1-16周',
            'cdmc': '合成教室',
          },
          '非对象行',
          {
            'kch': 'C2',
            'kcmc': '坏节次课程',
            'xqj': '9',
            'jc': 'abc',
            'zcd': '',
          },
          {
            'kch': 'C3',
            'kcmc': '',
            'xqj': '1',
            'jc': '3-4',
            'zcd': '1-16周',
          },
        ],
      }, finalUri: request.url);
    }
    if (path.endsWith('/kscx_cxXsksxxIndex.html')) {
      if (missingLists) return _json({}, finalUri: request.url);
      if (standardRows) {
        return _json({
          'items': [
            {
              'kch': 'C1',
              'kcmc': '合成课程',
              'xnm': '2026',
              'xqm': '3',
              'kssj': '2026-12-30 09:00-11:00',
              'cdmc': '合成考场',
              'zwh': '01',
              'ksfsmc': '闭卷',
            },
          ],
        }, finalUri: request.url);
      }
      return _json({
        'items': [
          {
            'kch': 'C1',
            'kcmc': '合成课程',
            'xnm': '2026',
            'xqm': '3',
            'kssj': '2026-12-30 09:00-11:00',
            'cdmc': '合成考场',
            'zwh': '01',
            'ksfsmc': '闭卷',
          },
          {
            'kch': 'C2',
            'kcmc': '缺时间课程',
            'xnm': '2026',
            'xqm': '3',
          },
          {
            'kch': 'C3',
            'kcmc': '坏年份课程',
            'xnm': 'bad',
            'xqm': '3',
            'kssj': '2026-12-31 10:00-11:00',
          },
          '非对象考试行',
        ],
      }, finalUri: request.url);
    }
    if (path.endsWith('/cjcx_cxXsgrcj.html')) {
      if (missingLists) return _json({}, finalUri: request.url);
      if (standardRows) {
        return _json({
          'items': [
            {
              'kch': 'C1',
              'kcmc': '数字成绩课程',
              'xnm': '2026',
              'xqm': '3',
              'xf': '2.0',
              'cj': '90',
              'jd': '4.0',
              'kcxzmc': '必修',
              'kcbj': '通识必修',
              'khfsmc': '考试',
            },
            {
              'kch': 'C2',
              'kcmc': '等级成绩课程',
              'xnm': '2025',
              'xqm': '12',
              'xf': '3.0',
              'cj': '优秀',
              'jd': '4.5',
              'kcxzmc': '限选',
            },
          ],
        }, finalUri: request.url);
      }
      return _json({
        'items': [
          {
            'kch': 'C1',
            'kcmc': '数字成绩课程',
            'xnm': '2026',
            'xqm': '3',
            'xf': '2.0',
            'cj': '90',
            'jd': '4.0',
            'kcxzmc': '必修',
            'kcbj': '通识必修',
            'khfsmc': '考试',
          },
          {
            'kch': 'C2',
            'kcmc': '等级成绩课程',
            'xnm': '2025',
            'xqm': '12',
            'xf': '',
            'cj': '优秀',
            'jd': null,
            'kcxzmc': '限选',
          },
          {
            'kch': 'C3',
            'kcmc': '空成绩课程',
            'xnm': '2025',
            'xqm': '12',
            'xf': '3.0',
            'cj': '--',
            'jd': null,
          },
          {
            'kch': 'C4',
            'kcmc': '缺学期课程',
            'xf': '2.0',
            'cj': '80',
          },
        ],
      }, finalUri: request.url);
    }
    if (path.endsWith('/xsxxxggl/xsgrxxwh_cxXsgrxx.html')) {
      return _html(
        _profileHtml(emptyData: emptyPlanData),
        finalUri: request.url,
      );
    }
    if (includePlan && path.endsWith('/xsxyqk_cxXsxyqkIndex.html')) {
      return _html(
        _jwPlanHtml(emptyData: emptyPlanData),
        finalUri: request.url,
      );
    }
    throw StateError('unexpected jwxt request: ${request.method} ${request.url}');
  });
}

_ScriptedTransport _loginTransport({
  bool hasSmsForm = true,
  bool wrongCode = false,
  bool captcha = false,
  String? menuBody,
}) {
  return _ScriptedTransport((request) async {
    final url = request.url;
    if (request.method == 'GET' && url.path.endsWith('/authserver/login')) {
      return _html(
        hasSmsForm
            ? '<html><form><input name="execution" value="exec-1">'
                  '<input name="dynamicCode"></form></html>'
            : '<html><form>账号密码登录</form></html>',
        finalUri: url,
      );
    }
    if (request.method == 'POST' && url.path.endsWith('/authserver/login')) {
      if (wrongCode) {
        return _html(
          '<html><form><input name="dynamicCode"><input name="lm"></form></html>',
          finalUri: url,
        );
      }
      if (captcha) {
        return _html('<html><div>请输入验证码</div></html>', finalUri: url);
      }
      return _html(
        '<html>主控菜单</html>',
        finalUri: Uri.parse(
          'https://jwxt.swust.edu.cn/jwglxt/xtgl/index_initMenu.html',
        ),
      );
    }
    if (url.path.endsWith('/xbsy/xbsy_cxJsxsMenuList.html')) {
      return _html(
        menuBody ?? '{"data":[{"gnmkmc":"学生评价"}]}',
        finalUri: url,
      );
    }
    throw StateError('unexpected login request: ${request.method} $url');
  });
}

String _aexpHtml({
  required int totalPages,
  required List<Map<String, String>> rows,
}) {
  final bodyRows = rows
      .map(
        (row) =>
            '<tr>'
            '<td><strong>${row['course'] ?? ''}</strong></td>'
            '<td><span>${row['project'] ?? ''}</span></td>'
            '<td>\n\t${row['time'] ?? ''}\n</td>'
            '<td> ${row['place'] ?? ''} </td>'
            '<td> ${row['teacher'] ?? ''} </td>'
            '<td>自选</td>'
            '<td>无</td>'
            '<td>已定</td>'
            '</tr>',
      )
      .join();
  return '<table class="tablelist">'
      '<thead><tr><th colspan="12">已预约0个项目，共学分</th></tr></thead>'
      '<tbody>'
      '<tr>'
      '<th>课程名称</th><th>项目名称</th><th>上课时间</th>'
      '<th>上课地点</th><th>指导老师</th><th>类型</th>'
      '<th>座位号</th><th>状态</th>'
      '</tr>'
      '$bodyRows'
      '</tbody></table><div>共 $totalPages 页</div>';
}

_ScriptedTransport _aexpTransport({
  String semester = '2026-2027-1',
  int pages = 2,
  bool stopMarker = false,
  bool timeout = false,
  bool forbidden = false,
}) {
  return _ScriptedTransport((request) async {
    final url = request.url;
    if (url.host == 'cas.swust.edu.cn') {
      return _html(
        '<html>aexp CAS</html>',
        finalUri: Uri.parse('$_aexpOrigin/swust/'),
      );
    }
    if (url.path.endsWith('/aexp/stuIndex.jsp')) {
      return _html('<frameset>aexp stuIndex</frameset>', finalUri: url);
    }
    if (url.path.endsWith('/aexp/stuLeft.jsp')) {
      return _html('<html>实践教学 菜单</html>', finalUri: url);
    }
    if (url.path.endsWith('/teachn/teachnAction/index.action')) {
      _expect(
        url.queryParameters['currYearterm'] == semester,
        'AEXP request must use active semester $semester',
      );
      if (timeout) return _html('<html>登录超时</html>', finalUri: url);
      if (forbidden) return _html('<html>越权访问</html>', finalUri: url);
      if (stopMarker) {
        return _html(
          '<table class="tablelist"><thead><tr><th colspan="8">共 2 页</th>'
          '</tr></thead><tbody><tr><td>暂无数据</td></tr></tbody></table>',
          finalUri: url,
        );
      }
      final pageNumber = url.queryParameters['page.pageNum'];
      if (pageNumber == null) {
        _expect(pages >= 1, 'page one must be requested');
        final rows = [
          {
            'course': 'AEXP合成实验A',
            'project': '项目甲',
            'time': '3周星期三7-8节',
            'place': '东区 实验楼101',
            'teacher': '张老师',
          },
          {
            'course': '坏时间课程',
            'project': '项目坏',
            'time': '时间待定',
            'place': '实验楼',
            'teacher': '李老师',
          },
          {
            'course': '',
            'project': '空课程',
            'time': '2周星期五1-2节',
            'place': '实验楼',
            'teacher': '王老师',
          },
        ];
        return _html(_aexpHtml(totalPages: pages, rows: rows), finalUri: url);
      }
      final requestedPage = int.tryParse(pageNumber);
      _expect(
        requestedPage != null && requestedPage >= 2 && requestedPage <= pages,
        'AEXP page parameter must start at 2 and stay bounded',
      );
      final page = requestedPage!;
      final rows = [
        {
          'course': 'AEXP合成实验$page',
          'project': '项目$page',
          'time': '${page + 1}周 星期四 5-6节',
          'place': '东区 实验楼20$page',
          'teacher': '陈老师',
        },
      ];
      return _html(_aexpHtml(totalPages: pages, rows: rows), finalUri: url);
    }
    throw StateError('unexpected AEXP request: ${request.method} $url');
  });
}

_ScriptedTransport _matrixTransport({
  bool expired = false,
  bool noLinks = false,
  bool emptyTables = false,
}) {
  return _ScriptedTransport((request) async {
    final url = request.url;
    if (url.host == 'cas.swust.edu.cn') {
      if (expired) {
        return _html(
          '<html>统一身份认证</html>',
          finalUri: Uri.parse('https://cas.swust.edu.cn/authserver/login'),
        );
      }
      return _html(
        _matrixPortalHtml(noLinks: noLinks),
        finalUri: Uri.parse(
          '$_matrixOrigin/acadmicManager/index.cfm?event=studentPortal%3ADEFAULT_EVENT',
        ),
      );
    }
    if (url.path.endsWith('/index.cfm') &&
        url.queryParameters['event'] == 'studentPortal:DEFAULT_EVENT') {
      if (expired) {
        return _html(
          '<html><form><input name="password"></form></html>',
          finalUri: url,
        );
      }
      return _html(_matrixPortalHtml(noLinks: noLinks), finalUri: url);
    }
    if (url.path.endsWith('/index.cfm') &&
        url.queryParameters['event'] == 'studentPortal:gradeQuery') {
      if (emptyTables) {
        return _html(
          '<table><thead><tr><th>课程名称</th><th>成绩</th></tr></thead>'
          '<tbody></tbody></table>',
          finalUri: url,
        );
      }
      return _html('''
<table><thead><tr><th>导航</th><th>说明</th></tr></thead>
<tbody><tr><td>首页</td><td>无关表格</td></tr></tbody></table>
<table><thead><tr><th>序号</th><th>课程名称</th><th>课程号</th><th>学分</th>
<th>成绩</th><th>绩点</th><th>课程性质</th><th>考核方式</th></tr></thead>
<tbody>
<tr><td>1</td><td>高等数学A</td><td>MATH1001</td><td>4.0</td>
<td>92</td><td>4.2</td><td>必修</td><td>考试</td></tr>
</tbody></table>
<table><thead><tr><th>课程名称</th><th>成绩</th></tr></thead>
<tbody><tr><td>通识选修</td><td>优秀</td></tr></tbody></table>
''', finalUri: url);
    }
    if (url.path.endsWith('/index.cfm') &&
        url.queryParameters['event'] == 'studentPortal:examQuery') {
      if (emptyTables) {
        return _html(
          '<table><thead><tr><th>课程名称</th><th>考试时间</th></tr></thead>'
          '<tbody></tbody></table>',
          finalUri: url,
        );
      }
      return _html('''
<table><thead><tr><th>课程名称</th><th>考试时间</th>
<th>考试地点</th><th>座位号</th></tr></thead>
<tbody>
<tr><td>高等数学A</td><td>2027-01-12 08:00-09:40</td>
<td>东1-101</td><td>12</td></tr>
<tr><td>大学物理</td><td>2027-01-15 14:00-15:40</td>
<td>西2-305</td><td>8</td></tr>
</tbody></table>
''', finalUri: url);
    }
    if (url.path.endsWith('/index.cfm') &&
        url.queryParameters['event'] == 'studentPortal:bufferQuery') {
      return _html('server error', finalUri: url, status: 500);
    }
    throw StateError('unexpected matrix request: ${request.method} $url');
  });
}

String _matrixPortalHtml({required bool noLinks}) {
  final links = noLinks
      ? '<a href="/acadmicManager/index.cfm?event=studentPortal:profile">'
            '个人信息</a>'
      : '''
<a href="/acadmicManager/index.cfm?event=studentPortal:gradeQuery">成绩查询</a>
<a href="https://matrix.dean.swust.edu.cn/acadmicManager/index.cfm?event=studentPortal:examQuery">考试安排</a>
<a href="/acadmicManager/index.cfm?event=studentPortal:bufferQuery">缓考查询</a>
<a href="/acadmicManager/index.cfm?event=studentPortal:logout">退出成绩</a>
<a href="javascript:void(0)">查询成绩</a>
<a href="https://evil.example/成绩">成绩外站</a>
<a href="/acadmicManager/index.cfm?event=studentPortal:profile">个人信息</a>
''';
  return '<html><body>'
      '<table><thead><tr><th>导航</th></tr></thead>'
      '<tbody><tr><td>门户</td></tr></tbody></table>'
      '$links</body></html>';
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart verify_v2_0_1_37.dart <0.1.37-plugin-dir>');
    exitCode = 64;
    return;
  }
  final pluginDir = Directory(args.single);
  final package = await PluginPackage.fromDirectory(pluginDir);
  final plugin = package.toExternalPlugin();
  _expect(plugin.manifest.version == '0.1.37', 'canonical package version');
  final authPage = plugin.views.page('auth')!;
  _expect(
    authPage.sourceSync['lightSync']
            ?.map((entry) => entry.action)
            .join(',') ==
        'syncJwglxtLight,syncAexpLight',
    'canonical views sourceSync light group',
  );
  _expect(
    authPage.sourceSync['fullSync']
            ?.map((entry) => entry.action)
            .join(',') ==
        'syncJwglxtFull,syncAexpFull,syncMatrixFull',
    'canonical views sourceSync full group',
  );
  _expect(
    authPage.actions['lightSync'] == 'syncJwglxtLight' &&
        authPage.actions['fullSync'] == 'syncJwglxtFull',
    'group fallback actions remain in page.actions',
  );
  _expect(
    authPage.sourceSync['lightSync']
            ?.map((entry) => entry.label)
            .join(',') ==
        '新教务,实验教务',
    'sourceSync light readable labels',
  );
  _expect(
    authPage.sourceSync['fullSync']
            ?.map((entry) => entry.label)
            .join(',') ==
        '新教务,实验教务,老教务',
    'sourceSync full readable labels',
  );
  _expect(
    authPage.actions['restoreSession'] == 'restoreSession',
    'restoreSession action is wired on auth page',
  );
  stdout.writeln(
    'OK canonical 0.1.37 package, labels and restore action',
  );

  // 0.1.33 canonical artifact regression: canonical key ordering puts
  // semesterId before yearStart/yearEnd/termIndex; the runtime must resolve it.
  {
    final oldDir = Directory(
      '${pluginDir.parent.path}${Platform.pathSeparator}0.1.33',
    );
    final oldPackage = await PluginPackage.fromDirectory(oldDir);
    final canonicalFlows = oldPackage.files['flows.json']!;
    final oldFlowDoc = jsonDecode(canonicalFlows) as Map<String, dynamic>;
    final oldFullSteps =
        ((oldFlowDoc['flows'] as Map)['fullSync'] as Map)['steps'] as List;
    final oldMapExams = oldFullSteps
        .cast<Map>()
        .firstWhere((step) => step['id'] == 'mapExams');
    final canonicalFieldOrder =
        (oldMapExams['fields'] as Map).keys.cast<String>().toList();
    _expect(
      canonicalFieldOrder.indexOf('semesterId') >= 0 &&
          canonicalFieldOrder.indexOf('semesterId') <
              canonicalFieldOrder.indexOf('yearStart'),
      'canonical 0.1.33 must place semesterId before dependency fields',
    );
    final oldPlugin = oldPackage.toExternalPlugin();
    final oldTransport = _jwTransport(standardRows: true);
    final oldOut = await _run(
      oldPlugin,
      'fullSync',
      oldTransport,
      MemoryPluginStorage(),
      _FakeSessionBridge(),
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      (oldOut['grades'] as List).length == 2 &&
          (oldOut['exams'] as List).isNotEmpty,
      'canonical 0.1.33 fullSync resolves row templates',
    );
    final oldGrades = oldOut['grades'] as List;
    _expect(
      (oldGrades.first as Map)['semesterId'] == '2026-2027-1',
      'canonical 0.1.33 grade semester mapping',
    );
    stdout.writeln(
      'OK canonical 0.1.33 fullSync root-cause regression (order-independent)',
    );
  }

  // Source defaults, switches, counts, tones and injected per-source status.
  {
    final transport = _ScriptedTransport(
      (_) async => throw StateError('refresh must not use network'),
    );
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final initial = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: {
        ..._hostContext(),
        'syncResultNeedsLogin': true,
        'syncResultOffline': false,
        'syncResultStatus': 'failed',
      },
    );
    _expect(initial['jwglxtEnabled'] == true, 'jwglxt default enabled');
    _expect(initial['aexpEnabled'] == true, 'aexp default enabled');
    _expect(initial['matrixEnabled'] == false, 'matrix default disabled');
    _expect(
      initial['sourceCountText'].toString() == '2',
      'default enabled count is 2',
    );
    _expect(initial['jwglxtBorderTone'] == 'accent', 'jwglxt border tone');
    _expect(initial['aexpIconTone'] == 'success', 'aexp default icon tone inherits accent-success style');
    _expect(initial['matrixBorderTone'] == 'card', 'matrix disabled border');
    _expect(
      initial['jwglxtStatusLabel'] == '未同步',
      'jwglxt ignores global needsLogin flag',
    );
    _expect(
      initial['aexpStatusLabel'] == '未同步' &&
          initial['aexpStatusTone'] == 'neutral',
      'aexp defaults to persisted unsynced state ignoring global failure',
    );
    await storage.write(_pluginId, 'state_jwglxt', 'success');
    await storage.write(_pluginId, 'detail_jwglxt', '已读取 3 门课程');
    final persistedGlobalFailure = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: {
        ..._hostContext(),
        'syncResultNeedsLogin': true,
        'syncResultOffline': false,
        'syncResultStatus': 'failed',
      },
    );
    _expect(
      persistedGlobalFailure['jwglxtStatusLabel'] == '同步成功' &&
          persistedGlobalFailure['jwglxtStatusTone'] == 'success' &&
          persistedGlobalFailure['jwglxtStatusDetail'] == '已读取 3 门课程',
      'persisted jwglxt success and detail survive global failure flags',
    );
    _expect(initial['matrixStatusLabel'] == '未同步', 'matrix initial status');

    final matrixOn = await _run(
      plugin,
      'toggleMatrix',
      transport,
      storage,
      session,
      initialVars: {'value': true},
    );
    _expect(matrixOn['matrixEnabled'] == true, 'toggleMatrix emits true');
    _expect(
      await storage.read(_pluginId, 'source_matrix_enabled') == true,
      'toggleMatrix persists true',
    );
    final afterMatrix = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(),
    );
    _expect(
      afterMatrix['sourceCountText'].toString() == '3',
      'matrix enabled count 3',
    );
    _expect(
      afterMatrix['matrixBorderTone'] == 'accent' &&
          afterMatrix['matrixIconTone'] == 'accent',
      'matrix enabled tones',
    );
    await _run(
      plugin,
      'toggleAexp',
      transport,
      storage,
      session,
      initialVars: {'value': false},
    );
    final afterAexp = await _run(
      plugin,
      'refreshSources',
      transport,
      storage,
      session,
      initialVars: _hostContext(),
    );
    _expect(afterAexp['aexpEnabled'] == false, 'toggleAexp persists false');
    _expect(
      afterAexp['sourceCountText'].toString() == '2',
      'aexp off count 2',
    );
    _expect(afterAexp['aexpIconTone'] == 'neutral', 'aexp disabled icon tone');
    await storage.write(_pluginId, 'source_aexp_enabled', true);
    await storage.write(_pluginId, 'source_matrix_enabled', false);
    stdout.writeln('OK refreshSources and three source switches');
  }

  // jwglxt full: canonical field order, non-standard rows, empty-safe mapping.
  {
    final transport = _jwTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final out = await _run(
      plugin,
      'syncJwglxtFull',
      transport,
      storage,
      session,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(transport.requests.length == 6, 'jwglxt full uses 6 requests');
    _expect(out['writeback'] == true, 'jwglxt full writeback');
    _expect(out['syncScope'] == 'full', 'jwglxt full scope');
    _expect(!out.containsKey('sourceId'), 'jwglxt keeps plugin-scoped source');
    final courses = out['courses'] as List;
    final sessions = out['sessions'] as List;
    final exams = out['exams'] as List;
    final grades = out['grades'] as List;
    _expect(
      courses.any((row) => (row as Map)['name'] == '合成课程'),
      'jwglxt valid course kept',
    );
    _expect(
      !courses.any((row) => (row as Map)['name'] == ''),
      'empty course name filtered',
    );
    _expect(
      sessions.length == 1 &&
          (sessions.first as Map)['courseId'] == 'C1' &&
          (sessions.first as Map)['weekday'] == 1 &&
          (sessions.first as Map)['startSlot'] == 1 &&
          (sessions.first as Map)['endSlot'] == 2,
      'bad session rows filtered and valid session parsed',
    );
    _expect(
      exams.length == 2 &&
          (exams.any(
            (row) => (row as Map)['courseName'] == '合成课程' &&
                row['examDate'] == '2026-12-30' &&
                row['startTime'] == '09:00' &&
                row['endTime'] == '11:00',
          )),
      'jwglxt exam date/time mapping',
    );
    _expect(
      exams.any(
        (row) =>
            (row as Map)['courseName'] == '缺时间课程' &&
            row['examDate'] == '' &&
            row['startTime'] == '',
      ),
      'missing kssj remains empty without crashing',
    );
    _expect(
      !exams.any((row) => (row as Map)['courseName'] == '坏年份课程'),
      'bad semester exam filtered',
    );
    _expect(
      grades.length == 3,
      'grades with text/empty score and null gradePoint parsed',
    );
    final numericGrade = grades.firstWhere(
      (row) => (row as Map)['courseName'] == '数字成绩课程',
    ) as Map;
    final textGrade = grades.firstWhere(
      (row) => (row as Map)['courseName'] == '等级成绩课程',
    ) as Map;
    final dashGrade = grades.firstWhere(
      (row) => (row as Map)['courseName'] == '空成绩课程',
    ) as Map;
    _expect(
      numericGrade['semesterId'] == '2026-2027-1' &&
          numericGrade['scoreText'] == '90' &&
          numericGrade['score'] == '90' &&
          numericGrade['gradePoint'] == '4.0',
      'canonical jwglxt grade field order resolved',
    );
    _expect(
      textGrade['semesterId'] == '2025-2026-2' &&
          textGrade['scoreText'] == '优秀' &&
          textGrade['score'] == '优秀' &&
          textGrade['credit'] == '' &&
          textGrade['gradePoint'] == null,
      'text score, empty xf, null jd tolerate',
    );
    _expect(
      dashGrade['scoreText'] == '--' &&
          dashGrade['score'] == '--' &&
          dashGrade['gradePoint'] == null,
      'dash score tolerated',
    );
    final mappedSource = DeclarativeImportMapper.effectiveSourceId(
      pluginId: _pluginId,
      outputs: out,
    );
    _expect(mappedSource == _pluginId, 'jwglxt sourceId remains pluginId');
    final mapped = DeclarativeImportMapper.fromOutputs(
      out,
      sourceId: mappedSource,
    );
    _expect(
      mapped.courses.isNotEmpty &&
          mapped.sessions.length == 1 &&
          mapped.exams.length == 2 &&
          mapped.grades.length == 3 &&
          mapped.planCourses.length == 3 &&
          mapped.planRequirements.length == 2 &&
          mapped.profile != null,
      'jwglxt full maps to neutral FetchBundle',
    );
    final planCourses = out['planCourses'] as List;
    final planRequirements = out['planRequirements'] as List;
    final profile = out['profile'] as Map;
    final completedPlan = planCourses.firstWhere(
      (row) => (row as Map)['courseName'] == '必修合成课程',
    ) as Map;
    final ongoingPlan = planCourses.firstWhere(
      (row) => (row as Map)['courseName'] == '限选合成课程',
    ) as Map;
    final pendingPlan = planCourses.firstWhere(
      (row) => (row as Map)['courseName'] == '其他合成课程',
    ) as Map;
    _expect(
      completedPlan['status'] == '4' &&
          completedPlan['semesterName'] == '2026-2027-1' &&
          completedPlan['suggestedSemester'] == '2026-2027-2' &&
          completedPlan['credit'] == '2.0' &&
          completedPlan['planCredit'] == '2.0' &&
          completedPlan['scoreText'] == '90' &&
          completedPlan['score'] == '90' &&
          completedPlan['inPlan'] == true,
      'plan course completed row and semesters: ${jsonEncode(completedPlan)}',
    );
    _expect(
      ongoingPlan['status'] == '3' &&
          pendingPlan['status'] == '1' &&
          planCourses.length == 3,
      'plan course Chinese status mapping',
    );
    _expect(
      planRequirements.length == 2 &&
          (planRequirements.first as Map)['id'] == '202531105zx1wfx' &&
          planRequirements.any(
            (row) =>
                (row as Map)['name'] == '必修' &&
                row['earnedCredit'] == '14.0' &&
                row['requiredCredit'] == '30.0' &&
                row['passed'] == '0',
          ) &&
          planRequirements.any(
            (row) =>
                (row as Map)['name'] == '选修' &&
                row['earnedCredit'] == '6.0' &&
                row['requiredCredit'] == '10.0' &&
                row['passed'] == '1',
          ),
      'plan requirement attributes parsed',
    );
    _expect(
      profile['studentNo'] == '20260001' &&
          profile['name'] == '合成学生' &&
          profile['college'] == '信息工程学院' &&
          profile['major'] == '软件工程' &&
          profile['className'] == '软件2401' &&
          profile['grade'] == '2024' &&
          profile['education'] == '本科',
      'profile supports span/input value fallback and aliases',
    );
    _expect(
      !(out['syncSummary'] as String).contains('等待确认写回'),
      'sync summary uses completed wording',
    );
    _expect(
      (out['semesters'] as List).length == 1 &&
          ((out['semesters'] as List).first as Map)['id'] == '2026-2027-1',
      'jwglxt semester metadata emitted',
    );
    stdout.writeln(
      'OK syncJwglxtFull (6 requests, plan/profile, non-standard rows)',
    );

    final emptyPlanTransport = _jwTransport(emptyPlanData: true);
    final emptyPlanOut = await _run(
      plugin,
      'syncJwglxtFull',
      emptyPlanTransport,
      MemoryPluginStorage(),
      _FakeSessionBridge(),
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      (emptyPlanOut['planCourses'] as List).isEmpty &&
          (emptyPlanOut['planRequirements'] as List).isEmpty,
      'empty plan data emits empty arrays without fake rows',
    );
    final emptyMapped = DeclarativeImportMapper.fromOutputs(
      emptyPlanOut,
      sourceId: _pluginId,
    );
    _expect(
      emptyMapped.planCourses.isEmpty &&
          emptyMapped.planRequirements.isEmpty &&
          emptyMapped.profile == null &&
          emptyMapped.courses.isNotEmpty,
      'empty plan/profile cannot map as overwrite payload',
    );
    stdout.writeln(
      'OK empty plan/profile mapping preserves old data semantics',
    );
  }

  // jwglxt light, missing lists/empty data, expiry and disabled/invalid guards.
  {
    final transport = _jwTransport(menuHasMarkers: false, includePlan: false);
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final light = await _run(
      plugin,
      'syncJwglxtLight',
      transport,
      storage,
      session,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(transport.requests.length == 3, 'jwglxt light uses 3 requests');
    _expect(!light.containsKey('grades'), 'light does not emit grades');
    _expect(
      light['syncScope'] == 'weekly' && light['syncMode'] == '轻量同步',
      'light scope/mode',
    );
    _expect(
      (light['courses'] as List).isNotEmpty,
      'menu without gnmkmc is not treated as auth expiry when host/status valid',
    );

    final emptyTransport = _jwTransport(missingLists: true, includePlan: false);
    await _expectFailure(
      plugin,
      'syncJwglxtLight',
      emptyTransport,
      storage,
      session,
      '未获取到可写回的新教务数据（课表/考试/成绩为空或格式未识别），请稍后重试',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      emptyTransport.requests.length == 3,
      'missing kbList/items fails without fake success',
    );

    final expiredTransport = _jwTransport(
      sessionExpired: true,
      includePlan: false,
    );
    await _expectFailure(
      plugin,
      'syncJwglxtLight',
      expiredTransport,
      storage,
      session,
      '登录状态已失效，请重新验证手机号',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      expiredTransport.requests.length == 1,
      'expired session stops after probe',
    );

    await storage.write(_pluginId, 'source_jwglxt_enabled', false);
    final disabledTransport = _jwTransport(includePlan: false);
    await _expectFailure(
      plugin,
      'syncJwglxtLight',
      disabledTransport,
      storage,
      session,
      '没有启用的数据源',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(disabledTransport.requests.isEmpty, 'disabled source no network');
    await storage.remove(_pluginId, 'source_jwglxt_enabled');

    final badTermTransport = _jwTransport(includePlan: false);
    await _expectFailure(
      plugin,
      'syncJwglxtLight',
      badTermTransport,
      storage,
      session,
      '当前学期不可用',
      initialVars: _hostContext(
        authState: 'signedIn',
        activeSemesterId: 'bad-id',
      ),
      contains: true,
    );
    _expect(badTermTransport.requests.isEmpty, 'bad semester no network');
    stdout.writeln(
      'OK lightSync and guards (format marker, empty lists, expiry, disabled)',
    );
  }

  // SMS login: keep the 0.1.33 session proof, split format vs auth failures.
  {
    final successTransport = _loginTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final broker = _broker(plugin, successTransport, storage, session);
    final out = await plugin.runFlow(
      'loginWithSms',
      broker: broker,
      prompts: (_) async => throw StateError('login flow must not prompt'),
      initialVars: {'phone': _phone, 'code': _code},
    );
    _expect(successTransport.requests.length == 3, 'login uses 3 requests');
    _expect(
      successTransport.requests[1].formBody?['username'] == _phone &&
          successTransport.requests[1].formBody?['dynamicCode'] == _code &&
          successTransport.requests[1].formBody?['lm'] == 'dynamicLogin',
      'SMS CAS form contract',
    );
    _expect(out['authenticated'] == '1', 'login authenticated');
    _expect(out['authPhoneMasked'] == _masked, 'login masked phone');
    _expect(
      out['afterLoginFullAction'] == 'fullSync' &&
          out['afterLoginWeeklyAction'] == 'lightSync',
      'post-login actions match sourceSync groups',
    );
    _expect(
      authPage.sourceSync.containsKey(out['afterLoginFullAction']) &&
          authPage.sourceSync.containsKey(out['afterLoginWeeklyAction']),
      'post-login actions enter sourceSync orchestration',
    );
    _expect(session.signedIn && session.masked == _masked, 'session activated');
    _expect(
      !jsonEncode(out).contains(_phone) && !jsonEncode(out).contains(_code),
      'login outputs avoid credentials',
    );
    _expect(
      !jsonEncode(broker.trace).contains(_phone) &&
          !jsonEncode(broker.trace).contains(_code),
      'login trace avoids credentials',
    );

    final formatSession = _FakeSessionBridge();
    final formatTransport = _loginTransport(menuBody: '{"data":[]}');
    await _expectFailure(
      plugin,
      'loginWithSms',
      formatTransport,
      storage,
      formatSession,
      '教务服务列表响应格式异常，无法确认登录状态，请稍后重试',
      initialVars: {'phone': _phone, 'code': _code},
    );
    _expect(
      !formatSession.signedIn && formatTransport.requests.length == 3,
      'menu format anomaly must not activate session or claim expired login',
    );

    final expiredLoginTransport = _loginTransport(
      menuBody: '<html><input name="login_slogin"></html>',
    );
    await _expectFailure(
      plugin,
      'loginWithSms',
      expiredLoginTransport,
      storage,
      _FakeSessionBridge(),
      '登录状态未建立，请检查手机号与动态码后重试',
      initialVars: {'phone': _phone, 'code': _code},
    );

    final wrongTransport = _loginTransport(wrongCode: true);
    await _expectFailure(
      plugin,
      'loginWithSms',
      wrongTransport,
      storage,
      _FakeSessionBridge(),
      '账号或动态码不正确',
      initialVars: {'phone': _phone, 'code': _code},
    );
    _expect(!_FakeSessionBridge().signedIn, 'wrong code no session');
    stdout.writeln(
      'OK loginWithSms (session proof, format anomaly split, credential boundary)',
    );
  }

  // D-32: pending persistent session verification via verifyExisting.
  {
    final transport = _jwTransport(includePlan: false);
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge()..markPending();
    final out = await _run(
      plugin,
      'restoreSession',
      transport,
      storage,
      session,
      initialVars: _hostContext(authState: 'reauthRequired'),
    );
    _expect(transport.requests.length == 1, 'restore performs one probe');
    _expect(
      out['authenticated'] == '1' &&
          out['authPhoneMasked'] == _masked &&
          out['authState'] == 'signedIn' &&
          out['needsReauth'] == false &&
          out['sessionRestorePending'] == false &&
          out['restoreSucceeded'] == '1',
      'restore emits verified signed-in state',
    );
    _expect(session.signedIn && !session.pending, 'pending session promoted');
    _expect(!jsonEncode(out).contains(_phone), 'restore output avoids phone');

    final expiredTransport = _jwTransport(
      sessionExpired: true,
      includePlan: false,
    );
    final expiredSession = _FakeSessionBridge()..markPending();
    await _expectFailure(
      plugin,
      'restoreSession',
      expiredTransport,
      storage,
      expiredSession,
      '会话已过期，请重新验证手机号',
      initialVars: _hostContext(authState: 'reauthRequired'),
    );
    _expect(expiredSession.pending, 'failed restore leaves host pending cleanup');

    final verifyFailSession = _FakeSessionBridge()
      ..markPending()
      ..verifySucceeds = false;
    await _expectFailure(
      plugin,
      'restoreSession',
      _jwTransport(includePlan: false),
      storage,
      verifyFailSession,
      '会话已过期或未处于待验证状态，请重新登录',
      initialVars: _hostContext(authState: 'reauthRequired'),
    );
    stdout.writeln(
      'OK restoreSession (verifyExisting promotes pending, failure path)',
    );
  }

  // AEXP: CAS warm-up, first page without pageNum, page 2+, table parsing.
  {
    final transport = _aexpTransport(pages: 2);
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final broker = _broker(plugin, transport, storage, session);
    final out = await plugin.runFlow(
      'syncAexpLight',
      broker: broker,
      prompts: (_) async => throw StateError('AEXP sync must not prompt'),
      maxRequests: 16,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(transport.requests.length == 5, 'AEXP two pages uses 5 requests');
    final timetableRequests = transport.requests.where(
      (request) => request.url.path.endsWith('/teachn/teachnAction/index.action'),
    );
    _expect(timetableRequests.length == 2, 'AEXP fetches two timetable pages');
    _expect(
      !timetableRequests.first.url.queryParameters.containsKey('page.pageNum'),
      'AEXP first page must not carry pageNum',
    );
    _expect(
      timetableRequests.elementAt(1).url.queryParameters['page.pageNum'] == '2',
      'AEXP second page must use pageNum=2',
    );
    _expect(
      timetableRequests.every(
        (request) =>
            request.url.queryParameters['currYearterm'] == '2026-2027-1',
      ),
      'AEXP every page carries currYearterm',
    );
    _expect(
      out['sourceId'] == 'aexp' &&
          out['writeback'] == true &&
          out['syncScope'] == 'weekly',
      'AEXP light source/scope/writeback',
    );
    final courses = out['courses'] as List;
    final sessions = out['sessions'] as List;
    _expect(courses.length == 2, 'AEXP two distinct courses parsed');
    _expect(sessions.length == 2, 'AEXP two valid sessions parsed');
    final firstSession = sessions.first as Map;
    _expect(
      firstSession['weekday'] == 3 &&
          firstSession['startSlot'] == 7 &&
          firstSession['endSlot'] == 8 &&
          firstSession['weeks'] == '3' &&
          firstSession['semesterId'] == '2026-2027-1' &&
          (firstSession['location'] as String).contains('实验楼101'),
      'AEXP time/location mapping',
    );
    _expect(
      sessions.every(
        (row) => (courses as List).any(
          (course) =>
              (course as Map)['id'] == (row as Map)['courseId'],
        ),
      ),
      'AEXP every session points to an emitted course',
    );
    _expect(
      out['syncCourses'] == out['courses'] &&
          out['syncSessions'] == out['sessions'],
      'AEXP preview aliases match standard keys',
    );
    final sourceId = DeclarativeImportMapper.effectiveSourceId(
      pluginId: _pluginId,
      outputs: out,
    );
    _expect(sourceId == '$_pluginId:aexp', 'AEXP scoped sourceId');
    final mapped = DeclarativeImportMapper.fromOutputs(
      out,
      sourceId: sourceId,
    );
    _expect(
      mapped.courses.length == 2 && mapped.sessions.length == 2,
      'AEXP outputs map to neutral FetchBundle',
    );
    _expect(
      !jsonEncode(broker.trace).contains('AEXP合成实验A') &&
          !jsonEncode(broker.trace).contains('currYearterm'),
      'AEXP trace avoids page bodies/URLs',
    );

    final fullTransport = _aexpTransport(
      semester: '2025-2026-2',
      pages: 1,
    );
    final fullOut = await _run(
      plugin,
      'syncAexpFull',
      fullTransport,
      storage,
      session,
      initialVars: _hostContext(
        authState: 'signedIn',
        activeSemesterId: '2025-2026-2',
      ),
    );
    _expect(
      fullTransport.requests.length == 4,
      'AEXP full single page uses 4 requests (within budget)',
    );
    _expect(
      fullOut['syncScope'] == 'full' &&
          fullOut['sourceId'] == 'aexp' &&
          (fullOut['syncSummary'] as String).contains('历史学期未覆盖'),
      'AEXP full scope and honest historical-term limitation',
    );
    _expect(
      (fullOut['sessions'] as List).every(
        (row) => (row as Map)['semesterId'] == '2025-2026-2',
      ),
      'AEXP cross-semester boundary stays isolated',
    );
    _expect(
      (fullOut['semesters'] as List).length == 1 &&
          ((fullOut['semesters'] as List).first as Map)['id'] ==
              '2025-2026-2',
      'AEXP full semester metadata',
    );

    final twelveTransport = _aexpTransport(pages: 12);
    final twelveOut = await _run(
      plugin,
      'syncAexpLight',
      twelveTransport,
      storage,
      session,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      twelveTransport.requests.length == 15 &&
          (twelveOut['sessions'] as List).length == 12,
      'AEXP 12-page flow stays at 15 requests (3 warm-up + 12 pages)',
    );
    stdout.writeln(
      'OK syncAexpLight/Full (pagination, tablelist, cross-semester, budget)',
    );
  }

  // AEXP: empty data, expired session, forbidden page and switch guard.
  {
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    final emptyTransport = _aexpTransport(stopMarker: true);
    await _expectFailure(
      plugin,
      'syncAexpLight',
      emptyTransport,
      storage,
      session,
      '未从实验教务系统识别出可写回的实验课程/时段数据',
      initialVars: _hostContext(authState: 'signedIn'),
      contains: true,
    );
    _expect(
      emptyTransport.requests.length == 4,
      'AEXP placeholder stops after first page and fails empty',
    );

    final timeoutTransport = _aexpTransport(timeout: true);
    await _expectFailure(
      plugin,
      'syncAexpLight',
      timeoutTransport,
      storage,
      session,
      '实验教务会话已失效，请重新验证手机号',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      timeoutTransport.requests.length == 4,
      'AEXP timeout stops after first page',
    );

    final forbiddenTransport = _aexpTransport(forbidden: true);
    await _expectFailure(
      plugin,
      'syncAexpLight',
      forbiddenTransport,
      storage,
      session,
      '实验教务初始化失败（越权访问），请稍后重试',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      forbiddenTransport.requests.length == 4,
      'AEXP forbidden stops after first page',
    );

    await storage.write(_pluginId, 'source_aexp_enabled', false);
    final disabledTransport = _aexpTransport();
    await _expectFailure(
      plugin,
      'syncAexpLight',
      disabledTransport,
      storage,
      session,
      '实验教务系统未启用',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(disabledTransport.requests.isEmpty, 'AEXP disabled no network');
    stdout.writeln(
      'OK AEXP guards (empty, timeout, forbidden, disabled)',
    );
  }

  // matrix: link discovery, bounded fetch, partial failure, table parsing.
  {
    final transport = _matrixTransport();
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    await storage.write(_pluginId, 'source_matrix_enabled', true);
    final broker = _broker(plugin, transport, storage, session);
    final out = await plugin.runFlow(
      'syncMatrixFull',
      broker: broker,
      prompts: (_) async => throw StateError('matrix sync must not prompt'),
      maxRequests: 16,
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(transport.requests.length == 4, 'matrix CAS + 3 discovered links');
    final fetchedEvents = transport.requests
        .skip(1)
        .map((request) => request.url.queryParameters['event'])
        .toList();
    _expect(
      fetchedEvents.join(',') ==
          'studentPortal:gradeQuery,studentPortal:examQuery,'
              'studentPortal:bufferQuery',
      'matrix links use relative/same-origin resolution and exclusions',
    );
    _expect(
      out['sourceId'] == 'matrix' &&
          out['writeback'] == true &&
          out['syncScope'] == 'full',
      'matrix source/scope/writeback',
    );
    final grades = out['grades'] as List;
    final exams = out['exams'] as List;
    _expect(grades.length == 2, 'matrix grade tables aggregated with all:true');
    final firstGrade = grades.first as Map;
    final secondGrade = grades.last as Map;
    _expect(
      firstGrade['courseName'] == '高等数学A' &&
          firstGrade['courseCode'] == 'MATH1001' &&
          firstGrade['credit'] == '4.0' &&
          firstGrade['scoreText'] == '92' &&
          firstGrade['gradePoint'] == '4.2' &&
          firstGrade['semesterId'] == '2026-2027-1',
      'matrix full grade columns mapped',
    );
    _expect(
      secondGrade['courseName'] == '通识选修' &&
          secondGrade['scoreText'] == '优秀' &&
          secondGrade['courseCode'] == '' &&
          secondGrade['gradePoint'] == null,
      'matrix optional columns tolerate absent headers',
    );
    _expect(exams.length == 2, 'matrix exam table parsed');
    final firstExam = exams.first as Map;
    _expect(
      firstExam['courseName'] == '高等数学A' &&
          firstExam['examDate'] == '2027-01-12' &&
          firstExam['startTime'] == '08:00' &&
          firstExam['endTime'] == '09:40' &&
          firstExam['location'] == '东1-101' &&
          firstExam['seatNo'] == '12',
      'matrix exam date/time/location mapped',
    );
    final sourceId = DeclarativeImportMapper.effectiveSourceId(
      pluginId: _pluginId,
      outputs: out,
    );
    _expect(sourceId == '$_pluginId:matrix', 'matrix scoped sourceId');
    final mapped = DeclarativeImportMapper.fromOutputs(
      out,
      sourceId: sourceId,
    );
    _expect(
      mapped.grades.length == 2 && mapped.exams.length == 2,
      'matrix outputs map to neutral FetchBundle',
    );
    _expect(
      !jsonEncode(broker.trace).contains('高等数学A') &&
          !jsonEncode(broker.trace).contains('gradeQuery'),
      'matrix trace avoids page bodies/URLs',
    );

    final emptyTransport = _matrixTransport(noLinks: true, emptyTables: true);
    await _expectFailure(
      plugin,
      'syncMatrixFull',
      emptyTransport,
      storage,
      session,
      '未从老教务系统中识别出可解析的数据表，可能该账号下本学期暂无数据',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      emptyTransport.requests.length == 1,
      'matrix no relevant links fails after portal only',
    );

    final emptyTablesTransport = _matrixTransport(emptyTables: true);
    await _expectFailure(
      plugin,
      'syncMatrixFull',
      emptyTablesTransport,
      storage,
      session,
      '未从老教务系统中识别出可解析的数据表，可能该账号下本学期暂无数据',
      initialVars: _hostContext(authState: 'signedIn'),
    );

    final expiredTransport = _matrixTransport(expired: true);
    await _expectFailure(
      plugin,
      'syncMatrixFull',
      expiredTransport,
      storage,
      session,
      '登录状态已失效，请重新验证手机号',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(
      expiredTransport.requests.length == 1,
      'matrix expired session stops before link fetch',
    );

    await storage.write(_pluginId, 'source_matrix_enabled', false);
    final disabledTransport = _matrixTransport();
    await _expectFailure(
      plugin,
      'syncMatrixFull',
      disabledTransport,
      storage,
      session,
      '老教务系统未启用',
      initialVars: _hostContext(authState: 'signedIn'),
    );
    _expect(disabledTransport.requests.isEmpty, 'matrix disabled no network');
    stdout.writeln(
      'OK syncMatrixFull (link discovery, partial failure, tables, guards)',
    );
  }

  // 0.1.37 per-source persisted and batch status isolation + progress/error alignment.
  {
    final noNet = _ScriptedTransport((_) async => throw StateError('no net'));
    final storage = MemoryPluginStorage();
    final session = _FakeSessionBridge();
    await storage.write(_pluginId, 'state_jwglxt', 'success');
    await storage.write(_pluginId, 'detail_jwglxt', '已写回：课程 +5');
    await storage.write(_pluginId, 'state_aexp', 'needsLogin');
    final mixed = await _run(plugin, 'refreshSources', noNet, storage, session, initialVars: _hostContext());
    _expect(mixed['jwglxtStatusLabel'] == '同步成功' && mixed['jwglxtStatusTone'] == 'success', 'jwglxt persisted success isolated');
    _expect(mixed['jwglxtStatusDetail'] == '已写回：课程 +5', 'jwglxt detail matches persisted success');
    _expect(mixed['aexpStatusLabel'] == '需要重新登录' && mixed['aexpStatusTone'] == 'warning', 'aexp persisted needsLogin isolated');
    _expect(mixed['matrixStatusLabel'] == '未同步' && mixed['matrixStatusTone'] == 'neutral', 'matrix untouched isolated');

    final failedBatch = await _run(plugin, 'refreshSources', noNet, storage, session, initialVars: {
      ..._hostContext(),
      'sourceSyncResults': [
        {'sourceId': 'jwglxt', 'ok': false, 'needsLogin': false, 'offline': false, 'summary': 'HTTP 500 响应解析失败'},
      ],
    });
    _expect(failedBatch['jwglxtStatusLabel'] == '同步失败' && failedBatch['jwglxtStatusTone'] == 'danger', 'jwglxt batch failure label');
    _expect(failedBatch['jwglxtStatusDetail'] == 'HTTP 500 响应解析失败', 'jwglxt detail matches current batch error, no mismatch with old success summary');
    _expect(failedBatch['aexpStatusLabel'] == '需要重新登录', 'aexp unaffected by jwglxt batch failure');

    final detailRows = failedBatch['sourceDetailRows'] as List;
    _expect(detailRows.length == 3, 'sourceDetailRows always has 3 rows');
    _expect((detailRows[0] as Map)['sourceId'] == 'jwglxt' && (detailRows[0] as Map)['statusLabel'] == '同步失败' && (detailRows[0] as Map)['summary'] == 'HTTP 500 响应解析失败', 'detail row 0 aligned with card 0');
    _expect((detailRows[1] as Map)['sourceId'] == 'aexp' && (detailRows[1] as Map)['statusLabel'] == '需要重新登录', 'detail row 1 aligned with card 1');
    _expect((detailRows[2] as Map)['sourceId'] == 'matrix' && (detailRows[2] as Map)['statusLabel'] == '未同步', 'detail row 2 aligned with card 2');

    await storage.write(_pluginId, 'state_matrix', 'success');
    await _run(plugin, 'syncJwglxtLight', _jwTransport(), storage, session, initialVars: _hostContext(authState: 'signedIn'));
    _expect(await storage.read(_pluginId, 'state_jwglxt') == 'success', 'jwglxt success persisted');
    _expect(await storage.read(_pluginId, 'progress_jwglxt') == '1', 'jwglxt progress persisted 1 on success');
    _expect(await storage.read(_pluginId, 'state_matrix') == 'success', 'matrix persisted state untouched by jwglxt sync');

    try {
      await _run(plugin, 'syncJwglxtLight', _jwTransport(sessionExpired: true), storage, session, initialVars: _hostContext(authState: 'signedIn'));
      throw StateError('expected expired session failure');
    } on PluginFailure catch (e) {
      _expect(e.message.contains('登录状态已失效'), 'expired session message');
    }
    _expect(await storage.read(_pluginId, 'state_jwglxt') == 'needsLogin', 'expired session persisted needsLogin for jwglxt');
    final errDetail = (await storage.read(_pluginId, 'detail_jwglxt'))?.toString() ?? '';
    _expect(errDetail.contains('登录状态已失效'), 'expired session persists failure detail for structured error block');
    _expect(await storage.read(_pluginId, 'state_matrix') == 'success', 'matrix success preserved when jwglxt expires');
    stdout.writeln('OK 0.1.37 per-source state/progress/error alignment and isolation');
  }
}
