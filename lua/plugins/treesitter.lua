return {
	{
		"nvim-treesitter/nvim-treesitter",
        event = "BufRead",
		build = ":TSUpdate",
		config = function()
			local configs = require("nvim-treesitter.configs")
			configs.setup({
				ensure_installed = { "lua", "javascript", "html", "python", "css", "json", "bash", "markdown", "latex", "markdown_inline", "java" },
                auto_install = true,
				sync_install = false,
				highlight = { enable = true },
				indent = { enable = true },
				rainbow = { enable = true },
			})
            vim.treesitter.language.register("markdown","telekasten")

            -- Smart App Control (Windows) blocks the first dlopen of freshly
            -- compiled parser DLLs ("An Application Control policy has
            -- blocked this file"), which would surface as an error every
            -- time a file is opened. Pre-load the parsers here (with a
            -- retry, since the second attempt in the same process succeeds)
            -- so highlighting attaches cleanly afterwards. Harmless no-op
            -- if Smart App Control is ever turned off.
            local function prewarm(lang)
                for attempt = 1, 3 do
                    -- add() is the non-deprecated loader (require_language was
                    -- deprecated in 0.12). It returns true on success / nil on
                    -- failure and may still throw when Smart App Control blocks
                    -- the dlopen; the retry loop covers both.
                    local ok, res = pcall(vim.treesitter.language.add, lang)
                    if ok and res then
                        break
                    end
                    if attempt == 2 then
                        vim.wait(400)
                    end
                end
            end
            for _, lang in ipairs({
                "lua", "javascript", "html", "python", "css", "json",
                "bash", "markdown", "markdown_inline", "latex", "java",
            }) do
                prewarm(lang)
            end
		end,
	},
}
