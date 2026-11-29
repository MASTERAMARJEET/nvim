-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("markdown_diagnostics", { clear = true }),
  pattern = "markdown",
  callback = function(args)
    vim.diagnostic.enable(false, { bufnr = args.buf })
  end,
})

local function set_document_code_highlights()
  -- Give examples a subtle surface so they read as code without straying
  -- from Arctic's dark palette. Keep foregrounds inherited for syntax colors.
  local code_bg = "#252735"
  for _, group in ipairs({ "helpExample", "markdownCodeBlock", "@markup.raw.block" }) do
    vim.api.nvim_set_hl(0, group, { bg = code_bg })
  end
end

vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("document_code_highlights", { clear = true }),
  callback = set_document_code_highlights,
})
set_document_code_highlights()
