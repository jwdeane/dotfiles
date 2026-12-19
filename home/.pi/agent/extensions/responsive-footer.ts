/**
 * Responsive footer for narrow terminals (for example Pi inside the Rex mobile app).
 *
 * The built-in footer keeps session stats and the active model on one line and drops
 * the model whenever the stats fill the width. It also truncates the directory line
 * from the end, which can hide the git branch or worktree name. This footer keeps the
 * built-in layout when everything fits, but wraps the model onto its own line and
 * preserves the branch on narrow widths.
 */

import { isAbsolute, relative, resolve, sep } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";

type FooterTheme = {
	fg(color: string, text: string): string;
	bold(text: string): string;
};

type FooterData = {
	getGitBranch(): string | null;
	getExtensionStatuses(): ReadonlyMap<string, string>;
	getAvailableProviderCount(): number;
	onBranchChange(callback: () => void): () => void;
};

function sanitizeStatusText(text: string): string {
	return text
		.replace(/[\r\n\t]/g, " ")
		.replace(/ +/g, " ")
		.trim();
}

function formatTokens(count: number): string {
	if (count < 1000) return count.toString();
	if (count < 10000) return `${(count / 1000).toFixed(1)}k`;
	if (count < 1000000) return `${Math.round(count / 1000)}k`;
	if (count < 10000000) return `${(count / 1000000).toFixed(1)}M`;
	return `${Math.round(count / 1000000)}M`;
}

function formatCwd(cwd: string, home: string | undefined): string {
	if (!home) return cwd;
	const resolvedCwd = resolve(cwd);
	const resolvedHome = resolve(home);
	const relativeToHome = relative(resolvedHome, resolvedCwd);
	const isInsideHome =
		relativeToHome === "" ||
		(relativeToHome !== ".." && !relativeToHome.startsWith(`..${sep}`) && !isAbsolute(relativeToHome));
	if (!isInsideHome) return cwd;
	return relativeToHome === "" ? "~" : `~${sep}${relativeToHome}`;
}

type UsageTotals = {
	input: number;
	output: number;
	cacheRead: number;
	cacheWrite: number;
	cost: number;
	latestCacheHitRate?: number;
};

function collectUsage(entries: ReturnType<ExtensionContext["sessionManager"]["getEntries"]>): UsageTotals {
	const totals: UsageTotals = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cost: 0 };

	const add = (usage: any) => {
		if (!usage) return;
		totals.input += usage.input ?? 0;
		totals.output += usage.output ?? 0;
		totals.cacheRead += usage.cacheRead ?? 0;
		totals.cacheWrite += usage.cacheWrite ?? 0;
		totals.cost += usage.cost?.total ?? 0;
	};

	for (const entry of entries) {
		if (entry.type === "usage") {
			add(entry.usage);
		} else if (entry.type === "message" && entry.message.role === "assistant") {
			const usage = entry.message.usage;
			add(usage);
			const promptTokens = (usage.input ?? 0) + (usage.cacheRead ?? 0) + (usage.cacheWrite ?? 0);
			totals.latestCacheHitRate = promptTokens > 0 ? ((usage.cacheRead ?? 0) / promptTokens) * 100 : undefined;
		} else if (entry.type === "message" && entry.message.role === "toolResult" && entry.message.usage) {
			add(entry.message.usage);
		} else if ((entry.type === "branch_summary" || entry.type === "compaction") && entry.usage) {
			add(entry.usage);
		}
	}

	return totals;
}

function getRoutedModel(ctx: ExtensionContext): { id: string; thinkingLevel?: string } | undefined {
	const model = ctx.model;
	if (!model || model.api !== "pi-virtual") return undefined;
	const entries = ctx.sessionManager.getEntries();
	for (let i = entries.length - 1; i >= 0; i--) {
		const entry = entries[i];
		if (entry.type !== "message" || entry.message.role !== "assistant") continue;
		const message = entry.message;
		if (message.stopReason === "error" || message.stopReason === "aborted") continue;
		if (message.api === "pi-virtual") return undefined;
		return { id: message.model, thinkingLevel: message.thinkingLevel };
	}
	return undefined;
}

function choosePwdSuffix(branchPart: string, sessionPart: string, width: number): string {
	if (!sessionPart) return branchPart;
	// Keep the branch intact and only include the session name when a useful slice
	// of the path still fits beside it.
	const both = branchPart + sessionPart;
	if (visibleWidth(both) + 4 <= width) return both;
	return branchPart;
}

function renderPwdLine(
	cwd: string,
	branch: string | null,
	sessionName: string | undefined,
	width: number,
	theme: FooterTheme,
): string {
	const home = process.env.HOME || process.env.USERPROFILE;
	const pwd = formatCwd(cwd, home);
	const branchPart = branch ? ` (${branch})` : "";
	const sessionPart = sessionName ? ` • ${sessionName}` : "";
	const full = pwd + branchPart + sessionPart;

	if (visibleWidth(full) <= width) {
		return theme.fg("dim", full);
	}

	const suffix = choosePwdSuffix(branchPart, sessionPart, width);
	const suffixWidth = visibleWidth(suffix);

	if (suffixWidth >= width) {
		// Even the branch/session suffix does not fit: show it instead of throwing
		// it away behind a truncated path.
		const preferred = branchPart || sessionPart || pwd;
		return theme.fg("dim", truncateToWidth(preferred.trimStart(), width, "..."));
	}

	const pathBudget = width - suffixWidth;
	if (pathBudget <= 0) {
		return theme.fg("dim", truncateToWidth(suffix.trimStart(), width, "..."));
	}

	const truncatedPath = truncateToWidth(pwd, pathBudget, "…");
	return theme.fg("dim", truncatedPath + suffix);
}

function renderFooter(
	ctx: ExtensionContext,
	pi: ExtensionAPI,
	theme: FooterTheme,
	footerData: FooterData,
	width: number,
): string[] {
	const safeWidth = Math.max(1, width);
	const state = ctx.model;
	const { input, output, cacheRead, cacheWrite, cost, latestCacheHitRate } = collectUsage(
		ctx.sessionManager.getEntries(),
	);
	const contextUsage = ctx.getContextUsage();
	const contextWindow = contextUsage?.contextWindow ?? state?.contextWindow ?? 0;
	const contextPercentValue = contextUsage?.percent ?? 0;
	const contextPercent = contextUsage?.percent !== null ? contextPercentValue.toFixed(1) : "?";

	const pwdLine = renderPwdLine(
		ctx.sessionManager.getCwd(),
		footerData.getGitBranch(),
		ctx.sessionManager.getSessionName(),
		safeWidth,
		theme,
	);

	const statsParts: string[] = [];
	if (input) statsParts.push(`↑${formatTokens(input)}`);
	if (output) statsParts.push(`↓${formatTokens(output)}`);
	if (cacheRead) statsParts.push(`R${formatTokens(cacheRead)}`);
	if (cacheWrite) statsParts.push(`W${formatTokens(cacheWrite)}`);
	if ((cacheRead > 0 || cacheWrite > 0) && latestCacheHitRate !== undefined) {
		statsParts.push(`CH${latestCacheHitRate.toFixed(1)}%`);
	}
	if (cost) statsParts.push(`$${cost.toFixed(3)}`);

	const settings = pi.getSettings();
	const autoCompactEnabled = settings.compaction?.enabled ?? true;
	const autoIndicator = autoCompactEnabled ? " (auto)" : "";
	const contextPercentDisplay =
		contextPercent === "?"
			? `?/${formatTokens(contextWindow)}${autoIndicator}`
			: `${contextPercent}%/${formatTokens(contextWindow)}${autoIndicator}`;
	const contextPercentStr =
		contextPercentValue > 90
			? theme.fg("error", contextPercentDisplay)
			: contextPercentValue > 70
				? theme.fg("warning", contextPercentDisplay)
				: contextPercentDisplay;
	statsParts.push(contextPercentStr);

	if (process.env.PI_EXPERIMENTAL === "1") {
		statsParts.push(`${theme.fg("dim", "•")} ${theme.bold(theme.fg("warning", "xp"))}`);
	}

	let statsLeft = statsParts.join(" ");
	if (visibleWidth(statsLeft) > safeWidth) {
		statsLeft = truncateToWidth(statsLeft, safeWidth, "...");
	}

	const modelName = state?.id || "no-model";
	let modelRight = modelName;
	if (state?.reasoning) {
		const thinkingLevel = ctx.thinkingLevel || "off";
		modelRight =
			thinkingLevel === "off" ? `${modelName} • thinking off` : `${modelName} • ${thinkingLevel}`;
	}
	const routed = getRoutedModel(ctx);
	if (routed) {
		const level = routed.thinkingLevel ? ` • ${routed.thinkingLevel}` : "";
		modelRight += ` → ${routed.id}${level}`;
	}

	let rightSide = modelRight;
	if (footerData.getAvailableProviderCount() > 1 && state) {
		const withProvider = `(${state.provider}) ${modelRight}`;
		if (visibleWidth(withProvider) <= safeWidth) {
			rightSide = withProvider;
		}
	}

	const statsLeftWidth = visibleWidth(statsLeft);
	const rightSideWidth = visibleWidth(rightSide);
	const minPadding = 2;
	const totalNeeded = statsLeftWidth + minPadding + rightSideWidth;

	const lines: string[] = [pwdLine];

	if (totalNeeded <= safeWidth) {
		const padding = " ".repeat(safeWidth - statsLeftWidth - rightSideWidth);
		lines.push(theme.fg("dim", statsLeft) + theme.fg("dim", padding + rightSide));
	} else {
		// Not enough horizontal room: give the model and stats their own lines
		// instead of truncating the model away.
		const modelLine = truncateToWidth(rightSide, safeWidth, "");
		lines.push(theme.fg("dim", modelLine));
		lines.push(theme.fg("dim", statsLeft));
	}

	const extensionStatuses = footerData.getExtensionStatuses();
	if (extensionStatuses.size > 0) {
		const statusLine = Array.from(extensionStatuses.entries())
			.sort(([a], [b]) => a.localeCompare(b))
			.map(([, text]) => sanitizeStatusText(text))
			.join(" ");
		lines.push(truncateToWidth(statusLine, safeWidth, theme.fg("dim", "...")));
	}

	return lines;
}

export default function (pi: ExtensionAPI) {
	let activeTui: { requestRender(): void } | undefined;

	const requestRender = () => activeTui?.requestRender();

	pi.on("session_start", async (_event, ctx) => {
		if (ctx.mode !== "tui") return;
		ctx.ui.setFooter((tui, theme, footerData) => {
			activeTui = tui;
			const unsubscribeBranch = footerData.onBranchChange(() => tui.requestRender());
			return {
				dispose() {
					unsubscribeBranch();
					if (activeTui === tui) activeTui = undefined;
				},
				invalidate() {},
				render(width: number): string[] {
					return renderFooter(ctx, pi, theme, footerData, width);
				},
			};
		});
	});

	pi.on("model_select", requestRender);
	pi.on("thinking_level_select", requestRender);
	pi.on("session_info_changed", requestRender);
	pi.on("session_compact", requestRender);
	pi.on("session_tree", requestRender);
}
