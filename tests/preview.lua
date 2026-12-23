local api = vim.api
local compile = require("typst.compile")
local original_preview = package.loaded["typst.preview"]
local original_project = package.loaded["typst.project"]
local original_config = package.loaded["typst.config"]
local original_pdf = compile._pdf
local original_command = compile._tinymist_command
local original_rpc = compile._start_tinymist
local original_open = vim.ui.open
local initial_buf = api.nvim_get_current_buf()
local root = vim.fn.getcwd()
local path = vim.fs.joinpath(root, "preview-test.typ")
local buf = api.nvim_create_buf(false, false)
local chapter = api.nvim_create_buf(false, false)
local other = api.nvim_create_buf(false, false)
local chapter_path = vim.fs.joinpath(root, "preview-chapter[1]-test.typ")
local other_path = vim.fs.joinpath(root, "preview-chapter1-test.typ")
local opts = { enabled = true, backend = "preview_test", update = "manual", delay = 15 }
local logs = {}
local preview

local ok, failure = pcall(function()
  api.nvim_buf_set_name(buf, path)
  api.nvim_buf_set_name(chapter, chapter_path)
  api.nvim_buf_set_name(other, other_path)
  api.nvim_set_current_buf(buf)
  local changed
  local chapter_entry = path
  local resolutions = {}
  package.loaded["typst.project"] = {
    entry = function(owner, callback) callback(owner == other and other_path or owner == chapter and chapter_entry or path) end,
    _entry = function(owner, callback, interactive)
      assert(not interactive)
      if owner == buf then
        table.insert(resolutions, callback)
      else
        callback(owner == other and other_path or chapter_entry)
      end
    end,
    _on_change = function(callback) changed = callback end,
    get_root = function() return root end,
    options = function() return { preview = { backend = "ignored_project_backend" } } end,
  }
  package.loaded["typst.config"] = {
    get = function() return { preview = opts } end,
  }
  package.loaded["typst.preview"] = nil
  preview = require("typst.preview")
  compile._tinymist_command = function() return { "tinymist" } end
  local compile_count, opens, updates, stops = 0, 0, 0, 0
  local fail_compile = false
  local handle = {}
  compile._pdf = function(_, entry, options, callback)
    assert(entry == path)
    compile_count = compile_count + 1
    local cancelled
    vim.schedule(function()
      if not cancelled then
        callback(not fail_compile and path .. ".pdf" or nil)
      end
    end)
    return function() cancelled = true end
  end
  preview.register("preview_test", {
    open = function(pdf)
      assert(pdf == path .. ".pdf")
      opens = opens + 1
      return handle
    end,
    update = function(state, pdf)
      assert(state == handle and pdf == path .. ".pdf")
      updates = updates + 1
    end,
    sync = function(state, file, line, col)
      assert(state == handle and file == path and line == 0 and col == 0)
      logs.sync = true
    end,
    stop = function(state)
      assert(state == handle)
      stops = stops + 1
    end,
  })

  preview.start()
  assert(vim.wait(1000, function() return opens == 1 end))
  assert(preview.status() == "preview_test")
  api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  api.nvim_exec_autocmds("BufWritePost", { buffer = buf })
  assert(compile_count == 1)
  preview.refresh()
  assert(vim.wait(1000, function() return updates == 1 end))
  assert(opens == 1 and compile_count == 2)
  preview.sync()
  assert(logs.sync)
  fail_compile = true
  preview.refresh()
  assert(vim.wait(25, function() return updates > 1 end) == false)
  assert(preview.status() == "preview_test")
  preview.stop()
  assert(preview.status() == "stopped" and stops == 1)

  opts.update = "on_type"
  fail_compile = false
  preview.start()
  assert(vim.wait(1000, function() return opens == 2 end))
  for _ = 1, 3 do
    api.nvim_exec_autocmds("TextChangedI", { buffer = buf })
  end
  assert(vim.wait(1000, function() return updates == 2 end))
  assert(compile_count == 5)
  api.nvim_exec_autocmds("TextChangedP", { buffer = buf })
  preview.stop()
  assert(vim.wait(40, function() return updates > 2 end) == false)
  assert(compile_count == 5 and stops == 2)

  opts.update = "on_save"
  preview.start()
  assert(vim.wait(1000, function() return opens == 3 end))
  api.nvim_exec_autocmds("TextChanged", { buffer = buf })
  assert(compile_count == 6)
  api.nvim_set_current_buf(other)
  api.nvim_exec_autocmds("BufWritePost", { buffer = other })
  preview.refresh()
  preview.stop()
  assert(compile_count == 6 and preview.status() == "stopped" and preview.status(buf) == "preview_test")
  api.nvim_set_current_buf(chapter)
  assert(preview.status() == "preview_test")
  api.nvim_exec_autocmds("BufWritePost", { buffer = chapter })
  assert(vim.wait(1000, function() return updates == 3 end))
  assert(compile_count == 7)
  preview.stop()
  assert(preview.status(buf) == "stopped")
  api.nvim_set_current_buf(buf)

  local connection = { encoding = "utf-8" }
  local handlers
  compile._start_tinymist = function(_, _, _, callbacks)
    handlers = callbacks
    vim.schedule(function() handlers.ready(connection) end)
    return connection
  end
  connection.stop = function() logs.browser_stop = true end
  connection.refresh = function(unsaved)
    assert(unsaved)
    logs.refreshes = (logs.refreshes or 0) + 1
  end
  connection.command = function(name, args, handler)
    if name == "doStartPreview" then
      assert(vim.tbl_contains(args[1], "--data-plane-host=127.0.0.1:0"))
      assert(vim.tbl_contains(args[1], "--no-open"))
      handler(nil, { dataPlanePort = 12345 })
    else
      assert(name == "scrollPreview" and args[2].filepath == path)
      logs.browser_sync = true
      handler()
    end
  end
  vim.ui.open = function(url)
    assert(url == "http://127.0.0.1:12345")
    return {}
  end
  opts.update = "manual"
  preview.start("browser")
  assert(vim.wait(1000, function() return preview.status() == "browser" end))
  preview.refresh()
  assert(logs.refreshes == 2)
  preview.sync()
  assert(logs.browser_sync)
  api.nvim_buf_set_lines(buf, 0, -1, false, { "first", "α end" })
  handlers.notification("tinymist/preview/scrollSource", { filepath = path, start = { 1, 2 } })
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, 2 }))
  local request = { uri = vim.uri_from_fname(path), selection = { start = { line = 0, character = 3 } } }
  assert(handlers.show_document(request))
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 1, 3 }))
  request.uri = vim.uri_from_fname(vim.fs.dirname(root) .. "/outside.typ")
  assert(not handlers.show_document(request))
  request.uri = "https://example.org/main.typ"
  assert(not handlers.show_document(request))
  request.uri = vim.uri_from_fname(chapter_path)
  assert(handlers.show_document(request))
  assert(api.nvim_get_current_buf() == chapter)
  request.uri = vim.uri_from_fname(path)
  preview.stop()
  assert(not handlers.show_document(request))
  assert(logs.browser_stop and preview.status() == "stopped")
  api.nvim_set_current_buf(buf)

  local pinned = vim.fs.joinpath(root, "preview-pinned-test.typ")
  local compilations, displayed = {}, {}
  compile._pdf = function(_, entry, _, callback)
    local request = { entry = entry, finish = callback }
    table.insert(compilations, request)
    return function() request.cancelled = true end
  end
  preview.register("retarget_test", {
    open = function(pdf) table.insert(displayed, pdf) end,
  })
  preview.start("retarget_test")
  local initial = compilations[1]
  api.nvim_set_current_buf(chapter)
  changed(chapter)
  assert(not initial.cancelled)
  initial.finish(path .. ".pdf")
  assert(#displayed == 0)
  chapter_entry = pinned
  resolutions[1](pinned)
  assert(compilations[2].entry == pinned and api.nvim_get_current_buf() == chapter)
  compilations[2].finish(pinned .. ".pdf")
  assert(preview.status() == "retarget_test")

  changed(chapter)
  changed(nil)
  chapter_entry = path
  resolutions[3](path)
  resolutions[2](pinned)
  assert(#compilations == 3 and compilations[3].entry == path)
  compilations[3].finish(path .. ".pdf")
  assert(vim.deep_equal(displayed, { pinned .. ".pdf", path .. ".pdf" }))

  changed(chapter)
  preview.stop(buf)
  resolutions[4](pinned)
  assert(#compilations == 3 and preview.status() == "stopped")

  opts.update = "on_type"
  api.nvim_set_current_buf(buf)
  preview.start("retarget_test")
  local pending = compilations[4]
  changed(nil)
  resolutions[5](path)
  assert(not pending.cancelled and #compilations == 4)

  changed(nil)
  api.nvim_exec_autocmds("BufWritePost", { buffer = buf })
  pending.finish(path .. ".pdf")
  assert(#compilations == 4 and #displayed == 2)
  resolutions[6](path)
  assert(#compilations == 5)
  compilations[5].finish(path .. ".pdf")
  assert(#displayed == 3)

  changed(nil)
  api.nvim_exec_autocmds("TextChangedI", { buffer = buf })
  vim.wait(40, function() return false end)
  assert(#compilations == 5)
  resolutions[7](path)
  assert(#compilations == 6)
  changed(nil)
  preview.stop()
  assert(compilations[6].cancelled)
  resolutions[8](path)
  compilations[6].finish(path .. ".pdf")
  assert(#compilations == 6 and #displayed == 3)

  preview.start("retarget_test")
  compilations[7].finish(path .. ".pdf")
  api.nvim_set_current_buf(other)
  preview.start("retarget_test")
  assert(compilations[8].entry == other_path)
  compilations[8].finish(nil)
  assert(preview.status() == "stopped" and preview.status(buf) == "retarget_test")
  preview.start("retarget_test")
  assert(compilations[9].entry == other_path)
  compilations[9].finish(other_path .. ".pdf")
  assert(preview.status() == "retarget_test" and preview.status(buf) == "retarget_test")
  preview.stop()
  preview.stop(buf)
end)

if preview then
  preview.stop()
end
if api.nvim_buf_is_valid(initial_buf) then
  api.nvim_set_current_buf(initial_buf)
end
api.nvim_buf_delete(buf, { force = true })
api.nvim_buf_delete(chapter, { force = true })
api.nvim_buf_delete(other, { force = true })
package.loaded["typst.preview"] = original_preview
package.loaded["typst.project"] = original_project
package.loaded["typst.config"] = original_config
compile._pdf = original_pdf
compile._tinymist_command = original_command
compile._start_tinymist = original_rpc
vim.ui.open = original_open
assert(ok, failure)
