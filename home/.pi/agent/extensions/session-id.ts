/**
 * /session-id — print the current Pi session ID and copy it to the clipboard.
 */

import { copyToClipboard, type ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function sessionIdExtension(pi: ExtensionAPI) {
	pi.registerCommand("session-id", {
		description: "Print the current session ID and copy it to the clipboard",
		handler: async (_args, ctx) => {
			const sessionId = ctx.sessionManager.getSessionId();
			try {
				await copyToClipboard(sessionId);
				ctx.ui.notify(`Session ID: ${sessionId} (copied to clipboard)`, "info");
			} catch (error) {
				const message = error instanceof Error ? error.message : String(error);
				ctx.ui.notify(`Session ID: ${sessionId} (copy failed: ${message})`, "warning");
			}
		},
	});
}
