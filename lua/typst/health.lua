local M = {}

local function check_executable(name, path, capability, install)
  if path and path ~= "" then
    vim.health.ok(name .. " found at " .. path .. ". " .. capability)
  else
    vim.health.warn(name .. " executable was not found on PATH. " .. capability, install)
  end
end

function M._tinymist_executable()
  local path = vim.fn.exepath("tinymist")
  if path ~= "" then
    return path
  end
  local mason = vim.fs.joinpath(vim.fn.stdpath("data"), "mason", "bin", "tinymist")
  if vim.fn.executable(mason) == 1 then
    return mason
  end
end

local function check_viewer()
  if vim.fn.has("mac") == 1 then
    local bundle_executable = "Skim.app/Contents/MacOS/Skim"
    local system_app = "/Applications/" .. bundle_executable
    local home = vim.uv.os_homedir()
    local user_app = home and vim.fs.joinpath(home, "Applications", bundle_executable)
    if vim.fn.executable(system_app) == 1 or (user_app and vim.fn.executable(user_app) == 1) then
      vim.health.ok("Skim found for optional PDF preview.")
    else
      vim.health.info("Skim was not found in /Applications or ~/Applications. Install it from https://skim-app.sourceforge.io/ for optional PDF preview.")
    end
  elseif vim.fn.has("win32") == 1 then
    local path = vim.fn.exepath("SumatraPDF.exe")
    if path == "" then
      for _, env in ipairs({ "ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA" }) do
        local dir = vim.env[env]
        if dir and dir ~= "" then
          local candidate = vim.fs.joinpath(dir, "SumatraPDF", "SumatraPDF.exe")
          if vim.fn.executable(candidate) == 1 then
            path = candidate
            break
          end
        end
      end
    end
    if path ~= "" then
      vim.health.ok("SumatraPDF found at " .. path .. " for optional PDF preview.")
    else
      vim.health.info("SumatraPDF was not found on PATH or in standard install directories. Install it from https://www.sumatrapdfreader.org/ or add the portable executable to PATH.")
    end
  elseif vim.fn.has("linux") == 1 then
    check_executable("Zathura", vim.fn.exepath("zathura"), "Optional PDF viewer.", {
      "Install Zathura and a PDF plugin (such as zathura-pdf-poppler) using your package manager.",
    })
  end

  vim.health.info("Custom PDF viewers require a user-configured command.")
  vim.health.info("PDF reload refreshes the displayed file after it changes. Source synchronization jumps between Typst source and PDF positions and requires backend support. Viewer detection alone verifies neither.")
end

function M.check()
  vim.health.start("Typst dependencies")

  local version = "Neovim " .. tostring(vim.version())
  if vim.fn.has("nvim-0.11") == 1 then
    vim.health.ok(version)
  else
    vim.health.error(version .. " is unsupported. Install Neovim 0.11 or later.")
  end

  check_executable("Tinymist", M._tinymist_executable(), "Provides LSP, formatting, diagnostics, compilation, exports and browser preview.", {
    "Install a release from https://github.com/Myriad-Dreamin/tinymist/releases and put tinymist on PATH.",
    "Local editing remains available. The Typst CLI provides direct compilation.",
  })

  local ok, loaded, reason = pcall(vim.treesitter.language.add, "typst")
  if ok and loaded then
    vim.health.ok("Typst Tree-sitter parser loaded.")
  else
    vim.health.warn("Typst Tree-sitter parser could not load. " .. tostring(ok and reason or loaded), {
      "Install a compatible parser from https://github.com/uben0/tree-sitter-typst on your runtimepath (for example via :TSInstall typst if available).",
      "Manual snippets remain available. Automatic context-sensitive edits and inline math display require a working parser.",
    })
  end

  check_executable("Typst CLI", vim.fn.exepath("typst"), "Optional for direct compilation and template initialization.", {
    "Install a release from https://github.com/typst/typst/releases and put typst on PATH.",
  })

  vim.health.start("PDF viewers")
  check_viewer()
end

return M
