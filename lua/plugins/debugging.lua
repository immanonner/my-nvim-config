return {
    "mfussenegger/nvim-dap",
    event = "VeryLazy",
    dependencies = { "rcarriga/nvim-dap-ui", "nvim-neotest/nvim-nio", "mfussenegger/nvim-dap-python" },
    config = function()
        local dap, dapui = require("dap"), require("dapui")
        dapui.setup()
        require("dap-python").setup()
        dap.listeners.before.attach.dapui_config = function()
            dapui.open()
        end
        dap.listeners.before.launch.dapui_config = function()
            dapui.open()
        end
        dap.listeners.before.event_terminated.dapui_config = function()
            dapui.close()
        end
        dap.listeners.before.event_exited.dapui_config = function()
            dapui.close()
        end
        vim.keymap.set("n", "<leader>dt", dap.toggle_breakpoint, {})
        vim.keymap.set("n", "<leader>dc", function()
            -- Java: the debug commands (vscode.java.startDebugSession) only exist
            -- once a jdtls client has attached and loaded the debug bundle.
            -- Pressing <leader>dc before that fails with "No LSP client found that
            -- supports ...". Wait for jdtls instead of failing.
            if vim.bo.filetype == "java" then
                local function jdtls_debug_ready()
                    for _, c in ipairs(vim.lsp.get_clients({ name = "jdtls" })) do
                        local cmds = (c.server_capabilities.executeCommandProvider
                            and c.server_capabilities.executeCommandProvider.commands) or {}
                        if vim.tbl_contains(cmds, "vscode.java.startDebugSession") then
                            return true
                        end
                    end
                    return false
                end
                if not jdtls_debug_ready() then
                    vim.notify("Waiting for jdtls to start (debug not ready yet)...", vim.log.levels.INFO)
                    vim.wait(15000, jdtls_debug_ready, 200)
                    if not jdtls_debug_ready() then
                        vim.notify(
                            "[java] jdtls is not ready to debug. Wait for it to attach (:LspInfo) and press <leader>dc again.",
                            vim.log.levels.WARN
                        )
                        return
                    end
                end
            end
            dap.continue()
        end, { desc = "Debug: continue / start" })
    end,
    ft = { "python","java" },
}
