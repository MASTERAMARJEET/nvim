local editor_context = require("opencode.editor_context")
local activity = require("opencode.activity")

local M = {}
local defaults = {
  command = { "opencode", "-c" },
  windows = {
    split = {
      position = "right",
      width = function(win)
        local split_count = 1
        for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_config(window).relative == "" then
            split_count = split_count + 1
          end
        end
        return math.min(math.floor(win:parent_size().width / split_count), 100)
      end,
    },
  },
  activity = {
    enabled = true,
    interval = 2000,
  },
}
local default_keymaps = {
  n = {
    open_split = "<leader>oo",
  },
  x = {
    mention_selection = "<leader>om",
  },
}
local installed_keymaps = {}
local config = vim.deepcopy(defaults)

local function notify_unavailable()
  vim.notify("Open an OpenCode terminal first to add the selection", vim.log.levels.WARN, {
    title = "OpenCode",
  })
end

function M.open_split()
  Snacks.terminal(config.command, {
    env = editor_context.env(),
    count = 2,
    win = vim.deepcopy(config.windows.split),
  })
end

function M.focus()
  local terminal = Snacks.terminal.get(config.command, {
    env = editor_context.env(),
    count = 2,
    win = vim.deepcopy(config.windows.split),
  })
  if terminal then
    terminal:show():focus()
    local buf = terminal.buf
    if buf and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal" then
      vim.schedule(function()
        if vim.api.nvim_get_current_buf() == buf then
          vim.cmd.startinsert()
        end
      end)
    end
    return true
  end
  return false
end

function M.mention_selection()
  if not editor_context.mention_selection() then
    notify_unavailable()
    return
  end
  if not M.focus() then
    M.open_split()
  end
end

function M.activity()
  return activity.status()
end

function M.statusline()
  return activity.statusline()
end

function M.setup(opts)
  opts = opts or {}
  local launch_opts = vim.deepcopy(opts)
  launch_opts.keymaps = nil
  config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), launch_opts)
  if config.activity.enabled then
    activity.start(config.command[1], config.activity.interval)
  else
    activity.stop()
  end
  local keymaps = vim.tbl_deep_extend("force", vim.deepcopy(default_keymaps), opts.keymaps or {})

  for _, mapping in ipairs(installed_keymaps) do
    pcall(vim.keymap.del, mapping.mode, mapping.key)
  end
  installed_keymaps = {}

  local function map(key, mode, callback, desc, extra)
    if key == false or key == nil then
      return
    end
    vim.keymap.set(mode, key, callback, vim.tbl_extend("force", { desc = desc }, extra or {}))
    installed_keymaps[#installed_keymaps + 1] = { mode = mode, key = key }
  end

  map(keymaps.n.open_split, "n", M.open_split, "OpenCode (right split)")
  map(keymaps.x.mention_selection, "x", M.mention_selection, "Mention selection in OpenCode")
end

return M
