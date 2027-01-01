-- JDTLS (Java LSP) configuration for nvim-jdtls.
--
-- All server/adapter paths are resolved from mason.nvim's data dir
-- (stdpath("data")/mason -> ~/AppData/Local/nvim-data/mason on Windows),
-- preferring mason's stable "share" layout and falling back to the raw
-- "packages" layout, so nothing is hard-coded to an OS or JDK version.

local home = vim.env.USERPROFILE or vim.env.HOME

-- First path in the list that is a readable file, else nil.
local function existing_file(...)
    for _, p in ipairs({ ... }) do
        if vim.fn.filereadable(p) == 1 then
            return p
        end
    end
    return nil
end

-- First path in the list that is an existing directory, else nil.
local function existing_dir(...)
    for _, p in ipairs({ ... }) do
        if vim.fn.isdirectory(p) == 1 then
            return p
        end
    end
    return nil
end

local function setup_jdtls(jdtls)
    local mason_root = vim.fn.stdpath("data") .. "/mason"
    local jdtls_pkg = mason_root .. "/packages/jdtls"
    local jdtls_share = mason_root .. "/share/jdtls"

    -- Eclipse equinox launcher: prefer mason's stable alias, fall back to the
    -- versioned jar shipped inside the raw jdtls package.
    local launcher = existing_file(
        jdtls_share .. "/plugins/org.eclipse.equinox.launcher.jar",
        jdtls_pkg .. "/plugins/org.eclipse.equinox.launcher.jar"
    )
    if not launcher then
        local globbed = vim.fn.glob(jdtls_pkg .. "/plugins/org.eclipse.equinox.launcher_[0-9]*.jar", true)
        if globbed ~= "" then
            launcher = globbed
        end
    end
    if not launcher then
        vim.notify("[java] jdtls launcher jar not found - run :MasonInstall jdtls", vim.log.levels.ERROR)
        return
    end

    -- jdtls reads config.ini from this directory (mason maps config_win/ -> share/jdtls/config/)
    local config_dir = existing_dir(jdtls_share .. "/config", jdtls_pkg .. "/config_win")
    if not config_dir then
        vim.notify("[java] jdtls config directory not found - run :MasonInstall jdtls", vim.log.levels.ERROR)
        return
    end

    -- Debug + unit-test support bundles (installed via mason-tool-installer).
    -- The debug plugin jar is loaded as an Eclipse bundle by jdtls itself;
    -- nvim-jdtls then starts the debug adapter through the running client.
    local bundles = {}

    local debug_plugin = existing_file(
        mason_root .. "/share/java-debug-adapter/com.microsoft.java.debug.plugin.jar",
        mason_root .. "/packages/java-debug-adapter/extension/server/com.microsoft.java.debug.plugin.jar"
    )
    if not debug_plugin then
        local globbed = vim.fn.glob(mason_root .. "/packages/java-debug-adapter/extension/server/com.microsoft.java.debug.plugin-*.jar", true)
        if globbed ~= "" then
            debug_plugin = globbed
        end
    end
    if debug_plugin then
        table.insert(bundles, debug_plugin)
    end

    -- java-test ships the test plugin, runner and junit jars together. Only the
    -- genuine OSGi bundles belong in init_options.bundles. The test runner (a fat
    -- jar) and the jacoco agent are NOT OSGi bundles; passing them here makes
    -- jdtls log "Failed to load extension bundles". They are wired in via JVM
    -- args instead. This matches nvim-jdtls' documented exclusion list.
    local excluded_test_jars = {
        ["com.microsoft.java.test.runner-jar-with-dependencies.jar"] = true,
        ["jacocoagent.jar"] = true,
    }
    for _, jar in ipairs(vim.split(vim.fn.glob(mason_root .. "/packages/java-test/extension/server/*.jar", true), "\n")) do
        if jar ~= "" and not excluded_test_jars[vim.fn.fnamemodify(jar, ":t")] then
            table.insert(bundles, jar)
        end
    end

    -- One dedicated LSP server & client per unique root_dir. Compute it once so
    -- the workspace dir and the dap config can both key off it.
    local root_dir = require("jdtls.setup").find_root({ ".git", "mvnw", "gradlew", "pom.xml", "build.gradle" })
        or vim.fn.getcwd()

    -- One workspace per project, under ~/jdtls-workspace/<project>. Derive the
    -- name from the root_dir (not the cwd) so it is stable and never empty even
    -- if nvim was launched from a directory whose path tail is blank.
    -- NOTE: use ":t", not ":p:t" — on Windows fnamemodify(":p:t") returns an
    -- empty string for absolute paths (a ":p" + ":t" quirk), which used to make
    -- every project share ~/jdtls-workspace/ and pile up stale workspace state.
    local project_name = vim.fn.fnamemodify(root_dir, ":t")
    if project_name == "" then
        project_name = "jdtls-workspace"
    end
    local workspace_dir = home .. "/jdtls-workspace/" .. project_name
    vim.fn.mkdir(home .. "/jdtls-workspace", "p")

    -- jdtls needs a JDK. Prefer JAVA_HOME/bin/java(.exe) when present, else fall
    -- back to `java` on PATH. The executable suffix differs by OS (java.exe on
    -- Windows, java elsewhere), so branch on win32 instead of hard-coding it.
    local java_exe = vim.fn.has("win32") == 1 and "java.exe" or "java"
    local java_cmd = "java"
    if vim.env.JAVA_HOME then
        local candidate = vim.env.JAVA_HOME .. "/bin/" .. java_exe
        if vim.fn.executable(candidate) == 1 then
            java_cmd = candidate
        end
    end

    local cmd = {
        java_cmd,
        "-Declipse.application=org.eclipse.jdt.ls.core.id1",
        "-Dosgi.bundles.defaultStartLevel=4",
        "-Declipse.product=org.eclipse.jdt.ls.core.product",
        "-Dlog.protocol=true",
        "-Dlog.level=ALL",
        "-Xmx1g",
        "--add-modules=ALL-SYSTEM",
        "--add-opens", "java.base/java.util=ALL-UNNAMED",
        "--add-opens", "java.base/java.lang=ALL-UNNAMED",
    }

    -- Lombok support: only add the agent if mason shipped lombok.jar.
    local lombok_jar = existing_file(jdtls_share .. "/lombok.jar", jdtls_pkg .. "/lombok.jar")
    if lombok_jar then
        table.insert(cmd, "-javaagent:" .. lombok_jar)
    end

    vim.list_extend(cmd, {
        "-jar", launcher,
        "-configuration", config_dir,
        "-data", workspace_dir,
    })

    -- cmp_nvim_lsp loads on VeryLazy in interactive sessions; tolerate it
    -- being absent (e.g. headless runs) by falling back to default capabilities.
    local capabilities = nil
    local ok_cmp, cmp_nvim_lsp = pcall(require, "cmp_nvim_lsp")
    if ok_cmp then
        capabilities = cmp_nvim_lsp.default_capabilities()
    end

    local config = {
        cmd = cmd,

        -- One dedicated LSP server & client per unique root_dir
        root_dir = root_dir,

        settings = {
            java = {
                home = vim.env.JAVA_HOME,
                eclipse = {
                    downloadSources = true,
                },
                configuration = {
                    updateBuildConfiguration = "interactive",
                },
                maven = {
                    downloadSources = true,
                },
                implementationsCodeLens = {
                    enabled = true,
                },
                referencesCodeLens = {
                    enabled = true,
                },
                references = {
                    includeDecompiledSources = true,
                },
                signatureHelp = { enabled = true },
                format = {
                    enabled = true,
                },
                completion = {
                    favoriteStaticMembers = {
                        "org.hamcrest.MatcherAssert.assertThat",
                        "org.hamcrest.Matchers.*",
                        "org.hamcrest.CoreMatchers.*",
                        "org.junit.jupiter.api.Assertions.*",
                        "java.util.Objects.requireNonNull",
                        "java.util.Objects.requireNonNullElse",
                        "org.mockito.Mockito.*",
                    },
                    importOrder = {
                        "java",
                        "javax",
                        "com",
                        "org",
                    },
                },
                sources = {
                    organizeImports = {
                        starThreshold = 9999,
                        staticStarThreshold = 9999,
                    },
                },
                codeGeneration = {
                    toString = {
                        template = "${object.className}{${member.name()}=${member.value}, ${otherMembers}}",
                    },
                    useBlocks = true,
                },
            },
        },

        -- Needed for auto-completion with method signatures and placeholders
        capabilities = capabilities,
        flags = {
            allow_incremental_sync = true,
        },
        init_options = {
            bundles = bundles,
            extendedClientCapabilities = jdtls.extendedClientCapabilities,
        },
    }

    -- Register the java debug adapter plus a single manual dap configuration
    -- for the file under the cursor.
    --
    -- nvim-jdtls' automatic main-class discovery (setup_dap_main_class_configs
    -- and the matching dap config provider) stalls on repos where the server
    -- reports a nil projectName from `vscode.java.resolveMainClass` (e.g. a
    -- coursework repo with no build file): the nil truncates
    -- `arguments = {mainClass, project}` to a single element, jdtls then
    -- rejects the request ("Index 1 out of bounds for length 1"), and the
    -- discovery chain never completes. That leaves dap.configurations.java
    -- empty -> "No configuration found for `java`".
    --
    -- Instead register one manual config. nvim-jdtls' enrich_dap_config
    -- resolves the main class + classpath at launch and defaults projectName
    -- to '' (an empty string is a valid second argument, so it dodges the
    -- truncation bug).
    local function register_dap()
        jdtls.setup_dap({ config_overrides = { hotcodereplace = "auto" } })

        local ok_dap, dap = pcall(require, "dap")
        if not ok_dap then
            return
        end

        if dap.providers and dap.providers.configs then
            dap.providers.configs["jdtls"] = nil
        end
        dap.configurations.java = {
            {
                type = "java",
                request = "launch",
                name = "Debug: current file",
                -- cwd lets nvim-jdtls' start_debug_adapter match this config to
                -- the running jdtls client for this project (it filters clients
                -- by client.config.root_dir == config.cwd).
                cwd = root_dir,
            },
        }
    end

    -- Safety net: also (re-)register once jdtls has attached, in case nvim-dap
    -- was not loadable yet when the ftplugin first ran. Also verify the client
    -- actually exposes the debug command, so a stale / bundle-less client is
    -- reported clearly instead of failing cryptically at <leader>dc.
    config["on_attach"] = function(client, bufnr)
        register_dap()
        local commands = (client.server_capabilities.executeCommandProvider
            and client.server_capabilities.executeCommandProvider.commands) or {}
        if not vim.tbl_contains(commands, "vscode.java.startDebugSession") then
            vim.notify(
                "[java] jdtls client is missing vscode.java.startDebugSession "
                .. "(the debug adapter bundle did not load). Restart Neovim so a "
                .. "fresh jdtls client starts with the debug bundle.",
                vim.log.levels.WARN
            )
        end
    end

    -- This starts a new client & server, or attaches to an existing client & server
    -- based on the `root_dir`.
    jdtls.start_or_attach(config)

    -- Register the dap config/adapter immediately too, so <leader>dc finds a
    -- configuration even if on_attach has not fired yet (jdtls still starting)
    -- or an already-running client is being reused. If jdtls is not ready the
    -- launch reports a clearer "No LSP client found ..." instead of a missing
    -- configuration.
    register_dap()
end

-- nvim-jdtls is lazy-loaded on the FileType java event; vim's built-in
-- ftplugin autocommand may run before lazy.nvim loads the plugin, so retry
-- once the event dispatch has finished if the module isn't available yet.
local ok, jdtls = pcall(require, "jdtls")
if ok then
    setup_jdtls(jdtls)
else
    vim.schedule(function()
        local ok2, jdtls2 = pcall(require, "jdtls")
        if ok2 then
            setup_jdtls(jdtls2)
        else
            vim.notify("[java] nvim-jdtls plugin failed to load", vim.log.levels.ERROR)
        end
    end)
end