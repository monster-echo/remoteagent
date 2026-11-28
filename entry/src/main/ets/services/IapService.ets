import { iap } from '@kit.IAPKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppConstants } from '../common/Constants';
import { ProTier } from '../common/Types';

export interface IapProductDisplay {
  productId: string;
  tier: ProTier;
  title: string;
  priceText: string;
  originalPriceText: string;
  badge: string;
  description: string;
}

export interface IapActionResult {
  success: boolean;
  tier: ProTier;
  message: string;
  /** 生效中的订阅到期时间（毫秒）；0 表示订单未提供，由 Store 按周期兜底。 */
  expireAt: number;
}

/** 商品目录。fromStore=false 时价格只是占位，不能当真实售价展示。 */
export interface IapCatalog {
  items: IapProductDisplay[];
  fromStore: boolean;
}

/** PurchaseData 外层：自动续期订阅返回 jwsSubscriptionStatus / jwsSubGroupStatus。 */
interface RawSubscriptionEnvelope {
  jwsSubscriptionStatus?: string;
  jwsSubGroupStatus?: string;
  productId?: string;
  purchaseToken?: string;
  purchaseOrderId?: string;
}

/** JWS 解码后的订阅组状态载荷。 */
interface SubGroupStatusPayload {
  environment?: string;
  lastSubscriptionStatus?: SubscriptionStatusPayload;
}

interface SubscriptionStatusPayload {
  status?: string | number;
  expiresTime?: number | string;
  lastPurchaseOrder?: PurchaseOrderPayload;
}

interface PurchaseOrderPayload {
  productType?: number | string;
  purchaseToken?: string;
  purchaseOrderId?: string;
  productId?: string;
}

interface SubscriptionInfo {
  active: boolean;
  expireAt: number;
  productId: string;
  purchaseToken: string;
  purchaseOrderId: string;
}

const TAG = 'RemoteIap';
const UNSUPPORTED_MSG = '当前设备不支持应用内购买';

export const DEFAULT_IAP_PRODUCTS: IapProductDisplay[] = [
  {
    productId: AppConstants.IAP_PRO_MONTHLY,
    tier: 'pro_monthly',
    title: 'Pro 月度订阅',
    priceText: '¥24',
    originalPriceText: '',
    badge: '灵活按月',
    description: '无限任务 · 5 台电脑 · 全套 MCP · 优先体验新能力'
  },
  {
    productId: AppConstants.IAP_PRO_YEARLY,
    tier: 'pro_yearly',
    title: 'Pro 年度订阅',
    priceText: '¥138',
    originalPriceText: '¥288',
    badge: '主推 · 省 52%',
    description: '同月度全部权益，年付更省 · 优先体验新能力'
  }
];

function tierOf(productId: string, fallback: ProTier): ProTier {
  for (let i = 0; i < DEFAULT_IAP_PRODUCTS.length; i++) {
    if (DEFAULT_IAP_PRODUCTS[i].productId === productId) return DEFAULT_IAP_PRODUCTS[i].tier;
  }
  return fallback;
}

/**
 * 华为 IAP Kit 自动续期订阅。
 *
 * 关键点（与普通买断不同）：
 * - createPurchase 返回的 purchaseData 里是 `jwsSubscriptionStatus`，
 *   解码后取 `lastSubscriptionStatus.status === '1'` 且 `expiresTime` 未过期；
 * - 恢复权益必须用 `PurchaseQueryType.CURRENT_ENTITLEMENT`，只返回当前生效中的订阅，
 *   不能使用 ALL（历史过期订单也会返回）；
 * - 客户端 JWS 未经服务端验签，只作为本地权益展示；生产环境应在服务端校验，
 *   并以 AGC 订阅通知/服务端查询结果为准。
 */
export class IapService {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Payment.IAP') && iap.ProductType.AUTORENEWABLE !== undefined;
    } catch (_e) {
      return false;
    }
  }

  /** 当前华为账号服务地是否支持 IAP 结算；失败时按不支持处理。 */
  static async checkEnvironment(context: common.UIAbilityContext): Promise<boolean> {
    if (!IapService.isSupported()) return false;
    try {
      await iap.queryEnvironmentStatus(context);
      return true;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'queryEnvironmentStatus failed: %{public}s', IapService.errText(e));
      return false;
    }
  }

  static async queryProducts(context: common.UIAbilityContext): Promise<IapCatalog> {
    if (!IapService.isSupported()) {
      return { items: DEFAULT_IAP_PRODUCTS, fromStore: false };
    }
    try {
      const param: iap.QueryProductsParameter = {
        productType: iap.ProductType.AUTORENEWABLE,
        productIds: [AppConstants.IAP_PRO_MONTHLY, AppConstants.IAP_PRO_YEARLY]
      };
      const products = await iap.queryProducts(context, param);
      if (!products || products.length === 0) {
        return { items: DEFAULT_IAP_PRODUCTS, fromStore: false };
      }
      const items: IapProductDisplay[] = [];
      for (let i = 0; i < DEFAULT_IAP_PRODUCTS.length; i++) {
        const def = DEFAULT_IAP_PRODUCTS[i];
        let matchedIndex = -1;
        for (let j = 0; j < products.length; j++) {
          if (products[j].id === def.productId) matchedIndex = j;
        }
        if (matchedIndex < 0) {
          items.push(def);
          continue;
        }
        const matched = products[matchedIndex];
        const hasPromo = matched.originalMicroPrice > 0 && matched.microPrice > 0 &&
          matched.originalMicroPrice > matched.microPrice;
        items.push({
          productId: def.productId,
          tier: def.tier,
          title: matched.name || def.title,
          priceText: matched.localPrice || def.priceText,
          originalPriceText: hasPromo && matched.originalLocalPrice ? matched.originalLocalPrice : '',
          badge: def.badge,
          description: matched.description || def.description
        });
      }
      let fromStore = true;
      for (let i = 0; i < DEFAULT_IAP_PRODUCTS.length; i++) {
        let found = false;
        for (let j = 0; j < products.length; j++) {
          if (products[j].id === DEFAULT_IAP_PRODUCTS[i].productId) found = true;
        }
        if (!found) fromStore = false;
      }
      return { items: items, fromStore: fromStore };
    } catch (e) {
      hilog.warn(0x0001, TAG, 'queryProducts failed: %{public}s', IapService.errText(e));
      return { items: DEFAULT_IAP_PRODUCTS, fromStore: false };
    }
  }

  static async purchase(context: common.UIAbilityContext, product: IapProductDisplay): Promise<IapActionResult> {
    if (!IapService.isSupported()) {
      return { success: false, tier: 'free', message: UNSUPPORTED_MSG, expireAt: 0 };
    }
    try {
      const param: iap.PurchaseParameter = {
        productId: product.productId,
        productType: iap.ProductType.AUTORENEWABLE
      };
      const result = await iap.createPurchase(context, param);
      const sub = IapService.parseSubscription(result.purchaseData);
      if (sub === null) {
        return { success: false, tier: 'free', message: '支付结果解析失败，请点「恢复购买」重试', expireAt: 0 };
      }
      if (!sub.active) {
        return { success: false, tier: 'free', message: '订阅未生效（可能已撤销或待支付）', expireAt: 0 };
      }
      if (sub.expireAt > 0 && sub.expireAt <= Date.now()) {
        return { success: false, tier: 'free', message: '订阅已到期，请重新购买', expireAt: 0 };
      }
      if (sub.purchaseToken && sub.purchaseOrderId) {
        await IapService.finishOrder(context, sub.purchaseToken, sub.purchaseOrderId);
      }
      return {
        success: true,
        tier: tierOf(sub.productId || product.productId, product.tier),
        message: `已开通「${product.title}」`,
        expireAt: sub.expireAt
      };
    } catch (e) {
      hilog.warn(0x0001, TAG, 'purchase failed: %{public}s', IapService.errText(e));
      return { success: false, tier: 'free', message: IapService.friendlyError(e), expireAt: 0 };
    }
  }

  static async restorePurchases(context: common.UIAbilityContext): Promise<IapActionResult> {
    if (!IapService.isSupported()) {
      return { success: false, tier: 'free', message: UNSUPPORTED_MSG, expireAt: 0 };
    }
    try {
      let bestTier: ProTier = 'free';
      let bestExpire = 0;
      let sawActive = false;
      let token: string | undefined = undefined;
      for (let page = 0; page < 5; page++) {
        const param: iap.QueryPurchasesParameter = {
          productType: iap.ProductType.AUTORENEWABLE,
          // 只取当前生效中的订阅；ALL 会把历史已过期订单也返回
          queryType: iap.PurchaseQueryType.CURRENT_ENTITLEMENT
        };
        if (token) param.continuationToken = token;
        const res = await iap.queryPurchases(context, param);
        const list: string[] = res.purchaseDataList || [];
        for (let i = 0; i < list.length; i++) {
          const sub = IapService.parseSubscription(list[i]);
          if (sub === null || !sub.active) continue;
          if (sub.expireAt > 0 && sub.expireAt <= Date.now()) continue;
          sawActive = true;
          if (sub.purchaseToken && sub.purchaseOrderId) {
            await IapService.finishOrder(context, sub.purchaseToken, sub.purchaseOrderId);
          }
          const tier = tierOf(sub.productId, 'free');
          if (bestTier === 'free' || sub.expireAt > bestExpire) {
            bestTier = tier !== 'free' ? tier : bestTier;
            if (sub.expireAt > bestExpire) bestExpire = sub.expireAt;
          }
        }
        token = res.continuationToken;
        if (!token) break;
      }
      if (bestTier === 'free' || !sawActive) {
        return { success: false, tier: 'free', message: '当前华为账号无生效中的订阅', expireAt: 0 };
      }
      return { success: true, tier: bestTier, message: '已恢复订阅权益', expireAt: bestExpire };
    } catch (e) {
      hilog.warn(0x0001, TAG, 'restore failed: %{public}s', IapService.errText(e));
      return { success: false, tier: 'free', message: IapService.friendlyError(e), expireAt: 0 };
    }
  }

  private static async finishOrder(context: common.UIAbilityContext, purchaseToken: string,
    purchaseOrderId: string): Promise<void> {
    try {
      await iap.finishPurchase(context, {
        productType: iap.ProductType.AUTORENEWABLE,
        purchaseToken: purchaseToken,
        purchaseOrderId: purchaseOrderId
      });
    } catch (e) {
      hilog.warn(0x0001, TAG, 'finishPurchase failed: %{public}s', IapService.errText(e));
    }
  }

  /**
   * 解析自动续期订阅的 PurchaseData：
   * { "jwsSubscriptionStatus": "header.payload.signature", ... }
   * JWS payload -> SubGroupStatusPayload -> lastSubscriptionStatus。
   */
  private static parseSubscription(raw: string): SubscriptionInfo | null {
    try {
      if (!raw) return null;
      const envelope = JSON.parse(raw) as RawSubscriptionEnvelope;
      const jws = envelope.jwsSubscriptionStatus || envelope.jwsSubGroupStatus || '';
      if (!jws) return null;
      const text = IapService.decodeJwsText(jws);
      if (!text) return null;
      const payload = JSON.parse(text) as SubGroupStatusPayload;
      const last = payload.lastSubscriptionStatus;
      if (!last) return null;
      const order = last.lastPurchaseOrder;
      const status = last.status === 1 || last.status === '1';
      let expireAt = IapService.numberOf(last.expiresTime);
      // 兼容秒级时间戳：小于 1e11 视为秒
      if (expireAt > 0 && expireAt < 100000000000) expireAt = expireAt * 1000;
      const info: SubscriptionInfo = {
        active: status,
        expireAt: expireAt,
        productId: order && order.productId ? order.productId : (envelope.productId ? envelope.productId : ''),
        purchaseToken: order && order.purchaseToken ? order.purchaseToken : (envelope.purchaseToken ? envelope.purchaseToken : ''),
        purchaseOrderId: order && order.purchaseOrderId ? order.purchaseOrderId :
          (envelope.purchaseOrderId ? envelope.purchaseOrderId : '')
      };
      return info;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'parse subscription failed: %{public}s', IapService.errText(e));
      return null;
    }
  }

  /** JWS 第二段 payload 的 base64url 解码；客户端不做验签，生产环境应由服务端完成。 */
  private static decodeJwsText(jws: string): string | null {
    try {
      const parts = jws.split('.');
      if (parts.length < 2) return null;
      let b64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
      const pad = b64.length % 4;
      if (pad === 2) b64 += '==';
      else if (pad === 3) b64 += '=';
      const bytes = new util.Base64Helper().decodeSync(b64);
      return util.TextDecoder.create('utf-8').decodeToString(bytes);
    } catch (_e) {
      return null;
    }
  }

  private static numberOf(value: number | string | undefined): number {
    if (typeof value === 'number') return value;
    if (typeof value === 'string') {
      const n = Number(value);
      return Number.isFinite(n) ? n : 0;
    }
    return 0;
  }

  private static friendlyError(e: Object): string {
    const code = (e as BusinessError)?.code;
    if (code === 801) return UNSUPPORTED_MSG;
    if (code === 1001860000) return '已取消支付';
    if (code === 1001860002) return '应用未授权，请从华为应用市场安装后重试';
    if (code === 1001860003) return '商品信息无效，请稍后重试';
    if (code === 1001860004) return '操作过于频繁，请稍后重试';
    if (code === 1001860005) return '网络异常，请检查网络后重试';
    if (code === 1001860007) return '当前地区暂未上架该商品';
    if (code === 1001860050) return '请先登录华为账号';
    if (code === 1001860054) return '当前账号所在国家或地区不支持应用内购买';
    if (code !== undefined) return `内购服务暂不可用（${code}）`;
    return '内购服务不可用，请稍后重试';
  }

  private static errText(e: Object): string {
    if (e instanceof Error) return e.message;
    const bizErr = e as BusinessError;
    if (bizErr && bizErr.code !== undefined) return `${bizErr.code}: ${bizErr.message ?? ''}`;
    return JSON.stringify(e);
  }
}
