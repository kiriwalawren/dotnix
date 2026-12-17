-- Paste yanked files, asking how to resolve each name conflict
-- (overwrite / skip / keep both, per file or for all remaining).

local state = ya.sync(function()
	local items = {}
	for _, f in pairs(cx.yanked) do
		if f.name then
			items[#items + 1] = { from = tostring(f.url), name = f.name }
		end
	end
	return tostring(cx.active.current.cwd), cx.yanked.is_cut, items
end)

local function ask(name)
	local cands = {
		{ on = "o", desc = "Overwrite " .. name, choice = "overwrite" },
		{ on = "O", desc = "Overwrite all remaining", choice = "overwrite", all = true },
		{ on = "s", desc = "Skip " .. name, choice = "skip" },
		{ on = "S", desc = "Skip all remaining", choice = "skip", all = true },
		{ on = "k", desc = "Keep both (add _1)", choice = "keep" },
		{ on = "K", desc = "Keep both for all remaining", choice = "keep", all = true },
		{ on = "c", desc = "Cancel paste", choice = "cancel" },
	}
	local idx = ya.which({ cands = cands })
	if not idx then
		return "cancel", false
	end
	return cands[idx].choice, cands[idx].all or false
end

return {
	entry = function()
		local cwd, is_cut, items = state()
		if #items == 0 then
			return
		end

		local plan, all = {}, nil
		for _, it in ipairs(items) do
			local from, to = Url(it.from), Url(cwd):join(it.name)
			local choice = "keep"
			if to ~= from and fs.cha(to, false) then
				if all then
					choice = all
				else
					local apply_all
					choice, apply_all = ask(it.name)
					if choice == "cancel" then
						return
					elseif apply_all then
						all = choice
					end
				end
			end
			if choice ~= "skip" then
				plan[#plan + 1] = { from = from, to = to, force = choice == "overwrite" }
			end
		end

		for _, p in ipairs(plan) do
			if is_cut then
				ya.task("move", { from = p.from, to = p.to, force = p.force }):spawn()
			else
				ya.task("copy", { from = p.from, to = p.to, force = p.force, follow = false }):spawn()
			end
		end

		if is_cut then
			ya.emit("unyank", {})
		end
	end,
}
