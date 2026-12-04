local custom_filename = require("lualine.components.filename"):extend()

function custom_filename:init(options)
  custom_filename.super.init(self, options)
  self.options.path = 1
end

function custom_filename:update_status()
  if vim.bo.filetype == "toggleterm" then
    return "Terminal " .. vim.b.toggle_number
  end
  return custom_filename.super.update_status(self)
end

return {
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      vim.g.trouble_lualine = false
      for i = #opts.sections.lualine_c, 1, -1 do
        local component = opts.sections.lualine_c[i]
        if
          type(component) == "table"
          and (component[1] == "navic" or (type(component[1]) == "function" and component.cond))
        then
          table.remove(opts.sections.lualine_c, i)
        end
      end
      table.insert(opts.sections.lualine_x, function()
        return require("opencode").statusline()
      end)
    end,
  },
  { "folke/noice.nvim", enabled = false },
  { "goolord/alpha-nvim", enabled = false },
  {
    "folke/snacks.nvim",
    opts = {
      bigfile = { enabled = false },
      dashboard = { enabled = false },
      explorer = { enabled = false },
      indent = { enabled = true },
      input = { enabled = false },
      notifier = { enabled = false },
      picker = {
        enabled = true,
        sources = {
          explorer = {
            auto_close = true,
            layout = {
              preset = "sidebar",
              preview = false,
              layout = {
                position = "float",
                width = 40,
                height = 0,
                row = 0,
                col = function(win)
                  return win:parent_size().width - 40
                end,
              },
            },
          },
        },
      },
      quickfile = { enabled = false },
      scope = { enabled = false },
      scroll = { enabled = false },
      statuscolumn = { enabled = false },
      words = { enabled = false },
    },
  },
  -- toggleterm
  {
    "akinsho/toggleterm.nvim",
    version = "*",
    opts = {
      size = 15,
      open_mapping = [[<c-\>]],
      hide_numbers = false,
      shade_filetypes = {},
      shade_terminals = true,
      shading_factor = 0,
      start_in_insert = false,
      insert_mappings = true,
      persist_size = true,
      direction = "float",
      close_on_exit = true,
      shell = vim.o.shell,
      float_opts = {
        border = "curved",
        height = math.ceil(vim.o.lines * 0.85),
        width = math.ceil(vim.o.columns * 0.9),
        winblend = 0,
        highlights = {
          border = "Normal",
          background = "Normal",
        },
      },
      winbar = {
        enabled = true,
      },
    },
    keys = {
      {
        "<C-\\>",
        "<cmd>ToggleTerm",
        desc = "Show/Hide terminal",
      },
      {
        "<leader>tf",
        "<cmd>ToggleTerm direction=float<cr>",
        desc = "Float",
      },
      {
        "<leader>th",
        "<cmd>ToggleTerm direction=horizontal size=15<cr>",
        desc = "Horizontal",
      },
      {
        "<leader>tv",
        "<cmd>ToggleTerm direction=vertical size=80<cr>",
        desc = "Vertical",
      },
      { "<leader>tr", "<cmd>ToggleTermSetName<cr>", desc = "Rename Terminal" },
    },
  },
}
