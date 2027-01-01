-- LSP Support
-- Uses the native vim.lsp.config / vim.lsp.enable API (Nvim 0.11+). The old
-- require('lspconfig')[server].setup() framework is deprecated and is removed
-- in nvim-lspconfig v3.0.0. nvim-lspconfig now ships data-only configs under
-- lsp/ that vim.lsp.config() merges automatically; we layer our own settings on
-- top and enable servers explicitly. See :h lspconfig-nvim-0.11.
return {
    -- LSP Configuration
    -- https://github.com/neovim/nvim-lspconfig
    "neovim/nvim-lspconfig",
    event = "VeryLazy",
    dependencies = {
        -- LSP Management
        -- https://github.com/williamboman/mason.nvim
        { "williamboman/mason.nvim" },
        -- https://github.com/williamboman/mason-lspconfig.nvim
        { "williamboman/mason-lspconfig.nvim" },

        -- Auto-Install LSPs, linters, formatters, debuggers
        -- https://github.com/WhoIsSethDaniel/mason-tool-installer.nvim
        { "WhoIsSethDaniel/mason-tool-installer.nvim" },

        -- Useful status updates for LSP
        -- https://github.com/j-hui/fidget.nvim
        { "j-hui/fidget.nvim",                        opts = {} },

        -- Additional lua configuration, makes nvim stuff amazing!
        -- https://github.com/folke/neodev.nvim
        { "folke/neodev.nvim",                        opts = {} },
    },
    config = function()
        require("mason").setup()
        require("mason-lspconfig").setup({
            automatic_installation = true,
            ensure_installed = {
                "bashls",
                "lua_ls",
                "pyright",
                "ruff",
                "ts_ls",
            },
        })

        require("mason-tool-installer").setup({
            -- Install these linters, formatters, debuggers automatically
            ensure_installed = {
                "java-debug-adapter",
                "java-test",
            },
        })

        -- There is an issue with mason-tools-installer running with VeryLazy, since it triggers on VimEnter which has already occurred prior to this plugin loading so we need to call install explicitly
        -- https://github.com/WhoIsSethDaniel/mason-tool-installer.nvim/issues/39
        vim.api.nvim_command("MasonToolsInstall")

        -- cmp capabilities for every server at once: '*' merges first (lowest
        -- priority), so each server inherits it unless it sets its own.
        local capabilities = require("cmp_nvim_lsp").default_capabilities()
        vim.lsp.config("*", { capabilities = capabilities })

        vim.lsp.config("lua_ls", {
            settings = {
                Lua = {
                    diagnostics = {
                        globals = { "vim" },
                    },
                },
            },
        })
        vim.lsp.config("pyright", {
            settings = {
                pyright = {
                    -- Using Ruff's import organizer
                    disableOrganizeImports = true,
                },
                python = {
                    analysis = {
                        -- Ignore all files for analysis to exclusively use Ruff for linting
                        ignore = { "*" },
                    },
                },
            },
        })
        vim.lsp.config("ruff", {
            init_options = {
                settings = {
                    -- Point ruff at this config's ruff.toml via stdpath so the
                    -- path is right on Linux (~/.config/nvim) and Windows alike.
                    args = { "--config=" .. vim.fn.stdpath("config") .. "/lua/ruff/ruff.toml" },
                },
            },
        })
        -- ts_ls and bashls need no overrides; they inherit the '*' capabilities.

        -- mason-lspconfig auto-enables installed servers, but enabling
        -- explicitly keeps things working even if a server lives on PATH
        -- instead of being Mason-managed.
        vim.lsp.enable({ "lua_ls", "pyright", "ruff", "ts_ls", "bashls" })

        vim.keymap.set("n", "K", vim.lsp.buf.hover, {})
        vim.keymap.set("n", "gd", vim.lsp.buf.definition, {})
        vim.keymap.set("n", "gD", vim.lsp.buf.declaration, {})
        vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, {})
        vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, {})
        vim.keymap.set("n", "<leader>cf", vim.lsp.buf.format, {})
    end,
}