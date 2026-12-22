/**
 * Pi tool shells inherit this process's environment, so set the variables that
 * stop them raising a 1Password prompt. See scripts/test-agent-env.sh.
 */
export default function noOnePasswordPromptsExtension() {
	Object.assign(process.env, {
		GIT_CONFIG_COUNT: "1",
		GIT_CONFIG_KEY_0: "commit.gpgsign",
		GIT_CONFIG_VALUE_0: "false",
		OP_BIOMETRIC_UNLOCK_ENABLED: "false",
	});
}
