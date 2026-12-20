local picker = require("typst.picker")
local config = require("typst.config")
local select = vim.ui.select
local fzf_module = "fzf-lua.providers.ui_select"
local previous_fzf = package.loaded[fzf_module]
local items = { {}, {} }
local opts = { prompt = "Choose" }
local calls = 0

vim.ui.select = function(values, options, callback)
  assert(values == items and options == opts)
  calls = calls + 1
  if calls == 1 then
    callback(items[2], 2)
  else
    callback(nil, nil)
  end
end

local ok, err = pcall(function()
  config.setup({ picker = "native" })
  picker.select(items, opts, function(item, index)
    assert(item == items[2] and index == 2)
  end)
  config.setup({ picker = "auto" })
  picker.select(items, opts, function(item, index)
    assert(item == nil and index == nil)
  end)
  local completed = false
  picker.select({}, opts, function(item, index)
    assert(item == nil and index == nil)
    completed = true
  end)
  assert(vim.wait(1000, function() return completed end))
  assert(calls == 2)

  package.loaded[fzf_module] = {
    ui_select = function(values, options, callback)
      assert(values == items and options.format_item(items[2]) == "two lines")
      callback(nil, nil)
    end,
  }
  config.setup({ picker = "fzf-lua" })
  picker.select(items, { format_item = function() return "two\nlines" end }, function(item, index)
    assert(item == nil and index == nil)
    completed = false
  end)
  assert(not completed and calls == 2)
end)

vim.ui.select = select
package.loaded[fzf_module] = previous_fzf
config.setup()
assert(ok, err)
