local M = {}

local state = {
  active_sessions = {},
  job = nil,
  timer = nil,
  command = nil,
  interval = 2000,
}

local function session_count(sessions)
  local count = 0
  for _ in pairs(sessions) do
    count = count + 1
  end
  return count
end

local function publish(sessions)
  local previous_count = session_count(state.active_sessions)
  local next_count = session_count(sessions)
  state.active_sessions = sessions
  if previous_count ~= next_count then
    vim.schedule(function()
      vim.api.nvim_exec_autocmds("User", {
        pattern = "OpenCodeActivityChanged",
        data = M.status(),
      })
      vim.cmd("redrawstatus")
    end)
  end
end

local function poll()
  if state.job or not state.command then
    return
  end

  local output = {}
  local job = vim.fn.jobstart({ state.command, "api", "get", "/api/session/active" }, {
    stdout_buffered = true,
    stderr_buffered = true,
    on_stdout = function(_, data)
      if data then
        output = data
      end
    end,
    on_exit = function(_, code)
      state.job = nil
      if code ~= 0 then
        publish({})
        return
      end

      local ok, response = pcall(vim.json.decode, table.concat(output, "\n"))
      if not ok or type(response) ~= "table" or type(response.data) ~= "table" then
        publish({})
        return
      end
      publish(response.data)
    end,
  })
  if job > 0 then
    state.job = job
  end
end

function M.status()
  local count = session_count(state.active_sessions)
  return {
    active = count > 0,
    count = count,
    sessions = vim.deepcopy(state.active_sessions),
  }
end

function M.statusline()
  local status = M.status()
  if not status.active then
    return ""
  end
  return ("󰚩 OpenCode%s"):format(status.count > 1 and (" ×" .. status.count) or "")
end

function M.start(command, interval)
  M.stop()
  state.command = command
  state.interval = interval or state.interval
  state.timer = vim.uv.new_timer()
  state.timer:start(0, state.interval, vim.schedule_wrap(poll))
end

function M.stop()
  if state.timer then
    state.timer:stop()
    state.timer:close()
    state.timer = nil
  end
  if state.job then
    pcall(vim.fn.jobstop, state.job)
    state.job = nil
  end
  state.command = nil
  publish({})
end

return M
