-- LSP setup (Neovim 0.11+ native API: vim.lsp.config / vim.lsp.enable).
--
-- Design goals:
--   * Servers are installed automatically through Mason (mason-lspconfig
--     `ensure_installed`), so a fresh machine just works.
--   * A server is only enabled when its executable actually exists. A missing
--     binary can never produce "Spawning language server ... failed" again.
--   * A server whose runtime (npm, go, php, ...) is not on this machine is
--     skipped quietly instead of failing to install.
--   * `:LspDoctor` shows what is installed / running / missing and why.

-- `needs` is the executable the Mason package requires to install (nil = ships
-- a standalone binary). `system` means "use whatever is on PATH, don't install".
local servers = {
  lua_ls = {
    config = {
      settings = {
        Lua = {
          runtime = { version = "LuaJIT" },
          hint = { enable = true },
          completion = { callSnippet = "Replace" },
          workspace = { checkThirdParty = false }, -- vim/plugin types come from lazydev.nvim
        },
      },
    },
  },
  ts_ls = {
    needs = "npm",
    config = {
      settings = {
        completions = { completeFunctionCalls = true },
        typescript = { inlayHints = { includeInlayParameterNameHints = "literals" } },
      },
    },
  },
  eslint = { needs = "npm" },
  tailwindcss = { needs = "npm" },
  cssls = { needs = "npm" },
  html = { needs = "npm" },
  jsonls = {
    needs = "npm",
    config = function()
      return {
        settings = {
          json = { schemas = require("schemastore").json.schemas(), validate = { enable = true } },
        },
      }
    end,
  },
  yamlls = {
    needs = "npm",
    config = function()
      return {
        settings = {
          yaml = {
            schemaStore = { enable = false, url = "" }, -- use SchemaStore.nvim instead
            schemas = require("schemastore").yaml.schemas(),
          },
        },
      }
    end,
  },
  bashls = { needs = "npm" },
  pyright = { needs = "npm" },
  ruff = {},
  taplo = {},
  marksman = {},
  clangd = { system = true },
  -- Only when the toolchain exists on this machine:
  gopls = { needs = "go" },
  phpactor = { needs = "php" },
  omnisharp = { needs = "dotnet" },
  jdtls = { needs = "java" },
}

-- Handled by their own plugins; never enable them from here.
--   rust_analyzer -> rustaceanvim (lua/plugins/rust.lua)
--   stylua        -> formatter only (conform.nvim); its LSP mode would duplicate it
local excluded = { "rust_analyzer", "stylua" }

-- Formatters / extras installed through Mason (conform.nvim uses them).
local tools = {
  { "stylua" },
  { "prettier", needs = "npm" },
  { "shfmt" },
}

local function runtime_ok(spec)
  return spec.needs == nil or vim.fn.executable(spec.needs) == 1
end

local function resolve(spec)
  local c = spec.config
  if type(c) == "function" then
    local ok, res = pcall(c)
    return ok and res or {}
  end
  return c or {}
end

local function mason_package(name)
  local ok, map = pcall(function() return require("mason-lspconfig.mappings").get_mason_map() end)
  return ok and map.lspconfig_to_package[name] or nil
end

-- Is the server's binary actually there? (Newer lspconfig configs use a
-- function for `cmd`, so for those we ask Mason instead of the PATH.)
local function available(name)
  local cfg = vim.lsp.config[name]
  local cmd = cfg and cfg.cmd
  if type(cmd) == "table" then return vim.fn.executable(cmd[1]) == 1, cmd[1] end
  local pkg = mason_package(name)
  if pkg then return require("mason-registry").is_installed(pkg), pkg end
  return false, nil
end

return {
  {
    "mason-org/mason.nvim",
    cmd = { "Mason", "MasonInstall", "MasonUpdate", "MasonLog" },
    build = ":MasonUpdate",
    opts = {
      ui = {
        icons = {
          package_installed = "✓",
          package_pending = "➜",
          package_uninstalled = "✗",
        },
      },
    },
  },

  { "b0o/SchemaStore.nvim", lazy = true },

  {
    "folke/lazydev.nvim",
    ft = "lua",
    opts = { library = { { path = "${3rd}/luv/library", words = { "vim%.uv" } } } },
  },

  {
    "neovim/nvim-lspconfig",
    event = { "BufReadPre", "BufNewFile" },
    dependencies = {
      "mason-org/mason.nvim",
      "mason-org/mason-lspconfig.nvim",
      "b0o/SchemaStore.nvim",
      "saghen/blink.cmp",
    },
    config = function()
      -- 1. Shared defaults for every server.
      vim.lsp.config("*", {
        capabilities = require("blink.cmp").get_lsp_capabilities(),
      })

      -- 2. Per-server settings.
      for name, spec in pairs(servers) do
        local cfg = resolve(spec)
        if next(cfg) then vim.lsp.config(name, cfg) end
      end

      -- 3. Install what this machine can run, enable what is installed.
      -- mason-lspconfig enables every Mason-installed server (and enables new
      -- ones the moment they finish installing). Nothing missing is enabled.
      require("mason-lspconfig").setup({
        ensure_installed = {}, -- installation is handled below, with error reporting
        automatic_enable = { exclude = excluded },
      })

      -- System-provided servers (e.g. clangd): enable only if the binary exists.
      for name, spec in pairs(servers) do
        if spec.system and available(name) then vim.lsp.enable(name) end
      end

      -- 4. Install servers + formatters this machine can run, report failures.
      local wanted = {}
      for name, spec in pairs(servers) do
        local pkg = mason_package(name)
        if pkg and not spec.system and runtime_ok(spec) then table.insert(wanted, pkg) end
      end
      for _, t in ipairs(tools) do
        if runtime_ok(t) then table.insert(wanted, t[1]) end
      end
      table.sort(wanted)
      local registry = require("mason-registry")
      registry.refresh(function()
        for _, pkg_name in ipairs(wanted) do
          local ok, pkg = pcall(registry.get_package, pkg_name)
          if ok and not pkg:is_installed() and not pkg:is_installing() then
            local handle = pkg:install()
            handle:once("closed", function()
              if not pkg:is_installed() then
                vim.schedule(function()
                  vim.notify(("Mason: failed to install %s (see :MasonLog)"):format(pkg_name),
                    vim.log.levels.WARN)
                end)
              end
            end)
          end
        end
      end)

      -- Diagnostics.
      vim.diagnostic.config({
        signs = {
          text = {
            [vim.diagnostic.severity.ERROR] = "\u{f057} ",
            [vim.diagnostic.severity.WARN] = "\u{f071} ",
            [vim.diagnostic.severity.INFO] = "\u{f05a} ",
            [vim.diagnostic.severity.HINT] = "\u{f0eb} ",
          },
        },
        virtual_text = { prefix = "●", spacing = 4, source = "if_many" },
        float = { border = "rounded", source = true },
        underline = true,
        update_in_insert = false,
        severity_sort = true,
      })

      -- Buffer-local setup once a server attaches. Neovim 0.11+ already gives
      -- grn/gra/gri/grr/grt/gO/K; snacks.lua owns gd/gD/gI/gy/grr pickers.
      vim.api.nvim_create_autocmd("LspAttach", {
        group = vim.api.nvim_create_augroup("UserLspConfig", { clear = true }),
        callback = function(ev)
          local client = vim.lsp.get_client_by_id(ev.data.client_id)
          local buf = ev.buf
          local function map(lhs, rhs, desc, mode)
            vim.keymap.set(mode or "n", lhs, rhs, { buffer = buf, desc = "LSP: " .. desc })
          end

          map("<leader>rn", vim.lsp.buf.rename, "Rename")
          map("<leader>ca", vim.lsp.buf.code_action, "Code action", { "n", "x" })
          map("<leader>D", vim.lsp.buf.type_definition, "Type definition")
          map("<leader>ds", function() Snacks.picker.lsp_symbols() end, "Document symbols")
          map("<leader>ws", function() Snacks.picker.lsp_workspace_symbols() end, "Workspace symbols")
          map("<C-k>", vim.lsp.buf.signature_help, "Signature help")
          map("<leader>wa", vim.lsp.buf.add_workspace_folder, "Add workspace folder")
          map("<leader>wr", vim.lsp.buf.remove_workspace_folder, "Remove workspace folder")
          map("<leader>wl", function() print(vim.inspect(vim.lsp.buf.list_workspace_folders())) end,
            "List workspace folders")

          if client and client:supports_method("textDocument/inlayHint") then
            vim.lsp.inlay_hint.enable(true, { bufnr = buf })
            map("<leader>th", function()
              vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = buf }), { bufnr = buf })
            end, "Toggle inlay hints")
          end

          if client and client:supports_method("textDocument/codeLens") then
            vim.lsp.codelens.enable(true, { bufnr = buf })
          end

          if client and client:supports_method("textDocument/documentHighlight") then
            local group = vim.api.nvim_create_augroup("LspHighlight" .. buf, { clear = true })
            vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
              group = group, buffer = buf, callback = vim.lsp.buf.document_highlight,
            })
            vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
              group = group, buffer = buf, callback = vim.lsp.buf.clear_references,
            })
          end
        end,
      })

      -- :LspDoctor -- one place to see why a server is or is not working.
      vim.api.nvim_create_user_command("LspDoctor", function()
        local names = vim.tbl_keys(servers)
        table.sort(names)
        local active = {}
        for _, c in ipairs(vim.lsp.get_clients()) do active[c.name] = true end
        local lines = { "LSP status (" .. #names .. " servers)", "" }
        for _, name in ipairs(names) do
          local spec = servers[name]
          local ok_bin, bin = available(name)
          local state
          if active[name] then
            state = "running"
          elseif spec.needs and vim.fn.executable(spec.needs) == 0 then
            state = ("skipped (needs `%s`, not installed)"):format(spec.needs)
          elseif not ok_bin then
            state = spec.system and ("MISSING: install `%s` with your package manager"):format(bin or name)
              or ("not installed yet (Mason installs on start; see `:Mason` / `:MasonLog`; package `%s`)")
              :format(bin or "?")
          else
            state = "ready (starts on matching filetype)"
          end
          table.insert(lines, ("%-12s %s"):format(name, state))
        end
        table.insert(lines, "")
        table.insert(lines, "rust_analyzer is managed by rustaceanvim; run :checkhealth vim.lsp for details.")
        vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "LspDoctor" })
      end, { desc = "Show LSP server install/run status" })
    end,
  },

  {
    "mason-org/mason-lspconfig.nvim",
    lazy = true,
    dependencies = { "mason-org/mason.nvim" },
  },

  {
    "j-hui/fidget.nvim",
    event = "LspAttach",
    opts = {},
  },

  {
    "stevearc/conform.nvim",
    event = { "BufWritePre" },
    cmd = { "ConformInfo", "Format" },
    keys = {
      {
        "<leader>fm",
        function()
          require("conform").format({ async = false, lsp_format = "fallback" })
          vim.cmd("write")
          print("Formatted and Saved")
        end,
        desc = "Format and Save File",
      },
    },
    config = function()
      require("conform").setup({
        default_format_opts = { lsp_format = "fallback", timeout_ms = 10000 },
        formatters_by_ft = {
          lua = { "stylua" },
          python = { "ruff_organize_imports", "ruff_format" },
          javascript = { "prettier" },
          javascriptreact = { "prettier" },
          typescript = { "prettier" },
          typescriptreact = { "prettier" },
          css = { "prettier" },
          scss = { "prettier" },
          html = { "prettier" },
          json = { "prettier" },
          jsonc = { "prettier" },
          yaml = { "prettier" },
          markdown = { "prettier" },
          sh = { "shfmt" },
          bash = { "shfmt" },
          rust = { "rustfmt" },
          toml = { "taplo" },
        },
      })
      vim.api.nvim_create_user_command("Format", function()
        require("conform").format()
      end, { desc = "Format current buffer" })
    end,
  },
}
