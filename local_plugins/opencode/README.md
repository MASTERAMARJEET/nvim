# opencode.nvim

A local Neovim plugin that connects the OpenCode TUI to the active Neovim
buffer and selection. It launches OpenCode in a Snacks terminal, shares editor
context through OpenCode's native editor-context WebSocket, and can add file
mentions to the TUI prompt without submitting them.

## Features

- Open `opencode -c` in a right split.
- Share the active file and Visual selection with the TUI as editor context.
- Insert the selected file/range into the TUI prompt without submitting.
- Expose active OpenCode sessions for statusline integrations.
- Configure or disable each default keymap.

## Requirements

- Neovim 0.10 or newer (LuaJIT and `vim.uv` are required).
- The OpenCode CLI (`opencode`) on `PATH`.
- [snacks.nvim](https://github.com/folke/snacks.nvim), with its terminal module
  available.
- An OpenCode CLI/TUI build that supports the editor-context WebSocket exposed
  via `OPENCODE_EDITOR_SSE_PORT`. There is no stable minimum OpenCode version:
  this is an internal protocol, not a versioned public API.

`:checkhealth opencode` reports the Neovim version, detected OpenCode CLI
version, required Snacks terminal, bridge state, and connected TUI clients. It
cannot guarantee protocol compatibility because OpenCode does not publish a
stable compatibility contract for this integration.

## Setup with lazy.nvim

This repository uses the plugin directly from `local_plugins/opencode`:

```lua
{
  dir = vim.fn.stdpath("config") .. "/local_plugins/opencode",
  name = "opencode",
  dependencies = { "folke/snacks.nvim" },
  opts = {
    keymaps = {
      n = {
        open_split = "<leader>oo",
      },
      x = {
        mention_selection = "<leader>om",
      },
    },
  },
  config = function(_, opts)
    require("opencode").setup(opts)
  end,
}
```

The same plugin can be installed from a separate repository in the future by
replacing `dir` with its repository source. The module API remains
`require("opencode")`.

The plugin source is self-contained in `local_plugins/opencode/`. The file
`lua/plugins/opencode.lua` in this Neovim config is only its LazyVim adapter;
it can be removed when the plugin gets its own repository.

For another plugin manager, add this directory to Neovim's `runtimepath` and
call setup:

```lua
require("opencode").setup({
  keymaps = {
      n = {
        open_split = "<leader>oo",
      },
      x = {
        mention_selection = "<leader>om",
      },
  },
})
```

## Keymaps

| Mode-specific option | Default | Description |
| --- | --- | --- |
| `keymaps.n.open_split` | `<leader>oo` | Normal: open `opencode -c` in a right split. |
| `keymaps.x.mention_selection` | `<leader>om` | Visual: add the selection to the TUI prompt. |

Set an individual mapping to `false` to disable it:

```lua
opts = {
  keymaps = {
    n = {
      open_split = "<leader>oc",
    },
  },
}
```

The mention mappings do **not** submit the prompt. They add a native OpenCode
file/range mention and focus the OpenCode split in terminal input mode. If it is
not already open, the plugin opens it; a mention issued before the TUI connects
is queued until initialization completes.

## Launch options

The default command and window geometry can be overridden in `setup()`:

```lua
require("opencode").setup({
  command = { "opencode", "-c", "--some-option" },
  windows = {
    split = {
      position = "left",
      width = 48,
    },
  },
  keymaps = {},
})
```

`command` is passed to `Snacks.terminal` as an argv list (not a shell string).
`windows.split` is merged with the defaults and passed as the Snacks terminal
`win` options. Snacks supports numeric or callback geometry.

## Agent activity and statuslines

The plugin polls OpenCode's active-session API through the `opencode api`
command (every two seconds by default). This reports active sessions from the
OpenCode service, including child sessions used by subagents. Set
`activity.enabled = false` to disable polling, or configure
`activity.interval` in milliseconds.

Activity is exposed independently of lualine, so any statusline can use it:

```lua
local opencode = require("opencode")

opencode.statusline() -- "" when idle; an indicator while any session is active
opencode.activity()   -- { active = boolean, count = number, sessions = table }
```

The plugin emits the `User` autocmd `OpenCodeActivityChanged` when the
active-session count changes. Its `data` contains the same status table
returned by `opencode.activity()`. Other statusline plugins can register a
refresh handler for this event. The lualine integration in this config is one
consumer of this public API.

## Editor context

When either terminal mapping starts OpenCode, the plugin starts a loopback
WebSocket server and passes its port to the TUI using
`OPENCODE_EDITOR_SSE_PORT`. The server shares the active file and Visual
selection with OpenCode. OpenCode's `prompt.editor` CLI setting includes that
context when you submit a prompt; it defaults to enabled. If you turned it off,
enable it in `~/.config/opencode/cli.json`:

```json
{
  "prompt": {
    "editor": true
  }
}
```

The plugin binds only to `127.0.0.1` and stops the server when Neovim exits.
OpenCode terminals that were already running before the bridge started do not
have the bridge environment; close and reopen them using the configured
keymap.

## Selection behavior

Visual characterwise, linewise, and blockwise selections are extracted from
Neovim's buffer using byte columns, including UTF-8 text. The native
`at_mentioned` message sent to OpenCode represents a line range, not exact
columns, so a partial-line selection becomes a mention of its containing line.
A one-line selection is sent with `lineStart` equal to `lineEnd`; the way that
range appears in the prompt depends on the OpenCode TUI version. Use the Visual
mode mapping to mention a selection.

## Tests

From the Neovim config root, run the headless integration/unit tests with:

```sh
nvim --headless -u NONE -i NONE \
  -c 'luafile local_plugins/opencode/tests/run.lua' -c 'qa!'
```

The suite opens a real loopback WebSocket connection and covers handshake,
initialization, disconnect/reconnect, cleanup, mention delivery, frame bounds,
selection extraction, and launch/keymap configuration.

## API

```lua
require("opencode").setup(opts)
require("opencode").open_split()
require("opencode").mention_selection()
require("opencode").activity()
require("opencode").statusline()
```

`setup()` installs the configured keymaps. `mention_selection()` adds a native
file/range mention to a connected OpenCode TUI and returns focus to its prompt
without submitting it.
