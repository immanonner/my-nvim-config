return {
	{
		"nvim-treesitter/nvim-treesitter",
		-- Load eagerly so the FileType highlighting autocmd below is registered
		-- before the first buffer is opened.
		lazy = false,
		config = function()
			-- nvim-treesitter's `main` branch removed the legacy
			-- require("nvim-treesitter.configs") / ensure_installed / highlight.enable
			-- API entirely (that stale call was the reason highlighting was dead).
			-- setup() now only accepts an install_dir; parsers + queries are managed
			-- explicitly and highlighting is started per buffer.
			require("nvim-treesitter").setup({})

			local languages = {
				"lua", "javascript", "html", "python", "css", "json",
				"bash", "markdown", "latex", "markdown_inline", "java",
			}

			-- Parsers are compiled with `zig cc` rather than MSVC, because this
			-- machine has no Visual Studio Build Tools (tree-sitter build hardcodes
			-- cl.exe on Windows). See lua/treesitter_zig.lua. Run :TSInstallZig to
			-- (re)install or update the parsers.
			require("treesitter_zig").setup({
				languages = languages,
				autostart = false,
			})

			-- Highlighting: start treesitter for a buffer only when a parser for its
			-- filetype can actually be loaded. If the parser is missing — or Windows
			-- Smart App Control blocks the dlopen of a freshly compiled parser DLL —
			-- we fall back silently to the legacy syntax highlighting enabled in
			-- lua/sets.lua instead of surfacing an error on every file open.
			local group = vim.api.nvim_create_augroup("user_treesitter_highlight", { clear = true })
			vim.api.nvim_create_autocmd("FileType", {
				group = group,
				callback = function(args)
					local lang = args.match
					local ok_lang, mapped = pcall(vim.treesitter.language.get_lang, args.match)
					if ok_lang and mapped then
						lang = mapped
					end
					local ok_add = pcall(vim.treesitter.language.add, lang)
					if ok_add then
						pcall(vim.treesitter.start, args.buf, lang)
					end
				end,
			})

			vim.treesitter.language.register("markdown", "telekasten")
		end,
	},
}