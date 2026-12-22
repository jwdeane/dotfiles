/**
 * rex-open — open a file or URL on the Rex client across the Rex boundary.
 *
 * Pi may run on a remote machine (for example mighty) while the Rex app is on
 * another (for example mair). `rex open` sends a file through the terminal to
 * the client and opens it in its default app, or opens a URL in its browser.
 *
 *   /rex-open                      open the file shown in the pane to the left
 *   /rex-open path/or/url          open an explicit path (relative to cwd) or URL
 *   /rex-open --client mair PATH   choose a Rex client explicitly
 *
 * The `rex_open` tool exposes the same behavior to the agent.
 */

import { execFile } from "node:child_process";
import { existsSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { isAbsolute, join, resolve } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

const REX_OPEN_TIMEOUT_MS = Number(process.env.REX_OPEN_TIMEOUT_MS) || 120_000;
const REX_QUERY_TIMEOUT_MS = 15_000;

type CommandResult = { code: number; stdout: string; stderr: string };

type FileCandidate = { path: string; blockId: string };

type LayoutNode = {
	rect?: number[];
	block_id?: string;
	split?: { before?: LayoutNode; after?: LayoutNode };
};

type WindowInfo = {
	window_id?: string;
	layers?: Array<{ layout?: LayoutNode; blocks?: Array<{ block_id?: string }> }>;
};

function rexBin(): string {
	return process.env.REX_BIN || "rex";
}

function runRex(args: string[], options: { cwd?: string; timeoutMs?: number } = {}): Promise<CommandResult> {
	return new Promise((resolvePromise) => {
		execFile(
			rexBin(),
			args,
			{
				cwd: options.cwd,
				env: process.env,
				timeout: options.timeoutMs ?? REX_QUERY_TIMEOUT_MS,
				maxBuffer: 32 * 1024 * 1024,
			},
			(error, stdout, stderr) => {
				if (!error) {
					resolvePromise({ code: 0, stdout: stdout ?? "", stderr: stderr ?? "" });
					return;
				}
				const rawCode = (error as { code?: unknown }).code;
				resolvePromise({
					code: typeof rawCode === "number" ? rawCode : 1,
					stdout: stdout ?? "",
					stderr: stderr || error.message,
				});
			},
		);
	});
}

function parseJson<T>(text: string): T | undefined {
	try {
		return JSON.parse(text) as T;
	} catch {
		return undefined;
	}
}

function compact(text: string): string {
	return text
		.trim()
		.split(/\n+/)
		.filter(Boolean)
		.join(" · ");
}

function expandHome(path: string): string {
	if (path === "~") return homedir();
	if (path.startsWith("~/")) return join(homedir(), path.slice(2));
	return path;
}

function existingFile(path: string): string | undefined {
	try {
		const expanded = expandHome(path);
		const stat = statSync(expanded);
		return stat.isFile() ? expanded : undefined;
	} catch {
		return undefined;
	}
}

function stripAnsi(text: string): string {
	return text
		.replace(/\x1b\][^\x07]*(?:\x07|\x1b\\)/g, "")
		.replace(/\x1b\[[0-9;?]*[ -/]*[@-~]/g, "");
}

function cleanCandidate(raw: string): string {
	return raw
		.trim()
		.replace(/^[`"'\[]+|[`"'\]×+›]+$/g, "")
		.replace(/[.,;:)\]}]+$/g, "")
		.trim();
}

function filesInText(text: string, baseDir?: string): string[] {
	const found: string[] = [];
	const seen = new Set<string>();

	const add = (candidate: string, base?: string): void => {
		const cleaned = cleanCandidate(candidate);
		if (!cleaned) return;
		const expanded = expandHome(cleaned);
		let absolute: string | undefined;
		if (isAbsolute(expanded)) absolute = expanded;
		else if (base) absolute = resolve(base, expanded);
		if (!absolute) return;
		const file = existingFile(absolute);
		if (file && !seen.has(file)) {
			seen.add(file);
			found.push(file);
		}
	};

	const lines = stripAnsi(text)
		.split(/\r?\n/)
		.map((line) => line.trim())
		.filter(Boolean);

	// Codex file preview shows the filename followed by "in /path/to/dir/".
	for (let i = 0; i < lines.length; i++) {
		const match = lines[i].match(/^in\s+(.+?)\s*$/);
		if (!match) continue;
		const dir = expandHome(match[1].trim().replace(/\/+$/, ""));
		for (let j = i - 1; j >= Math.max(0, i - 6); j--) {
			const line = lines[j];
			if (/^(No preview|esc close|p show path)/i.test(line)) continue;
			if (line.startsWith("/") || line.startsWith("~/")) continue;
			add(resolve(dir, cleanCandidate(line)));
		}
	}

	for (const line of lines) {
		const cleaned = cleanCandidate(line);
		if (cleaned.startsWith("/") || cleaned.startsWith("~/")) add(cleaned, baseDir);
		for (const match of line.matchAll(/(?:^|[\s("'`])((?:~|\.{1,2})?\/[^\s)"'`]+)/g)) {
			add(match[1], baseDir);
		}
		if (/^[^\s/]+\.[A-Za-z0-9]{1,10}$/.test(cleaned)) add(cleaned, baseDir);
	}

	return found;
}

function collectLayout(node: LayoutNode | undefined, out: Map<string, number[]>): void {
	if (!node || typeof node !== "object") return;
	if (typeof node.block_id === "string" && Array.isArray(node.rect)) out.set(node.block_id, node.rect);
	if (node.split) {
		collectLayout(node.split.before, out);
		collectLayout(node.split.after, out);
	}
}

function leftBlocks(session: { windows?: WindowInfo[] }, windowId: string | undefined, currentId: string) {
	let fallbackWindow: WindowInfo | undefined;
	const candidates: Array<{ blockId: string; rect: number[] }> = [];

	for (const window of session.windows ?? []) {
		if (windowId && window.window_id !== windowId) continue;
		fallbackWindow ??= window;
		for (const layer of window.layers ?? []) {
			const rects = new Map<string, number[]>();
			collectLayout(layer.layout, rects);
			const currentRect = rects.get(currentId);
			if (!currentRect) continue;
			for (const [blockId, rect] of rects) {
				if (blockId === currentId) continue;
				if (rect[0] + rect[2] <= currentRect[0] + 1e-6) {
					candidates.push({ blockId, rect });
				}
			}
			if (candidates.length > 0) break;
		}
		if (candidates.length > 0) break;
	}

	if (candidates.length === 0 && fallbackWindow) {
		// No pane to the left: fall back to the other panes in the window.
		for (const layer of fallbackWindow.layers ?? []) {
			const rects = new Map<string, number[]>();
			collectLayout(layer.layout, rects);
			for (const [blockId, rect] of rects) {
				if (blockId !== currentId) candidates.push({ blockId, rect });
			}
		}
	}

	// Nearest to the left first.
	candidates.sort((a, b) => b.rect[0] + b.rect[2] - (a.rect[0] + a.rect[2]));
	return candidates.map((candidate) => candidate.blockId);
}

async function paneCwd(blockId: string): Promise<string | undefined> {
	const result = await runRex(["block", "call", "-b", blockId, "process", "{}"]);
	if (result.code !== 0) return undefined;
	const data = parseJson<{
		foreground?: { cwd?: string };
		ancestors?: Array<{ cwd?: string }>;
	}>(result.stdout);
	return data?.foreground?.cwd ?? data?.ancestors?.[0]?.cwd;
}

async function findLeftPaneFiles(): Promise<{ candidates: FileCandidate[]; error?: string }> {
	const blockId = process.env.REX_BLOCK;
	if (!blockId) return { candidates: [], error: "REX_BLOCK is not set; pass a path or URL instead." };

	const inspectBlock = await runRex(["block", "inspect", blockId, "--json"]);
	if (inspectBlock.code !== 0) {
		return { candidates: [], error: compact(inspectBlock.stderr || inspectBlock.stdout || "rex block inspect failed") };
	}
	const blockInfo = parseJson<{
		session_id?: string;
		block?: { window_id?: string };
	}>(inspectBlock.stdout);
	const sessionId = blockInfo?.session_id;
	const windowId = blockInfo?.block?.window_id;
	if (!sessionId) return { candidates: [], error: "Could not determine the current Rex session." };

	const inspectSession = await runRex(["session", "inspect", sessionId, "--json"]);
	if (inspectSession.code !== 0) {
		return { candidates: [], error: compact(inspectSession.stderr || inspectSession.stdout || "rex session inspect failed") };
	}
	const session = parseJson<{ windows?: WindowInfo[] }>(inspectSession.stdout);
	if (!session) return { candidates: [], error: "Could not read the Rex session layout." };

	const candidates: FileCandidate[] = [];
	const seen = new Set<string>();
	for (const siblingId of leftBlocks(session, windowId, blockId)) {
		const capture = await runRex(["capture", "-b", siblingId, "--trim"]);
		if (capture.code !== 0) continue;
		const cwd = await paneCwd(siblingId);
		for (const path of filesInText(capture.stdout, cwd)) {
			if (seen.has(path)) continue;
			seen.add(path);
			candidates.push({ path, blockId: siblingId });
		}
	}

	if (candidates.length === 0) {
		return { candidates, error: "No file path found in the adjacent pane; pass a path or URL." };
	}
	return { candidates };
}

async function resolveClient(clientArg?: string): Promise<{ id?: string; label?: string }> {
	if (clientArg) return { id: clientArg, label: clientArg };
	if (process.env.REX_CLIENT) return { id: process.env.REX_CLIENT, label: process.env.REX_CLIENT };

	const blockId = process.env.REX_BLOCK;
	if (!blockId) return {};

	const inspect = await runRex(["block", "inspect", blockId, "--json"]);
	if (inspect.code !== 0) return {};
	const info = parseJson<{ block?: { owner?: string } }>(inspect.stdout);
	const owner = info?.block?.owner;
	if (!owner) return {};

	const clients = await runRex(["client", "ls", "--json"]);
	let label = owner;
	if (clients.code === 0) {
		const list = parseJson<{ clients?: Array<{ client_id?: string; info?: { label?: string } }> }>(clients.stdout);
		const match = list?.clients?.find((client) => client.client_id === owner);
		if (match?.info?.label) label = match.info.label;
	}
	return { id: owner, label };
}

function resolveOpenTarget(raw: string, cwd: string): { kind: "url" | "file"; value: string } {
	const trimmed = raw.trim().replace(/^["'`](.*)["'`]$/, "$1");
	if (/^[A-Za-z][A-Za-z0-9+.-]*:/.test(trimmed) && !/^[A-Za-z]:[\\/]/.test(trimmed)) {
		return { kind: "url", value: trimmed };
	}
	const expanded = expandHome(trimmed);
	const absolute = isAbsolute(expanded) ? expanded : resolve(cwd, expanded);
	if (!existsSync(absolute)) throw new Error(`No such file: ${absolute}`);
	if (!statSync(absolute).isFile()) throw new Error(`Not a file: ${absolute}`);
	return { kind: "file", value: absolute };
}

async function openOnClient(
	target: string,
	options: { client?: string; cwd?: string },
): Promise<{ clientId?: string; clientLabel?: string }> {
	const client = await resolveClient(options.client);
	const args: string[] = [];
	if (client.id) args.push("-C", client.id);
	args.push("open", "--", target);
	const result = await runRex(args, { cwd: options.cwd, timeoutMs: REX_OPEN_TIMEOUT_MS });
	if (result.code !== 0) {
		throw new Error(compact(result.stderr || result.stdout || `rex open exited with ${result.code}`));
	}
	return { clientId: client.id, clientLabel: client.label };
}

function parseClientFlag(args: string): { client?: string; rest: string } {
	const rest = args.trim();
	const match = rest.match(/^(?:--client|-C)(?:=|\s+)(\S+)(?:\s+|$)/);
	if (!match) return { rest };
	return { client: match[1], rest: rest.slice(match[0].length).trim() };
}

async function chooseInferredTarget(
	ctx: ExtensionContext,
	interactive: boolean,
): Promise<{ target?: string; error?: string }> {
	const { candidates, error } = await findLeftPaneFiles();
	if (candidates.length === 0) {
		if (interactive && ctx.hasUI) {
			const entered = await ctx.ui.input("Open on Rex client (path or URL):", "");
			if (!entered?.trim()) return { error: error ?? "No target selected." };
			return { target: entered.trim() };
		}
		return { error: error ?? "No file found in the adjacent pane." };
	}
	if (candidates.length === 1) return { target: candidates[0].path };
	if (interactive && ctx.hasUI) {
		const choice = await ctx.ui.select(
			"Open which file on the Rex client?",
			candidates.map((candidate) => candidate.path),
		);
		if (!choice) return { error: "Cancelled." };
		return { target: choice };
	}
	return {
		error: `Found several files; pass one explicitly: ${candidates.map((candidate) => candidate.path).join(", ")}`,
	};
}

export default function rexOpenExtension(pi: ExtensionAPI) {
	pi.registerCommand("rex-open", {
		description: "Open a file or URL on the Rex client (default: file shown in the pane to the left)",
		handler: async (args, ctx) => {
			const { client, rest } = parseClientFlag(args);
			try {
				let target: string;
				if (rest) {
					target = resolveOpenTarget(rest, ctx.cwd).value;
				} else {
					const inferred = await chooseInferredTarget(ctx, true);
					if (!inferred.target) {
						ctx.ui.notify(inferred.error ?? "Nothing to open.", "warning");
						return;
					}
					target = resolveOpenTarget(inferred.target, ctx.cwd).value;
				}
				const opened = await openOnClient(target, { client, cwd: ctx.cwd });
				const where = opened.clientLabel ? ` on ${opened.clientLabel}` : " on the Rex client";
				ctx.ui.notify(`Opened ${target}${where}`, "info");
			} catch (error) {
				const message = error instanceof Error ? error.message : String(error);
				ctx.ui.notify(message, "error");
			}
		},
	});

	pi.registerTool({
		name: "rex_open",
		label: "Open on Rex client",
		description:
			"Open a file from this machine or a URL on the Rex client across the Rex boundary (for example, open a file shown in the pane to the left on the laptop's default app). Omit target to use the file shown in the adjacent pane (prefers the pane to the left).",
		parameters: Type.Object({
			target: Type.Optional(
				Type.String({
					description:
						"File path on this machine (absolute, ~/..., or relative to the working directory) or URL. Omit to detect the file shown in the pane to the left.",
				}),
			),
			client: Type.Optional(
				Type.String({
					description: "Rex client label or ID. Defaults to the client that owns this pane.",
				}),
			),
		}),
		async execute(_toolCallId, params, _signal, _onUpdate, ctx) {
			try {
				let target: string;
				if (params.target?.trim()) {
					target = resolveOpenTarget(params.target, ctx.cwd).value;
				} else {
					const inferred = await chooseInferredTarget(ctx, false);
					if (!inferred.target) {
						return {
							content: [{ type: "text", text: inferred.error ?? "No file found in the adjacent pane." }],
							details: { opened: false },
						};
					}
					target = resolveOpenTarget(inferred.target, ctx.cwd).value;
				}
				const opened = await openOnClient(target, { client: params.client, cwd: ctx.cwd });
				const where = opened.clientLabel ? ` on ${opened.clientLabel}` : " on the Rex client";
				return {
					content: [{ type: "text", text: `Opened ${target}${where}` }],
					details: { opened: true, target, client: opened.clientId ?? opened.clientLabel ?? null },
				};
			} catch (error) {
				const message = error instanceof Error ? error.message : String(error);
				return {
					content: [{ type: "text", text: `Failed to open: ${message}` }],
					details: { opened: false, error: message },
				};
			}
		},
	});
}
