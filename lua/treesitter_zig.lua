--- Zig-based tree-sitter parser installer for Windows (no MSVC required).
---
--- nvim-treesitter compiles parsers with `tree-sitter build`, which on Windows
--- hardcodes MSVC (`cl.exe`). When Visual Studio Build Tools are not installed,
--- every parser install fails with "program not found: cl.exe".
---
--- This module sidesteps that: it downloads each grammar at the revision pinned
--- by nvim-treesitter, compiles `src/parser.c` (plus `src/scanner.c` when the
--- grammar ships an external scanner) with `zig cc`, and copies the query files
--- that nvim-treesitter bundles under `runtime/queries/<lang>` into the install
--- directory that nvim reads from.
---
--- Usage:
---   require('treesitter_zig').setup({ languages = { 'java', 'python', ... } })
---   require('treesitter_zig').ensure({ 'java', ... })  -- installs only missing
---   :TSInstallZig java python                          -- explicit list
---   :TSInstallZig                                       -- configured languages

local M = {}

local fs = vim.fs
local uv = vim.uv or vim.loop
local fn = vim.fn

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'treesitter-zig' })
end

local function sh(cmd, cwd)
  return vim.system(cmd, { cwd = cwd, text = true }):wait()
end

local function is_dir(path)
  local st = uv.fs_stat(path)
  return st and st.type == 'directory'
end

--- Directory of the installed nvim-treesitter plugin (holds runtime/queries).
local function plugin_root()
  for p in vim.o.runtimepath:gmatch('([^,]+)') do
    if is_dir(fs.joinpath(p, 'runtime', 'queries')) then
      return p
    end
  end
  return nil
end

--- install_info (url + pinned revision) for a language, from nvim-treesitter.
local function get_install_info(lang)
  local ok, parsers = pcall(require, 'nvim-treesitter.parsers')
  if ok and type(parsers) == 'table' and parsers[lang] then
    return parsers[lang].install_info
  end
  return nil
end

local function cache_dir()
  local d = fs.joinpath(fn.stdpath('cache'), 'treesitter-zig')
  if fn.isdirectory(d) == 0 then
    fn.mkdir(d, 'p')
  end
  return d
end

--- Directory nvim reads parsers/queries from (nvim-treesitter's install_dir).
local function install_dir()
  return fs.joinpath(fn.stdpath('data'), 'site')
end

--- Download + extract the grammar tarball at the pinned revision.
--- Returns the grammar root (the dir containing src/parser.c).
local function fetch_grammar(lang, info, dest)
  local url = (info.url or ('https://github.com/tree-sitter/tree-sitter-' .. lang)):gsub('%.git$', '')
  local revision = info.revision or info.branch or 'main'
  local archive_rel = lang .. '.tar.gz'
  local curl = sh({ 'curl', '-sL', url .. '/archive/' .. revision .. '.tar.gz', '-o', fs.joinpath(dest, archive_rel) })
  if curl.code ~= 0 then
    return nil, 'curl failed (' .. curl.code .. '): ' .. (curl.stderr or '')
  end

  -- Run tar from inside dest with a relative filename: GNU tar (what Git Bash
  -- puts on PATH) misreads the "C:" drive-letter colon in absolute Windows
  -- paths as a remote-host specification and refuses to extract.
  local tar = sh({ 'tar', '-xzf', archive_rel }, dest)
  if tar.code ~= 0 then
    return nil, 'tar failed (' .. tar.code .. '): ' .. (tar.stderr or '')
  end

  -- GitHub extracts to <dest>/<repo>-<revision>/ ; repo is the URL's last segment.
  local repo_name = url:match('([^/]+)$') or ('tree-sitter-' .. lang)
  local root
  for name in vim.fs.dir(dest) do
    if name:sub(1, #repo_name) == repo_name and is_dir(fs.joinpath(dest, name)) then
      root = fs.joinpath(dest, name)
      break
    end
  end
  if not root then
    return nil, 'extracted grammar directory not found under ' .. dest
  end

  if info.location then
    root = fs.joinpath(root, info.location)
  end
  return root
end

--- Compile a grammar with zig cc into a shared library.
local function compile_grammar(root, out_so)
  local parser_c = fs.joinpath(root, 'src', 'parser.c')

  -- A few grammars ship only grammar.js and must be generated first. The
  -- tree-sitter CLI (a node global, reachable via vim.system on Windows) emits
  -- src/parser.c from grammar.js. If the CLI is missing, this fails cleanly and
  -- the language is reported as failed rather than crashing the install.
  if not uv.fs_stat(parser_c) and uv.fs_stat(fs.joinpath(root, 'grammar.js')) then
    local gen = sh({ 'tree-sitter', 'generate' }, root)
    if gen.code ~= 0 then
      return nil,
        ('tree-sitter generate failed (%d): %s'):format(gen.code, (gen.stderr or 'tree-sitter CLI not found'))
    end
  end

  if not uv.fs_stat(parser_c) then
    return nil, 'src/parser.c not found under ' .. root
  end

  local files = { parser_c }
  local scanner_c = fs.joinpath(root, 'src', 'scanner.c')
  if uv.fs_stat(scanner_c) then
    table.insert(files, scanner_c)
  end

  -- External scanners include <tree_sitter/parser.h>; point the include path at
  -- the grammar's src/ dir (where tree_sitter/ lives) so angled includes resolve.
  local res = sh({ 'zig', 'cc', '-shared', '-O2', '-I', fs.joinpath(root, 'src'), '-o', out_so, unpack(files) })
  if res.code ~= 0 then
    return nil, 'zig cc failed (' .. res.code .. '): ' .. (res.stderr or '')
  end

  -- zig cc drops a .pdb and an import .lib beside the output. nvim resolves a
  -- parser with the glob `parser/<lang>.*` and dlopens the FIRST match, so a
  -- stray <lang>.pdb would be loaded instead of <lang>.so. Drop the artifacts.
  local parser_dir = vim.fs.dirname(out_so)
  for name in vim.fs.dir(parser_dir) do
    if name:match('%.pdb$') or name:match('%.lib$') then
      uv.fs_unlink(fs.joinpath(parser_dir, name))
    end
  end

  return true
end

--- Recursively copy bundled queries into the install dir.
local function copy_tree(src, dest)
  if fn.isdirectory(dest) == 0 then
    fn.mkdir(dest, 'p')
  end
  for name in vim.fs.dir(src) do
    local sp = fs.joinpath(src, name)
    local dp = fs.joinpath(dest, name)
    if is_dir(sp) then
      copy_tree(sp, dp)
    else
      uv.fs_copyfile(sp, dp)
    end
  end
end

local function install_queries(lang)
  local root = plugin_root()
  if not root then
    return nil, 'nvim-treesitter plugin root not found on runtimepath'
  end
  local src = fs.joinpath(root, 'runtime', 'queries', lang)
  if not is_dir(src) then
    return nil, 'no bundled queries for ' .. lang
  end
  local dest = fs.joinpath(install_dir(), 'queries', lang)
  fn.delete(dest, 'rf')
  copy_tree(src, dest)
  return true
end

--- Install the given languages. Returns true if every language succeeded.
function M.install(langs)
  local cache = cache_dir()
  local site = install_dir()
  if fn.isdirectory(fs.joinpath(site, 'parser')) == 0 then
    fn.mkdir(fs.joinpath(site, 'parser'), 'p')
  end

  local ok_count, failures = 0, {}
  for _, lang in ipairs(langs) do
    notify('installing parser: ' .. lang)
    local info = get_install_info(lang)
      or { url = 'https://github.com/tree-sitter/tree-sitter-' .. lang }

    local root, ferr = fetch_grammar(lang, info, cache)
    local cok, cerr
    if root then
      cok, cerr = compile_grammar(root, fs.joinpath(site, 'parser', lang .. '.so'))
    end
    local qok, qerr
    if cok then
      qok, qerr = install_queries(lang)
    end

    if root and cok and qok then
      ok_count = ok_count + 1
    else
      table.insert(failures, lang .. ': ' .. (ferr or cerr or qerr or 'unknown error'))
    end
  end

  -- Let nvim pick up the freshly built parsers.
  pcall(function()
    local parsers = require('nvim-treesitter.parsers')
    if parsers.reload_parsers then
      parsers.reload_parsers()
    end
  end)

  if #failures > 0 then
    notify(
      ('installed %d parser(s); failed: %s'):format(ok_count, table.concat(failures, ' | ')),
      vim.log.levels.WARN
    )
  else
    notify(('installed %d parser(s)'):format(ok_count))
  end
  return #failures == 0
end

--- Install only the languages that are not yet installed.
function M.ensure(langs)
  local ok, ts = pcall(require, 'nvim-treesitter')
  local installed = (ok and ts.get_installed and ts.get_installed()) or {}
  local missing = {}
  for _, lang in ipairs(langs) do
    if not installed[lang] then
      table.insert(missing, lang)
    end
  end
  if #missing == 0 then
    return true
  end
  notify('installing missing parsers: ' .. table.concat(missing, ', '))
  return M.install(missing)
end

--- Register :TSInstallZig and optionally auto-install on startup.
function M.setup(opts)
  opts = opts or {}
  local languages = opts.languages or {}

  vim.api.nvim_create_user_command('TSInstallZig', function(cmd)
    local arg = vim.trim(cmd.args or '')
    local list = (arg == '') and languages or vim.split(arg, '%s+')
    M.install(list)
  end, { nargs = '?', desc = 'Install tree-sitter parsers with zig cc (no MSVC)' })

  if opts.autostart then
    vim.schedule(function()
      M.ensure(languages)
    end)
  end
end

return M