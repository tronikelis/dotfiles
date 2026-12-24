local function get_cwd()
    if vim.bo.buftype ~= "" and vim.bo.filetype ~= "directory" then
        return
    end
    return vim.fn.expand("%:p:h")
end

local function accept(arg)
    local file = arg.fargs[1]
    local curr_dir = get_cwd()

    vim.cmd.e(vim.fs.joinpath(curr_dir, file))
end

local function complete(query)
    local out = require("utils").system_find(query, 100, { cwd = get_cwd() }):wait()
    require("utils").assert_notify(out.code == 0, "fd command failed")
    return vim.split(out.stdout or "", "\n", { trimempty = true })
end

vim.api.nvim_create_user_command("E", accept, {
    nargs = 1,
    complete = complete,
})
