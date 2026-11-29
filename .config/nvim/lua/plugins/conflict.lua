return {
    {
        "akinsho/git-conflict.nvim",
        event = "BufRead",
        version = "*",
        opts = {
            default_mappings = true,
            default_commands = true,
            disable_diagnostics = false,
            list_opener = 'copen',
            highlights = {
                incoming = 'DiffAdd',
                current = 'DiffText',
            },
        },
    },
}
