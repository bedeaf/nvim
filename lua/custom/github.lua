-- Git / GitHub from Neovim: commit, push and pull requests for the repo of the current file.
-- LazyVim already provides: Space gs status, gl log, gd diff, gb blame, gB open in browser,
-- gp / gP pull request list, gi / gI issues. This module adds the write side.
local M = {}

local function repo_root()
  local root = vim.fs.root(0, '.git')
  if not root then
    vim.notify('Bu dosya bir git deposunda değil', vim.log.levels.WARN)
  end
  return root
end

local function git(root, args)
  local result = vim.system(vim.list_extend({'git', '-C', root}, args), {text = true}):wait()
  return result.code == 0, vim.trim((result.stdout or '') .. (result.stderr or ''))
end

-- Runs in a floating terminal so prompts (gh questions, credentials) stay answerable.
local function run(root, cmd, title)
  Snacks.terminal(cmd, {
    cwd = root,
    auto_close = false,
    win = {position = 'float', title = ' ' .. title .. ' ', width = 0.7, height = 0.6},
  })
end

local function default_branch(root)
  local ok, ref = git(root, {'symbolic-ref', '--short', 'refs/remotes/origin/HEAD'})
  return ok and ref:gsub('^origin/', '') or 'main'
end

function M.commit()
  local root = repo_root()
  if not root then return end
  vim.cmd('silent! wall')
  local _, staged = git(root, {'diff', '--cached', '--name-only'})
  local function ask_message()
    vim.ui.input({prompt = 'Commit mesajı: '}, function(msg)
      if not msg or vim.trim(msg) == '' then return end
      local ok, out = git(root, {'commit', '-m', msg})
      vim.notify(out, ok and vim.log.levels.INFO or vim.log.levels.ERROR, {title = 'git commit'})
    end)
  end
  if staged ~= '' then
    ask_message()
    return
  end
  local _, changes = git(root, {'status', '--porcelain'})
  if changes == '' then
    vim.notify('Commit edilecek değişiklik yok', vim.log.levels.INFO)
    return
  end
  -- Nothing staged: show what would go in before staging everything.
  vim.ui.select({'Evet, hepsini ekle', 'Hayır (Space gs ile tek tek seç)'}, {
    prompt = 'Stage edilmiş dosya yok. Şunların hepsi eklensin mi?\n' .. changes,
  }, function(_, idx)
    if idx ~= 1 then return end
    git(root, {'add', '-A'})
    ask_message()
  end)
end

function M.push()
  local root = repo_root()
  if not root then return end
  run(root, {'git', 'push', '-u', 'origin', 'HEAD'}, 'git push')
end

function M.new_branch()
  local root = repo_root()
  if not root then return end
  vim.ui.input({prompt = 'Yeni branch adı: '}, function(name)
    if not name or vim.trim(name) == '' then return end
    local ok, out = git(root, {'switch', '-c', vim.trim(name)})
    vim.notify(out, ok and vim.log.levels.INFO or vim.log.levels.ERROR, {title = 'git switch'})
  end)
end

function M.pr_create()
  local root = repo_root()
  if not root then return end
  local _, branch = git(root, {'branch', '--show-current'})
  if branch == default_branch(root) then
    vim.notify('Şu an ' .. branch .. ' branch\'indesin. PR için önce Space gN ile yeni branch aç.',
      vim.log.levels.WARN)
    return
  end
  -- Pushes the branch if needed, then asks title / body with commit info prefilled.
  run(root, {'sh', '-c', 'git push -u origin HEAD && gh pr create --fill'}, 'gh pr create')
end

function M.pr_open()
  local root = repo_root()
  if not root then return end
  run(root, {'gh', 'pr', 'view', '--web'}, 'gh pr view')
end

function M.setup()
  local map = vim.keymap.set
  map('n', '<leader>gc', M.commit, {desc = 'Git commit'})
  map('n', '<leader>gu', M.push, {desc = 'Git push (upload)'})
  map('n', '<leader>gN', M.new_branch, {desc = 'Git new branch'})
  map('n', '<leader>gn', M.pr_create, {desc = 'GitHub: new pull request'})
  map('n', '<leader>gw', M.pr_open, {desc = 'GitHub: open this branch\'s PR in browser'})
end

return M
