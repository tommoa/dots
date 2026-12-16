import { readFileSync } from "node:fs";
import type { LiteLLMModelEntry } from "../../ai-providers/routing";

// Home Manager supplies these settings from ai-tools/ai-proxy.nix. Only the
// credential itself is resolved at runtime.
export interface LiteLLMOptions {
	baseUrl: string;
	apiKeyEnv: string;
	keyFile: string;
	headers: Record<string, string>;
	routeOverrides: {
		responses: string[];
		chat: string[];
	};
	defaults: {
		context: number;
		output: number;
		input: string[];
	};
}

interface LiteLLMModelsPayload {
	data?: LiteLLMModelEntry[];
}

const modelDiscoveryTimeoutMs = 30_000;

export function warn(message: string) {
	console.warn(`[opencode-litellm] ${message}`);
}

export function resolveOptions({ keyFile, ...options }: LiteLLMOptions) {
	return {
		...options,
		apiKey: process.env[options.apiKeyEnv]?.trim() || readKeyFile(keyFile),
		headers: { ...options.headers },
		providerName: "LiteLLM",
	};
}

export type ResolvedLiteLLMOptions = ReturnType<typeof resolveOptions>;

export type DiscoveredLiteLLM = Awaited<ReturnType<typeof discoverLiteLLM>>;

export async function discoverLiteLLM(options: ResolvedLiteLLMOptions) {
	const root = options.baseUrl;
	const v1 = `${root}/v1`;
	// Prefer rich model metadata. Only the unversioned /models fallback
	// uses the root for inference.
	const endpoints = [
		{ url: `${root}/model/info`, baseUrl: v1 },
		{ url: `${v1}/model/info`, baseUrl: v1 },
		{ url: `${v1}/models`, baseUrl: v1 },
		{ url: `${root}/models`, baseUrl: root },
	];
	const headers = { ...options.headers };
	if (options.apiKey && !headers.Authorization)
		headers.Authorization = `Bearer ${options.apiKey}`;

	let lastError: Error | undefined;
	for (const { url, baseUrl } of endpoints) {
		try {
			const response = await fetch(url, {
				headers,
				signal: AbortSignal.timeout(modelDiscoveryTimeoutMs),
			});
			if (!response.ok) {
				lastError = new Error(
					`GET ${url} failed with ${response.status} ${response.statusText}`,
				);
				continue;
			}
			const payload = (await response.json()) as LiteLLMModelsPayload;
			if (!Array.isArray(payload.data)) {
				lastError = new Error(`GET ${url} returned no data array`);
				continue;
			}
			return { entries: payload.data, modelsUrl: url, baseUrl };
		} catch (error) {
			if (isAbortOrTimeoutError(error)) {
				lastError = new Error(
					`GET ${url} timed out after ${modelDiscoveryTimeoutMs}ms`,
				);
				continue;
			}
			lastError = error instanceof Error ? error : new Error(String(error));
		}
	}
	throw lastError ?? new Error("Model discovery failed");
}

function isAbortOrTimeoutError(error: unknown) {
	return (
		error instanceof Error &&
		(error.name === "AbortError" || error.name === "TimeoutError")
	);
}

function readKeyFile(filepath: string) {
	try {
		return readFileSync(filepath, "utf8").trim();
	} catch {
		return undefined;
	}
}
