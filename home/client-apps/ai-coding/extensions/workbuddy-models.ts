import { execSync } from 'node:child_process';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { getAgentDir } from '@earendil-works/pi-coding-agent';
import type {
  ExtensionAPI,
  ProviderConfig,
  ProviderModelConfig,
} from '@earendil-works/pi-coding-agent';

const PROVIDER_ID = 'workbuddy';
const CACHE_FILE = 'workbuddy-models.json';
const FETCH_TIMEOUT_MS = 10_000;

// workbuddy2api /v1/models: chat models carry context_length and
// max_output_tokens; image and video models carry neither, only op tags.
type UpstreamModel = {
  id?: unknown;
  name?: unknown;
  context_length?: unknown;
  max_output_tokens?: unknown;
  modalities?: { input?: unknown };
  supports_reasoning?: unknown;
  reasoning_supported_efforts?: unknown;
};

type ModelsJsonProvider = { baseUrl?: unknown; apiKey?: unknown };

function agentPath(file: string): string {
  return join(getAgentDir(), file);
}

function positiveInt(value: unknown): number | undefined {
  return typeof value === 'number' && Number.isFinite(value) && value > 0
    ? Math.floor(value)
    : undefined;
}

function strings(value: unknown): string[] {
  return Array.isArray(value)
    ? value.filter((item): item is string => typeof item === 'string')
    : [];
}

function isChatModel(raw: UpstreamModel): boolean {
  return (
    positiveInt(raw.context_length) !== undefined &&
    positiveInt(raw.max_output_tokens) !== undefined
  );
}

function toModel(raw: UpstreamModel): ProviderModelConfig | undefined {
  if (typeof raw.id !== 'string' || !isChatModel(raw)) return undefined;
  const contextWindow = positiveInt(raw.context_length);
  const maxTokens = positiveInt(raw.max_output_tokens);
  if (contextWindow === undefined || maxTokens === undefined) return undefined;

  const input = strings(raw.modalities?.input).filter(
    (modality): modality is 'text' | 'image' => modality === 'text' || modality === 'image',
  );
  const efforts = strings(raw.reasoning_supported_efforts);
  // Hide levels the gateway does not accept. A model with a single fixed effort
  // advertises no list, which pi represents by omitting the map entirely.
  const thinkingLevelMap =
    efforts.length > 0
      ? {
          off: efforts.includes('off') ? 'off' : null,
          minimal: efforts.includes('minimal') ? 'minimal' : null,
          low: efforts.includes('low') ? 'low' : null,
          medium: efforts.includes('medium') ? 'medium' : null,
          high: efforts.includes('high') ? 'high' : null,
          xhigh: efforts.includes('xhigh') ? 'xhigh' : null,
          max: efforts.includes('max') ? 'max' : null,
        }
      : undefined;

  return {
    type: 'chat',
    id: raw.id,
    api: 'openai-completions',
    name: typeof raw.name === 'string' && raw.name.length > 0 ? raw.name : raw.id,
    input: input.length > 0 ? input : ['text'],
    reasoning: raw.supports_reasoning === true,
    ...(thinkingLevelMap ? { thinkingLevelMap } : {}),
    // The gateway bills credits (its per-model `credits` multiplier), not USD
    // per token, so per-token cost accounting stays at zero.
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
    contextWindow,
    maxTokens,
  };
}

function loadCache(): ProviderModelConfig[] {
  if (!existsSync(agentPath(CACHE_FILE))) return [];
  try {
    const parsed = JSON.parse(readFileSync(agentPath(CACHE_FILE), 'utf-8')) as {
      models?: unknown;
    };
    return Array.isArray(parsed.models) ? (parsed.models as ProviderModelConfig[]) : [];
  } catch {
    return [];
  }
}

function saveCache(models: ProviderModelConfig[]): void {
  try {
    writeFileSync(
      agentPath(CACHE_FILE),
      JSON.stringify({ fetchedAt: new Date().toISOString(), models }, null, 2),
      'utf-8',
    );
  } catch {
    // Discovery still applies to this session; the next start refetches.
  }
}

// models.json is resolved by pi itself at request time; this only needs the
// endpoint and key early enough to populate an empty cache at startup.
function resolveConfigValue(raw: unknown): string | undefined {
  if (typeof raw !== 'string' || raw.length === 0) return undefined;
  if (raw.startsWith('!')) {
    try {
      return execSync(raw.slice(1), {
        encoding: 'utf-8',
        stdio: ['ignore', 'pipe', 'ignore'],
      }).trim();
    } catch {
      return undefined;
    }
  }
  if (raw.startsWith('$')) {
    const name = raw.startsWith('${') ? raw.slice(2, -1) : raw.slice(1);
    return process.env[name];
  }
  return raw;
}

function configuredEndpoint(): { baseUrl?: string; apiKey?: string } {
  if (!existsSync(agentPath('models.json'))) return {};
  try {
    const parsed = JSON.parse(readFileSync(agentPath('models.json'), 'utf-8')) as {
      providers?: Record<string, ModelsJsonProvider>;
    };
    const provider = parsed.providers?.[PROVIDER_ID];
    return {
      baseUrl: typeof provider?.baseUrl === 'string' ? provider.baseUrl : undefined,
      apiKey: resolveConfigValue(provider?.apiKey),
    };
  } catch {
    return {};
  }
}

async function fetchModels(
  baseUrl: string,
  apiKey: string | undefined,
  signal: AbortSignal,
): Promise<ProviderModelConfig[]> {
  const url = `${baseUrl.replace(/\/+$/, '')}/models`;
  const response = await fetch(url, {
    ...(apiKey ? { headers: { Authorization: `Bearer ${apiKey}` } } : {}),
    signal,
  });
  if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
  const payload = (await response.json()) as { data?: unknown };
  const rows = Array.isArray(payload.data) ? payload.data : [];
  const models = rows
    .map((row) => toModel(row as UpstreamModel))
    .filter((model): model is ProviderModelConfig => model !== undefined);
  // An empty or malformed catalog would wipe the provider's models.
  if (models.length === 0) throw new Error(`${url}: no chat models`);
  return models;
}

export default async function workbuddyModels(pi: ExtensionAPI): Promise<void> {
  let models = loadCache();

  // Endpoint and apiKey come from models.json; this registration only supplies
  // the catalog and the discovery hook.
  const register = (): void => {
    const endpoint = configuredEndpoint();
    const config: ProviderConfig = {
      // pi rejects custom models without a provider-level baseUrl, even though
      // models.json already carries the same endpoint.
      ...(endpoint.baseUrl ? { baseUrl: endpoint.baseUrl } : {}),
      refreshModels: async (context) => {
        if (!context.allowNetwork || !context.baseUrl) return models;
        const apiKey = context.credential?.type === 'api_key' ? context.credential.key : undefined;
        const fetched = await fetchModels(
          context.baseUrl,
          apiKey,
          AbortSignal.any([context.signal, AbortSignal.timeout(FETCH_TIMEOUT_MS)]),
        );
        models = fetched;
        saveCache(fetched);
        return fetched;
      },
      ...(models.length > 0 ? { models } : {}),
    };
    pi.registerProvider(PROVIDER_ID, config);
  };

  register();

  pi.registerCommand('workbuddy-refresh', {
    description: 'Refetch the workbuddy model catalog from the gateway.',
    handler: async (_args, ctx) => {
      const baseUrl = ctx.modelRegistry.getProvider(PROVIDER_ID)?.baseUrl;
      if (!baseUrl) {
        ctx.ui.notify('workbuddy is not configured.', 'error');
        return;
      }
      try {
        const fetched = await fetchModels(
          baseUrl,
          await ctx.modelRegistry.getApiKeyForProvider(PROVIDER_ID),
          AbortSignal.timeout(FETCH_TIMEOUT_MS),
        );
        models = fetched;
        saveCache(fetched);
        register();
        ctx.ui.notify(`Refreshed ${fetched.length} workbuddy models.`, 'info');
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        ctx.ui.notify(`Failed to refresh workbuddy models: ${message}`, 'error');
      }
    },
  });

  // Only interactive and RPC sessions refresh catalogs; list-models and one-shot
  // runs read the catalog as registered. Populate an empty cache here so the
  // first run after deployment sees the gateway's models too.
  if (models.length === 0 && !process.env.PI_OFFLINE) {
    const endpoint = configuredEndpoint();
    if (endpoint.baseUrl) {
      try {
        models = await fetchModels(
          endpoint.baseUrl,
          endpoint.apiKey,
          AbortSignal.timeout(FETCH_TIMEOUT_MS),
        );
        saveCache(models);
        register();
      } catch {
        // Gateway unreachable: the next launch or `/workbuddy-refresh` retries.
      }
    }
  }
}
