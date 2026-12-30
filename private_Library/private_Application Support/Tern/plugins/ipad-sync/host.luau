local CONFIG = tern.plugin.dir .. "/../.."

local function is_folder(path)
	return (pcall(tern.fs.list, path))
end

local function read_folder(root, prefix, files)
	for _, name in tern.fs.list(`{root}/{prefix}`) do
		local path = prefix .. name
		if string.sub(name, 1, 1) == "." then
			continue
		end
		if is_folder(`{root}/{path}`) then
			read_folder(root, path .. "/", files)
			continue
		end
		files[path] = tern.fs.read(`{root}/{path}`)
	end
	return files
end

tern.on("message", function()
	return {
		settings = tern.fs.read(CONFIG .. "/settings.json"),
		themes = read_folder(CONFIG .. "/themes", "", {}),
		plugins = read_folder(CONFIG .. "/plugins", "", {}),
	}
end)
