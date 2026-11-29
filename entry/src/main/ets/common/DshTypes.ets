/** DSH (DeepSeek Harness) domain objects exposed by the PC bridge. */

@ObservedV2
export class DshWorkspace {
  @Trace workspaceId: string = '';
  @Trace requestedSessionId: string = '';
  @Trace title: string = '';
  @Trace path: string = '';
  @Trace sessionCount: number = 0;
  @Trace status: string = 'ok';
}

@ObservedV2
export class DshSession {
  @Trace sessionId: string = '';
  @Trace workspaceId: string = '';
  @Trace requestedSessionId: string = '';
  @Trace title: string = '';
  @Trace prompt: string = '';
  @Trace status: string = 'unknown';
  @Trace createdAt: number = 0;
  @Trace updatedAt: number = 0;
  @Trace stepCount: number = 0;
  @Trace lastText: string = '';
  @Trace errorText: string = '';
  @Trace cwd: string = '';

  isLive(): boolean {
    return this.status === 'running' || this.status === 'awaiting_approval';
  }

  statusLabel(): string {
    if (this.status === 'running') return '执行中';
    if (this.status === 'awaiting_approval') return '待审批';
    if (this.status === 'completed') return '已完成';
    if (this.status === 'stopped') return '已中断';
    if (this.status === 'failed') return '失败';
    return '未知';
  }
}

@ObservedV2
export class DshAutomation {
  @Trace automationId: string = '';
  @Trace title: string = '';
  @Trace prompt: string = '';
  @Trace active: boolean = true;
  @Trace nextAt: number = 0;
  @Trace schedule: string = '';
  @Trace target: string = '';
}

export interface DshBridgeState {
  relayOnline: boolean;
  controllerOnline: boolean;
  latency: number;
  deviceName: string;
  dshVersion: string;
  pluginVersion: string;
}
