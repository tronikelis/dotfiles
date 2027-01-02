local M = {}

local hl_normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })

local DEFAULT_ARGS = {
    "--preview-window",
    "right,<60(down)",
    string.format("--color=bg:#%x", hl_normal.bg),
    "--bind",
    "ctrl-q:become:echo \x1bquickfix {*f}",
}

local FILE_SEPARATOR = "·"

---@param fzfexpr string
local function get_file_preview(fzfexpr)
    return string.format(
        "bat --style=plain --color=always %s 2>/dev/null || ls -LCF --color=always %s",
        fzfexpr,
        fzfexpr
    )
end

---@param name string
local function rm_if_exists(name)
    if vim.uv.fs_stat(name) then
        vim.fs.rm(name)
    end
end

---@param str string
---@param color integer
local function ansi_color(str, color)
    return string.format("\x1b[%dm%s\x1b[0m", color, str)
end

---@param path string
---@param cwd string?
---@return string
local function path_make_cwd(path, cwd)
    if cwd and vim.fn.isabsolutepath(path) == 0 then
        return vim.fs.joinpath(cwd, path)
    end
    return path
end

---@param filename string
---@param opts Fzf.Opts
---@return boolean?
function M.action_open_file(filename, opts)
    filename = path_make_cwd(filename, opts.cwd)
    if vim.uv.fs_stat(filename) then
        vim.cmd.e(filename)
        return true
    end
end

---@param output string
---@param qf_maker fun(line: string):table?
---@param opts Fzf.Opts
---@return boolean?
local function action_quickfix(output, qf_maker, opts)
    local filename = output:match("^\x1bquickfix (.*)$")
    if not filename then
        return
    end

    local items = {}
    for line in io.lines(filename) do
        local item = qf_maker(line)
        if not item then
            return
        end
        if item.filename then
            item.filename = path_make_cwd(item.filename, opts.cwd)
        end
        table.insert(items, item)
    end
    vim.fn.setqflist({}, " ", {
        items = items,
    })
    vim.cmd("cfirst")
    rm_if_exists(filename)

    return true
end

---@param output string
---@param separator string
---@return string?,integer?,integer?,string?
local function parse_fileloc(output, separator)
    local file, line, col, rest =
        output:match(string.format("^(.-)%s(.-)%s(.-)%s(.*)$", separator, separator, separator))
    return file, tonumber(line), tonumber(col), rest
end

---@return fun(line: string):table?
local function qf_maker_file()
    return function(line)
        return {
            filename = line,
            lnum = 1,
            col = 1,
        }
    end
end

---@param separator string
---@return fun(line: string):table?
local function qf_maker_fileloc(separator)
    return function(line)
        local file, lnum, col, rest = parse_fileloc(line, separator)
        if file and lnum and col then
            return {
                filename = file,
                lnum = lnum,
                col = col,
                text = rest,
            }
        end
    end
end

---@param output string
---@param separator string
---@param opts Fzf.Opts
---@return boolean?
local function action_open_fileloc(output, separator, opts)
    local file, line, col = parse_fileloc(output, separator)
    if file and line and col then
        if M.action_open_file(file, opts) then
            vim.api.nvim_win_set_cursor(0, { line, col - 1 })
            return true
        end
    end
end

---@param separator string
local function args_bat_fileloc_preview(separator)
    return {
        "--delimiter",
        separator,
        "--preview-window",
        "+{2}/2,<60(down)",
        "--preview",
        "bat --style=plain --color=always --highlight-line {2} {1}",
    }
end

---@class Fzf.Opts
---@field title string?
---@field cwd string?
---@field query string?
---@field header string?

---@param args string[]
---@param stdin (string[]|string)?
---@param on_stdout fun(data: string, opts: Fzf.Opts)
---@param opts Fzf.Opts?
---@return integer
function M.run(args, stdin, on_stdout, opts)
    opts = opts or {}

    local gcwd = vim.fn.getcwd(-1, -1)
    opts.cwd = opts.cwd or gcwd
    opts.cwd = vim.fs.abspath(opts.cwd)

    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"

    local width = math.min(160, vim.o.columns - 10)
    local height = math.min(35, vim.o.lines - 10)
    local winid = vim.api.nvim_open_win(buf, true, {
        relative = "editor",
        width = width,
        height = height,
        row = math.min(5, vim.o.lines),
        col = math.floor((vim.o.columns - width) / 2),
        border = "rounded",
        title = opts.title,
        style = "minimal",
    })

    local stdin_redirect_filename = os.tmpname()
    local output_filename = os.tmpname()

    local function get_output()
        local output = ""
        if vim.uv.fs_stat(output_filename) then
            output = vim.trim(vim.fn.readblob(output_filename))
        end
        rm_if_exists(output_filename)
        rm_if_exists(stdin_redirect_filename)
        return output
    end

    local args_fin = {}
    vim.list_extend(args_fin, DEFAULT_ARGS)

    local header = {}
    if opts.cwd ~= gcwd then
        table.insert(header, string.format("cwd: %s", vim.fs.relpath(gcwd, opts.cwd) or opts.cwd))
    end
    if opts.header then
        table.insert(header, opts.header)
    end
    if #header ~= 0 then
        vim.list_extend(args_fin, {
            "--header",
            table.concat(header, ", "),
        })
    end

    if opts.query then
        vim.list_extend(args_fin, {
            "--query",
            opts.query,
        })
    end

    vim.list_extend(args_fin, args)

    local args_escaped = {}
    for _, v in ipairs(args_fin) do
        table.insert(args_escaped, vim.fn.shellescape(v))
    end

    local exited = false
    local function on_exit()
        if exited then
            return
        end
        exited = true
        if vim.api.nvim_win_is_valid(winid) then
            vim.api.nvim_win_close(winid, true)
        end
        local output = get_output()
        if output ~= "" then
            on_stdout(output, opts)
        end
    end

    local stdin_input = ""
    local stdin_redirect = ""
    if type(stdin) == "table" then
        vim.fn.writefile(stdin, stdin_redirect_filename, "b")
        stdin_redirect = string.format("<%s", vim.fn.shellescape(stdin_redirect_filename))
    elseif type(stdin) == "string" then
        stdin_input = string.format("%s |", stdin)
    end

    local job = vim.fn.jobstart(
        string.format(
            "%sfzf %s >%s %s",
            stdin_input,
            table.concat(args_escaped, " "),
            vim.fn.shellescape(output_filename),
            stdin_redirect
        ),
        {
            term = true,
            on_exit = on_exit,
            stdin = "null",
            cwd = opts.cwd,
        }
    )
    vim.cmd("startinsert")

    vim.api.nvim_create_autocmd("WinLeave", {
        callback = function(ev)
            if ev.win == winid then
                on_exit()
                return true
            end
        end,
    })

    return job
end

---@param qf table
---@param separator string
---@param trim boolean
---@param opts Fzf.Opts?
local function fzf_run_qf(qf, separator, trim, opts)
    local cwd = vim.fn.getcwd(-1, -1)
    opts.cwd = cwd

    local items = {}
    for _, v in ipairs(qf.items) do
        local filename = v.filename
        if not filename then
            filename = vim.api.nvim_buf_get_name(v.bufnr)
        end
        filename = vim.fs.relpath(cwd, filename) or filename
        if trim then
            v.text = vim.trim(v.text)
        end
        table.insert(
            items,
            ansi_color(filename, 35)
                .. separator
                .. ansi_color(tostring(v.lnum), 32)
                .. separator
                .. v.col
                .. separator
                .. v.text
        )
    end

    local args = {
        "--ansi",
    }
    vim.list_extend(args, args_bat_fileloc_preview(separator))

    M.run(args, items, function(output, fin_opts)
        if action_quickfix(output, qf_maker_fileloc(separator), fin_opts) then
            return
        end
        action_open_fileloc(output, separator, fin_opts)
    end, opts)
end

---@param opts Fzf.Opts
---@param trim boolean
local function lsp_on_list_fzf_run(opts, trim)
    return function(what)
        if #what.items == 1 then
            vim.fn.setloclist(0, {}, " ", what)
            pcall(function()
                vim.cmd("lfirst | lolder")
            end)
            return
        end
        fzf_run_qf(what, FILE_SEPARATOR, trim, opts)
    end
end

---@param opts Fzf.Opts?
function M.qf(opts)
    opts = opts or {}

    local separator = FILE_SEPARATOR
    local qf = vim.fn.getqflist({ items = 1, title = 1 })
    fzf_run_qf(
        qf,
        separator,
        true,
        vim.tbl_extend("force", {
            title = string.format("Qf:%s", qf.title),
        }, opts)
    )
end

---@param opts Fzf.Opts?
function M.files(opts)
    opts = opts or {}

    M.run({ "--preview", get_file_preview("{}") }, "rg --files --hidden", function(output, fin_opts)
        if action_quickfix(output, qf_maker_file(), fin_opts) then
            return
        end
        M.action_open_file(output, fin_opts)
    end, vim.tbl_extend("force", { title = "Files" }, opts))
end

---@param opts Fzf.Opts?
---@param rg_args string[]?
function M.live_grep(opts, rg_args)
    opts = opts or {}
    rg_args = rg_args or {}

    local header
    if #rg_args ~= 0 then
        header = string.format("args: %s", table.concat(rg_args, " "))
    end

    local rg_args_escaped = {}
    for _, v in ipairs(rg_args) do
        table.insert(rg_args_escaped, vim.fn.shellescape(v))
    end

    local separator = FILE_SEPARATOR

    local rg_command = string.format(
        "rg 2>&1 --field-match-separator=%s --trim --column --color=always %s --",
        separator,
        table.concat(rg_args_escaped, " ")
    )

    local reload = string.format("reload:%s {q}", rg_command)

    ---@param output string
    ---@param fin_opts Fzf.Opts
    local function action_default(output, fin_opts)
        if action_quickfix(output, qf_maker_fileloc(separator), fin_opts) then
            return
        end
        action_open_fileloc(output, separator, fin_opts)
    end

    ---@param query string
    ---@param fuzzy_opts Fzf.Opts
    local function run_fuzzy(query, fuzzy_opts)
        local args = {
            "--ansi",
        }
        vim.list_extend(args, args_bat_fileloc_preview(separator))

        local stdin = string.format("%s %s", rg_command, vim.fn.shellescape(query))
        fuzzy_opts = vim.tbl_extend("force", fuzzy_opts, {
            title = string.format("Grepped: %s", query),
        })

        M.run(args, stdin, action_default, fuzzy_opts)
    end

    local args = {
        "--disabled",
        "--ansi",
        "--bind",
        string.format("start:%s", reload),
        "--bind",
        string.format("change:%s", reload),
        "--bind",
        "ctrl-f:become:echo \x1bfuzzy {q}",
    }
    vim.list_extend(args, args_bat_fileloc_preview(separator))

    M.run(args, nil, function(output, fin_opts)
        if vim.startswith(output, "\x1bfuzzy") then
            local fuzzy_query = output:match("^\x1bfuzzy (.*)$")
            run_fuzzy(fuzzy_query or "", fin_opts)
            return
        end
        action_default(output, fin_opts)
    end, vim.tbl_extend("force", { header = header, title = "LiveGrep" }, opts))
end

---@param opts Fzf.Opts?
function M.lsp_definitions(opts)
    opts = opts or {}

    vim.lsp.buf.definition({
        on_list = lsp_on_list_fzf_run(
            vim.tbl_extend("force", {
                title = "Lsp Definitions",
            }, opts),
            true
        ),
    })
end

---@param opts Fzf.Opts?
function M.lsp_typedefs(opts)
    opts = opts or {}

    vim.lsp.buf.type_definition({
        on_list = lsp_on_list_fzf_run(
            vim.tbl_extend("force", {
                title = "Lsp Type Definitions",
            }, opts),
            true
        ),
    })
end

---@param opts Fzf.Opts?
function M.lsp_implementation(opts)
    opts = opts or {}

    vim.lsp.buf.implementation({
        on_list = lsp_on_list_fzf_run(
            vim.tbl_extend("force", {
                title = "Lsp Implementations",
            }, opts),
            true
        ),
    })
end

---@param opts Fzf.Opts?
function M.lsp_references(opts)
    opts = opts or {}

    vim.lsp.buf.references(nil, {
        on_list = lsp_on_list_fzf_run(vim.tbl_extend("force", { title = "Lsp References" }, opts), true),
    })
end

---@param opts Fzf.Opts?
function M.lsp_document_symbol(opts)
    opts = opts or {}

    vim.lsp.buf.document_symbol({
        on_list = lsp_on_list_fzf_run(vim.tbl_extend("force", { title = "Lsp Document Symbols" }, opts), false),
    })
end

---@param opts Fzf.Opts?
function M.grep_project(opts)
    opts = opts or {}

    local separator = FILE_SEPARATOR

    local args = {
        "--ansi",
    }
    vim.list_extend(args, args_bat_fileloc_preview(separator))

    M.run(
        args,
        string.format(
            "rg --color=always --field-match-separator=%s --trim --hidden --column ''",
            vim.fn.shellescape(separator)
        ),
        function(output, fin_opts)
            if action_quickfix(output, qf_maker_fileloc(separator), fin_opts) then
                return
            end
            action_open_fileloc(output, separator, fin_opts)
        end,
        vim.tbl_extend("force", { title = "Grep Project" }, opts)
    )
end

---@param opts Fzf.Opts?
function M.oldfiles(opts)
    opts = opts or {}

    local cwd = vim.fn.getcwd(-1, -1)
    local oldfiles = {}
    for _, v in ipairs(vim.v.oldfiles) do
        local relpath = vim.fs.relpath(cwd, v)
        if relpath then
            table.insert(oldfiles, relpath)
        end
    end

    M.run(
        { "--preview", get_file_preview("{}") },
        oldfiles,
        function(output, fin_opts)
            if action_quickfix(output, qf_maker_file(), fin_opts) then
                return
            end
            M.action_open_file(output, fin_opts)
        end,
        vim.tbl_extend("force", {
            title = "Oldfiles",
            cwd = cwd,
        }, opts)
    )
end

---@param opts Fzf.Opts?
function M.buffers(opts)
    opts = opts or {}

    local cwd = vim.fn.getcwd(-1, -1)
    local bufnrs = vim.api.nvim_list_bufs()

    local items = {}
    for _, v in ipairs(bufnrs) do
        local info = vim.fn.getbufinfo(v)[1]
        local name = vim.api.nvim_buf_get_name(v)
        name = vim.fs.relpath(cwd, name) or name
        table.insert(items, {
            lastused = info.lastused,
            name = name,
            nr = v,
        })
    end
    vim.list.unique(items, "name")
    table.sort(items, function(a, b)
        return a.lastused > b.lastused
    end)

    local stdin = {}
    for _, v in ipairs(items) do
        table.insert(stdin, ansi_color(tostring(v.nr), 32) .. FILE_SEPARATOR .. v.name)
    end

    ---@param output string
    ---@return integer?,string?
    local function parse_output(output)
        local nr, name = output:match(string.format("^(.-)%s(.-)$", FILE_SEPARATOR))
        if not nr or not name then
            return
        end
        local nr_number = tonumber(nr)
        if not nr_number then
            return
        end
        return nr, name
    end

    ---@param line string
    ---@return table?
    local function qf_maker(line)
        local nr, name = parse_output(line)
        if not nr or not name then
            return
        end
        local nr_number = tonumber(nr)
        if not nr_number then
            return
        end
        if not vim.uv.fs_stat(name) then
            name = nil
        end

        return {
            bufnr = tonumber(nr),
            filename = name,
            lnum = 1,
            col = 1,
        }
    end

    M.run(
        {
            "--ansi",
            "--preview",
            get_file_preview("{2}"),
            "--delimiter",
            FILE_SEPARATOR,
        },
        stdin,
        function(output, fin_opts)
            if action_quickfix(output, qf_maker, fin_opts) then
                return
            end
            local _, name = parse_output(output)
            if name then
                M.action_open_file(name, fin_opts)
                return
            end
        end,
        vim.tbl_extend("force", {
            title = "Buffers",
            cwd = cwd,
        }, opts)
    )
end

return M
