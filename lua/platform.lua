--- Platform detection for a config that runs on both Linux and Windows.
---
--- Neovim's canonical OS checks are vim.fn.has() feature flags:
---   win32   -> Windows
---   unix    -> any Unix-like (Linux *and* macOS)
---   macunix -> macOS specifically
--- NOTE: vim.uv.os() is not available in every Neovim build, so we deliberately
--- do not rely on it; vim.fn.has() is the portable, supported mechanism.
---
--- Everything platform-specific in this config branches off this module instead
--- of hard-coding paths or assuming one OS's tooling. Keep this file tiny.

local M = {}

M.is_windows = vim.fn.has("win32") == 1
M.is_mac     = vim.fn.has("macunix") == 1
M.is_linux   = vim.fn.has("unix") == 1 and not M.is_windows and not M.is_mac

-- WSL reports as Linux but exposes Windows interop binaries (clip.exe,
-- powershell.exe). That is the only environment where the WslClipboard provider
-- is the right choice; native Windows and native Linux both use Neovim's
-- built-in / auto-detected clipboard instead.
M.is_wsl = M.is_linux and vim.fn.executable("clip.exe") == 1

return M