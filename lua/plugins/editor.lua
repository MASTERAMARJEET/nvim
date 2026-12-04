return {
  { "folke/flash.nvim", enabled = false },
  {
    "nvim-treesitter/nvim-treesitter-context",
    opts = {
      max_lines = 3,
      mode = "topline",
      trim_scope = "inner",
    },
  },
  {
    "folke/which-key.nvim",
    opts = {
      preset = "classic",
    },
  },
}
