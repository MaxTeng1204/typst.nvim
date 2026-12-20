local root = vim.fn.getcwd()
vim.opt.runtimepath:prepend(root)

for _, path in ipairs(vim.fn.glob("tests/*.lua", true, true)) do
  if vim.fs.basename(path) ~= "run.lua" and vim.fn.isdirectory(root .. "/" .. path) == 0 then
    print("Running " .. path)
    dofile(root .. "/" .. path)
  end
end
