return {
  {
    dir = vim.fn.stdpath("config") .. "/local_plugins/opencode",
    name = "opencode",
    dependencies = { "folke/snacks.nvim" },
    opts = {
      -- Set a keymap to false to disable that action.
      keymaps = {
        n = { -- Normal mode
          open_split = "<leader>oo",
        },
        x = { -- Visual mode
          mention_selection = "<leader>oo",
        },
      },
    },
    config = function(_, opts)
      require("opencode").setup(opts)
    end,
  },
}
