-- Minimal implementation of OpenCode's native editor-context WebSocket.
-- OpenCode connects to this loopback server using OPENCODE_EDITOR_SSE_PORT.
local bit = require("bit")

local M = {}

local WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
local PROTOCOL_VERSION = "2025-11-25"
local MAX_HEADER_BYTES = 16 * 1024
local MAX_FRAME_BYTES = 1024 * 1024
local MAX_BUFFER_BYTES = MAX_HEADER_BYTES + MAX_FRAME_BYTES + 32
local state = {
  server = nil,
  port = nil,
  clients = {},
  connections = {},
  pending_mentions = {},
  last_win = nil,
  last_selection = nil,
  last_selection_key = "",
  augroup = nil,
}

local function u32(value)
  return value % 4294967296
end

local function sha1(message)
  local bytes = { message:byte(1, #message) }
  local bit_length = #message * 8
  local high = math.floor(bit_length / 4294967296)
  local low = bit_length % 4294967296

  table.insert(bytes, 0x80)
  while #bytes % 64 ~= 56 do
    table.insert(bytes, 0)
  end
  for shift = 24, 0, -8 do
    table.insert(bytes, bit.band(bit.rshift(high, shift), 0xff))
  end
  for shift = 24, 0, -8 do
    table.insert(bytes, bit.band(bit.rshift(low, shift), 0xff))
  end

  local h0, h1, h2, h3, h4 = 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0
  for chunk = 1, #bytes, 64 do
    local words = {}
    for i = 0, 15 do
      local index = chunk + i * 4
      words[i] = bit.bor(
        bit.lshift(bytes[index], 24),
        bit.lshift(bytes[index + 1], 16),
        bit.lshift(bytes[index + 2], 8),
        bytes[index + 3]
      )
    end
    for i = 16, 79 do
      words[i] = bit.rol(bit.bxor(words[i - 3], words[i - 8], words[i - 14], words[i - 16]), 1)
    end

    local a, b, c, d, e = h0, h1, h2, h3, h4
    for i = 0, 79 do
      local f, k
      if i <= 19 then
        f, k = bit.bor(bit.band(b, c), bit.band(bit.bnot(b), d)), 0x5a827999
      elseif i <= 39 then
        f, k = bit.bxor(b, c, d), 0x6ed9eba1
      elseif i <= 59 then
        f, k = bit.bor(bit.band(b, c), bit.band(b, d), bit.band(c, d)), 0x8f1bbcdc
      else
        f, k = bit.bxor(b, c, d), 0xca62c1d6
      end
      local temp = u32(bit.rol(a, 5) + f + e + k + words[i])
      e, d, c, b, a = d, c, bit.rol(b, 30), a, temp
    end

    h0, h1, h2, h3, h4 = u32(h0 + a), u32(h1 + b), u32(h2 + c), u32(h3 + d), u32(h4 + e)
  end

  local output = {}
  for _, word in ipairs({ h0, h1, h2, h3, h4 }) do
    for shift = 24, 0, -8 do
      output[#output + 1] = string.char(bit.band(bit.rshift(word, shift), 0xff))
    end
  end
  return table.concat(output)
end

local function base64(input)
  local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local output = {}
  for index = 1, #input, 3 do
    local a, b, c = input:byte(index, index + 2)
    a, b, c = a or 0, b or 0, c or 0
    local value = a * 65536 + b * 256 + c
    local x1 = math.floor(value / 262144) % 64
    local x2 = math.floor(value / 4096) % 64
    local x3 = math.floor(value / 64) % 64
    local x4 = value % 64
    output[#output + 1] = alphabet:sub(x1 + 1, x1 + 1)
    output[#output + 1] = alphabet:sub(x2 + 1, x2 + 1)
    output[#output + 1] = index + 1 <= #input and alphabet:sub(x3 + 1, x3 + 1) or "="
    output[#output + 1] = index + 2 <= #input and alphabet:sub(x4 + 1, x4 + 1) or "="
  end
  return table.concat(output)
end

local function encode_frame(payload, opcode)
  opcode = opcode or 1
  local length = #payload
  local header
  if length < 126 then
    header = string.char(0x80 + opcode, length)
  elseif length < 65536 then
    header = string.char(0x80 + opcode, 126, math.floor(length / 256), length % 256)
  else
    local high = math.floor(length / 4294967296)
    local low = length % 4294967296
    header = string.char(
      0x80 + opcode,
      127,
      0,
      0,
      0,
      high % 256,
      bit.band(bit.rshift(low, 24), 0xff),
      bit.band(bit.rshift(low, 16), 0xff),
      bit.band(bit.rshift(low, 8), 0xff),
      bit.band(low, 0xff)
    )
  end
  return header .. payload
end

local function decode_frame(buffer)
  if #buffer < 2 then
    return nil
  end
  local first, second = buffer:byte(1, 2)
  if bit.band(first, 0x70) ~= 0 then
    return nil, "reserved bits set"
  end
  if bit.band(first, 0x80) == 0 then
    return nil, "fragmented frames are unsupported"
  end
  local opcode = bit.band(first, 0x0f)
  local masked = bit.band(second, 0x80) ~= 0
  if not masked then
    return nil, "client frame is not masked"
  end
  local length = bit.band(second, 0x7f)
  local index = 3

  if length == 126 then
    if #buffer < 4 then
      return nil
    end
    length = buffer:byte(3) * 256 + buffer:byte(4)
    index = 5
  elseif length == 127 then
    if #buffer < 10 then
      return nil
    end
    local high, low = 0, 0
    for i = 3, 6 do
      high = high * 256 + buffer:byte(i)
    end
    for i = 7, 10 do
      low = low * 256 + buffer:byte(i)
    end
    length = high * 4294967296 + low
    index = 11
  end
  if length > MAX_FRAME_BYTES then
    return nil, "frame too large"
  end
  if opcode >= 8 and length > 125 then
    return nil, "control frame too large"
  end

  local mask
  if masked then
    if #buffer < index + 3 then
      return nil
    end
    mask = { buffer:byte(index, index + 3) }
    index = index + 4
  end

  local finish = index + length - 1
  if #buffer < finish then
    return nil
  end
  local payload = buffer:sub(index, finish)
  if masked then
    local decoded = {}
    for i = 1, #payload do
      decoded[i] = string.char(bit.bxor(payload:byte(i), mask[((i - 1) % 4) + 1]))
    end
    payload = table.concat(decoded)
  end
  return { opcode = opcode, payload = payload }, buffer:sub(finish + 1)
end

local function is_file_window(win)
  if not vim.api.nvim_win_is_valid(win) then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  return vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= ""
end

local function active_file_window()
  local current = vim.api.nvim_get_current_win()
  if is_file_window(current) then
    state.last_win = current
    return current
  end
  if state.last_win and is_file_window(state.last_win) then
    return state.last_win
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if is_file_window(win) then
      state.last_win = win
      return win
    end
  end
end

local function normalized_range(start_line, start_col, end_line, end_col)
  if start_line > end_line or (start_line == end_line and start_col > end_col) then
    return end_line, end_col, start_line, start_col
  end
  return start_line, start_col, end_line, end_col
end

local function line_length(buf, line)
  return #(vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1] or "")
end

local function selected_char_end(buf, line, column)
  local text = vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1] or ""
  local first = text:byte(column) or 0
  local width = first >= 0xf0 and 4 or first >= 0xe0 and 3 or first >= 0xc0 and 2 or 1
  return column + width
end

local function extract_selection(buf, start_line, start_col, end_line, end_col, mode)
  start_line, start_col, end_line, end_col = normalized_range(start_line, start_col, end_line, end_col)
  if mode == "V" then
    start_col = 1
    end_col = line_length(buf, end_line) + 1
  end
  if mode == "\22" then
    local left, right = math.min(start_col, end_col), math.max(start_col, end_col)
    local lines = {}
    for line = start_line, end_line do
      local text = vim.api.nvim_buf_get_lines(buf, line - 1, line, false)[1] or ""
      local first = math.min(left - 1, #text)
      local last = math.min(right, #text)
      lines[#lines + 1] = text:sub(first + 1, last)
    end
    return table.concat(lines, "\n"), start_line, left, end_line, right
  end
  local lines = vim.api.nvim_buf_get_text(buf, start_line - 1, start_col - 1, end_line - 1, end_col, {})
  return table.concat(lines, "\n"), start_line, start_col, end_line, end_col
end

local function selection_in_window(win, buf)
  if win ~= vim.api.nvim_get_current_win() then
    return nil
  end
  local mode = vim.fn.mode(1)
  if mode ~= "v" and mode ~= "V" and mode ~= "\22" then
    return nil
  end

  local cursor = vim.api.nvim_win_get_cursor(win)
  local visual = vim.fn.getpos("v")
  local start_line, start_col, end_line, end_col = normalized_range(visual[2], visual[3], cursor[1], cursor[2] + 1)
  end_col = selected_char_end(buf, end_line, end_col)
  if mode == "V" then
    end_col = line_length(buf, end_line) + 1
  end
  return {
    text = extract_selection(buf, start_line, start_col, end_line, end_col, mode),
    selection = {
      start = { line = start_line, character = start_col },
      ["end"] = { line = end_line, character = end_col },
    },
  }
end

local function build_selection()
  local win = active_file_window()
  if not win then
    return nil
  end
  local buf = vim.api.nvim_win_get_buf(win)
  state.last_win = win
  local selection = selection_in_window(win, buf)
  local file_path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p")
  if selection then
    selection.filePath = file_path
    return selection
  end

  local cursor = vim.api.nvim_win_get_cursor(win)
  local character = cursor[2] + 1
  return {
    text = "",
    filePath = file_path,
    selection = {
      start = { line = cursor[1], character = character },
      ["end"] = { line = cursor[1], character = character },
    },
  }
end

local function selection_key(selection)
  if not selection then
    return ""
  end
  local start = selection.selection.start
  local finish = selection.selection["end"]
  return table.concat({
    selection.filePath,
    start.line,
    start.character,
    finish.line,
    finish.character,
    selection.text,
  }, "\0")
end

local function send(client, message)
  if not client:is_closing() then
    client:write(encode_frame(vim.json.encode(message)))
  end
end

local send_mention

local function broadcast_selection(force, selection)
  selection = selection or build_selection() or state.last_selection
  local key = selection_key(selection)
  if not selection or (not force and key == state.last_selection_key) then
    return
  end
  state.last_selection = selection
  state.last_selection_key = key
  for client in pairs(state.clients) do
    send(client, {
      jsonrpc = "2.0",
      method = "selection_changed",
      params = selection,
    })
  end
end

local function close_client(client)
  state.clients[client] = nil
  state.connections[client] = nil
  if not client:is_closing() then
    client:close()
  end
end

local function process_message(client, payload)
  local ok, message = pcall(vim.json.decode, payload)
  if not ok or type(message) ~= "table" then
    return
  end
  if message.method == "initialize" and message.id ~= nil then
    send(client, {
      jsonrpc = "2.0",
      id = message.id,
      result = {
        protocolVersion = PROTOCOL_VERSION,
        serverInfo = { name = "nvim-opencode-editor-context", version = "0.1.0" },
      },
    })
    state.clients[client] = true
    for _, selection in ipairs(state.pending_mentions) do
      send_mention(selection)
    end
    state.pending_mentions = {}
    vim.schedule(function()
      broadcast_selection(true)
    end)
  end
end

local function process_frame(client, frame)
  if frame.opcode == 1 then
    process_message(client, frame.payload)
  elseif frame.opcode == 8 then
    client:write(encode_frame("", 8), function()
      close_client(client)
    end)
  elseif frame.opcode == 9 then
    client:write(encode_frame(frame.payload, 10))
  end
end

local function handshake_response(request)
  local lower_request = request:lower()
  if
    not lower_request:find("upgrade:%s*websocket")
    or not lower_request:find("connection:[^\r\n]*upgrade")
    or not lower_request:find("sec%-websocket%-version:%s*13")
  then
    return nil
  end
  local key = request:match("[Ss]ec%-[Ww]eb[Ss]ocket%-[Kk]ey:%s*([^\r\n]+)")
  if not key then
    return nil
  end
  key = vim.trim(key)
  return table.concat({
    "HTTP/1.1 101 Switching Protocols",
    "Upgrade: websocket",
    "Connection: Upgrade",
    "Sec-WebSocket-Accept: " .. base64(sha1(key .. WS_GUID)),
    "",
    "",
  }, "\r\n")
end

local function read_client(client, chunk)
  local connection = state.connections[client]
  if not connection then
    return
  end
  connection.buffer = connection.buffer .. chunk
  if #connection.buffer > MAX_BUFFER_BYTES then
    close_client(client)
    return
  end

  if not connection.upgraded then
    local header_end = connection.buffer:find("\r\n\r\n", 1, true)
    if not header_end then
      if #connection.buffer > MAX_HEADER_BYTES then
        close_client(client)
      end
      return
    end
    local request = connection.buffer:sub(1, header_end + 3)
    local response = handshake_response(request)
    if not response then
      close_client(client)
      return
    end
    connection.upgraded = true
    connection.buffer = connection.buffer:sub(header_end + 4)
    client:write(response)
  end

  while connection.buffer ~= "" do
    local frame, rest_or_error = decode_frame(connection.buffer)
    if not frame then
      if rest_or_error then
        close_client(client)
      end
      return
    end
    connection.buffer = rest_or_error
    process_frame(client, frame)
  end
end

local function accept_client(server)
  local client = assert(vim.uv.new_tcp())
  server:accept(client)
  state.connections[client] = { buffer = "", upgraded = false }
  client:read_start(function(err, chunk)
    if err or not chunk then
      close_client(client)
      return
    end
    read_client(client, chunk)
  end)
end

local function update_from_editor()
  if not is_file_window(vim.api.nvim_get_current_win()) then
    return
  end
  broadcast_selection(false)
end

function M.ensure()
  if state.server and state.port then
    return { port = state.port }
  end
  local server = assert(vim.uv.new_tcp(), "Could not create OpenCode editor-context server")
  assert(server:bind("127.0.0.1", 0))
  assert(server:listen(16, function(err)
    if err then
      vim.schedule(function()
        vim.notify("OpenCode editor-context server error: " .. err, vim.log.levels.ERROR)
      end)
      return
    end
    accept_client(server)
  end))
  local address = assert(server:getsockname(), "Could not get OpenCode editor-context port")
  state.server, state.port = server, address.port

  if not state.augroup then
    state.augroup = vim.api.nvim_create_augroup("NvimOpenCodeEditorContext", { clear = true })
    vim.api.nvim_create_autocmd("WinLeave", {
      group = state.augroup,
      callback = function()
        local win = vim.api.nvim_get_current_win()
        if is_file_window(win) then
          state.last_win = win
        end
      end,
    })
    vim.api.nvim_create_autocmd({
      "BufEnter",
      "CursorMoved",
      "CursorMovedI",
      "TextChanged",
      "TextChangedI",
      "WinEnter",
    }, {
      group = state.augroup,
      callback = update_from_editor,
      desc = "Publish Neovim editor context to OpenCode TUI",
    })
    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = state.augroup,
      callback = M.stop,
      desc = "Stop OpenCode editor-context server",
    })
  end
  update_from_editor()
  return { port = state.port }
end

function M.env()
  return {
    OPENCODE_EDITOR_SSE_PORT = tostring(M.ensure().port),
    CLAUDE_CODE_SSE_PORT = "",
  }
end

send_mention = function(selection)
  if not selection then
    return false
  end
  if not next(state.clients) then
    if #state.pending_mentions < 50 then
      state.pending_mentions[#state.pending_mentions + 1] = selection
    end
    return true
  end
  local start_line = selection.selection.start.line
  local end_line = selection.selection["end"].line
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end
  for client in pairs(state.clients) do
    send(client, {
      jsonrpc = "2.0",
      method = "at_mentioned",
      params = {
        filePath = selection.filePath,
        lineStart = start_line,
        lineEnd = end_line,
      },
    })
  end
  return true
end

function M.mention_selection()
  M.ensure()
  local selection = build_selection()
  if not selection then
    return false
  end
  state.last_selection = selection
  state.last_selection_key = selection_key(selection)
  broadcast_selection(true, selection)
  return send_mention(selection)
end

function M.mention_range(start_line, end_line)
  M.ensure()
  local win = active_file_window()
  if not win then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  local line_count = vim.api.nvim_buf_line_count(buf)
  start_line = math.max(1, math.min(start_line, line_count))
  end_line = math.max(1, math.min(end_line, line_count))
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end

  local lines = vim.api.nvim_buf_get_lines(buf, start_line - 1, end_line, false)
  local selection = {
    text = table.concat(lines, "\n"),
    filePath = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p"),
    selection = {
      start = { line = start_line, character = 1 },
      ["end"] = { line = end_line, character = line_length(buf, end_line) + 1 },
    },
  }
  state.last_win = win
  state.last_selection = selection
  state.last_selection_key = selection_key(selection)
  broadcast_selection(true, selection)
  return send_mention(selection)
end

function M.stop()
  for client in pairs(state.connections) do
    close_client(client)
  end
  if state.server and not state.server:is_closing() then
    state.server:close()
  end
  state.server, state.port = nil, nil
  state.last_win, state.last_selection = nil, nil
  state.last_selection_key = ""
  state.pending_mentions = {}
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
end

function M.status()
  return {
    running = state.server ~= nil,
    port = state.port,
    clients = vim.tbl_count(state.clients),
    pending_mentions = #state.pending_mentions,
  }
end

function M.compatibility()
  local nvim = vim.version()
  return {
    nvim = nvim,
    supported = nvim.major > 0 or nvim.minor >= 10,
    protocol_version = PROTOCOL_VERSION,
  }
end

M._test = {
  decode_frame = decode_frame,
  build_selection = build_selection,
  extract_selection = extract_selection,
}

return M
