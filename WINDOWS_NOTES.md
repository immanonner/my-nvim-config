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
startup via `vim.treesitter.language.require_language` with retries, so the
FileType highlight attach later finds them already loaded. Harmless no-op if
Smart App Control is ever disabled.

## Verified working (headless)

- jdtls attaches and answers `textDocument/documentSymbol`.
- DAP debug adapter starts (`vscode.java.startDebugSession` returns a port).
- treesitter highlighting active for java/lua/python/json/etc.