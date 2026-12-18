import { UsageSnapshot, displayModelName } from './cursorApi';
import { centsToDollars, formatPercent, totalUsagePercent, usageHealth } from './usageIntelligence';
import { buildBurnForecast } from './forecast';
import { CockpitSettings, StatusBarFormat } from './webview/preferences';
import { DaySpend } from './historyStore';

export type HealthTone = 'safe' | 'warning' | 'critical';

function healthIcon(health: HealthTone): string {
  if (health === 'critical') return '$(flame)';
  if (health === 'warning') return '$(warning)';
  return '$(zap)';
}

function healthDot(health: HealthTone): string {
  if (health === 'critical') return '●';
  if (health === 'warning') return '●';
  return '●';
}

function compactTokens(n: number): string {
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
  if (n >= 1_000) return `${(n / 1_000).toFixed(0)}k`;
  return String(n);
}

export function resolveNamedModel(
  usage: UsageSnapshot,
  pinnedModelIds: string[]
): { id: string; label: string } | undefined {
  const models = usage.modelUsage ?? [];
  for (const id of pinnedModelIds) {
    const found = models.find((m) => m.modelId === id);
    if (found) return { id: found.modelId, label: found.label };
  }
  const top = [...models].sort((a, b) => b.chargedCents - a.chargedCents)[0];
  if (!top) return undefined;
  return { id: top.modelId, label: top.label || displayModelName(top.modelId) };
}

export function formatStatusBar(
  usage: UsageSnapshot,
  settings: CockpitSettings,
  pinnedModelIds: string[] = [],
  dailySpend: DaySpend[] = []
): string {
  const plan = usage.planUsage;
  const pct = totalUsagePercent(usage);
  const health = usageHealth(usage, settings.warningThreshold, settings.criticalThreshold);
  const icon = healthIcon(health);
  const named = resolveNamedModel(usage, pinnedModelIds);
  const sand = usage.sandUsage;
  const sandText = sand && sand.usagePercent >= 0 ? ` · Bot ${formatPercent(sand.usagePercent)}` : '';

  const hasUsageData =
    (plan && (plan.limit > 0 || pct !== undefined || plan.autoPercentUsed !== undefined || plan.apiPercentUsed !== undefined)) ||
    Boolean(sand && sand.usagePercent >= 0);

  if (!hasUsageData) {
    return `${icon} ${usage.provider === 'antigravity' ? 'Antigravity' : 'Cursor usage'}`;
  }

  if (!plan) {
    if (sand && sand.usagePercent >= 0) return `${icon} GrokBot ${formatPercent(sand.usagePercent)}`;
    return `${icon} ${usage.provider === 'antigravity' ? 'Antigravity' : 'Cursor usage'}`;
  }

  const used = centsToDollars(plan.includedSpend);
  const limit = centsToDollars(plan.limit);
  const pctText = formatPercent(pct);
  const format: StatusBarFormat = settings.statusBarFormat;

  if (usage.provider === 'antigravity') {
    const fiveH = plan.autoPercentUsed;
    const weekly = plan.apiPercentUsed;
    switch (format) {
      case 'icon':
        return icon;
      case 'dot':
        return `${healthDot(health)} ${icon}`;
      case 'percent':
        return `${icon} AG ${pctText}`;
      case 'dotPercent':
        return `${healthDot(health)} AG ${pctText}`;
      case 'namePercent':
        return `${icon} ${named?.label ?? 'Gemini'} ${pctText}`;
      case 'resetDate': {
        const resetStr = usage.billingCycleEndMs
          ? ` · Reset ${new Date(usage.billingCycleEndMs).toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' })}`
          : '';
        return `${icon} AG ${pctText}${resetStr}`;
      }
      case 'runway':
      case 'full':
      default:
        if (fiveH !== undefined && weekly !== undefined) {
          return `${icon} AG Gemini · 5h ${formatPercent(fiveH)} · Wk ${formatPercent(weekly)}`;
        }
        return `${icon} AG Gemini · ${pctText} used`;
    }
  }

  const burn = buildBurnForecast(usage, dailySpend, settings.weeklyBudgetCents);

  switch (format) {
    case 'icon':
      return icon;
    case 'dot':
      return `${healthDot(health)} ${icon}`;
    case 'percent':
      return `${icon} ${pctText}${sandText}`;
    case 'dotPercent':
      return `${healthDot(health)} ${pctText}${sandText}`;
    case 'namePercent':
      return `${icon} ${named?.label ?? 'Usage'} ${pctText}${sandText}`;
    case 'runway': {
      if (!burn) return `${icon} ${pctText}${sandText}`;
      const days =
        burn.runwayDays === null
          ? `${Math.ceil(burn.daysRemaining)}d cycle`
          : burn.runwayDays <= 0
            ? 'limit hit'
            : `~${Math.ceil(burn.runwayDays)}d left`;
      const pace =
        burn.paceLevel === 'alert' ? 'hot' : burn.paceLevel === 'warn' ? 'fast' : 'ok';
      return `${icon} ${burn.bindingLabel} ${days} · ${pace}${sandText}`;
    }
    case 'resetDate': {
      const resetStr = usage.billingCycleEndMs
        ? ` · Reset ${new Date(usage.billingCycleEndMs).toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' })}`
        : '';
      return `${icon} ${pctText}${resetStr}${sandText}`;
    }
    case 'full':
    default: {
      const auto = plan.autoPercentUsed;
      const api = plan.apiPercentUsed;
      if (burn?.runwayDays !== null && burn?.runwayDays !== undefined && burn.runwayDays <= burn.daysRemaining) {
        const d = Math.ceil(burn.runwayDays);
        if (d <= 0) {
          const detail = plan.limit > 0 ? ` • ${used}/${limit}` : ` • ${pctText} used`;
          return `${icon} Limit risk${detail}${sandText}`;
        }
        return `${icon} ~${d}d runway · ${pctText}${sandText}`;
      }
      if (auto !== undefined && api !== undefined) {
        const binding = api >= auto ? 'Other' : 'Cursor';
        if (health === 'critical') {
          return `${icon} ${binding} limit • Cursor ${formatPercent(auto)} · Other ${formatPercent(api)}${sandText}`;
        }
        if (plan.limit > 0) {
          return `${icon} Cursor ${formatPercent(auto)} · Other ${formatPercent(api)} · ${used}/${limit}${sandText}`;
        }
        return `${icon} Cursor ${formatPercent(auto)} · Other ${formatPercent(api)}${sandText}`;
      }
      if (plan.limit > 0) {
        if (health === 'critical') return `${icon} Limit risk • ${used}/${limit}${sandText}`;
        if (health === 'warning') return `${icon} ${pctText} used • ${used}/${limit}${sandText}`;
        return `${icon} Safe • ${used}/${limit}${sandText}`;
      }
      if (health === 'critical') return `${icon} Limit risk • ${pctText} used${sandText}`;
      if (health === 'warning') return `${icon} ${pctText} used${sandText}`;
      return `${icon} Safe • ${pctText} used${sandText}`;
    }
  }
}

/** Rotate variants when statusBarMode is "rotate". */
export function statusBarVariants(
  usage: UsageSnapshot,
  settings: CockpitSettings,
  pinnedModelIds: string[] = [],
  dailySpend: DaySpend[] = []
): string[] {
  const primary = formatStatusBar(usage, settings, pinnedModelIds, dailySpend);
  const variants = [primary];
  const named = resolveNamedModel(usage, pinnedModelIds);
  if (named) {
    const model = (usage.modelUsage ?? []).find((m) => m.modelId === named.id);
    if (model) {
      variants.push(`$(zap) ${named.label} ${centsToDollars(model.chargedCents)}`);
    }
  }
  const tokens = (usage.totalInputTokens ?? 0) + (usage.totalOutputTokens ?? 0);
  if (tokens > 0) {
    variants.push(`$(zap) ${compactTokens(tokens)} tokens`);
  }
  const burn = buildBurnForecast(usage, dailySpend, settings.weeklyBudgetCents);
  if (burn?.runwayDays !== null && burn?.runwayDays !== undefined) {
    variants.push(
      formatStatusBar(usage, { ...settings, statusBarFormat: 'runway' }, pinnedModelIds, dailySpend)
    );
  }
  if (usage.billingCycleEndMs) {
    const d = Math.max(0, Math.ceil((usage.billingCycleEndMs - Date.now()) / 86_400_000));
    const resetDateStr = new Date(usage.billingCycleEndMs).toLocaleDateString(undefined, {
      month: 'numeric',
      day: 'numeric',
    });
    variants.push(`$(calendar) Reset ${resetDateStr} (~${d}d)`);
  }
  if (usage.sandUsage) {
    variants.push(`$(robot) GrokBot ${formatPercent(usage.sandUsage.usagePercent)}`);
  }
  return variants;
}
