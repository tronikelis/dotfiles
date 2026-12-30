local augroup = vim.api.nvim_create_augroup("plugin/dir.lua", {})

vim.keymap.set("n", "-", "<Plug>(nvim-dir-up)")

vim.api.nvim_create_autocmd("FileType", {
    group = augroup,
    pattern = "directory",
    callback = function(ev)
        -- reset these to their default values
        vim.keymap.set("n", "o", "o", { buf = ev.buf })
        vim.keymap.set("n", "a", "a", { buf = ev.buf })

        vim.api.nvim_buf_create_user_command(ev.buf, "Edit", function()
            vim.bo[ev.buf].modifiable = true
            vim.bo[ev.buf].readonly = false
        end)
    end,
})

-- icon support
local ns = vim.api.nvim_create_namespace("plugin/dir.lua")
vim.api.nvim_set_decoration_provider(ns, {
    on_win = function(_, _, buf)
        if vim.bo[buf].filetype ~= "directory" then
            return false
        end

        if vim.bo[buf].modifiable then
            vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
            return false
        end
    end,
    ---@return integer
    on_range = function(_, _, buf, row, _, end_row)
        ---@param name string
        ---@param target_row integer
        local function set_extmark(name, target_row)
            ---@type string, string
            local icon, hl = require("nvim-web-devicons").get_icon(name, nil, { default = true })
            if name:match("/$") then
                icon, hl = "", "Directory"
            end

            vim.api.nvim_buf_set_extmark(buf, ns, target_row, 0, {
                id = target_row + 1,
                virt_text = { { icon .. " ", hl }, { " " } },
                virt_text_pos = "inline",
            })
        end

        local i = -1
        for _, name in ipairs(vim.api.nvim_buf_get_lines(buf, row, end_row, true)) do
            i = i + 1
            if name ~= "" then
                set_extmark(name, row + i)
            end
        end

        return end_row
    end,
})
