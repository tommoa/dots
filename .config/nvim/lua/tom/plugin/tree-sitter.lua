return {
  {
    'arborist-ts/arborist.nvim',
    event = { 'BufReadPre', 'BufNewFile' },
    cmd = { 'Arborist', 'ArboristInstall', 'ArboristUpdate', 'ArboristClean' },
    config = function()
      require('arborist').setup({
        prefer_wasm = vim.fn.has('nvim-0.13') == 1 and vim._ts_add_language_from_wasm ~= nil,
        install_popular = false,
        update_cadence = 'weekly',
      })
    end,
  },
}
