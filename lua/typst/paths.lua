local M = {}
local fs, api = vim.fs, vim.api
local windows = vim.fn.has("win32") == 1

local function normalize(path)
  return fs.normalize(path, { expand_env = false })
end

local function key(path)
  path = normalize(path)
  return windows and path:lower() or path
end

function M.absolute(base, path)
  if path:match("^[/\\]") or path:match("^%a:[/\\]") then return normalize(path) end
  return normalize(fs.joinpath(base, path))
end

-- Resolve existing ancestors even when the file or output directory is new.
function M.realpath(path)
  local resolved = vim.uv.fs_realpath(path)
  if resolved then return normalize(resolved) end
  local parent = fs.dirname(path)
  if not parent or parent == path then return path end
  return fs.joinpath(M.realpath(parent), fs.basename(path))
end

function M.inside(path, root)
  return vim.startswith(key(path), key(root):gsub("/$", "") .. "/")
end

-- bufnr() treats filenames such as chapter[1].typ as patterns.
function M.buffer(path)
  local target = key(path)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local name = api.nvim_buf_get_name(buf)
    if name ~= "" and key(name) == target then return buf end
  end
  return -1
end

return M
