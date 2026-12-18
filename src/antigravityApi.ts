import { execFile } from 'child_process';
import * as https from 'https';
import * as os from 'os';
import * as path from 'path';
import * as fs from 'fs';
import { promisify } from 'util';
import { ModelUsageSummary, QuotaBucket, UsageSnapshot } from './cursorApi';

const execFileAsync = promisify(execFile);

export interface AgyUsageBucket {
  id: string;
  name: string;
  description?: string;
  window?: string;
  remaining_fraction: number;
  reset_time?: string;
}

export interface AgyUsageGroup {
  name: string;
  description?: string;
  buckets: AgyUsageBucket[];
}

export interface AgyUsageJson {
  status?: string;
  response?: string;
  usage?: {
    input_tokens?: number;
    output_tokens?: number;
    thinking_tokens?: number;
    cache_read_tokens?: number;
    total_tokens?: number;
  };
  command?: {
    name?: string;
    data?: {
      description?: string;
      groups?: AgyUsageGroup[];
    };
  };
}

export interface LanguageServerModelConfig {
  label?: string;
  modelOrAlias?: { model?: string };
  quotaInfo?: {
    remainingFraction?: number;
    resetTime?: string;
  };
}

export interface LanguageServerUserStatus {
  userStatus?: {
    email?: string;
    planStatus?: {
      planInfo?: {
        planName?: string;
        teamsTier?: string;
      };
    };
    cascadeModelConfigData?: {
      clientModelConfigs?: LanguageServerModelConfig[];
    };
  };
}

export interface AntigravityFetchResult {
  usage: UsageSnapshot;
  email: string;
  sourceMethod: 'agy-cli' | 'language-server';
}

function clampPercent(v: number): number {
  if (!Number.isFinite(v)) return 0;
  return Math.max(0, Math.min(100, v));
}

function parseIsoMs(iso?: string): number | undefined {
  if (!iso) return undefined;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) ? ms : undefined;
}

function formatResetShort(resetMs?: number): string {
  if (!resetMs) return 'reset unknown';
  const diff = Math.max(0, resetMs - Date.now());
  const days = Math.floor(diff / 86_400_000);
  const hours = Math.floor((diff % 86_400_000) / 3_600_000);
  const mins = Math.floor((diff % 3_600_000) / 60_000);
  if (days > 0) return `resets in ${days}d ${hours}h`;
  if (hours > 0) return `resets in ${hours}h ${mins}m`;
  return `resets in ${mins}m`;
}

function extractModelsFromDescription(desc?: string): string[] {
  if (!desc) return [];
  const match = desc.match(/Models within this group:\s*(.+)$/i);
  if (!match) return [];
  return match[1]
    .split(/[,;]/)
    .map((s) => s.trim())
    .filter(Boolean);
}

/**
 * Pure parser for `agy usage --json` output.
 */
export function parseAgyUsageOutput(rawJson: string | AgyUsageJson): AntigravityFetchResult {
  const parsed: AgyUsageJson =
    typeof rawJson === 'string' ? (JSON.parse(rawJson) as AgyUsageJson) : rawJson;

  const groups = parsed.command?.data?.groups ?? [];
  if (!groups.length) {
    throw new Error('Antigravity CLI returned no quota groups. Make sure you are signed in to agy.');
  }

  const quotaBuckets: QuotaBucket[] = [];
  const modelUsage: ModelUsageSummary[] = [];
  const seenModels = new Set<string>();
  const resetTimes: number[] = [];
  const summaryParts: string[] = [];

  for (const group of groups) {
    const groupModels = extractModelsFromDescription(group.description);
    let maxGroupUsed = 0;

    for (const b of group.buckets ?? []) {
      const remainingPct = clampPercent((b.remaining_fraction ?? 0) * 100);
      const usedPct = clampPercent(100 - remainingPct);
      maxGroupUsed = Math.max(maxGroupUsed, usedPct);
      const resetMs = parseIsoMs(b.reset_time);
      if (resetMs) resetTimes.push(resetMs);

      const windowLabel =
        b.window === '5h' ? '5-Hour Limit' : b.window === 'weekly' ? 'Weekly Limit' : b.name;

      quotaBuckets.push({
        id: b.id || `${group.name}-${b.window ?? quotaBuckets.length}`,
        label: `${group.name} · ${windowLabel}`,
        detail: `${remainingPct.toFixed(1)}% remaining · ${formatResetShort(resetMs)}`,
        percentUsed: usedPct,
      });

      summaryParts.push(`${b.window ?? b.name}: ${remainingPct.toFixed(0)}% left`);
    }

    for (const modelLabel of groupModels) {
      const modelId = modelLabel.toLowerCase().replace(/\s+/g, '-');
      if (seenModels.has(modelId)) continue;
      seenModels.add(modelId);
      modelUsage.push({
        modelId,
        label: modelLabel,
        isAuto: false,
        eventCount: 1,
        chargedCents: 0,
        requestUnits: Number(maxGroupUsed.toFixed(1)),
        inputTokens: parsed.usage?.input_tokens ?? 0,
        outputTokens: parsed.usage?.output_tokens ?? 0,
        cacheReadTokens: parsed.usage?.cache_read_tokens ?? 0,
      });
    }
  }

  const bindingUsed = quotaBuckets.length
    ? Math.max(...quotaBuckets.map((b) => b.percentUsed))
    : 0;

  // Prefer weekly reset for cycle end if present, otherwise earliest reset
  const weeklyBucket = groups
    .flatMap((g) => g.buckets ?? [])
    .find((b) => b.window === 'weekly' && b.reset_time);
  const billingCycleEndMs =
    parseIsoMs(weeklyBucket?.reset_time) ??
    (resetTimes.length ? Math.min(...resetTimes) : undefined);

  const fiveHourBucket = quotaBuckets.find((b) => b.id.includes('5h') || b.label.includes('5-Hour'));
  const weeklyQuotaBucket = quotaBuckets.find(
    (b) => b.id.includes('weekly') || b.label.includes('Weekly')
  );

  const usage: UsageSnapshot = {
    source: 'modern',
    provider: 'antigravity',
    planName: 'Antigravity (Gemini)',
    billingCycleEndMs,
    displayMessage:
      summaryParts.length > 0
        ? `Antigravity CLI (${summaryParts.join(' · ')})`
        : 'Antigravity CLI connected',
    planUsage: {
      totalSpend: 0,
      includedSpend: 0,
      remaining: 0,
      limit: 0,
      autoPercentUsed: fiveHourBucket?.percentUsed,
      apiPercentUsed: weeklyQuotaBucket?.percentUsed,
      totalPercentUsed: bindingUsed,
    },
    quotaBuckets,
    totalEventsThisPeriod: modelUsage.length,
    totalInputTokens: parsed.usage?.input_tokens ?? 0,
    totalOutputTokens: parsed.usage?.output_tokens ?? 0,
    totalCacheReadTokens: parsed.usage?.cache_read_tokens ?? 0,
    totalCostCentsFromEvents: 0,
    autoBucketModels: [],
    byModel: modelUsage.map((m) => ({
      modelIntent: m.modelId,
      inputTokens: m.inputTokens,
      outputTokens: m.outputTokens,
      cacheReadTokens: m.cacheReadTokens,
      totalCents: 0,
    })),
    modelUsage,
    recentEvents: [],
    chats: [],
    raw: {
      period: parsed,
    },
  };

  return {
    usage,
    email: 'Antigravity Account',
    sourceMethod: 'agy-cli',
  };
}

/**
 * Pure parser for Antigravity Language Server `GetUserStatus` RPC response
 * (used by Henrik-3/AntigravityQuota and n2ns/antigravity-panel).
 */
export function parseLanguageServerStatus(data: LanguageServerUserStatus): AntigravityFetchResult {
  const userStatus = data.userStatus;
  if (!userStatus) {
    throw new Error('Antigravity Language Server returned empty userStatus.');
  }

  const email = userStatus.email || 'Antigravity Account';
  const planName =
    userStatus.planStatus?.planInfo?.planName ||
    userStatus.planStatus?.planInfo?.teamsTier ||
    'Antigravity IDE';

  const configs = userStatus.cascadeModelConfigData?.clientModelConfigs ?? [];
  const quotaBuckets: QuotaBucket[] = [];
  const modelUsage: ModelUsageSummary[] = [];
  const resetTimes: number[] = [];

  for (const cfg of configs) {
    const label = cfg.label || cfg.modelOrAlias?.model || 'Unknown Model';
    const modelId = cfg.modelOrAlias?.model || label.toLowerCase().replace(/\s+/g, '-');
    const remainingFraction = cfg.quotaInfo?.remainingFraction;
    const remainingPct =
      remainingFraction !== undefined ? clampPercent(remainingFraction * 100) : 100;
    const usedPct = clampPercent(100 - remainingPct);
    const resetMs = parseIsoMs(cfg.quotaInfo?.resetTime);
    if (resetMs) resetTimes.push(resetMs);

    if (cfg.quotaInfo) {
      quotaBuckets.push({
        id: modelId,
        label,
        detail: `${remainingPct.toFixed(1)}% remaining · ${formatResetShort(resetMs)}`,
        percentUsed: usedPct,
      });
    }

    modelUsage.push({
      modelId,
      label,
      isAuto: false,
      eventCount: 1,
      chargedCents: 0,
      requestUnits: Number(usedPct.toFixed(1)),
      inputTokens: 0,
      outputTokens: 0,
      cacheReadTokens: 0,
    });
  }

  const bindingUsed = quotaBuckets.length
    ? Math.max(...quotaBuckets.map((b) => b.percentUsed))
    : 0;
  const billingCycleEndMs = resetTimes.length ? Math.min(...resetTimes) : undefined;

  const usage: UsageSnapshot = {
    source: 'modern',
    provider: 'antigravity',
    planName,
    billingCycleEndMs,
    displayMessage: `Antigravity Language Server · ${quotaBuckets.length} model quotas tracked`,
    planUsage: {
      totalSpend: 0,
      includedSpend: 0,
      remaining: 0,
      limit: 0,
      totalPercentUsed: bindingUsed,
    },
    quotaBuckets,
    totalEventsThisPeriod: modelUsage.length,
    totalInputTokens: 0,
    totalOutputTokens: 0,
    totalCacheReadTokens: 0,
    totalCostCentsFromEvents: 0,
    autoBucketModels: [],
    byModel: [],
    modelUsage,
    recentEvents: [],
    chats: [],
    raw: {
      period: data,
    },
  };

  return {
    usage,
    email,
    sourceMethod: 'language-server',
  };
}

function candidateAgyPaths(): string[] {
  const home = os.homedir();
  const candidates = ['agy'];
  if (process.platform === 'win32') {
    const localAppData = process.env.LOCALAPPDATA || path.join(home, 'AppData', 'Local');
    candidates.push(path.join(localAppData, 'agy', 'bin', 'agy.exe'));
    candidates.push(path.join(localAppData, 'Programs', 'agy', 'agy.exe'));
  } else {
    candidates.push(path.join(home, '.local', 'bin', 'agy'));
    candidates.push('/usr/local/bin/agy');
    candidates.push('/opt/homebrew/bin/agy');
  }
  return candidates;
}

async function fetchViaAgyCli(): Promise<AntigravityFetchResult> {
  let lastError: Error | undefined;
  for (const bin of candidateAgyPaths()) {
    if (bin !== 'agy' && !fs.existsSync(bin)) continue;
    try {
      const { stdout } = await execFileAsync(bin, ['usage', '--json'], {
        timeout: 10000,
        windowsHide: true,
      });
      return parseAgyUsageOutput(stdout);
    } catch (err: any) {
      lastError = err instanceof Error ? err : new Error(String(err));
    }
  }
  throw lastError ?? new Error('agy CLI not found');
}

async function discoverLanguageServer(): Promise<{ port: number; csrfToken: string } | undefined> {
  try {
    if (process.platform === 'win32') {
      const psCmd =
        'Get-CimInstance Win32_Process | Where-Object { $_.Name -match "language_server" -and $_.CommandLine -match "csrf_token" } | Select-Object -First 1 -ExpandProperty CommandLine';
      const { stdout } = await execFileAsync('powershell.exe', ['-NoProfile', '-Command', psCmd], {
        timeout: 5000,
        windowsHide: true,
      });
      const cmdLine = stdout.trim();
      if (!cmdLine) return undefined;
      const csrfMatch = cmdLine.match(/--csrf_token[=\s]+([^\s"]+)/i);
      const portMatch = cmdLine.match(/--extension_server_port[=\s]+(\d+)/i);
      if (csrfMatch && portMatch) {
        return { port: Number(portMatch[1]), csrfToken: csrfMatch[1] };
      }
      return undefined;
    }

    const { stdout } = await execFileAsync('ps', ['-ax', '-o', 'command='], {
      timeout: 5000,
    });
    const line = stdout
      .split(/\r?\n/)
      .find((l) => l.includes('language_server') && l.includes('csrf_token'));
    if (!line) return undefined;
    const csrfMatch = line.match(/--csrf_token[=\s]+([^\s"]+)/i);
    const portMatch = line.match(/--extension_server_port[=\s]+(\d+)/i);
    if (csrfMatch && portMatch) {
      return { port: Number(portMatch[1]), csrfToken: csrfMatch[1] };
    }
  } catch {
    // Ignore process discovery errors
  }
  return undefined;
}

function postLanguageServerRpc(
  port: number,
  csrfToken: string
): Promise<LanguageServerUserStatus> {
  return new Promise((resolve, reject) => {
    const payload = JSON.stringify({
      metadata: {
        ideName: 'antigravity',
        extensionName: 'antigravity',
        locale: 'en',
      },
    });

    const req = https.request(
      {
        hostname: '127.0.0.1',
        port,
        path: '/exa.language_server_pb.LanguageServerService/GetUserStatus',
        method: 'POST',
        rejectUnauthorized: false,
        timeout: 5000,
        headers: {
          'Content-Type': 'application/json',
          'Content-Length': Buffer.byteLength(payload),
          'Connect-Protocol-Version': '1',
          'X-Codeium-Csrf-Token': csrfToken,
        },
      },
      (res) => {
        let body = '';
        res.on('data', (chunk) => (body += chunk));
        res.on('end', () => {
          if (res.statusCode && res.statusCode >= 400) {
            reject(new Error(`Language Server HTTP ${res.statusCode}: ${body}`));
            return;
          }
          try {
            resolve(JSON.parse(body) as LanguageServerUserStatus);
          } catch (err) {
            reject(err);
          }
        });
      }
    );

    req.on('error', reject);
    req.on('timeout', () => {
      req.destroy(new Error('Language Server request timed out'));
    });
    req.write(payload);
    req.end();
  });
}

/**
 * Fetch Antigravity / Gemini quota usage.
 * Strategy:
 * 1. Try official `agy usage --json` CLI (works standalone and with Antigravity).
 * 2. Fallback to Antigravity Language Server local RPC (`GetUserStatus`), matching GitHub's AntigravityQuota.
 */
export async function fetchAntigravityUsage(): Promise<AntigravityFetchResult> {
  try {
    return await fetchViaAgyCli();
  } catch (cliErr: any) {
    const ls = await discoverLanguageServer();
    if (ls) {
      try {
        const status = await postLanguageServerRpc(ls.port, ls.csrfToken);
        return parseLanguageServerStatus(status);
      } catch (lsErr: any) {
        throw new Error(
          `Antigravity detection failed. CLI: ${cliErr?.message ?? cliErr}; Language Server: ${lsErr?.message ?? lsErr}`
        );
      }
    }
    throw new Error(
      `Antigravity / Gemini quota not detected. Install/sign in to 'agy' CLI or run Antigravity IDE (${cliErr?.message ?? cliErr}).`
    );
  }
}
