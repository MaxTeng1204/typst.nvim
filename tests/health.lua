local function report()
  vim.cmd("checkhealth typst")
  local buf = vim.api.nvim_get_current_buf()
  local output
  assert(vim.wait(1000, function()
    output = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    return output:find("PDF reload", 1, true) or output:find("ERROR", 1, true)
  end), output)
  return output
end

local function contains(output, text)
  assert(output:find(text, 1, true), ("Expected %q in:\n%s"):format(text, output))
end

local output = report()
contains(output, "Neovim")
contains(output, "Tinymist")
contains(output, "Typst Tree-sitter parser")
contains(output, "Typst CLI")
contains(output, "Source synchronization")

local original_has = vim.fn.has
local original_exepath = vim.fn.exepath
local original_executable = vim.fn.executable
local original_add = vim.treesitter.language.add
local ok, failure = pcall(function()
  local platform = "linux"
  local tools = {}
  local viewer
  vim.fn.has = function(feature)
    if feature == "mac" or feature == "win32" or feature == "linux" or feature == "nvim-0.11" then
      return (feature == platform or feature == "nvim-0.11") and 1 or 0
    end
    return original_has(feature)
  end
  vim.fn.exepath = function(command)
    return tools[command] or ""
  end
  vim.fn.executable = function(path)
    return path == viewer and 1 or 0
  end
  vim.treesitter.language.add = function(lang)
    assert(lang == "typst")
    return nil, "incompatible parser"
  end

  output = report()
  contains(output, "Tinymist executable was not found on PATH")
  contains(output, "incompatible parser")
  contains(output, "Manual snippets remain available")
  contains(output, "Typst CLI executable was not found on PATH")
  contains(output, "zathura-pdf-poppler")

  tools.tinymist = "/tools/tinymist"
  tools.typst = "/tools/typst"
  tools.zathura = "/tools/zathura"
  vim.treesitter.language.add = function()
    return true
  end
  output = report()
  contains(output, "Tinymist found at /tools/tinymist")
  contains(output, "Typst Tree-sitter parser loaded")
  contains(output, "Typst CLI found at /tools/typst")
  contains(output, "Zathura found at /tools/zathura")

  platform = "mac"
  viewer = "/Applications/Skim.app/Contents/MacOS/Skim"
  contains(report(), "Skim found")

  platform = "win32"
  tools["SumatraPDF.exe"] = "C:/tools/SumatraPDF.exe"
  contains(report(), "SumatraPDF found")
end)
vim.fn.has = original_has
vim.fn.exepath = original_exepath
vim.fn.executable = original_executable
vim.treesitter.language.add = original_add
assert(ok, failure)
