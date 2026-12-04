-- Extra colorschemes (dark-focused). Browse them with live preview: <leader>uC
-- To make one the default, set it in LazyVim's opts, e.g.:
--   { "LazyVim/LazyVim", opts = { colorscheme = "kanagawa-wave" } }
-- tokyonight and catppuccin ship with LazyVim already.
return {
  { "rebelot/kanagawa.nvim", lazy = true }, -- kanagawa-wave, kanagawa-dragon
  { "rose-pine/neovim", name = "rose-pine", lazy = true }, -- rose-pine-main, rose-pine-moon
  { "ellisonleao/gruvbox.nvim", lazy = true },
  { "sainnhe/gruvbox-material", lazy = true },
  { "sainnhe/everforest", lazy = true },
  { "sainnhe/sonokai", lazy = true },
  { "EdenEast/nightfox.nvim", lazy = true }, -- nightfox, carbonfox, duskfox, nordfox, terafox
  { "navarasu/onedark.nvim", lazy = true },
  { "olimorris/onedarkpro.nvim", lazy = true }, -- onedark, onedark_vivid, onedark_dark
  { "Mofiqul/dracula.nvim", lazy = true },
  { "gbprod/nord.nvim", lazy = true },
  { "AlexvZyl/nordic.nvim", lazy = true },
  { "bluz71/vim-moonfly-colors", name = "moonfly", lazy = true },
  { "bluz71/vim-nightfly-colors", name = "nightfly", lazy = true },
  { "craftzdog/solarized-osaka.nvim", lazy = true },
  { "scottmckendry/cyberdream.nvim", lazy = true },
  { "marko-cerovac/material.nvim", lazy = true },
  { "tiagovla/tokyodark.nvim", lazy = true },
  { "vague2k/vague.nvim", lazy = true },
  { "Mofiqul/vscode.nvim", lazy = true },
  { "projekt0n/github-nvim-theme", name = "github-theme", lazy = true },
  { "ribru17/bamboo.nvim", lazy = true, opts = {} }, -- variants need setup() to have run
  { "oxfist/night-owl.nvim", lazy = true },
  { "datsfilipe/vesper.nvim", lazy = true },
  { "slugbyte/lackluster.nvim", lazy = true },
}
