local root = vim.fn.getcwd() .. "/local_plugins/opencode"
vim.opt.runtimepath:prepend(root)

local bridge = require("opencode.editor_context")
local plugin = require("opencode")
local assertions = 0

local function eq(actual, expected, label)
  assertions = assertions + 1
  assert(actual == expected, ("%s: expected %q, got %q"):format(label, expected, actual))
end

local function contains(value, expected, label)
  assertions = assertions + 1
  assert(value:find(expected, 1, true), label .. ": missing " .. expected)
end

local function masked_frame(payload)
  local mask = { 0x12, 0x34, 0x56, 0x78 }
  local bytes = {}
  for index = 1, #payload do
    bytes[index] = string.char(bit.bxor(payload:byte(index), mask[((index - 1) % 4) + 1]))
  end
  return string.char(0x81, 0x80 + #payload, unpack(mask)) .. table.concat(bytes)
end

local function connect_and_initialize(port, id)
  local socket = assert(vim.uv.new_tcp())
  local response = ""
  socket:connect("127.0.0.1", port, function(err)
    assert(not err, err)
    socket:read_start(function(_, chunk)
      if chunk then
        response = response .. chunk
      end
    end)
    socket:write(table.concat({
      "GET / HTTP/1.1\r\n",
      "Host: 127.0.0.1\r\n",
      "Upgrade: websocket\r\n",
      "Connection: Upgrade\r\n",
      "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n",
      "Sec-WebSocket-Version: 13\r\n\r\n",
      masked_frame(vim.json.encode({ jsonrpc = "2.0", id = id, method = "initialize", params = {} })),
    }))
  end)
  local received = vim.wait(1500, function()
    return response:find("Sec%-WebSocket%-Accept: s3pPLMBiTxaQ9kYGzzhZRbK%+xOo=") ~= nil
      and response:find('"protocolVersion":"2025-11-25"', 1, true) ~= nil
  end, 10)
  assert(received, "WebSocket handshake or initialize response timed out: " .. vim.inspect(response))
  return socket, function()
    return response
  end
end

-- Idempotent start, protocol handshake, initialize, disconnect, and reconnect.
local buf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_name(buf, vim.fn.getcwd() .. "/opencode-test-fixture.txt")
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "alpha", "界xyz", "third" })
vim.api.nvim_set_current_buf(buf)
local first = bridge.ensure()
local duplicate = bridge.ensure()
eq(first.port, duplicate.port, "ensure is idempotent")
local socket, response = connect_and_initialize(first.port, 1)
assert(
  vim.wait(1000, function()
    return bridge.status().clients == 1
  end, 10),
  "TUI client did not register"
)
assert(bridge.mention_range(1, 1), "single-line mention should send to connected TUI")
assert(
  vim.wait(1000, function()
    return response():find('"method":"at_mentioned"', 1, true) ~= nil
      and response():find('"lineStart":1', 1, true) ~= nil
      and response():find('"lineEnd":1', 1, true) ~= nil
  end, 10),
  "single-line mention was not sent as a one-line range"
)
socket:close()
assert(
  vim.wait(1000, function()
    return bridge.status().clients == 0
  end, 10),
  "TUI disconnect was not cleaned up"
)

local second = connect_and_initialize(first.port, 2)
assert(
  vim.wait(1000, function()
    return bridge.status().clients == 1
  end, 10),
  "TUI did not reconnect"
)
second:close()
bridge.stop()
eq(bridge.status().running, false, "stop closes bridge")
eq(bridge.status().clients, 0, "stop clears clients")
local bridge_autocmds = 0
for _, autocmd in ipairs(vim.api.nvim_get_autocmds({})) do
  if autocmd.group_name == "NvimOpenCodeEditorContext" then
    bridge_autocmds = bridge_autocmds + 1
  end
end
eq(bridge_autocmds, 0, "stop removes autocmds")
assert(bridge.ensure().port > 0, "bridge restarts after stop")
bridge.stop()

-- Selection extraction covers direction, linewise/blockwise modes, UTF-8,
-- and one-line ranges. Columns are Neovim byte columns.
local extract = bridge._test.extract_selection
local incomplete = bridge._test.decode_frame("\x81")
eq(incomplete, nil, "incomplete frame is buffered")
local oversized = "\x81\xff" .. string.rep("\0", 4) .. "\0\x10\0\1"
local _, oversized_error = bridge._test.decode_frame(oversized)
contains(oversized_error, "too large", "oversized frame rejected")
eq(extract(buf, 1, 2, 1, 4, "v"), "lph", "single-line character selection")
eq(extract(buf, 3, 2, 1, 2, "v"), "lpha\n界xyz\nth", "reversed multiline selection")
eq(extract(buf, 2, 1, 3, 1, "V"), "界xyz\nthird", "linewise selection")
eq(extract(buf, 1, 4, 3, 4, "\22"), "h\nx\nr", "blockwise selection")
eq(extract(buf, 2, 1, 2, 3, "v"), "界", "Unicode byte-column selection")

-- Repeated setup removes only this plugin's prior mappings; custom launch
-- configuration is accepted without starting a terminal.
vim.g.mapleader = " "
plugin.setup({ activity = { enabled = false } })
eq(plugin.activity().active, false, "activity starts idle")
eq(plugin.statusline(), "", "statusline is empty while idle")
eq(next(vim.fn.maparg("go", "n", false, true)), nil, "no Normal-mode operator mapping")
eq(next(vim.fn.maparg("go", "x", false, true)), nil, "no Visual-mode operator mapping")
eq(next(vim.fn.maparg(" oO", "n", false, true)), nil, "no floating-window mapping")
eq(plugin.open_float, nil, "no floating-window API")
eq(vim.fn.maparg(" om", "x", false, true).desc, "Mention selection in OpenCode", "Visual selection mapping")
plugin.setup({
  command = { "opencode-custom", "--cwd" },
  windows = { split = { position = "left", width = 42 } },
  activity = { enabled = false },
  keymaps = {
    n = { open_split = "<leader>zq" },
  },
})
eq(vim.fn.maparg(" zq", "n", false, true).desc, "OpenCode (right split)", "custom mapping")
eq(vim.fn.maparg(" om", "x", false, true).desc, "Mention selection in OpenCode", "Visual-mode mapping retained")
local terminal_call
local focused = false
local has_terminal = true
local fake_terminal = {
  show = function(self)
    return self
  end,
  focus = function(self)
    focused = true
    return self
  end,
}
_G.Snacks = {
  terminal = setmetatable({
    get = function(command, opts)
      terminal_call = { command = command, opts = opts }
      return has_terminal and fake_terminal or nil
    end,
  }, {
    __call = function(_, command, opts)
      terminal_call = { command = command, opts = opts }
    end,
  }),
}
plugin.open_split()
eq(terminal_call.command[1], "opencode-custom", "custom launch command")
eq(terminal_call.command[2], "--cwd", "custom launch arguments")
eq(terminal_call.opts.win.position, "left", "custom split position")
eq(terminal_call.opts.win.width, 42, "custom split width")
plugin.mention_selection()
eq(focused, true, "mention focuses OpenCode terminal")
eq(terminal_call.opts.count, 2, "mention targets the split terminal")
assert(bridge.status().pending_mentions > 0, "mention waits for TUI initialization")
has_terminal = false
terminal_call = nil
plugin.mention_selection()
eq(terminal_call.command[1], "opencode-custom", "mention opens OpenCode when no terminal exists")
eq(terminal_call.opts.count, 2, "new terminal uses the configured split")
plugin.setup({ keymaps = { n = { open_split = false } }, activity = { enabled = false } })
eq(next(vim.fn.maparg(" zq", "n", false, true)), nil, "setup replaces prior mapping")
bridge.stop()
_G.Snacks = nil

print(("opencode.nvim: %d assertions passed"):format(assertions))
