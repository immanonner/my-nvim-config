return {
    {
        "hrsh7th/cmp-nvim-lsp",
        event = "VeryLazy",
    },
    {
        "github/copilot.vim",
        event = "VeryLazy",
        config = function()
            -- stdpath('config') resolves to ~/.config/nvim on Linux and
            -- %LOCALAPPDATA%\nvim on Windows, so this is correct on both. The
            -- ScriptingPlayground dir is personal; expand ~ so it is portable.
            vim.g.copilot_workspace_folders = {
                vim.fn.stdpath("config"),
                vim.fn.expand("~/ScriptingPlayground"),
            }
        end,
    },
    {
        "L3MON4D3/LuaSnip",
        dependencies = {
            "saadparwaiz1/cmp_luasnip",
            "rafamadriz/friendly-snippets",
            "iurimateus/luasnip-latex-snippets.nvim",
        },
        config = function()
            local ls = require("luasnip")
            ls.config.setup({
                enable_autosnippets = true,
            })
        end,
        event = "VeryLazy",
    },
    {
        "iurimateus/luasnip-latex-snippets.nvim",
        requires = { "L3MON4D3/LuaSnip" },
        event = "VeryLazy",
        config = function()
            require("luasnip-latex-snippets").setup({
                use_treesitter = true,
                allow_on_markdown = true,
            })
        end,
    },
    {
        "hrsh7th/nvim-cmp",
        event = "VeryLazy",
        config = function()
            -- Set up nvim-cmp.
            local cmp = require("cmp")
            require("luasnip.loaders.from_vscode").load()
            cmp.setup({
                snippet = {
                    -- REQUIRED - you must specify a snippet engine
                    expand = function(args)
                        -- vim.fn["vsnip#anonymous"](args.body) -- For `vsnip` users.
                        require("luasnip").lsp_expand(args.body) -- For `luasnip` users.
                        -- require('snippy').expand_snippet(args.body) -- For `snippy` users.
                        -- vim.fn["UltiSnips#Anon"](args.body) -- For `ultisnips` users.
                        -- vim.snippet.expand(args.body) -- For native neovim snippets (Neovim v0.10+)
                    end,
                },
                window = {
                    completion = cmp.config.window.bordered(),
                    documentation = cmp.config.window.bordered(),
                },
                mapping = cmp.mapping.preset.insert({
                    ["<C-b>"] = cmp.mapping.scroll_docs(-4),
                    ["<C-f>"] = cmp.mapping.scroll_docs(4),
                    ["<C-Space>"] = cmp.mapping.complete(),
                    ["<C-E>"] = cmp.mapping.abort(),
                    ["<CR>"] = cmp.mapping.confirm({ select = true }), -- Accept currently selected item. Set `select` to `false` to only confirm explicitly selected items.
                }),
                sources = cmp.config.sources({
                    { name = "nvim_lsp" },
                    --{ name = "vsnip" }, -- For vsnip users.
                    { name = "luasnip", options = { show_autosnippets = true } }, -- For luasnip users.
                    -- { name = 'ultisnips' }, -- For ultisnips users.
                    -- { name = 'snippy' }, -- For snippy users.
                }, {
                    { name = "buffer" },
                }),
            })

            -- Set configuration for specific filetype.
            cmp.setup.filetype("gitcommit", {
                sources = cmp.config.sources({
                    { name = "git" }, -- You can specify the `git` source if [you were installed it](https://github.com/petertriho/cmp-git).
                }, {
                    { name = "buffer" },
                }),
            })

            -- Use buffer source for `/` and `?` (if you enabled `native_menu`, this won't work anymore).
            cmp.setup.cmdline({ "/", "?" }, {
                mapping = cmp.mapping.preset.cmdline(),
                sources = {
                    { name = "buffer" },
                },
            })
        end,
    },
}
