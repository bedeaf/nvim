-- Faster C++ highlighting.
--
-- nvim-treesitter's C++ highlight query spells out namespaced names level by
-- level (a::f, a::b::f, a::b::c::f and deeper through #has-ancestor?), once
-- for calls, once for template calls and once for definitions. Tree-sitter
-- compiles every such pattern by walking the whole C++ parse table, so the
-- first C++ file of a session waited ~0.7 s for the query alone.
--
-- Here those twelve patterns become three that match any depth: a small Lua
-- check climbs the a::b:: chain and looks at what holds the whole name. The
-- rest of the query stays as nvim-treesitter ships it, and when its patterns
-- change shape the original query is used unchanged.
local M = {}

-- The node that holds a whole a::b::c name, given its innermost part.
local function holder(node)
  local parent = node:parent()
  while parent and parent:type() == 'qualified_identifier' do
    node, parent = parent, parent:parent()
  end
  return parent
end

-- #cpp-name-in? @name kind: the whole a::b::c name sits directly in a `kind` node.
local function name_in(match, _, _, predicate)
  local nodes = match[predicate[2]]
  if not nodes or #nodes == 0 then
    return false
  end
  for _, node in ipairs(nodes) do
    local parent = holder(node)
    if not parent or parent:type() ~= predicate[3] then
      return false
    end
  end
  return true
end

local REPLACEMENT = [[
((qualified_identifier (identifier) @function) @_name
  (#cpp-name-in? @_name function_declarator))

((qualified_identifier (identifier) @function.call) @_name
  (#cpp-name-in? @_name call_expression))

((qualified_identifier (template_function (identifier) @function.call)) @_name
  (#cpp-name-in? @_name call_expression))
]]

-- Patterns replaced (the three one-level ones must all be present).
local ONE_LEVEL = {
  '(function_declarator (qualified_identifier (identifier) @function))',
  '(call_expression (qualified_identifier (identifier) @function.call))',
  '(call_expression (qualified_identifier (template_function (identifier) @function.call)))',
}
-- GNU C's local labels: rare, and the costliest C pattern.
local LABEL = '(declaration type: (type_identifier) @_type declarator: (identifier) @label (#eq? @_type "__label__"))'

-- Top-level patterns of a query text, with their byte spans.
local function patterns(text)
  local found, depth, start, i, n = {}, 0, nil, 1, #text
  while i <= n do
    local ch = text:sub(i, i)
    if ch == ';' and depth == 0 then
      i = text:find('\n', i) or n
    elseif ch == '"' then
      i = i + 1
      while i <= n and text:sub(i, i) ~= '"' do
        if text:sub(i, i) == '\\' then
          i = i + 1
        end
        i = i + 1
      end
    elseif ch == '(' or ch == '[' then
      if depth == 0 then
        start = i
      end
      depth = depth + 1
    elseif ch == ')' or ch == ']' then
      depth = depth - 1
      if depth == 0 then
        local stop = i
        local tail = text:sub(stop + 1):match('^[%*%+%?]?%s*@[%w%._%-]+') or text:sub(stop + 1):match('^[%*%+%?]')
        while tail do
          stop = stop + #tail
          tail = text:sub(stop + 1):match('^%s*@[%w%._%-]+')
        end
        local flat = text:sub(start, stop):gsub('%s+', ' '):gsub('%( ', '('):gsub(' %)', ')')
        found[#found + 1] = {start = start, stop = stop, flat = flat}
        i = stop
      end
    end
    i = i + 1
  end
  return found
end

-- nvim-treesitter's C and C++ highlight files. It is not on the runtimepath
-- yet when the first file opens, so its folder comes from lazy.nvim.
local function query_files()
  if package.loaded['nvim-treesitter'] then
    return vim.treesitter.query.get_files('cpp', 'highlights')
  end
  local ok, config = pcall(require, 'lazy.core.config')
  local plugin = ok and config.plugins['nvim-treesitter']
  if not plugin then
    return {}
  end
  local root = plugin.dir .. '/runtime/queries/'
  local handle = io.open(root .. 'cpp/highlights.scm', 'r')
  local modeline = handle and handle:read('*l')
  if handle then
    handle:close()
  end
  if modeline ~= '; inherits: c' then
    return {}
  end
  return {root .. 'c/highlights.scm', root .. 'cpp/highlights.scm'}
end

-- The C++ highlight query with the namespaced-name patterns replaced, or nil.
function M.build()
  local files = query_files()
  if #files == 0 then
    return nil
  end
  local parts = {}
  for _, file in ipairs(files) do
    local handle = io.open(file, 'r')
    if not handle then
      return nil
    end
    parts[#parts + 1] = handle:read('*a')
    handle:close()
  end
  local text = table.concat(parts, '\n')
  local drop, first, seen = {}, nil, 0
  for _, pattern in ipairs(patterns(text)) do
    local nested = pattern.flat:find('(qualified_identifier (qualified_identifier', 1, true)
    local one = vim.tbl_contains(ONE_LEVEL, pattern.flat)
    if one then
      seen = seen + 1
    end
    if nested or one or pattern.flat == LABEL then
      drop[#drop + 1] = pattern
      if not first and (nested or one) then
        first = pattern
      end
    end
  end
  if seen ~= #ONE_LEVEL then
    return nil
  end
  table.sort(drop, function(a, b) return a.start > b.start end)
  for _, pattern in ipairs(drop) do
    local new = pattern == first and REPLACEMENT or ''
    text = text:sub(1, pattern.start - 1) .. new .. text:sub(pattern.stop + 1)
  end
  -- Modelines are read from the top of a set query: the C file's must not apply twice.
  return '\n' .. text
end

function M.apply()
  local ok, text = pcall(M.build)
  if ok and text then
    vim.treesitter.query.set('cpp', 'highlights', text)
  end
end

-- Call after lazy.nvim is set up. Setting a query only stores its text: it is
-- compiled when the first C++ buffer needs it.
function M.setup()
  vim.treesitter.query.add_predicate('cpp-name-in?', name_in, {force = true})
  M.apply()
end

return M
