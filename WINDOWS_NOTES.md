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

Fix (in `ftplugin/java.lua` on_attach): skip auto-discovery and register one
manual config for the file under the cursor:

```lua
dap.providers.configs["jdtls"] = nil   -- disable the stalling provider
dap.configurations.java = {
  { type = "java", request = "launch", name = "Debug: current file" },
}
```

nvim-jdtls' `enrich_dap_config` (wired up by `setup_dap`) then resolves the main
class from the current buffer (`resolve_classname`) and the classpath at launch,
and defaults `projectName` to `''` — an empty string is a valid second argument,
so it dodges the truncation bug. With a single config `pick_if_many` auto-runs
it, so `<leader>dc` launches immediately. Verified headless: a debug session
starts with `mainClass=week1_project_swilliams`, `projectName=''`, correct
`javaExec` and `classPaths`.

Note: this debugs console Java. Swing/JavaFX GUI debugging is a separate
workflow — jdtls DAP doesn't drive GUI toolkits well.

## Verified working (headless)

- jdtls attaches and answers `textDocument/documentSymbol`.
- A full dap debug session starts for a coursework file (manual config +
  `enrich_dap_config`; the session initializes).
- treesitter highlighting active for java/lua/python/json/etc. (no deprecation
  warnings).