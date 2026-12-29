	-- Admin access: hand another running copy of this script a set of chat commands.
	--
	-- The page is modelled on "Allowed players": pick the players, flip the switch, and those
	-- players may then type commands into game chat which this client carries out.  `bring`
	-- sends the victim to the character of whoever issued the command rather than to the
	-- character of whoever owns this menu, which is what makes the grant mean something.
	do
		local commandNames = {
			"kick",
			"void",
			"kill",
			"bring",
			"noleg",
			"noarm",
			"fling",
			"sky",
			"anchor",
			"counter",
			"lagserver",
			"anti",
		}
		local counterModes = { "kill", "void", "fling", "grab" }
		local antiModes = { "kick", "grab", "explosion" }
		local antiFlags = { kick = "AntiKick", grab = "AntiGrab", explosion = "AntiExplosion" }
		local granted = {}

		-- "admin olarak arkadaşım ;kill attı, hiçkimseye birşey olmadı": the grant table was
		-- filled once, by the Give admin switch.  Anyone put on the list after that -- or who
		-- joined after it was filled, or who is only recorded under their display name -- was
		-- refused in silence, because runCommand looked the author up in a stale cache.  The
		-- roster is now read from the list every time it is needed.
		tbl7.Administrators = tbl7.Administrators or {}
		tbl7.AdminCommands = tbl7.AdminCommands or {}
		tbl7.AdminCounter = tbl7.AdminCounter or {}
		tbl7.AdminAnti = tbl7.AdminAnti or {}
		tbl7.AdminPrefix = tbl7.AdminPrefix or ";"
		tbl7.AdminSkyHeight = tbl7.AdminSkyHeight or 420
		tbl7.AdminChat = true
		tbl7.AdminAnnounce = true
		tbl7.AdminRoster = granted

		local Access = tbl15.Admin:AddLeftGroupbox("Admin access", "user-check")
		local Policy = tbl15.Admin:AddRightGroupbox("Admin policy", "sliders-horizontal")

		local function copyChoices(source)
			local out = {}
			if type(source) ~= "table" then
				return out
			end
			if #source > 0 then
				for _, name in ipairs(source) do
					out[string.lower(tostring(name))] = true
				end
				return out
			end
			for name, flag in pairs(source) do
				if flag then
					out[string.lower(tostring(name))] = true
				end
			end
			return out
		end

		local function inList(list, wanted)
			for _, name in ipairs(list) do
				if name == wanted then
					return true
				end
			end
			return false
		end

		local function rosterKeys()
			local names = {}
			for _, list in ipairs({ tbl7.Administrators, tbl7.AdminNames }) do
				if type(list) == "table" then
					for key, value in pairs(list) do
						local words = {}
						if type(key) == "string" then
							table.insert(words, key)
						elseif typeof(key) == "Instance" then
							table.insert(words, key.Name)
							table.insert(words, key.DisplayName or key.Name)
						end
						if type(value) == "string" then
							table.insert(words, value)
						elseif typeof(value) == "Instance" then
							table.insert(words, value.Name)
							table.insert(words, value.DisplayName or value.Name)
						end
						for _, word in ipairs(words) do
							if word ~= nil and tostring(word) ~= "" then
								names[string.lower(tostring(word))] = true
							end
						end
					end
				end
			end
			return names
		end

		local function listed(player)
			if player == nil then
				return false
			end
			local names = rosterKeys()
			return names[string.lower(tostring(player.Name))] == true
				or names[string.lower(tostring(player.DisplayName or player.Name))] == true
		end

		local function switchOn()
			return toggles.GiveAdmin ~= nil and toggles.GiveAdmin.Value == true
		end

		-- reconcile the cache with the list; cheap, because a roster of admins is small
		local function sync(state)
			if state == nil then
				state = switchOn()
			end
			if state ~= true then
				table.clear(granted)
				return
			end
			local commands = tbl7.AdminCommands or {}
			local allowed = 0
			for _ in pairs(commands) do
				allowed = allowed + 1
			end
			if allowed == 0 then
				table.clear(granted)
				return
			end
			for player in pairs(granted) do
				if player == nil or player.Parent ~= Players or not listed(player) then
					granted[player] = nil
				end
			end
			for _, player in ipairs(Players:GetPlayers()) do
				if granted[player] == nil and listed(player) then
					granted[player] = { commands = commands }
				end
			end
		end

		local function countRoster()
			local total = 0
			for _ in pairs(granted) do
				total = total + 1
			end
			return total
		end

		local rosterLabel = Access:AddLabel("AdminRoster", {
			Text = "No one has admin right now.",
			DoesWrap = true,
			Tooltip = "Whoever is listed here may run the permitted commands from chat.",
		})

		local picks, counters, antis, targets

		local function refresh()
			local lines = {}
			for player, rights in pairs(granted) do
				if player == nil or player.Parent ~= Players then
					granted[player] = nil
				else
					local names = {}
					for _, name in ipairs(commandNames) do
						if rights.commands[name] then
							table.insert(names, name)
						end
					end
					table.insert(lines, tbl12.FormatPlayer(player, false) .. ": "
						.. (#names > 0 and table.concat(names, ", ") or "nothing"))
				end
			end
			if #lines == 0 then
				pcall(function() rosterLabel:SetText("No one has admin right now.") end)
				return
			end
			pcall(function() rosterLabel:SetText("Admin: " .. table.concat(lines, ", ")) end)
		end

		local function commit(state)
			local commands = copyChoices(picks ~= nil and picks.Value)
			local total = 0
			for _ in pairs(commands) do
				total = total + 1
			end
			tbl7.AdminCommands = commands
			sync(state and true or false)
			refresh()
			if state then
				fn18("Admin given to " .. countRoster() .. " player(s), " .. total .. " command(s).", "Admin access")
			else
				fn18("Admin taken back from everyone.", "Admin access")
			end
		end

		picks = Access:AddDropdown("AdminCommands", {
			Text = "Permitted commands",
			Values = commandNames,
			Multi = true,
			AllowNull = true,
			Searchable = true,
			Default = { "kick", "void", "kill", "bring" },
			Tooltip = "What an admin player is allowed to type while the switch is on.",
			Callback = function(chosen)
				tbl7.AdminCommands = copyChoices(chosen)
				for _, rights in pairs(granted) do
					rights.commands = tbl7.AdminCommands
				end
				refresh()
			end,
		})

		counters = Access:AddDropdown("AdminCounter", {
			Text = "Counter options",
			Values = counterModes,
			Multi = true,
			AllowNull = true,
			Default = { "kill" },
			Tooltip = "Which counter attacks the counter command may ask for.",
			Callback = function(chosen)
				tbl7.AdminCounter = copyChoices(chosen)
			end,
		})

		antis = Access:AddDropdown("AdminAnti", {
			Text = "Anti options",
			Values = antiModes,
			Multi = true,
			AllowNull = true,
			Default = { "kick", "grab", "explosion" },
			Tooltip = "Which protections the anti command may switch on.",
			Callback = function(chosen)
				tbl7.AdminAnti = copyChoices(chosen)
			end,
		})

		targets = tbl12.CreatePlayerDropdown(Access, "Admin", tbl7.Administrators, true, true, function()
			-- picking someone after the switch was flipped has to take effect immediately
			sync()
			refresh()
		end, "Admin players")

		Access:AddToggle("GiveAdmin", {
			Text = "Give admin",
			Default = false,
			Tooltip = "While on, the players picked above may run the permitted commands from chat.",
			Callback = commit,
		})

		Access:AddButton({
			Text = "Clear admins",
			Tooltip = "Empties the list and turns the switch back off.",
			Func = function()
				table.clear(tbl7.Administrators)
				table.clear(granted)
				pcall(function() targets:SetValue({}) end)
				if toggles.GiveAdmin then
					pcall(function() toggles.GiveAdmin:SetValue(false) end)
				end
				refresh()
			end,
		})

		local listener = Policy:AddToggle("AdminChat", {
			Text = "Listen for admin commands",
			Default = true,
			Tooltip = "Turns the chat listener on and off.",
			Callback = function(state)
				tbl7.AdminChat = state and true or false
			end,
		})

		Policy:AddToggle("AdminAnnounce", {
			Text = "Announce admin commands",
			Default = true,
			Tooltip = "Says what an admin command just did.",
			Callback = function(state)
				tbl7.AdminAnnounce = state and true or false
			end,
		})

		Policy:AddInput("AdminPrefix", {
			Text = "Command prefix",
			Placeholder = ";",
			Default = ";",
			Tooltip = "What an admin has to type in front of a command.",
			Callback = function(value)
				local text2 = tostring(value)
				tbl7.AdminPrefix = text2 == "" and ";" or text2
			end,
		})

		Policy:AddSlider("AdminSkyHeight", {
			Text = "Sky height",
			Default = 420,
			Min = 120,
			Max = 1200,
			Rounding = 0,
			Compact = true,
			Tooltip = "How far above the map the sky command puts a player.",
			Callback = function(height)
				tbl7.AdminSkyHeight = tonumber(height) or 420
			end,
		})

		local function rootOf(player)
			local _, origin = tbl12.Char(player)
			return origin
		end

		local function humanoidOf(player)
			local _, _, alive = tbl12.Char(player)
			return alive
		end

		local function nameOf(player)
			if player == nil then
				return "???"
			end
			return tbl12.FormatPlayer(player, false)
		end

		local function locate(needle)
			local want = string.lower(tostring(needle or ""))
			if want == "" then
				return nil
			end
			for _, player in ipairs(Players:GetPlayers()) do
				if player ~= localPlayer and (string.lower(player.Name) == want
					or string.lower(player.DisplayName or player.Name) == want) then
					return player
				end
			end
			for _, player in ipairs(Players:GetPlayers()) do
				if player ~= localPlayer and (string.find(string.lower(player.Name), want, 1, true)
					or string.find(string.lower(player.DisplayName or player.Name), want, 1, true)) then
					return player
				end
			end
			return nil
		end

		local actions = {}

		-- tbl12.Kill only acts inside 15000 studs of workspace.SpawnLocation.  Places without
		-- that part -- most of them -- made every kill command a silent no-op, which is the
		-- reported "arkadasim ;kill atti, kimseye birsey olmadim".  Run the shipped path first,
		-- then finish the job, and only claim it worked when the target is actually down.
		function actions.kill(victim)
			local humanoid = humanoidOf(victim)
			if humanoid == nil then
				return false, nameOf(victim) .. " has no humanoid to kill."
			end
			if humanoid.Health <= 0 then
				return false, nameOf(victim) .. " is already down."
			end
			pcall(tbl12.Kill, victim)
			if humanoid.Health > 0 then
				pcall(function()
					humanoid.BreakJointsOnDeath = false
					humanoid:ChangeState(Enum.HumanoidStateType.Dead)
				end)
				pcall(function()
					if humanoid.Health > 0 then
						humanoid.Health = 0
					end
				end)
			end
			if humanoid.Health > 0 then
				return false, nameOf(victim) .. " could not be killed."
			end
			return true
		end

		function actions.void(victim)
			return tbl12.Void(victim)
		end

		function actions.fling(victim)
			return tbl12.Fling(victim)
		end

		function actions.kick(victim)
			return tbl14.Kick(victim)
		end

		function actions.noleg(victim)
			return tbl12.BreakLimb(victim, "Legs")
		end

		function actions.noarm(victim)
			return tbl12.BreakLimb(victim, "Arms")
		end

		function actions.bring(victim, author)
			local from = rootOf(author)
			local to = rootOf(victim)
			if from == nil or to == nil then
				return false
			end
			return tbl12.Teleport(to, from.CFrame)
		end

		function actions.sky(victim)
			local origin = rootOf(victim)
			if origin == nil then
				return false
			end
			return tbl12.Teleport(origin, origin.CFrame + Vector3.new(0, tbl7.AdminSkyHeight or 420, 0))
		end

		function actions.anchor(victim)
			local origin = rootOf(victim)
			if origin == nil then
				return false
			end
			tbl7.Anchored = tbl7.Anchored or {}
			return tbl12.SetAnchored(origin, true)
		end

		function actions.counter(victim, mode)
			if mode == "void" then
				return tbl12.Void(victim)
			end
			if mode == "fling" then
				return tbl12.Fling(victim)
			end
			if mode == "grab" then
				local origin = rootOf(victim)
				if origin == nil then
					return false
				end
				return tbl12.Grab(origin)
			end
			return tbl12.Kill(victim)
		end

		function actions.lagserver()
			local handle = toggles.LineLagToggle
			if handle == nil then
				return false
			end
			handle:SetValue(true)
			return true
		end

		function actions.protect(victim)
			tbl7.Whitelisted = tbl7.Whitelisted or {}
			tbl7.Whitelisted[victim] = true
			local handle = options.WhitelistDropdown
			if handle ~= nil then
				pcall(function() handle:SetValue(tbl7.Whitelisted) end)
			end
			return true
		end

		function actions.guard(mode)
			local handle = toggles[antiFlags[mode]]
			if handle == nil then
				return false
			end
			handle:SetValue(true)
			return true
		end

		local function speak(message)
			if tbl7.AdminAnnounce == false then
				return
			end
			fn18(message, "Admin command")
		end

		local function take(words)
			return table.remove(words, 1)
		end

		-- runCommand(author, line) carries out one chat line as if author had typed it.
		local function runCommand(author, line)
			if tbl7.AdminChat == false or author == nil or type(line) ~= "string" then
				return false
			end
			sync()
			local rights = granted[author]
			if rights == nil then
				-- a stranger typing the prefix gets nothing; somebody on the list wants to know
				-- why their command was ignored
				if listed(author) then
					fn18(nameOf(author) .. " typed an admin command, but admin is not given to them "
						.. "(the switch is off, or no command is permitted).", "Admin access")
				end
				return false
			end
			local prefix = tbl7.AdminPrefix or ";"
			if string.sub(line, 1, #prefix) ~= prefix then
				return false
			end
			local words = {}
			for word in string.gmatch(string.sub(line, #prefix + 1), "%S+") do
				table.insert(words, word)
			end
			local name = string.lower(tostring(take(words) or ""))
			if name == "" then
				return false
			end
			if rights.commands[name] ~= true then
				speak(name .. " is not permitted for " .. nameOf(author) .. ".")
				return false
			end

			if name == "lagserver" then
				local done = actions.lagserver()
				speak(done and "Line-lagging the server." or "Line-lag is not available.")
				return done and true or false
			end

			if name == "counter" then
				local mode = "kill"
				local first = words[1]
				if first ~= nil and inList(counterModes, string.lower(first)) then
					mode = string.lower(take(words))
				end
				if tbl7.AdminCounter[mode] ~= true then
					speak("counter " .. mode .. " is not permitted.")
					return false
				end
				local victim = locate(words[1])
				if victim == nil then
					speak("counter needs a player: " .. prefix .. "counter " .. mode .. " <player>")
					return false
				end
				local done = actions.counter(victim, mode)
				speak((done and "Countered " or "Could not counter ") .. nameOf(victim) .. " (" .. mode .. ")")
				return done and true or false
			end

			if name == "anti" then
				local first = words[1]
				local mode = first and string.lower(first)
				if mode ~= nil and inList(antiModes, mode) then
					if tbl7.AdminAnti[mode] ~= true then
						speak("anti " .. mode .. " is not permitted.")
						return false
					end
					take(words)
					local done = actions.guard(mode)
					speak(done and ("Anti " .. mode .. " switched on.") or ("Anti " .. mode .. " is not available."))
					return done and true or false
				end
				local victim = locate(first)
				if victim == nil then
					speak("anti needs a player or a guard: " .. prefix .. "anti <player>")
					return false
				end
				take(words)
				speak("Protected " .. nameOf(victim) .. ".")
				return actions.protect(victim)
			end

			local victim = locate(words[1])
			if victim == nil then
				speak("No player called " .. tostring(words[1]) .. ".")
				return false
			end
			local action = actions[name]
			if action == nil then
				speak(name .. " is not a known admin command.")
				return false
			end
			local character, origin = tbl12.Char(victim)
			if character == nil or origin == nil then
				speak(nameOf(victim) .. " has no character to work on.")
				return false
			end
			local ok, done, why = pcall(action, victim, author)
			if not ok then
				speak(name .. " failed on " .. nameOf(victim) .. ": " .. tostring(done))
				return false
			end
			if done then
				speak("Ran " .. name .. " on " .. nameOf(victim) .. ".")
			else
				speak(why or (name .. " did not take on " .. nameOf(victim) .. "."))
			end
			return done and true or false
		end

		pcall(function()
			Players.PlayerAdded:Connect(function(player)
				-- whoever is on the list regains their right the moment they walk back in
				if listed(player) then
					sync()
					refresh()
				end
			end)
			Players.PlayerRemoving:Connect(function(player)
				if granted[player] ~= nil then
					granted[player] = nil
					refresh()
				end
			end)
		end)

		-- the harness drives the page through these, and so does anything else in the
		-- script that wants to know who was given admin
		tbl7.AdminHandle = runCommand
		lib.AdminRoster = granted
		lib.AdminCommandNames = commandNames
		lib.RunAdminCommand = runCommand
		commit(toggles.GiveAdmin ~= nil and toggles.GiveAdmin.Value == true)

		local function bridge()
			local ok, chat = pcall(function()
				return game:GetService("TextChatService")
			end)
			if not ok or chat == nil then
				return false
			end
			local before = chat.OnIncomingMessage
			chat.OnIncomingMessage = function(message)
				local spoken, author = nil, nil
				pcall(function()
					spoken = message.Text
					local source = message.TextSource
					if source ~= nil then
						author = Players:GetPlayerByUserId(source.UserId)
					end
				end)
				if spoken ~= nil and author ~= nil then
					pcall(runCommand, author, spoken)
				end
				if type(before) == "function" then
					return before(message)
				end
			end
			return true
		end

		local bridged = select(2, pcall(bridge))
		if bridged ~= true then
			pcall(function()
				local root = ReplicatedStorage:FindFirstChild("DefaultChatV2")
				local box = root ~= nil and (root:FindFirstChild("RemoteEvents") or root) or nil
				local remote = box ~= nil and box:FindFirstChild("ChannelChat") or nil
				if remote ~= nil and remote.OnClientEvent ~= nil then
					remote.OnClientEvent:Connect(function(...)
						local author, spoken = nil, nil
						for _, value in ipairs({ ... }) do
							if typeof(value) == "Instance" and value:IsA("Player") then
								author = value
							elseif type(value) == "string" and #value > 0 then
								spoken = value
							end
						end
						if author ~= nil and spoken ~= nil then
							pcall(runCommand, author, spoken)
						end
					end)
				end
			end)
		end
	end
