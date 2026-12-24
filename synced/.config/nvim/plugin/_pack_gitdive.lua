require("gitdive").setup({
    get_absolute_file = function()
        return vim.fn.expand("%:p")
    end,
})
