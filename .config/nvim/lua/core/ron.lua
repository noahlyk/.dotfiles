-- RON files: syntax diagnostics straight from treesitter (no LSP).
-- Flags real parse errors (ERROR / missing nodes) as you edit.
local ns = vim.api.nvim_create_namespace("ron_syntax")

local function check(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local ok, parser = pcall(vim.treesitter.get_parser, buf, "ron")
  if not ok or not parser then return end
  local tree = parser:parse(true)[1]
  local diags = {}
  if tree and tree:root():has_error() then
    local function walk(node)
      if node:type() == "ERROR" or node:missing() then
        local sr, sc, er, ec = node:range()
        local msg = node:missing() and ("missing " .. node:type()) or "syntax error"
        if node:type() == "ERROR" and sr == er and sc == ec then ec = sc + 1 end
        diags[#diags + 1] = {
          lnum = sr, col = sc, end_lnum = er, end_col = ec,
          severity = vim.diagnostic.severity.ERROR, source = "ron", message = msg,
        }
        if node:type() == "ERROR" then return end -- don't spam children
      end
      if node:has_error() or node:missing() then
        for child in node:iter_children() do walk(child) end
      end
    end
    walk(tree:root())
  end
  vim.diagnostic.set(ns, buf, diags)
end

vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost", "TextChanged", "InsertLeave" }, {
  pattern = "*.ron",
  callback = function(a) check(a.buf) end,
})
