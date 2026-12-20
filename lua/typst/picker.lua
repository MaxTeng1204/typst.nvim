local M = {}

local function telescope(items, opts, callback)
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  require("telescope.pickers").new({}, {
    prompt_title = opts.prompt,
    finder = require("telescope.finders").new_table({
      results = items,
      entry_maker = function(item)
        local text = (opts.format_item or tostring)(item)
        return { value = item, display = text, ordinal = text }
      end,
    }),
    sorter = require("telescope.config").values.generic_sorter({}),
    attach_mappings = function(buf)
      actions.select_default:replace(function()
        local entry = state.get_selected_entry()
        actions.close(buf)
        callback(entry and entry.value, entry and entry.index)
      end)
      return true
    end,
  }):find()
end

function M.select(items, opts, callback)
  local picker = require("typst.config").get().picker
  if picker == "snacks" then
    local ok, mod = pcall(require, "snacks.picker")
    if ok then return mod.select(items, opts, callback) end
  elseif picker == "telescope" and pcall(require, "telescope") then
    return telescope(items, opts, callback)
  elseif picker == "fzf-lua" then
    local ok, fzf = pcall(require, "fzf-lua")
    if ok then
      local lines = {}
      for i, item in ipairs(items) do
        lines[i] = i .. "\t" .. (opts.format_item or tostring)(item):gsub("[\r\n]", " ")
      end
      return fzf.fzf_exec(lines, {
        prompt = opts.prompt,
        fzf_opts = { ["--with-nth"] = "2.." },
        actions = { default = function(selection)
          local i = tonumber(selection[1]:match("^%d+"))
          callback(items[i], i)
        end },
      })
    end
  end
  return vim.ui.select(items, opts, callback)
end

return M
