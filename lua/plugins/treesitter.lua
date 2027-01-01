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

			-- Parser install differs by OS. Windows has no MSVC (tree-sitter build
			-- hardcodes cl.exe), so parsers are compiled with `zig cc` via
			-- lua/treesitter_zig.lua (:TSInstallZig). Linux/macOS have cc/gcc/clang,
			-- so nvim-treesitter's normal build works (:TSInstall). The highlighting
			-- autocmd below is shared and OS-agnostic either way.
			local platform = require("platform")
			if platform.is_windows then
				require("treesitter_zig").setup({
					languages = languages,
					autostart = false,
				})
			end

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