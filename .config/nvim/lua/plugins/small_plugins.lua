return {
  { "ray-x/go.nvim", ft="go", },
  { "ray-x/guihua.lua", ft="go", },
  { "tpope/vim-sleuth", event = "BufReadPre", },
  { "lukas-reineke/indent-blankline.nvim", main = "ibl", event="BufReadPost", },
  { "folke/twilight.nvim", ft = "markdown" },
  { "djoshea/vim-autoread", event = "BufRead" },
  {
    "3rd/image.nvim",
    build = false, -- so that it doesn't build the rock https://github.com/3rd/image.nvim/issues/91#issuecomment-2453430239
    -- Was a start plugin: it loaded eagerly AND probed the terminal for graphics
    -- support at startup (a likely cause of Oil feeling laggy on launch). VeryLazy
    -- lets Oil paint first, then image.nvim initializes right after.
    event = "VeryLazy",
    opts = {
      processor = "magick_cli",
      -- Unicode placeholders are text cells, so tmux panes, splits and scrolling move
      -- and clip images with the text instead of leaving them painted on the screen.
      kitty_method = "unicode-placeholders",
      -- Hide images while their tmux window is not the visible one (needs visual-activity off).
      tmux_show_only_in_active_window = true,
    }
  },
}
