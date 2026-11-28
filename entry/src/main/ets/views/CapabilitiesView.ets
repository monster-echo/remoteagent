import { promptAction } from '@kit.ArkUI';
import { BreakpointType } from '../common/Constants';
import { Layout } from '../common/Layout';
import { McpTool, WorkflowTemplate } from '../common/Types';
import { WORKFLOW_CATALOG } from '../common/WorkflowCatalog';
import { AppStore } from '../services/AppStore';
import {
  Chevron,
  GroupCard,
  ListRow,
  RiskPill,
  SectionHeader,
  SegmentedControl,
  StatusDot
} from '../components/CommonUi';
import { TabHeader } from '../components/NavHeader';

/** Tab 2「能力」：内置工作流 + MCP 权限沙箱，两段式原生列表。 */
@ComponentV2
export struct CapabilitiesView {
  @Param breakpoint: BreakpointType = 'sm';
  @Param onRunWorkflow: (templateId: string) => void = (_templateId: string) => {};
  @Param onOpenMcp: (toolId: string) => void = (_toolId: string) => {};
  @Param onOpenE2ee: () => void = () => {};
  @Param onRequirePro: () => void = () => {};
  @Local store: AppStore = AppStore.getInstance();
  @Local segment: number = 0;
  @Local query: string = '';

  private workflows(): WorkflowTemplate[] {
    const q = this.query.trim().toLowerCase();
    if (q.length === 0) return WORKFLOW_CATALOG;
    const out: WorkflowTemplate[] = [];
    for (let i = 0; i < WORKFLOW_CATALOG.length; i++) {
      const w = WORKFLOW_CATALOG[i];
      if (w.title.toLowerCase().includes(q) || w.scope.toLowerCase().includes(q) ||
        w.subtitle.toLowerCase().includes(q)) {
        out.push(w);
      }
    }
    return out;
  }

  private mcpTools(): McpTool[] {
    const q = this.query.trim().toLowerCase();
    if (q.length === 0) return this.store.mcpTools;
    const out: McpTool[] = [];
    for (let i = 0; i < this.store.mcpTools.length; i++) {
      const tool = this.store.mcpTools[i];
      if (tool.name.toLowerCase().includes(q) || tool.detail.toLowerCase().includes(q) ||
        tool.permission.toLowerCase().includes(q)) {
        out.push(tool);
      }
    }
    return out;
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 1600 });
    } catch (_e) {
      // best-effort
    }
  }

  @Builder
  workflowRow(workflow: WorkflowTemplate, last: boolean) {
    Column() {
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(workflow.title)
              .fontSize(15)
              .fontColor($r('app.color.text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (workflow.highRisk) {
              RiskPill({ level: 'L3_HIGH', text: '含审批' })
            }
          }
          Text(workflow.subtitle)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(workflow.scope)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
        Chevron()
      }
      .width('100%')
      .constraintSize({ minHeight: 58 })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .onClick(() => this.onRunWorkflow(workflow.id))

      if (!last) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))
          .margin({ left: 16 })
      }
    }
    .width('100%')
  }

  @Builder
  automationRows() {
    ListRow({
      title: '定时任务',
      subtitle: '每天 18:00 自动汇总工作日志（随守护进程开放）',
      value: '即将开放',
      onTap: () => this.onRequirePro()
    })
    ListRow({
      title: '模板市场',
      subtitle: '导入其他职场人的安全审核工作流',
      value: '即将上线',
      showChevron: false,
      last: true,
      onTap: () => this.toast('模板市场将在 V1.1 开放')
    })
  }

  build() {
    Column() {
      Column() {
        TabHeader({
          title: '能力',
          encrypting: false,
          onLock: () => this.onOpenE2ee()
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: Layout.contentMax(this.breakpoint) })

      Column() {
        Row({ space: 8 }) {
          Image($r('app.media.ic_search'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
          TextInput({ text: this.query, placeholder: '搜索工作流或 MCP 能力' })
            .layoutWeight(1)
            .height(34)
            .padding(0)
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
            .placeholderColor($r('app.color.text_muted'))
            .placeholderFont({ size: 14 })
            .backgroundColor(Color.Transparent)
            .onChange((value: string) => {
              this.query = value;
            })
          if (this.query.length > 0) {
            Image($r('app.media.ic_close'))
              .width(14)
              .height(14)
              .fillColor($r('app.color.text_muted'))
              .accessibilityText('清除搜索')
              .onClick(() => {
                this.query = '';
              })
          }
        }
        .width('100%')
        .height(36)
        .padding({ left: 12, right: 12 })
        .borderRadius(18)
        .backgroundColor($r('app.color.fill_subtle'))

        SegmentedControl({
          options: ['常用工作流', 'MCP 权限沙箱'],
          selected: this.segment,
          onSelect: (index: number) => {
            this.segment = index;
          }
        })
          .margin({ top: 10 })
      }
      .width('100%')
      .constraintSize({ maxWidth: Layout.listMax(this.breakpoint) })
      .padding({ left: Layout.gutter(this.breakpoint), right: Layout.gutter(this.breakpoint) })

      Scroll() {
        Column({ space: 12 }) {
          if (this.segment === 0) {
            Row() {
              Text('内置工作流')
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
              Blank()
              Text(`${this.workflows().length} 项`)
                .fontSize(12)
                .fontColor($r('app.color.text_muted'))
            }
            .width('100%')
            .padding({ top: 6, bottom: 2 })

            if (this.workflows().length > 0) {
              Column() {
                ForEach(this.workflows(), (workflow: WorkflowTemplate, index: number) => {
                  this.workflowRow(workflow, index === this.workflows().length - 1)
                }, (workflow: WorkflowTemplate) => workflow.id)
              }
              .width('100%')
              .borderRadius(16)
              .backgroundColor($r('app.color.bg_surface'))
              .border({ width: 0.5, color: $r('app.color.border_subtle') })
              .clip(true)
            } else {
              Column({ space: 4 }) {
                Text('无匹配工作流')
                  .fontSize(14)
                  .fontColor($r('app.color.text_secondary'))
                Text('试试「清理」「邮件」「构建」')
                  .fontSize(11)
                  .fontColor($r('app.color.text_muted'))
              }
              .width('100%')
              .padding(24)
            }

            SectionHeader({ title: '自动化与扩展', inset: 0 })
            GroupCard() {
              this.automationRows()
            }

            Row({ space: 6 }) {
              Image($r('app.media.ic_shield'))
                .width(13)
                .height(13)
                .fillColor($r('app.color.text_muted'))
              Text('所有工作流共用同一套目录白名单与 L1/L2/L3 风险分级')
                .fontSize(10)
                .fontColor($r('app.color.text_muted'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 2, top: 2 })
          } else {
            Row() {
              Text('电脑端 MCP 服务')
                .fontSize(13)
                .fontColor($r('app.color.text_secondary'))
              Blank()
              Text(`${this.store.mcpTools.length} 个 · 最小权限`)
                .fontSize(12)
                .fontColor($r('app.color.text_muted'))
            }
            .width('100%')
            .padding({ top: 6, bottom: 2 })

            Column() {
              ForEach(this.mcpTools(), (tool: McpTool, index: number) => {
                Column() {
                  Row({ space: 10 }) {
                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        StatusDot({ tone: tool.enabled ? 'online' : 'muted' })
                        Text(tool.name)
                          .fontSize(15)
                          .fontColor($r('app.color.text_primary'))
                      }
                      Text(`${tool.detail} · ${tool.permission}`)
                        .fontSize(11)
                        .fontColor($r('app.color.text_secondary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Button({ type: ButtonType.Circle }) {
                      Image($r('app.media.ic_info'))
                        .width(15)
                        .height(15)
                        .fillColor($r('app.color.text_muted'))
                    }
                    .width(32)
                    .height(32)
                    .backgroundColor(Color.Transparent)
                    .accessibilityText('查看 MCP 权限详情')
                    .onClick(() => this.onOpenMcp(tool.id))

                    Toggle({ type: ToggleType.Switch, isOn: tool.enabled })
                      .selectedColor($r('app.color.action_primary_bg'))
                      .onChange((value: boolean) => {
                        this.store.setMcpEnabled(tool.id, value);
                        this.toast(`${tool.name} ${value ? '已启用' : '已停用'}`);
                      })
                  }
                  .width('100%')
                  .constraintSize({ minHeight: 56 })
                  .padding({ left: 16, right: 14, top: 8, bottom: 8 })

                  if (index < this.mcpTools().length - 1) {
                    Row()
                      .width('100%')
                      .height(0.5)
                      .backgroundColor($r('app.color.divider'))
                      .margin({ left: 16 })
                  }
                }
                .width('100%')
              }, (tool: McpTool) => tool.id)

              if (this.mcpTools().length === 0) {
                Column({ space: 4 }) {
                  Text('无匹配 MCP 服务')
                    .fontSize(14)
                    .fontColor($r('app.color.text_secondary'))
                  Text('试试搜索 Filesystem / Mail / Git')
                    .fontSize(11)
                    .fontColor($r('app.color.text_muted'))
                }
                .width('100%')
                .padding(24)
              }
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor($r('app.color.bg_surface'))
            .border({ width: 0.5, color: $r('app.color.border_subtle') })
            .clip(true)

            Row({ space: 6 }) {
              Image($r('app.media.ic_terminal'))
                .width(13)
                .height(13)
                .fillColor($r('app.color.text_muted'))
              Text('MCP 开关实时同步到电脑端守护进程；外部 Server 需在电脑端本地配置')
                .fontSize(10)
                .fontColor($r('app.color.text_muted'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 2, top: 2 })
          }

          Row().height(12)
        }
        .width('100%')
        .constraintSize({ maxWidth: Layout.listMax(this.breakpoint) })
        .padding({ left: Layout.gutter(this.breakpoint), right: Layout.gutter(this.breakpoint) })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: Layout.listMax(this.breakpoint) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }
}
