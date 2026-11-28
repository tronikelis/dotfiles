local M = {}

function M.lsp_enable_metals()
    local augroup = vim.api.nvim_create_augroup("plugin/startup.lsp.metals", {})
    vim.api.nvim_create_autocmd("FileType", {
        group = augroup,
        pattern = { "scala", "sbt" },
        callback = function()
            if not _G.__nvim_metals_config then
                _G.__nvim_metals_config = require("metals").bare_config()
                local config = _G.__nvim_metals_config

                config.init_options.statusBarProvider = "off"
                config.capabilities = require("blink.cmp").get_lsp_capabilities()
            end
            require("metals").initialize_or_attach(_G.__nvim_metals_config)
        end,
    })
end

return M
