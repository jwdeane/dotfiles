/**
 * /session-id — print the current Pi session ID and directory, and copy them to the clipboard.
 */

import { copyToClipboard, type ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function sessionIdExtension(pi: ExtensionAPI) {
	pi.registerCommand("session-id", {
		description: "Print the current session ID and directory, and copy them to the clipboard",
		handler: async (_args, ctx) => {
			const sessionId = ctx.sessionManager.getSessionId();
			const details = `Session ID: ${sessionId}\nDirectory: ${ctx.cwd}`;
			try {
				await copyToClipboard(details);
				ctx.ui.notify(`${details}\n(copied to clipboard)`, "info");
			} catch (error) {
				const message = error instanceof Error ? error.message : String(error);
				ctx.ui.notify(`${details}\n(copy failed: ${message})`, "warning");
			}
		},
	});
}
