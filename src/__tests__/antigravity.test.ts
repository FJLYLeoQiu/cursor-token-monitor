import { describe, it } from 'node:test';
import * as assert from 'node:assert/strict';
import { parseAgyUsageOutput, parseLanguageServerStatus } from '../antigravityApi';
import { formatStatusBar } from '../statusBar';
import { CockpitSettings } from '../webview/preferences';

const baseSettings: CockpitSettings = {
  provider: 'antigravity',
  statusBarFormat: 'full',
  statusBarMode: 'spend',
  notificationsEnabled: true,
  warningThreshold: 65,
  criticalThreshold: 85,
  viewMode: 'card',
  displayMode: 'dashboard',
  refreshIntervalSeconds: 60,
  weeklyBudgetCents: 0,
};

describe('antigravityApi', () => {
  it('parses agy usage --json output into UsageSnapshot', () => {
    const sample = {
      status: 'SUCCESS',
      usage: { input_tokens: 1200, output_tokens: 450, cache_read_tokens: 300, total_tokens: 1950 },
      command: {
        name: 'usage',
        data: {
          groups: [
            {
              name: 'Gemini Models',
              description: 'Models within this group: Gemini 4 Hydrogen, Gemini 3 Pro',
              buckets: [
                {
                  id: 'gemini-weekly',
                  name: 'Weekly Limit Remaining',
                  window: 'weekly',
                  remaining_fraction: 0.78,
                  reset_time: '2026-12-21T05:43:32Z',
                },
                {
                  id: 'gemini-5h',
                  name: 'Five Hour Limit Remaining',
                  window: '5h',
                  remaining_fraction: 0.89,
                  reset_time: '2026-12-18T10:29:17Z',
                },
              ],
            },
          ],
        },
      },
    };

    const res = parseAgyUsageOutput(sample);
    assert.equal(res.sourceMethod, 'agy-cli');
    assert.equal(res.usage.provider, 'antigravity');
    assert.equal(res.usage.quotaBuckets.length, 2);
    assert.equal(Math.round(res.usage.planUsage?.totalPercentUsed ?? 0), 22);
    assert.equal(Math.round(res.usage.planUsage?.autoPercentUsed ?? 0), 11);
    assert.equal(Math.round(res.usage.planUsage?.apiPercentUsed ?? 0), 22);
    assert.deepEqual(
      res.usage.modelUsage.map((m) => m.label),
      ['Gemini 4 Hydrogen', 'Gemini 3 Pro']
    );
  });

  it('parses Language Server GetUserStatus response', () => {
    const res = parseLanguageServerStatus({
      userStatus: {
        email: 'dev@example.com',
        planStatus: { planInfo: { planName: 'Google AI Pro' } },
        cascadeModelConfigData: {
          clientModelConfigs: [
            {
              label: 'Gemini 3 Pro (High)',
              modelOrAlias: { model: 'gemini-3-pro-high' },
              quotaInfo: {
                remainingFraction: 0.65,
                resetTime: '2026-12-19T00:00:00Z',
              },
            },
          ],
        },
      },
    });

    assert.equal(res.sourceMethod, 'language-server');
    assert.equal(res.email, 'dev@example.com');
    assert.equal(res.usage.planName, 'Google AI Pro');
    assert.equal(res.usage.quotaBuckets.length, 1);
    assert.equal(Math.round(res.usage.quotaBuckets[0].percentUsed), 35);
  });

  it('formats status bar for antigravity provider', () => {
    const res = parseAgyUsageOutput({
      command: {
        data: {
          groups: [
            {
              name: 'Gemini Models',
              buckets: [
                { id: 'gemini-5h', name: '5h', window: '5h', remaining_fraction: 0.89 },
                { id: 'gemini-weekly', name: 'Weekly', window: 'weekly', remaining_fraction: 0.78 },
              ],
            },
          ],
        },
      },
    });

    const text = formatStatusBar(res.usage, baseSettings);
    assert.match(text, /AG Gemini/);
    assert.match(text, /5h 11%/);
    assert.match(text, /Wk 22%/);
  });
});
