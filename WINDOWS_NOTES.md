# Windows setup notes

Everything below was needed to get Java LSP + debugging + treesitter working on
this machine (Windows 11, git-bash). Neovim config lives in this repo and is
junctioned to `%LOCALAPPDATA%\nvim`; data dir is `%LOCALAPPDATA%\nvim-data`.

## Toolchain requirements

| Tool | Version | Why / where |
|------|---------|-------------|
| JDK | **25** (Temurin) | jdtls 1.64.0 bundles require JavaSE 25. JDK 21 fails with exit code 13 / `osgi.ee` capability errors. `JAVA_HOME` must point here. |
| zig | 0.17.1 | No MSVC/gcc on this box; nvim-treesitter uses `zig` as its C compiler. Needs the **full** distribution (`lib/` next to `zig.exe`), not just the exe. |
| tree-sitter CLI | **0.25.10** (pinned) | nvim-treesitter always passes `--no-bindings` (removed in CLI 0.27.x). Install with `npm i -g tree-sitter-cli@0.25.10 --allow-scripts=tree-sitter-cli`. |
| ripgrep | any recent | On PATH (`%USERPROFILE%\rg-bin`). |

PATH used for headless runs:
```
PATH="/c/Program Files/Neovim/bin:/c/Users/Sean/jdk-25/bin:/c/Users/Sean/rg-bin:/c/Users/Sean/zig:$PATH"
JAVA_HOME="C:\Users\Sean\jdk-25"
```

## jdtls is installed manually (mason registry URL is dead)

The mason registry URL for `eclipse.jdt.ls` snapshots returns 404 (broken
upstream too). Instead the release was placed directly into mason's layout so
`is_installed()` returns true and mason won't retry the dead URL:

- `nvim-data/mason/packages/jdtls/` — full extract (bin, config_*, features, plugins, lombok.jar)
- `nvim-data/mason/share/jdtls/plugins/org.eclipse.equinox.launcher.jar` — stable-named launcher (copied from the versioned `org.eclipse.equinox.launcher_1.8.0.v20260804-1928.jar`)
- `nvim-data/mason/share/jdtls/config/` — from `config_win/` (incl. `config.ini`)
- `nvim-data/mason/share/jdtls/lombok.jar`

Source artifact that worked:
`https://download.eclipse.org/jdtls/milestones/1.64.0/jdt-language-server-1.64.0-202612071418.tar.gz`
plus `lombok.jar` from the project's lombok site.

`java-debug-adapter` and `java-test` installed normally via mason. No adapter
jar path is needed in config — `jdtls.setup_dap()` wires `dap.adapters.java`
through the running client's `vscode.java.startDebugSession`.

## nvim-treesitter Windows path bug (LOCAL PATCH — reapply after updates)

`nvim-treesitter/lua/nvim-treesitter/shell_command_selectors.lua` builds cleanup
commands like `cmd /C if exist <path> rmdir /s /q <path>`. `cmdpath()` only
converted `/` to `\` when `shellslash` was on, but nvim's `stdpath()` returns
forward slashes, so cmd.exe parsed `C:/Users/...` as switches and failed with
`Invalid switch - "Users"`. Patched to always normalize on win32:

```lua
-- before
if vim.opt.shellslash:get() then
-- after
if fn.has "win32" == 1 or vim.opt.shellslash:get() then
```

This lives in `nvim-data/lazy/nvim-treesitter/...` and is **overwritten by any
plugin update** — reapply it if parser builds start failing with `Invalid switch`.

## Smart App Control parser pre-warm

Smart App Control (enabled/enforce on this machine) blocks the **first** dlopen
of a freshly compiled parser DLL in a process (`uv_dlopen: An Application
Control policy has blocked this file`); an immediate retry succeeds and the
parser is then cached. `lua/plugins/treesitter.lua` pre-warms all parsers at
startup via `vim.treesitter.language.add` (with retries), so the FileType
highlight attach later finds them already loaded. (`require_language` was
deprecated in nvim 0.12; `add` is its replacement and returns true/nil instead
of throwing.) Harmless no-op if Smart App Control is ever disabled.

## Debugging (nvim-dap + jdtls)

`<leader>dc` (dap.continue) originally failed with "No configuration found for
`java`". Root cause: nvim-jdtls' automatic main-class discovery
(`setup_dap_main_class_configs` and its matching dap config provider) calls
`vscode.java.resolveMainClass`, which returns `projectName: nil` for repos that
aren't proper Java projects (e.g. the BsCompSci coursework repo — scattered
files, no build file). nvim-jdtls then builds `arguments = {mainClass, project}`
with a nil project; Lua truncates that to a single element, jdtls rejects the
request ("Index 1 out of bounds for length 1") and never responds, so the
discovery chain stalls and `dap.configurations.java` stays empty.

Fix (in `ftplugin/java.lua`): skip auto-discovery and register one manual config
for the file under the cursor. The registration lives in a `register_dap()`
helper that is called **twice** — once from `on_attach` (safety net for late
nvim-dap loading) and once **immediately after `start_or_attach`**, so the config
and adapter exist as soon as the java buffer opens:

```lua
local function register_dap()
  jdtls.setup_dap({ config_overrides = { hotcodereplace = "auto" } })
  local ok_dap, dap = pcall(require, "dap")
  if not ok_dap then return end
  dap.providers.configs["jdtls"] = nil   -- disable the stalling provider
  dap.configurations.java = {
    { type = "java", request = "launch", name = "Debug: current file" },
  }
end
-- ... config["on_attach"] = function() register_dap() end ...
jdtls.start_or_attach(config)
register_dap()   -- register immediately, don't wait for on_attach
```

Registering immediately matters because `on_attach` does **not** reliably run:
`start_or_attach` reuses an already-running jdtls client for the same `root_dir`
(and keeps that client's original `on_attach`), and `on_attach` also hasn't fired
yet if `<leader>dc` is pressed before jdtls finishes starting. With the config
registered up front, `<leader>dc` always finds it.

nvim-jdtls' `enrich_dap_config` (wired up by `setup_dap`) then resolves the main
class from the current buffer (`resolve_classname`) and the classpath at launch,
and defaults `projectName` to `''` — an empty string is a valid second argument,
so it dodges the truncation bug. With a single config `pick_if_many` auto-runs
it, so `<leader>dc` launches immediately. Verified headless (netrw flow):
`dap.configurations.java` count is 1 **immediately** (before jdtls attaches),
the adapter is registered, and `dap.continue` launches the program under the
debugger (`mainClass=week1_project_swilliams`, `projectName=''`).

### Troubleshooting "No configuration found for `java`"

Two distinct failure modes, and how to tell them apart:

1. **Empty config** — `No configuration found for \`java\`. You need to add configs
   to \`dap.configurations.java\`. Means `dap.configurations.java` was empty when
   `<leader>dc` ran. Causes: a stale nvim session started before this fix (old
   `on_attach`), or pressing `<leader>dc` before the config was registered.
   **Fix: fully restart nvim**, open the `.java` file, and give jdtls ~2–5s to
   start (watch `:LspInfo` / the `Ready` message) before pressing `<leader>dc`.
2. **Missing/not-ready adapter** — `Config references missing adapter \`java\`` or
   `No LSP client found that supports vscode.java.startDebugSession`. Means the
   config exists but jdtls isn't ready to serve the debug commands. **Fix: wait
   for jdtls** (`:LspInfo` shows it attached) and press `<leader>dc` again. A stale
   client started before `java-debug-adapter` was installed also lands here —
   restart nvim.

Root cause behind mode 2 (fixed in `ftplugin/java.lua`): the jdtls workspace was
computed with `vim.fn.getcwd()` + `fnamemodify(..., ":p:t")`. On Windows that
combination returns an **empty** string, so every project fell back to the shared
`~/jdtls-workspace/` directory. Re-opening projects in the same workspace piled
up stale `.metadata` state and made the debug bundle load flaky — the client then
failed to advertise `vscode.java.startDebugSession`. The workspace name is now
derived from `root_dir` with `:t` (which works on Windows), giving one clean,
project-specific workspace (`~/jdtls-workspace/<ProjectName>`). The dap config
also sets `cwd = root_dir` so nvim-jdtls can match the config to the client, and
`on_attach` warns if a client is missing the debug command.

Two more hardening fixes:

- **`<leader>dc` now waits for jdtls** (`lua/plugins/debugging.lua`). The debug
  commands only exist once jdtls has attached and loaded the debug bundle, so
  pressing `<leader>dc` right after opening a `.java` file used to fail with
  "No LSP client found that supports vscode.java.startDebugSession". The mapping
  now polls for a jdtls client advertising that command (up to 15s) before calling
  `dap.continue()`, so pressing it early waits instead of erroring.
- **Bundle list excludes non-OSGi jars** (`ftplugin/java.lua`). The java-test
  runner (`com.microsoft.java.test.runner-jar-with-dependencies.jar`) and
  `jacocoagent.jar` are not OSGi bundles; passing them in `init_options.bundles`
  made jdtls log "Failed to load extension bundles". They are now excluded
  (matching nvim-jdtls' documented exclusion list).

Headless note: starting a debug session then `:qa` can segfault in `--headless`
(dapui/nvim-nio with no UI). This is a test-harness artifact only; it does not
happen in an interactive session.

Note: this debugs console Java. Swing/JavaFX GUI debugging is a separate
workflow — jdtls DAP doesn't drive GUI toolkits well.

## Verified working (headless)

- jdtls attaches and answers `textDocument/documentSymbol`.
- A full dap debug session starts for a coursework file (manual config +
  `enrich_dap_config`; the session initializes).
- treesitter highlighting active for java/lua/python/json/etc. (no deprecation
  warnings).