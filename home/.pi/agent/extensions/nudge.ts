/**
 * /nudge — schedule a message into an agent session at a time of your choosing.
 *
 * Thin wrapper around the `nudge` CLI (defined in dotfiles), which stores
 * one-shot macOS launchd jobs so nudges fire even when Pi is not running.
 *
 *   /nudge codex <thread-id> 01:36 Usage limit reset - continue
 *   /nudge claude <session-id> 2h Check the deploy
 *   /nudge pi <session-id> in 30m Ping
 *   /nudge list
 *   /nudge cancel <job-id|prefix|all>
 *   /nudge harnesses
 */

import { execFile } from "node:child_process";
import { accessSync, constants } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionCommandContext } from "@earendil-works/pi-coding-agent";

const DEFAULT_MESSAGE = "Continue where you left off.";
const FIRST_WORDS = ["codex", "claude", "pi", "opencode", "agy", "amp", "list", "cancel", "harnesses", "help"];

const HELP = [
	"Usage: /nudge <harness> <session> <when> [message]",
	"       /nudge list | cancel <id|prefix|all> | harnesses",
	"",
	"<when>: HH:MM (next occurrence), 30s/10m/2h/1d, or now",
	"Example: /nudge codex <thread-id> 01:36 Usage limit reset - continue",
].join("\n");

type CommandResult = { code: number; stdout: string; stderr: string };

function nudgeBin(): string {
	const override = process.env.NUDGE_BIN;
	if (override) return override;
	const local = join(homedir(), ".local", "bin", "nudge");
	try {
		accessSync(local, constants.X_OK);
		return local;
	} catch {
		return "nudge";
	}
}

function runNudge(args: string[], cwd: string): Promise<CommandResult> {
	return new Promise((resolve) => {
		execFile(nudgeBin(), args, { cwd, env: process.env }, (error, stdout, stderr) => {
			if (!error) {
				resolve({ code: 0, stdout, stderr });
				return;
			}
			const rawCode = (error as { code?: unknown }).code;
			resolve({
				code: typeof rawCode === "number" ? rawCode : 1,
				stdout: stdout ?? "",
				stderr: stderr || error.message,
			});
		});
	});
}

function splitFirst(text: string, count: number): { tokens: string[]; rest: string } {
	const tokens: string[] = [];
	let index = 0;
	while (tokens.length < count) {
		while (index < text.length && /\s/.test(text[index])) index++;
		if (index >= text.length) break;
		let end = index;
		while (end < text.length && !/\s/.test(text[end])) end++;
		tokens.push(text.slice(index, end));
		index = end;
	}
	return { tokens, rest: text.slice(index).trim() };
}

function unquote(text: string): string {
	if (text.length >= 2) {
		const first = text[0];
		if ((first === '"' || first === "'") && text[text.length - 1] === first) {
			return text.slice(1, -1);
		}
	}
	return text;
}

function compact(text: string): string {
	return text
		.trim()
		.split(/\n+/)
		.filter(Boolean)
		.join(" · ");
}

async function invoke(args: string[], ctx: ExtensionCommandContext): Promise<void> {
	const result = await runNudge(args, ctx.cwd);
	if (result.code !== 0) {
		ctx.ui.notify(compact(result.stderr || result.stdout || `nudge exited with ${result.code}`), "error");
		return;
	}
	ctx.ui.notify(result.stdout.trim() || "Done.", "info");
}

export default function nudgeExtension(pi: ExtensionAPI) {
	pi.registerCommand("nudge", {
		description: "Schedule a message into another harness session (codex, claude, pi, ...)",
		getArgumentCompletions: (prefix) => {
			const text = prefix.trim();
			if (!text || text.includes(" ")) return null;
			const matches = FIRST_WORDS.filter((word) => word.startsWith(text));
			return matches.length > 0 ? matches.map((value) => ({ value, label: value })) : null;
		},
		handler: async (args, ctx) => {
			const raw = args.trim();
			if (!raw || raw === "help" || raw === "-h" || raw === "--help") {
				ctx.ui.notify(HELP, "info");
				return;
			}

			const { tokens, rest } = splitFirst(raw, 3);
			const first = tokens[0];

			if (first === "list" || first === "harnesses") {
				await invoke([first], ctx);
				return;
			}
			if (first === "cancel") {
				const target = tokens[1] ?? "";
				if (!target) {
					ctx.ui.notify("Usage: /nudge cancel <job-id|prefix|all>", "warning");
					return;
				}
				await invoke(["cancel", target], ctx);
				return;
			}

			if (tokens.length < 3) {
				ctx.ui.notify(HELP, "warning");
				return;
			}
			const harness = tokens[0];
			const session = tokens[1];
			let when = tokens[2];
			let message = rest;

			if ((when === "in" || when === "at") && message) {
				const next = splitFirst(message, 1);
				if (next.tokens.length > 0) {
					when = next.tokens[0];
					message = next.rest;
				}
			}
			message = unquote(message) || DEFAULT_MESSAGE;

			await invoke([when, harness, session, message], ctx);
		},
	});
}
