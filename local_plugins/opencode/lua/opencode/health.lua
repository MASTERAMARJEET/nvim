local M = {}

function M.check()
  local health = vim.health or vim
  health.start("opencode.nvim")

  local compatibility = require("opencode.editor_context").compatibility()
  local version = compatibility.nvim
  if compatibility.supported then
    health.ok(("Neovim %d.%d.%d"):format(version.major, version.minor, version.patch))
  else
    health.error(("Neovim 0.10 or newer is required (found %d.%d)"):format(version.major, version.minor))
  end
  health.info(
    "OpenCode editor-context protocol: "
      .. compatibility.protocol_version
      .. " (internal protocol; compatibility may change)"
  )

  if vim.fn.executable("opencode") == 1 then
    local version_lines = vim.fn.systemlist({ "opencode", "--version" })
    local version = table.concat(version_lines, " "):gsub("%s+$", "")
    if version ~= "" then
      health.ok("OpenCode CLI is available: " .. version)
    else
      health.ok("OpenCode CLI is available on PATH")
    end
    health.info("OpenCode support requires a build exposing the editor-context WebSocket via OPENCODE_EDITOR_SSE_PORT")
    health.info("The protocol is internal; this check cannot guarantee compatibility with every CLI release")
  else
    health.error("OpenCode CLI not found on PATH")
  end

  if Snacks and Snacks.terminal then
    health.ok("Snacks terminal is available")
  else
    health.error("Snacks terminal is unavailable; install snacks.nvim and enable its terminal")
  end

  local status = require("opencode.editor_context").status()
  if status.running then
    health.ok(("Editor-context bridge listening on 127.0.0.1:%d"):format(status.port))
  else
    health.warn("Editor-context bridge has not started yet; open an OpenCode terminal to start it")
  end
  if status.clients > 0 then
    health.ok(("Connected OpenCode TUI clients: %d"):format(status.clients))
  else
    health.warn("No OpenCode TUI is connected")
  end
end

return M
