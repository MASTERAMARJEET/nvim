local function set_document_code_highlights()
  if vim.g.colors_name ~= "arctic" then
    return
  end

  local comment = vim.api.nvim_get_hl(0, { name = "Comment", link = false })
  if not comment.fg then
    return
  end

  for _, group in ipairs({ "helpExample", "markdownCodeBlock", "@markup.raw.block" }) do
    vim.api.nvim_set_hl(0, group, { fg = comment.fg })
  end
end

return {
  {
    "rockyzhang24/arctic.nvim",
    name = "arctic",
    branch = "v2",
    dependencies = { "rktjmp/lush.nvim" },
    lazy = false,
    priority = 1000,
    config = function()
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = vim.api.nvim_create_augroup("arctic_document_code_highlights", { clear = true }),
        callback = set_document_code_highlights,
      })
      set_document_code_highlights()
    end,
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "arctic",
    },
  },
}
