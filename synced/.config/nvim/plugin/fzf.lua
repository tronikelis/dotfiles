local function current_wd()
    return vim.fn.expand("%:p:h")
end

local function cwd_child()
    local cwd = vim.fn.getcwd(-1, -1)
    local wd = current_wd()

    while wd ~= cwd and vim.fs.dirname(wd) ~= cwd do
        if wd == "/" then
            break
        end
        wd = vim.fs.dirname(wd)
    end

    return wd
end

---@param mappings [string?, string?]
---@param get_opts fun(): table
local function map_files_grep_picker(mappings, get_opts)
    local function get_visual_selection()
        local mode = vim.api.nvim_get_mode().mode
        assert(vim.list_contains({ "v", "V", "\22" }, mode))
        return vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."), { type = mode })
    end

    if mappings[1] then
        vim.keymap.set("n", mappings[1], function()
            local opts = get_opts()
            require("fzf").files(opts)
        end)
    end
    if mappings[2] then
        vim.keymap.set({ "n", "x" }, mappings[2], function()
            local opts = get_opts()
            if vim.list_contains({ "v", "V", "\22" }, vim.api.nvim_get_mode().mode) then
                require("fzf").grep(vim.tbl_extend("force", opts, {
                    query = vim.trim(get_visual_selection()[1]),
                }))
            else
                require("fzf").live_grep(opts)
            end
        end)
    end
end

vim.keymap.set("n", "<c-p>", function()
    require("fzf").files()
end)

map_files_grep_picker({ "<leader>fr", "<leader>fR" }, function()
    return { cwd = current_wd() }
end)

map_files_grep_picker({ "<leader>fh", "<leader>fH" }, function()
    return { cwd = cwd_child() }
end)

map_files_grep_picker({ nil, "<leader>fg" }, function()
    return {}
end)

vim.keymap.set("n", "<leader>fG", function()
    require("fzf").live_grep({
        query = vim.fn.expand("<cword>"),
    })
end)

vim.keymap.set("n", "<leader>fp", function()
    require("fzf").grep_project()
end)

vim.keymap.set("n", "<leader>of", function()
    require("fzf").oldfiles()
end)

vim.keymap.set("n", "<leader>qf", function()
    require("fzf").qf()
end)

vim.keymap.set("n", "<leader>b", function()
    require("fzf").buffers()
end)

vim.api.nvim_create_user_command("LiveGrep", function(ev)
    require("fzf").live_grep(nil, ev.fargs)
end, { nargs = "*" })

---@param file string
---@param fargs_joined string
---@param cwd string?
local function navigate_to_first_git_hunk(file, fargs_joined, cwd)
    local out = vim.system({
        "bash",
        "-c",
        string.format("git diff %s -- %s | grep ^@@ | head -n 1", fargs_joined, vim.fn.shellescape(file)),
    }, { text = true, cwd = cwd }):wait()
    if not require("utils").assert_notify(out.code == 0, out.stderr) then
        return
    end

    local stdout = vim.trim(out.stdout)
    local line = stdout:match("%+(%d+)")
    if line then
        vim.cmd(string.format("normal! %dG", line))
    end
end

vim.api.nvim_create_user_command("GitDiff", function(ev)
    local fargs_joined = table.concat(
        vim.iter(ev.fargs)
            :map(function(v)
                return vim.fn.shellescape(v)
            end)
            :totable(),
        " "
    )

    local cmd = string.format("git diff --name-only %s", fargs_joined)
    local preview = string.format("git diff %s -- {} | delta", fargs_joined)

    local cwd = vim.fs.root(0, ".git")
    if not require("utils").assert_notify(cwd, "Not in git directory") then
        return
    end

    if
        vim.system({ "bash", "-c", string.format("git diff %s --quiet", fargs_joined) }, { cwd = cwd }):wait().code == 0
    then
        vim.notify("No differences")
        return
    end

    require("fzf").run(
        {
            "--preview",
            preview,
        },
        cmd,
        function(output, opts)
            require("fzf").action_open_file(output, opts)
            navigate_to_first_git_hunk(output, fargs_joined, cwd)
        end,
        { cwd = cwd }
    )
end, { nargs = "*" })
