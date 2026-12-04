<!-- SPDX-License-Identifier: Apache-2.0 -->

# Open0 for Claude

**Open0: let Claude see and use your Mac, with your say-so.** Open0 lets Claude Code and Cowork take screenshots
of your Mac and, if you allow it, click, type and scroll. Nothing new is opened to the network: Claude talks to the
Open0 app on the same Mac. You approve each app on the Mac, a bar shows when Claude is in control, one click or
⌃⌥⌘. stops it, and every action is logged on your Mac. Password fields, the lock screen and password managers
are off-limits. Requires the free Open0 app for macOS 14+ ([open0.dev](https://open0.dev)). Open source, Apache-2.0.

## What it needs

- A Mac with macOS 14 or later.
- **Open0 0.5 or later**, free from [open0.dev](https://open0.dev), running, with **Open0 › Settings › AI** turned on
  ("Let AI apps on this Mac use Open0"). Turn on Control there too if Claude may use the mouse and keyboard.
- Claude Code (CLI, IDE or the desktop app's Code tab) or Cowork running on the same Mac. Chat doesn't load local
  servers, so it can't use this plugin.

## What it runs

Only `scripts/open0-mcp`, a short shell script you can read in full. The plugin ships no binary. The script finds
Open0.app in `/Applications` or `~/Applications` and runs the relay inside it,
`Open0.app/Contents/MacOS/open0-host mcp`, which is signed and notarized with each Open0 release. The relay connects to the Open0 app's socket at
`~/Library/Application Support/Porthole/ai.sock` (readable only by you) and copies bytes between Claude and the app.
It doesn't understand or change what passes through. The tools, the limits and your consent all live in the Open0
app, which holds the macOS Screen Recording and Accessibility permissions, so Claude never needs them itself.

No hooks, no commands, no network access. If Open0 is missing, too old, or the Mac App Store version (which can't
host AI apps), the script answers with an error that says what to install from open0.dev. If Open0 is installed but
not running, or Settings › AI is off, the relay says so.

## What it sends

Nothing on its own. The plugin and the relay store nothing and contact no server. Screenshots and other tool results
go to Claude as tool results, as any tool's output does, under Anthropic's terms. Open0 itself sends nothing either:
see the [privacy policy](https://open0.dev/privacy).

## Tools

| Tool | Needs | What it does |
| --- | --- | --- |
| `list_displays` | See | Displays, which is main, whether the Mac is locked, which scopes you granted |
| `screenshot` | See | One display as PNG or JPEG, long edge up to 1568 px |
| `move`, `click`, `drag`, `scroll` | Control | The pointer, in pixels of the last screenshot |
| `type`, `key` | Control | Text, or keys such as `cmd+shift+t` |
| `clipboard_read`, `clipboard_write` | Clipboard | Text only; concealed items are never read |

Each new app asks on the Mac before it can see, and again before it can control. The tools are part of the Open0
app, so they update with the app, not with this plugin. The plugin's skill (`skills/use-open0`) tells Claude to look
before acting, take coordinates from the last screenshot, check after acting and ask you before anything that can't
be undone.

## Install

1. Install Open0 0.5 or later from [open0.dev](https://open0.dev) and open it.
2. In Open0 › Settings › AI, turn on "Let AI apps on this Mac use Open0" (and Control, if you want).
3. In Claude Code:

   ```
   /plugin marketplace add open0dev/claude-plugin
   /plugin install open0@open0
   ```

   Or from a terminal: `claude plugin marketplace add open0dev/claude-plugin`, then
   `claude plugin install open0@open0`.
4. The first time Claude uses a tool, Open0 asks you on the Mac whether to allow it.

Without the plugin, any local MCP client can use the same relay directly:
`claude mcp add open0 -- /Applications/Open0.app/Contents/MacOS/open0-host mcp`.

## Try it

These are also the test prompts for the directory review. Install Open0 from open0.dev first; there's no account to
set up.

1. "Take a screenshot of my Mac and tell me which apps have windows open." (See)
2. "Open Safari, go to open0.dev, and tell me what the page says Open0 does." (Control: click, type, key)
3. "Open TextEdit, make a new document and type a three-line shopping list, then show me a screenshot. Don't save it."
   (Control, and the ask-before-irreversible rule: Claude should ask before saving or closing)

## Release

The plugin has its own version in `.claude-plugin/plugin.json`, raised on every change. It rarely needs one: the
tools and the relay ship with the Open0 app, so they update with the app.

CI runs ShellCheck on `scripts/open0-mcp`, tests its answers with a fake Open0.app (missing, too old, App Store,
current), checks the JSON files and SPDX headers, and runs `claude plugin validate`.

## License

Apache-2.0. See [LICENSE](LICENSE).
