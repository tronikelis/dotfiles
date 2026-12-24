vim.api.nvim_create_user_command("YankPath", function(ev)
    local line = ""
    if ev.count ~= -1 then
        line = string.format("%d,%d:", ev.line1, ev.line2)
    end

    local path = ""
    if vim.bo.filetype == "directory" then
        path = vim.fn.expand("%:~")
        path = vim.fs.relpath(vim.fn.getcwd(-1, -1), path) or path
    else
        path = vim.fn.expand("%:~:.")
    end

    vim.fn.setreg("+", line .. path)
end, { range = true })
