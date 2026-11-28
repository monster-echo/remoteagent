import { relationalStore, preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import {
  AppSettings,
  AppSettingsSnapshot,
  AuditCategory,
  AuditRecord,
  AuditSnapshot,
  DeviceSnapshot,
  McpSnapshot,
  McpTool,
  PairedDevice,
  RemoteTask,
  RiskLevel,
  TaskSnapshot
} from '../common/Types';

const TAG = 'RemoteDatabase';

/**
 * 本地持久化：
 * - RDB 存设备证书、任务历史、审计哈希链（S1 安全等级，卸载即清）；
 * - Preferences 只存非敏感设置与 MCP 开关。
 * - 业务载荷不落盘明文以外的内容；BYOK Key 在写入前已经过 CryptoVault（HUKS）加密。
 */
export class RemoteDatabase {
  private rdb: relationalStore.RdbStore | null = null;
  private prefs: preferences.Preferences | null = null;

  async init(context: common.Context): Promise<void> {
    if (!this.prefs) {
      this.prefs = await preferences.getPreferences(context, AppConstants.PREFS_NAME);
    }
    if (!this.rdb) {
      const config: relationalStore.StoreConfig = {
        name: AppConstants.DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S1
      };
      this.rdb = await relationalStore.getRdbStore(context, config);
      await this.createTables();
    }
  }

  private async createTables(): Promise<void> {
    if (!this.rdb) return;
    await this.rdb.executeSql(`
      CREATE TABLE IF NOT EXISTS ra_devices (
        device_id TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        paired_at INTEGER NOT NULL
      )
    `);
    await this.rdb.executeSql(`
      CREATE TABLE IF NOT EXISTS ra_tasks (
        task_id TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    `);
    await this.rdb.executeSql(`
      CREATE TABLE IF NOT EXISTS ra_audits (
        id TEXT PRIMARY KEY,
        ts INTEGER NOT NULL,
        category TEXT NOT NULL,
        title TEXT NOT NULL,
        detail TEXT NOT NULL,
        risk TEXT NOT NULL,
        device_name TEXT NOT NULL,
        hash TEXT NOT NULL,
        prev_hash TEXT NOT NULL
      )
    `);
    // 审计日志默认保留 30 天；任务记录保留 90 天，均可在设置中提前清空
    try {
      await this.rdb.executeSql('DELETE FROM ra_audits WHERE ts < ?', [Date.now() - 30 * 24 * 3600 * 1000]);
      await this.rdb.executeSql('DELETE FROM ra_tasks WHERE updated_at < ?', [Date.now() - 90 * 24 * 3600 * 1000]);
    } catch (_e) {
      // 首次建表或清理失败不影响使用
    }
  }

  // ---------------- settings ----------------

  async loadSettings(): Promise<AppSettings> {
    const defaults = new AppSettings();
    if (!this.prefs) return defaults;
    try {
      const raw = await this.prefs.get(AppConstants.SETTINGS_KEY, '') as string;
      if (!raw) return defaults;
      return AppSettings.fromSnapshot(JSON.parse(raw) as AppSettingsSnapshot);
    } catch (e) {
      hilog.warn(0x0001, TAG, 'load settings failed: %{public}s', JSON.stringify(e));
      return defaults;
    }
  }

  async saveSettings(settings: AppSettings): Promise<void> {
    if (!this.prefs) return;
    try {
      await this.prefs.put(AppConstants.SETTINGS_KEY, JSON.stringify(settings.toSnapshot()));
      await this.prefs.flush();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'save settings failed: %{public}s', JSON.stringify(e));
    }
  }

  // ---------------- MCP ----------------

  async loadMcp(): Promise<McpTool[]> {
    if (!this.prefs) return [];
    try {
      const raw = await this.prefs.get(AppConstants.MCP_KEY, '') as string;
      if (!raw) return [];
      const rows = JSON.parse(raw) as McpSnapshot[];
      const out: McpTool[] = [];
      for (let i = 0; i < rows.length; i++) {
        out.push(McpTool.fromSnapshot(rows[i]));
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  async saveMcp(tools: McpTool[]): Promise<void> {
    if (!this.prefs) return;
    try {
      const rows: McpSnapshot[] = [];
      for (let i = 0; i < tools.length; i++) {
        rows.push(tools[i].toSnapshot());
      }
      await this.prefs.put(AppConstants.MCP_KEY, JSON.stringify(rows));
      await this.prefs.flush();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'save mcp failed: %{public}s', JSON.stringify(e));
    }
  }

  // ---------------- devices ----------------

  async loadDevices(): Promise<PairedDevice[]> {
    const out: PairedDevice[] = [];
    if (!this.rdb) return out;
    try {
      const pred = new relationalStore.RdbPredicates('ra_devices');
      pred.orderByAsc('sort_order');
      const rs = await this.rdb.query(pred, ['json']);
      while (rs.goToNextRow()) {
        try {
          const snap = JSON.parse(rs.getString(rs.getColumnIndex('json'))) as DeviceSnapshot;
          out.push(PairedDevice.fromSnapshot(snap));
        } catch (_e) {
          // 跳过损坏行
        }
      }
      rs.close();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'load devices failed: %{public}s', JSON.stringify(e));
    }
    return out;
  }

  async saveDevices(devices: PairedDevice[]): Promise<void> {
    if (!this.rdb) return;
    try {
      await this.rdb.executeSql('DELETE FROM ra_devices');
      for (let i = 0; i < devices.length; i++) {
        const bucket: relationalStore.ValuesBucket = {
          'device_id': devices[i].deviceId,
          'json': JSON.stringify(devices[i].toSnapshot()),
          'sort_order': i,
          'paired_at': devices[i].pairedAt
        };
        await this.rdb.insert('ra_devices', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'save devices failed: %{public}s', JSON.stringify(e));
    }
  }

  // ---------------- tasks ----------------

  async saveTask(task: RemoteTask): Promise<void> {
    if (!this.rdb) return;
    try {
      const bucket: relationalStore.ValuesBucket = {
        'task_id': task.taskId,
        'json': JSON.stringify(task.toSnapshot()),
        'status': task.status,
        'created_at': task.createdAt,
        'updated_at': task.updatedAt
      };
      await this.rdb.insert('ra_tasks', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      await this.trimTasks();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'save task failed: %{public}s', JSON.stringify(e));
    }
  }

  private async trimTasks(): Promise<void> {
    if (!this.rdb) return;
    try {
      await this.rdb.executeSql(
        'DELETE FROM ra_tasks WHERE task_id NOT IN (SELECT task_id FROM ra_tasks ORDER BY updated_at DESC LIMIT ?)',
        [AppConstants.MAX_HISTORY]);
    } catch (_e) {
      // 清理失败不影响主流程
    }
  }

  async loadTasks(limit: number): Promise<RemoteTask[]> {
    const out: RemoteTask[] = [];
    if (!this.rdb) return out;
    try {
      const pred = new relationalStore.RdbPredicates('ra_tasks');
      pred.orderByDesc('updated_at');
      pred.limitAs(limit);
      const rs = await this.rdb.query(pred, ['json']);
      while (rs.goToNextRow()) {
        try {
          const snap = JSON.parse(rs.getString(rs.getColumnIndex('json'))) as TaskSnapshot;
          out.push(RemoteTask.fromSnapshot(snap));
        } catch (_e) {
          // 跳过损坏行
        }
      }
      rs.close();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'load tasks failed: %{public}s', JSON.stringify(e));
    }
    return out;
  }

  async deleteTask(taskId: string): Promise<void> {
    if (!this.rdb) return;
    try {
      const pred = new relationalStore.RdbPredicates('ra_tasks');
      pred.equalTo('task_id', taskId);
      await this.rdb.delete(pred);
    } catch (_e) {
      // ignore
    }
  }

  // ---------------- audits ----------------

  async addAudit(record: AuditRecord): Promise<void> {
    if (!this.rdb) return;
    try {
      const bucket: relationalStore.ValuesBucket = {
        'id': record.id,
        'ts': record.ts,
        'category': record.category,
        'title': record.title,
        'detail': record.detail,
        'risk': record.risk,
        'device_name': record.deviceName,
        'hash': record.hash,
        'prev_hash': record.prevHash
      };
      await this.rdb.insert('ra_audits', bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      await this.rdb.executeSql(
        'DELETE FROM ra_audits WHERE id NOT IN (SELECT id FROM ra_audits ORDER BY ts DESC LIMIT ?)',
        [AppConstants.MAX_AUDIT]);
    } catch (e) {
      hilog.warn(0x0001, TAG, 'add audit failed: %{public}s', JSON.stringify(e));
    }
  }

  async loadAudits(limit: number): Promise<AuditRecord[]> {
    const out: AuditRecord[] = [];
    if (!this.rdb) return out;
    try {
      const pred = new relationalStore.RdbPredicates('ra_audits');
      pred.orderByDesc('ts');
      pred.limitAs(limit);
      const rs = await this.rdb.query(pred);
      while (rs.goToNextRow()) {
        const snap: AuditSnapshot = {
          id: rs.getString(rs.getColumnIndex('id')),
          ts: rs.getLong(rs.getColumnIndex('ts')),
          category: rs.getString(rs.getColumnIndex('category')) as AuditCategory,
          title: rs.getString(rs.getColumnIndex('title')),
          detail: rs.getString(rs.getColumnIndex('detail')),
          risk: rs.getString(rs.getColumnIndex('risk')) as RiskLevel,
          deviceName: rs.getString(rs.getColumnIndex('device_name')),
          hash: rs.getString(rs.getColumnIndex('hash')),
          prevHash: rs.getString(rs.getColumnIndex('prev_hash'))
        };
        out.push(AuditRecord.fromSnapshot(snap));
      }
      rs.close();
    } catch (e) {
      hilog.warn(0x0001, TAG, 'load audits failed: %{public}s', JSON.stringify(e));
    }
    return out;
  }

  // ---------------- wipe ----------------

  async clearAll(): Promise<void> {
    try {
      if (this.rdb) {
        await this.rdb.executeSql('DELETE FROM ra_tasks');
        await this.rdb.executeSql('DELETE FROM ra_audits');
        await this.rdb.executeSql('DELETE FROM ra_devices');
      }
      if (this.prefs) {
        await this.prefs.clear();
        await this.prefs.flush();
      }
    } catch (e) {
      hilog.warn(0x0001, TAG, 'clear all failed: %{public}s', JSON.stringify(e));
    }
  }

  async clearAudits(): Promise<void> {
    try {
      if (this.rdb) await this.rdb.executeSql('DELETE FROM ra_audits');
    } catch (_e) {
      // ignore
    }
  }
}
