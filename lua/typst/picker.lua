local M = {}

local function telescope(items, opts, callback)
  local actions = require("telescope.actions")
  local state = require("telescope.actions.state")
  local complete = vim.schedule_wrap(callback)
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
      local confirmed = false
      vim.api.nvim_create_autocmd("BufWipeout", {
        buffer = buf,
        once = true,
        callback = function()
          if not confirmed then
            complete()
          end
        end,
      })
      actions.select_default:replace(function()
        local entry = state.get_selected_entry()
        confirmed = true
        actions.close(buf)
        if entry then
          complete(entry.value, entry.index)
        else
          complete()
        end
      end)
      return true
    end,
  }):find()
end

function M.select(items, opts, callback)
  if #items == 0 then
    vim.schedule(function() callback() end)
    return
  end
  local picker = require("typst.config").get().picker
  if picker == "snacks" then
    local ok, snacks = pcall(require, "snacks")
    if ok then
      local handle = snacks.picker.select(items, opts, callback)
      if not handle then
        vim.schedule(function() callback() end)
      end
      return handle
    end
  elseif picker == "telescope" and pcall(require, "telescope") then
    return telescope(items, opts, callback)
  elseif picker == "fzf-lua" then
    local ok, fzf = pcall(require, "fzf-lua.providers.ui_select")
    if ok then
      return fzf.ui_select(items, vim.tbl_extend("force", opts, {
        format_item = function(item)
          return (opts.format_item or tostring)(item):gsub("[\r\n]", " ")
        end,
      }), callback)
    end
  end
  return vim.ui.select(items, opts, callback)
end

return M
