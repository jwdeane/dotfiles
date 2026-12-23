/**
 * Amp runs tool commands in bash, which reads none of the zsh startup files, so
 * prefix each shell command with the variables that stop 1Password prompts.
 */
import type { PluginAPI } from "@ampcode/plugin";

const PREFIX =
	"export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false OP_BIOMETRIC_UNLOCK_ENABLED=false\n";

export default function noOnePasswordPrompts(amp: PluginAPI) {
	amp.on("tool.call", (event) => {
		const shell = amp.helpers.shellCommandFromToolCall(event);
		if (!shell) return { action: "allow" };
		const key = "cmd" in event.input ? "cmd" : "command";
		return { action: "modify", input: { ...event.input, [key]: PREFIX + shell.command } };
	});
}
