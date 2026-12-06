-- doctr: K explains C/C++ functions, types and constants in Turkish
-- (signature reading + Turkish glibc manual + Turkish man pages). github.com/bedeaf/doctr.nvim
return {
  {'bedeaf/doctr.nvim', build = ':DoctrKur', opts = {}},
  -- LazyVim maps K to hover on every LSP attach; leave K to doctr (it falls back to hover outside C/C++).
  {'neovim/nvim-lspconfig', opts = function(_, opts)
    table.insert(opts.servers['*'].keys, {'K', false})
  end},
}
