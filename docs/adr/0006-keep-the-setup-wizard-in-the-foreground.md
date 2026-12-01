# Keep the setup wizard in the foreground

Launch the bundled Bash wizard in the CLI’s foreground process group so it can read the operator’s terminal. Clear the screen only when output is a terminal to keep redirected output readable. Keep the staged procedure inside a function so Bash parses the entire procedure before showing the first prompt.

Swift handles Kite credentials after the wizard returns. The generic authoring template also supports visible Readline prompts and wraps its color escapes in `\001` and `\002` so Readline calculates the prompt width correctly. It prompts again when a double-quoted default would require interpreting shell escapes or expansion.
