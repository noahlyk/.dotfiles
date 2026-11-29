-- nvim-treesitter `main` branch: it only installs parsers and provides the
-- indentexpr. Highlighting is native (vim.treesitter.start), incremental
-- selection is native in 0.12 (`an` / `in` in visual mode), and textobjects
-- come from nvim-treesitter-textobjects (also `main`), wired with plain keymaps.
local parsers = {
  'go', 'lua', 'python', 'rust', 'typescript', 'tsx', 'regex', 'vim', 'vimdoc',
  'bash', 'markdown', 'markdown_inline', 'kdl', 'sql', 'terraform',
  'html', 'css', 'javascript', 'yaml', 'json', 'toml', 'ron', 'query',
}

return {
  {
    "nvim-treesitter/nvim-treesitter-context",
    event = { "BufReadPost", "BufNewFile" },
    opts = {
      multiline_threshold = 1,
      mode = "topline",
    },
  },

  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    branch = "main",
    event = { "BufReadPost", "BufNewFile" },
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    config = function()
      require("nvim-treesitter-textobjects").setup({
        select = { lookahead = true },
        move = { set_jumps = true },
      })

      local select = require("nvim-treesitter-textobjects.select")
      local move = require("nvim-treesitter-textobjects.move")
      local swap = require("nvim-treesitter-textobjects.swap")

      for lhs, query in pairs({
        af = "@function.outer", ["if"] = "@function.inner",
        ac = "@class.outer", ic = "@class.inner",
        aa = "@parameter.outer", ia = "@parameter.inner",
        ai = "@conditional.outer", ii = "@conditional.inner",
        at = "@comment.outer",
      }) do
        vim.keymap.set({ "x", "o" }, lhs, function()
          select.select_textobject(query, "textobjects")
        end, { desc = "TS textobject " .. query })
      end

      local function jump(fn, query)
        return function() fn(query, "textobjects") end
      end
      vim.keymap.set({ "n", "x", "o" }, "]m", jump(move.goto_next_start, "@function.outer"), { desc = "Next function start" })
      vim.keymap.set({ "n", "x", "o" }, "]]", jump(move.goto_next_start, "@class.outer"), { desc = "Next class start" })
      vim.keymap.set({ "n", "x", "o" }, "]M", jump(move.goto_next_end, "@function.outer"), { desc = "Next function end" })
      vim.keymap.set({ "n", "x", "o" }, "][", jump(move.goto_next_end, "@class.outer"), { desc = "Next class end" })
      vim.keymap.set({ "n", "x", "o" }, "[m", jump(move.goto_previous_start, "@function.outer"), { desc = "Prev function start" })
      vim.keymap.set({ "n", "x", "o" }, "[[", jump(move.goto_previous_start, "@class.outer"), { desc = "Prev class start" })
      vim.keymap.set({ "n", "x", "o" }, "[M", jump(move.goto_previous_end, "@function.outer"), { desc = "Prev function end" })
      vim.keymap.set({ "n", "x", "o" }, "[]", jump(move.goto_previous_end, "@class.outer"), { desc = "Prev class end" })

      vim.keymap.set("n", "<leader>a", function() swap.swap_next("@parameter.inner") end, { desc = "Swap next parameter" })
      vim.keymap.set("n", "<leader>A", function() swap.swap_previous("@parameter.inner") end, { desc = "Swap previous parameter" })
    end,
  },

  {
    'nvim-treesitter/nvim-treesitter',
    branch = "main",
    build = ":TSUpdate",
    -- Load on first real file instead of at startup so an empty launch (Oil)
    -- stays off the first-paint path.
    event = { "BufReadPost", "BufNewFile" },
    config = function()
      local ts = require('nvim-treesitter')
      ts.setup({})
      -- Async and idempotent: only missing parsers get built.
      ts.install(parsers)
      vim.treesitter.language.register('ron', 'ron')

      -- Native incremental selection (nvim 0.12: `an` grows, `in` shrinks);
      -- keep the old <C-Space> / <C-BS> habit.
      vim.keymap.set("n", "<C-Space>", "van", { remap = true, desc = "Select treesitter node" })
      vim.keymap.set("x", "<C-Space>", "an", { remap = true, desc = "Grow selection" })
      vim.keymap.set("x", "<C-BS>", "in", { remap = true, desc = "Shrink selection" })

      -- Start highlighting + treesitter indent per filetype. pcall because the
      -- filetype may have no parser (the bash parser serves filetype "sh", etc.).
      local function attach(buf)
        if pcall(vim.treesitter.start, buf) then
          vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        end
      end
      vim.api.nvim_create_autocmd('FileType', {
        group = vim.api.nvim_create_augroup('UserTreesitter', { clear = true }),
        callback = function(ev) attach(ev.buf) end,
      })
      -- This plugin lazy-loads on BufReadPost, which can fire after FileType
      -- already ran for the first buffer.
      attach(vim.api.nvim_get_current_buf())
    end,
  },
}
