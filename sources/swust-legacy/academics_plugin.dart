/// 学业大插件：当前贡献成绩/考试分段页与动态标题。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/grades_page.dart';
import '../../ui/state/app_state.dart';
import '../plugin_kernel.dart';
import '../ui_contracts.dart';

const String academicsPluginId = 'academics';
const String academicsTabId = 'academics';

void installAcademicsPlugin(PluginInstaller i) {
  i.contribute(
    Slots.navTab,
    NavTabContribution(
      id: academicsTabId,
      label: '成绩',
      icon: Icons.insights_outlined,
      activeIcon: Icons.insights_rounded,
      order: 20,
      builder: (_) => const GradesPage(),
      headerBuilder: (context) {
        final segment = context.select<AppState, int>(
          (state) => state.browsing.segment,
        );
        return Text(segment == 1 ? '考试' : '成绩');
      },
    ),
  );
}
