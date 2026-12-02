-- Claude Code in a right-hand split that takes 30% of the screen.
-- Space cc shows / hides it. Claude starts in the project root of the file you are editing,
-- so it sees that project. Each project keeps its own session; hiding never stops one.
local M = {}

local RATIO = 0.30
local MIN_WIDTH = 40
local state = {win = nil, sessions = {}} -- sessions[root] = terminal buffer

local function width()
  return math.max(MIN_WIDTH, math.floor(vim.o.columns * RATIO))
end

local function visible()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

local function project_root()
  local ok, root = pcall(function() return require('custom.ide.project').root(0) end)
  if ok and type(root) == 'string' and vim.fn.isdirectory(root) == 1 then
    return root
  end
  return vim.fn.getcwd()
end

local function style(win, root)
  vim.wo[win].winfixwidth = true
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].foldcolumn = '0'
  -- Show which project this session belongs to.
  vim.wo[win].winbar = ' Claude · ' .. vim.fn.fnamemodify(root, ':~')
end

local function terminal_keys(buf)
  local opts = {buffer = buf, nowait = true}
  -- The global terminal <Esc> map leaves terminal mode; here Esc must reach Claude (stop / cancel).
  vim.keymap.set('t', '<Esc>', '<Esc>', vim.tbl_extend('force', opts, {desc = 'Esc to Claude'}))
  -- Ctrl+\ Ctrl+n still leaves terminal mode. Ctrl+h jumps back to the code without it.
  vim.keymap.set('t', '<C-h>', '<C-\\><C-n><C-w>h', vim.tbl_extend('force', opts, {desc = 'Back to code'}))
end

local function start(root)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(state.win, buf)
  vim.api.nvim_set_current_win(state.win)
  vim.fn.jobstart({'claude'}, {term = true, cwd = root})
  vim.bo[buf].buflisted = false
  terminal_keys(buf)
  state.sessions[root] = buf
  vim.api.nvim_create_autocmd('TermClose', {
    buffer = buf,
    once = true,
    callback = function()
      -- /exit: close the split and forget this project's session.
      vim.schedule(function()
        state.sessions[root] = nil
        if visible() and vim.api.nvim_win_get_buf(state.win) == buf and #vim.api.nvim_list_wins() > 1 then
          vim.api.nvim_win_close(state.win, true)
          state.win = nil
        end
        if vim.api.nvim_buf_is_valid(buf) then
          vim.api.nvim_buf_delete(buf, {force = true})
        end
      end)
    end,
  })
end

function M.toggle()
  if visible() then
    vim.api.nvim_win_hide(state.win)
    state.win = nil
    return
  end
  local root = project_root()
  vim.cmd('botright vsplit')
  state.win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_width(state.win, width())
  local buf = state.sessions[root]
  if buf and vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_win_set_buf(state.win, buf)
  else
    start(root)
  end
  style(state.win, root)
  vim.cmd('startinsert')
end

function M.setup()
  vim.keymap.set('n', '<leader>cc', M.toggle, {desc = 'Claude Code: show / hide (30%, project root)'})
  vim.api.nvim_create_autocmd('VimResized', {
    group = vim.api.nvim_create_augroup('ClaudeSplit', {clear = true}),
    callback = function()
      if visible() then
        vim.api.nvim_win_set_width(state.win, width())
      end
    end,
  })
end

return M
