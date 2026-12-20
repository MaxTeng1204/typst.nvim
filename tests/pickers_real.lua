local enabled = {
  snacks = vim.env.TYPST_TEST_SNACKS == "1",
  telescope = vim.env.TYPST_TEST_TELESCOPE == "1",
  ["fzf-lua"] = vim.env.TYPST_TEST_FZF_LUA == "1",
}
if not (enabled.snacks or enabled.telescope or enabled["fzf-lua"]) then
  return
end

local api = vim.api
local config = require("typst.config")
local picker = require("typst.picker")
local ui_select = vim.ui.select
local item = { label = "Typst picker test" }

local function exercise(name, interact)
  config.setup({ picker = name })
  for _, accept in ipairs({ true, false }) do
    local source_win = api.nvim_get_current_win()
    local calls, actual, index, callback_win = 0
    local handle = picker.select({ item }, {
      prompt = "Typst picker",
      format_item = function(value) return value.label end,
    }, function(selected, idx)
      calls, actual, index, callback_win = calls + 1, selected, idx, api.nvim_get_current_win()
    end)
    interact(handle, accept)
    assert(vim.wait(3000, function() return calls > 0 end), name .. " callback missing")
    assert(vim.wait(1000, function() return api.nvim_get_current_win() == source_win end))
    assert(calls == 1 and callback_win == source_win, name .. " callback must run once in the source window")
    if accept then
      assert(actual == item and index == 1, name .. " returned the wrong item or index")
    else
      assert(actual == nil and index == nil, name .. " cancellation returned an item")
    end
    assert(vim.ui.select == ui_select)
  end
end

local ok, err = pcall(function()
  if enabled.snacks then
    exercise("snacks", function(handle, accept)
      assert(handle and vim.wait(3000, function() return handle:current() ~= nil end))
      if accept then
        handle:action("confirm")
      else
        handle:close()
      end
    end)
  end
  if enabled.telescope then
    local actions = require("telescope.actions")
    local state = require("telescope.actions.state")
    exercise("telescope", function(_, accept)
      local buf = api.nvim_get_current_buf()
      assert(vim.bo[buf].filetype == "TelescopePrompt")
      assert(vim.wait(3000, function() return state.get_selected_entry() ~= nil end))
      if accept then
        actions.select_default(buf)
      else
        actions.close(buf)
      end
    end)
  end
  if enabled["fzf-lua"] then
    exercise("fzf-lua", function(_, accept)
      local job
      assert(vim.wait(3000, function()
        local buf = api.nvim_get_current_buf()
        job = vim.b[buf].terminal_job_id
        return job and table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n"):find(item.label, 1, true)
      end), "fzf terminal did not show the item")
      api.nvim_chan_send(job, accept and "\r" or "\3")
    end)
  end
end)

config.setup()
assert(ok, err)
