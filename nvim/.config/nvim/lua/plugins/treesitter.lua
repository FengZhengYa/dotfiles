return {
  "nvim-treesitter/nvim-treesitter",
  build = ":TSUpdate",
  opts = {
    ensure_installed = { "lua", "vim", "vimdoc", "bash", "json", "yaml", "markdown" },
    highlight = { enable = true },
  },
}
