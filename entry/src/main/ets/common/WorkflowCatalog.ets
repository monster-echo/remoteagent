import { LogLevel, RiskLevel, WorkflowStepBlueprint, WorkflowTemplate } from './Types';

function step(title: string, tool: string, risk: RiskLevel, plannedMs: number, doneMetric: string,
  logText: string, logLevel: LogLevel, targets: string[], commandText: string): WorkflowStepBlueprint {
  const s: WorkflowStepBlueprint = {
    title: title,
    toolName: tool,
    riskLevel: risk,
    plannedMs: plannedMs,
    doneMetric: doneMetric,
    logText: logText,
    logLevel: logLevel,
    targets: targets,
    commandText: commandText
  };
  return s;
}

function empty(): string[] {
  return [];
}

/**
 * 内置 8 条高频工作流。
 *
 * 步骤时长刻意保持 0.6–1.5s：这是端侧演示引擎的节奏，真实守护进程会按 Planner 结果回填
 * plannedMs；UI 只读模型的 durationMs，不感知来源。
 */
export const WORKFLOW_CATALOG: WorkflowTemplate[] = [
  {
    id: 'clean',
    title: '清理下载目录',
    subtitle: '归档分类 + 旧安装包移入回收站',
    scope: '目录读写',
    riskLevel: 'L3_HIGH',
    highRisk: true,
    promptHint: '清理下载目录，按类型归档，并把 7 天前的安装包移入回收站',
    commandPreview: 'trash ~/Downloads/Xcode_16_beta.dmg\n' +
      'trash ~/Downloads/node-v20.11.pkg\n' +
      '# 共 12 项旧安装包 · 预计释放 1.84 GB',
    artifactFileName: 'summary_1128.md',
    artifactMime: 'text/markdown',
    screenshot: false,
    steps: [
      step('扫描 ~/Downloads', 'filesystem.scan', 'L1_LOW', 900, '86 项',
        '扫描 ~/Downloads：86 项 / 3.12 GB', 'info', empty(), ''),
      step('按类型归档文件', 'filesystem.move', 'L2_MEDIUM', 1200, '64 项',
        '归档 64 个文件 → Docs/ Media/ Archives/', 'ok', empty(),
        'mkdir -p ~/Downloads/Docs ~/Downloads/Media ~/Downloads/Archives && mv ~/Downloads/*.{pdf,md} ~/Downloads/Docs/'),
      step('移除 12 个旧安装包', 'filesystem.trash', 'L3_HIGH', 900, '1.84 GB',
        '高危操作挂起：等待手机端一次性审批凭证', 'warn',
        ['~/Downloads/Xcode_16_beta.dmg', '~/Downloads/node-v20.11.pkg', '~/Downloads/Figma-124.3.dmg',
          '~/Downloads/Chrome_131.pkg', '~/Downloads/Postman_11.pkg', '~/Downloads/ollama-darwin.zip',
          '~/Downloads/wechat_devtools.dmg', '~/Downloads/pnpm-9.12.pkg', '~/Downloads/vscode-insiders.dmg',
          '~/Downloads/Docker_4.34.dmg', '~/Downloads/termius-9.8.dmg', '~/Downloads/Arc_1.2.dmg'],
        'trash ~/Downloads/*.dmg ~/Downloads/*.pkg ~/Downloads/*.zip --older-than 7d'),
      step('生成清理报告', 'docs.summary', 'L1_LOW', 700, '已生成',
        '回传清理报告 summary_1128.md', 'ok', empty(), '')
    ]
  },
  {
    id: 'mail',
    title: '汇总未读邮件',
    subtitle: '只读提取紧急待办，不发送、不标记',
    scope: '邮件只读',
    riskLevel: 'L1_LOW',
    highRisk: false,
    promptHint: '汇总今日未读邮件中的紧急事项，生成工作简报',
    commandPreview: 'mail.search --unread --today\n' +
      'mail.extract --priority urgent\n' +
      '# 只读连接 · 不写入邮箱状态',
    artifactFileName: 'mail_digest_1128.md',
    artifactMime: 'text/markdown',
    screenshot: false,
    steps: [
      step('连接 Mail IMAP', 'mcp.mail', 'L1_LOW', 800, '只读',
        'Mail IMAP 只读连接建立，最小权限 OAuth', 'info', empty(), ''),
      step('提取紧急待办', 'mcp.mail', 'L1_LOW', 1000, '14 封',
        '提取 14 封未读邮件中的 6 条紧急待办', 'ok', empty(), ''),
      step('生成今日简报', 'docs.summary', 'L1_LOW', 700, '已生成',
        '生成今日工作简报 mail_digest_1128.md', 'ok', empty(), '')
    ]
  },
  {
    id: 'build',
    title: '执行构建巡检',
    subtitle: '白名单脚本 + 单测 + 构建快照',
    scope: '终端白名单',
    riskLevel: 'L2_MEDIUM',
    highRisk: false,
    promptHint: '执行构建巡检，跑完单测并把构建结果快照回传',
    commandPreview: '$ ./scripts/ci-check.sh\n' +
      '$ pnpm build && pnpm test\n' +
      '# 仅允许 ~/Work 目录内白名单脚本',
    artifactFileName: 'build_report_1128.txt',
    artifactMime: 'text/plain',
    screenshot: true,
    steps: [
      step('校验白名单脚本', 'shell.whitelist', 'L2_MEDIUM', 800, 'OK',
        '白名单校验通过：scripts/ci-check.sh', 'ok', empty(),
        'cd ~/Work/remote-agent && ./scripts/ci-check.sh --dry-run'),
      step('执行构建与单测', 'shell.whitelist', 'L2_MEDIUM', 1400, '42 passed',
        '构建完成：128 modules transformed in 2.4s，42 项单测通过', 'ok', empty(),
        'pnpm build && pnpm test -- --runInBand'),
      step('回传构建快照', 'screen.capture', 'L1_LOW', 700, '已回传',
        '构建终端单帧快照已加密回传', 'ok', empty(), '')
    ]
  },
  {
    id: 'snapshot',
    title: '桌面静态快照',
    subtitle: '按需单帧，不做像素级串流',
    scope: '屏幕只读',
    riskLevel: 'L1_LOW',
    highRisk: false,
    promptHint: '帮我截一张当前电脑桌面的照片，确认环境状态',
    commandPreview: 'screen.capture --single-frame --e2ee\n' +
      '# 仅当前前台窗口 · WebP 加密回传',
    artifactFileName: 'desktop_snap_0941.png',
    artifactMime: 'image/png',
    screenshot: true,
    steps: [
      step('锁定前台窗口', 'screen.capture', 'L1_LOW', 600, 'Finder',
        '前台窗口：Finder — ~/Downloads', 'info', empty(), ''),
      step('单帧加密截屏', 'screen.capture', 'L1_LOW', 900, '2560×1440',
        '单帧截图完成：2560×1440 · WebP 加密', 'ok', empty(), ''),
      step('回传快照', 'docs.summary', 'L1_LOW', 500, '已回传',
        '快照经 E2EE 回传至手机端', 'ok', empty(), '')
    ]
  },
  {
    id: 'weekly',
    title: '归档本周周报',
    subtitle: '汇聚任务日志，按周归档并提醒',
    scope: '周报归档',
    riskLevel: 'L2_MEDIUM',
    highRisk: false,
    promptHint: '把本周任务日志汇总成周报，归档到周报目录并提醒我审阅',
    commandPreview: 'logs.aggregate --range this-week\n' +
      'docs.write ~/Work/Weekly/report_1124.md\n' +
      '# 定时内核上线后可配置为每周五 18:00 自动执行',
    artifactFileName: 'weekly_report_1124.md',
    artifactMime: 'text/markdown',
    screenshot: false,
    steps: [
      step('汇聚本周任务日志', 'filesystem.read', 'L1_LOW', 900, '5 天',
        '读取过去 5 天审计日志与任务摘要', 'info', empty(), ''),
      step('生成周报归档', 'filesystem.write', 'L2_MEDIUM', 1200, '已归档',
        '写入 ~/Work/Weekly/report_1124.md', 'ok', empty(),
        'mkdir -p ~/Work/Weekly && cp /tmp/report_1124.md ~/Work/Weekly/'),
      step('推送审阅提醒', 'notification.push', 'L1_LOW', 600, '已通知',
        '已推送审阅提醒', 'ok', empty(), '')
    ]
  },
  {
    id: 'image',
    title: '批量压缩图片',
    subtitle: '批量转 WebP，保留原图可回滚',
    scope: '目录读写',
    riskLevel: 'L2_MEDIUM',
    highRisk: false,
    promptHint: '把素材目录里的图片批量压缩成 WebP，生成前后对比清单',
    commandPreview: 'img.scan ~/Downloads/Media\n' +
      'img.compress --format webp --quality 82 --keep-origin\n' +
      '# 原图保留在 Archives/Origin',
    artifactFileName: 'image_compress_report.md',
    artifactMime: 'text/markdown',
    screenshot: false,
    steps: [
      step('扫描图片目录', 'filesystem.scan', 'L1_LOW', 800, '128 张',
        '扫描 128 张图片，总计 842 MB', 'info', empty(), ''),
      step('批量压缩转 WebP', 'filesystem.write', 'L2_MEDIUM', 1400, '节省 62%',
        '压缩完成：842 MB → 320 MB，节省 62%', 'ok', empty(),
        'img.compress ~/Downloads/Media --format webp --quality 82 --keep-origin'),
      step('生成对比清单', 'docs.summary', 'L1_LOW', 600, '已生成',
        '生成图片压缩对比清单', 'ok', empty(), '')
    ]
  },
  {
    id: 'quote',
    title: '检索客户报价单',
    subtitle: '本地文档只读，提取关键条款',
    scope: '文档只读',
    riskLevel: 'L1_LOW',
    highRisk: false,
    promptHint: '在项目目录里找出某客户去年报价单，提取付款与交付关键条款',
    commandPreview: 'files.search --query "客户报价单" --year 2025\n' +
      'docs.extract --clause payment,delivery\n' +
      '# 只读命中 3 份文档',
    artifactFileName: 'quote_summary.md',
    artifactMime: 'text/markdown',
    screenshot: false,
    steps: [
      step('检索客户报价单', 'filesystem.search', 'L1_LOW', 1100, '3 份命中',
        '在 ~/Work/Clients 中命中 3 份 2025 年报价单', 'info', empty(), ''),
      step('提取关键条款', 'docs.extract', 'L1_LOW', 1200, '9 条',
        '提取付款 / 交付 / 违约条款共 9 条', 'ok', empty(), ''),
      step('生成摘要报告', 'docs.summary', 'L1_LOW', 700, '已生成',
        '生成报价条款摘要 quote_summary.md', 'ok', empty(), '')
    ]
  },
  {
    id: 'convert',
    title: '批量文档转换',
    subtitle: 'Word / Markdown 批量转 PDF',
    scope: '目录读写',
    riskLevel: 'L2_MEDIUM',
    highRisk: false,
    promptHint: '把交付目录里的 Word 与 Markdown 文档批量转换成 PDF，放到 out 目录',
    commandPreview: 'docs.convert ~/Work/Deliver --to pdf --out ~/Work/Deliver/out\n' +
      '# 24 份文档 · 不覆盖同名文件',
    artifactFileName: 'convert_report.md',
    artifactMime: 'text/markdown',
    screenshot: false,
    steps: [
      step('扫描待转换文档', 'filesystem.scan', 'L1_LOW', 700, '24 份',
        '扫描 24 份 Word / Markdown 文档', 'info', empty(), ''),
      step('批量转 PDF', 'docs.convert', 'L2_MEDIUM', 1500, '24 份',
        '转换完成 24 份，输出至 Deliver/out', 'ok', empty(),
        'docs.convert ~/Work/Deliver --to pdf --out ~/Work/Deliver/out'),
      step('校验输出目录', 'filesystem.scan', 'L1_LOW', 600, '0 异常',
        '输出目录校验通过，0 个异常文件', 'ok', empty(), '')
    ]
  }
];

export function findWorkflow(id: string): WorkflowTemplate | null {
  for (let i = 0; i < WORKFLOW_CATALOG.length; i++) {
    if (WORKFLOW_CATALOG[i].id === id) return WORKFLOW_CATALOG[i];
  }
  return null;
}

/** 从自然语言里猜工作流；猜不到就按自定义任务生成通用三步计划。 */
export function inferWorkflowId(prompt: string): string {
  const text = prompt.toLowerCase();
  if (text.includes('清理') || text.includes('下载') || text.includes('trash') || text.includes('删除')) return 'clean';
  if (text.includes('邮件') || text.includes('mail') || text.includes('未读')) return 'mail';
  if (text.includes('构建') || text.includes('build') || text.includes('巡检') || text.includes('测试')) return 'build';
  if (text.includes('截图') || text.includes('快照') || text.includes('截屏')) return 'snapshot';
  if (text.includes('周报') || text.includes('归档本周')) return 'weekly';
  if (text.includes('图片') || text.includes('压缩') || text.includes('webp')) return 'image';
  if (text.includes('报价') || text.includes('条款') || text.includes('检索')) return 'quote';
  if (text.includes('转换') || text.includes('pdf') || text.includes('格式')) return 'convert';
  return 'custom';
}

export function customHighRisk(prompt: string): boolean {
  const text = prompt.toLowerCase();
  return text.includes('删除') || text.includes('清理') || text.includes('rm ') ||
    text.includes('trash') || text.includes('git push') || text.includes('发送邮件') ||
    text.includes('外发') || text.includes('sudo');
}

/** 自定义任务的通用计划；命中高危关键词时追加一个必须审批的 L3 步骤。 */
export function buildCustomSteps(prompt: string): WorkflowStepBlueprint[] {
  const steps: WorkflowStepBlueprint[] = [];
  steps.push(step('解析指令并裁剪上下文', 'planner.context', 'L1_LOW', 700, 'E2EE',
    '已结合授权目录摘要生成执行计划', 'info', empty(), ''));
  steps.push(step('沙箱受限执行', 'sandbox.exec', 'L1_LOW', 1100, '受控',
    '在授权目录沙箱内执行，未越权访问', 'ok', empty(), ''));
  if (customHighRisk(prompt)) {
    steps.push(step('高危操作二次确认', 'filesystem.trash', 'L3_HIGH', 900, '已确认',
      '命中高危规则，已挂起等待手机端审批', 'warn',
      ['授权目录内受影响的文件或命令'], prompt));
  }
  steps.push(step('回传执行摘要', 'docs.summary', 'L1_LOW', 700, '已回传',
    '执行摘要与产物已加密回传', 'ok', empty(), ''));
  return steps;
}
