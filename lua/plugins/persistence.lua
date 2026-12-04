return {
  {
    "folke/persistence.nvim",
    event = "VeryLazy",
    opts = {
      options = { "buffers", "curdir", "folds", "tabpages", "winsize", "terminal" },
    },
    config = function(_, opts)
      require("persistence").setup(opts)

      if vim.fn.argc() == 0 then
        vim.schedule(function()
          require("persistence").load()
        end)
      end
    end,
  },
}
