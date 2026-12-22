/// 综合页大插件：拥有综合入口页面贡献。
library;

import 'package:flutter/material.dart';

import '../../ui/campus_hub_page.dart';
import '../plugin_kernel.dart';
import '../ui_contracts.dart';

const String hubPluginId = 'hub';
const String hubTabId = 'hub';

void installHubPlugin(PluginInstaller i) {
  i.contribute(
    Slots.navTab,
    NavTabContribution(
      id: hubTabId,
      label: '综合',
      icon: Icons.apps_outlined,
      activeIcon: Icons.apps_rounded,
      order: 30,
      builder: (_) => const CampusHubPage(),
    ),
  );
}
