/// 扩展工具插件：将既有规则助手与日历 MCP 的设置入口迁为宿主贡献。
///
/// 目前只迁移入口贡献；页面内部状态与业务实现仍在宿主，停用仅撤入口。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/ai_settings_page.dart';
import '../../mcp/mcp_host.dart';
import '../../ui/mcp_page.dart';
import '../../ui/state/app_state.dart';
import '../../ui/widgets/settings_kit.dart';
import '../plugin_kernel.dart';
import '../ui_contracts.dart';

const String aiToolsPluginId = 'assistantTools.ai';
const String mcpToolsPluginId = 'assistantTools.mcp';

void installAssistantToolsPlugin(PluginInstaller i) {
  switch (i.pluginId) {
    case aiToolsPluginId:
      _installAiTools(i);
    case mcpToolsPluginId:
      _installMcpTools(i);
  }
}

void _installAiTools(PluginInstaller i) {
  i.contribute(
    Slots.settingsEntry,
    SettingsEntryContribution(
      id: aiToolsPluginId,
      section: 'assistantTools',
      order: 10,
      builder: (context) {
        final state = context.read<AppState>();
        return SettingsTile(
          icon: Icons.auto_awesome_rounded,
          title: 'AI 工具',
          subtitle: state.showAiOrb ? '规则解析 · 悬浮球已开' : '规则解析 · 悬浮球已关',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()),
          ),
        );
      },
    ),
  );
}

void _installMcpTools(PluginInstaller i) {
  i.contribute(
    Slots.settingsEntry,
    SettingsEntryContribution(
      id: mcpToolsPluginId,
      section: 'assistantTools',
      order: 20,
      builder: (context) => SettingsTile(
        icon: Icons.hub_outlined,
        title: 'MCP 服务',
        subtitle: McpHost.instance.isRunning
            ? '运行中 · 外部 AI 可读写日程'
            : '把日程能力外接给其他 AI 应用',
        onTap: () => showMcpPage(context),
      ),
    ),
  );
}
