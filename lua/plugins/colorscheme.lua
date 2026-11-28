return {
  {
    "rockyzhang24/arctic.nvim",
    name = "arctic",
    branch = "v2",
    dependencies = { "rktjmp/lush.nvim" },
    lazy = false,
    priority = 1000,
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "arctic",
    },
  },
}
