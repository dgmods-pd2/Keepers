KeepersHostageModal = KeepersHostageModal or {}

function KeepersHostageModal:is_open()
	return alive(self._ws)
end

function KeepersHostageModal:close()
	if self._mouse_id and managers.mouse_pointer then
		pcall(managers.mouse_pointer.remove_mouse, managers.mouse_pointer, self._mouse_id)
		self._mouse_id = nil
	end
	if alive(self._ws) then
		pcall(function()
			self._ws:disconnect_keyboard()
		end)
		if managers.gui_data then
			pcall(managers.gui_data.destroy_workspace, managers.gui_data, self._ws)
		end
	end
	self._ws = nil
	self._panel = nil
	self._buttons = {}

	local player = managers.player and managers.player:player_unit()
	if alive(player) and player:base() and player:base().controller then
		local ctrl = player:base():controller()
		if ctrl and ctrl.set_enabled then
			ctrl:set_enabled(true)
		end
	end
end

function KeepersHostageModal:show(params)
	if self:is_open() then
		self:close()
		return
	end
	if not managers.gui_data or not managers.mouse_pointer then
		return
	end
	if managers.system_menu and managers.system_menu:is_active() then
		return
	end

	params = params or {}
	local cards = params.cards or {}
	local actions = params.actions or {}

	local ws = managers.gui_data:create_fullscreen_workspace()
	if not alive(ws) then
		return
	end
	self._ws = ws
	self._buttons = {}

	local root = ws:panel()
	local panel = root:panel({
		name = "kpr_hostage_modal_root",
		layer = 2000
	})
	self._panel = panel

	-- Dim background
	panel:rect({
		name = "backdrop",
		color = Color(0.58, 0, 0, 0),
		w = root:w(),
		h = root:h(),
		layer = 0
	})

	local card_count = math.max(1, math.min(#cards, 3))
	local card_w = 236
	local card_h = 188
	local card_gap = 14
	local pad = 22
	local header_h = 82
	local footer_h = (#actions > 0) and 52 or 16
	local box_w = math.max(580, pad * 2 + card_count * card_w + (card_count - 1) * card_gap)
	local box_h = pad + header_h + card_h + footer_h + pad

	local box = panel:panel({
		name = "modal_box",
		w = box_w,
		h = box_h,
		layer = 1
	})
	box:set_center(root:w() * 0.5, root:h() * 0.5)

	box:rect({
		color = Color(0.95, 0.07, 0.09, 0.12),
		w = box_w,
		h = box_h,
		layer = 0
	})

	-- Outer border
	local border_col = params.border_color or Color(0.9, 0.24, 0.66, 0.96)
	box:rect({ color = border_col, x = 0, y = 0, w = box_w, h = 2, layer = 2 })
	box:rect({ color = border_col, x = 0, y = box_h - 2, w = box_w, h = 2, layer = 2 })
	box:rect({ color = border_col, x = 0, y = 0, w = 2, h = box_h, layer = 2 })
	box:rect({ color = border_col, x = box_w - 2, y = 0, w = 2, h = box_h, layer = 2 })

	-- Header title + ESC hint
	box:text({
		text = tostring(params.title or "CONTROLE DE REFENS"),
		font = tweak_data.menu.pd2_large_font,
		font_size = 24,
		color = Color(1, 0.95, 0.97, 1),
		x = pad,
		y = 14,
		w = box_w - pad * 2 - 110,
		h = 28,
		layer = 3
	})
	box:text({
		text = "[ESC] Cancelar",
		font = tweak_data.menu.pd2_small_font,
		font_size = 14,
		color = Color(0.75, 0.7, 0.78, 0.85),
		align = "right",
		x = box_w - pad - 115,
		y = 18,
		w = 115,
		h = 20,
		layer = 3
	})

	-- Current state badge line
	if params.state_text and params.state_text ~= "" then
		box:text({
			text = tostring(params.state_text),
			font = tweak_data.menu.pd2_small_font,
			font_size = 16,
			color = params.state_color or Color(1, 0.68, 0.86, 1),
			x = pad,
			y = 44,
			w = box_w - pad * 2,
			h = 22,
			layer = 3
		})
	end

	-- Live heist counters line
	if params.stats_text and params.stats_text ~= "" then
		box:text({
			text = tostring(params.stats_text),
			font = tweak_data.menu.pd2_small_font,
			font_size = 15,
			color = Color(0.92, 0.86, 0.9, 0.95),
			x = pad,
			y = 66,
			w = box_w - pad * 2,
			h = 22,
			layer = 3
		})
	end

	-- Cards row
	local row_w = card_count * card_w + (card_count - 1) * card_gap
	local start_x = (box_w - row_w) * 0.5
	local cards_y = pad + header_h

	for i = 1, card_count do
		local c = cards[i]
		if c then
			local cx = start_x + (i - 1) * (card_w + card_gap)
			local card = box:panel({
				name = "card_" .. i,
				x = cx,
				y = cards_y,
				w = card_w,
				h = card_h,
				layer = 3
			})

			local enabled = (c.enabled ~= false)
			local is_active = (c.active == true)
			local is_accent = (c.accent == "warn")
			local base_bg = is_active and Color(0.9, 0.09, 0.22, 0.15)
				or (is_accent and Color(0.9, 0.16, 0.14, 0.08) or Color(0.9, 0.11, 0.14, 0.19))
			local hover_bg = is_active and Color(0.95, 0.13, 0.32, 0.22)
				or (is_accent and Color(0.95, 0.26, 0.22, 0.1) or Color(0.95, 0.17, 0.23, 0.32))
			local base_border = is_active and Color(0.95, 0.35, 0.9, 0.45)
				or (is_accent and Color(0.85, 0.95, 0.68, 0.25)
				or (enabled and Color(0.7, 0.3, 0.48, 0.68) or Color(0.45, 0.35, 0.35, 0.4)))

			local bg = card:rect({
				color = base_bg,
				w = card_w,
				h = card_h,
				layer = 0
			})
			local b_top = card:rect({ color = base_border, x = 0, y = 0, w = card_w, h = 2, layer = 4 })
			local b_bot = card:rect({ color = base_border, x = 0, y = card_h - 2, w = card_w, h = 2, layer = 4 })
			local b_left = card:rect({ color = base_border, x = 0, y = 0, w = 2, h = card_h, layer = 4 })
			local b_right = card:rect({ color = base_border, x = card_w - 2, y = 0, w = 2, h = card_h, layer = 4 })

			-- Hotkey badge
			card:text({
				text = "[" .. tostring(c.hotkey or i) .. "]",
				font = tweak_data.menu.pd2_small_font,
				font_size = 16,
				color = Color(0.95, 1, 0.85, 0.35),
				x = 10,
				y = 8,
				w = 40,
				h = 22,
				layer = 5
			})

			-- Active badge
			if is_active then
				card:text({
					text = "ATIVO",
					font = tweak_data.menu.pd2_small_font,
					font_size = 14,
					color = Color(1, 0.45, 1, 0.55),
					align = "right",
					x = card_w - 72,
					y = 9,
					w = 62,
					h = 20,
					layer = 5
				})
			end

			-- Card title
			card:text({
				text = tostring(c.title or ""),
				font = tweak_data.menu.pd2_medium_font,
				font_size = 18,
				color = enabled and Color.white or Color(0.6, 0.7, 0.7, 0.7),
				align = "center",
				wrap = true,
				word_wrap = true,
				x = 10,
				y = 38,
				w = card_w - 20,
				h = 44,
				layer = 5
			})

			-- Subtitle / status line
			if c.line1 and c.line1 ~= "" then
				card:text({
					text = tostring(c.line1),
					font = tweak_data.menu.pd2_small_font,
					font_size = 14,
					color = is_active and Color(1, 0.45, 1, 0.55)
						or (is_accent and Color(1, 1, 0.8, 0.4) or Color(1, 0.55, 0.85, 1)),
					align = "center",
					wrap = true,
					word_wrap = true,
					x = 10,
					y = 84,
					w = card_w - 20,
					h = 24,
					layer = 5
				})
			end

			-- Description
			card:text({
				text = tostring(c.desc or ""),
				font = tweak_data.menu.pd2_small_font,
				font_size = 14,
				color = Color(0.88, 0.78, 0.83, 0.9),
				align = "center",
				wrap = true,
				word_wrap = true,
				x = 12,
				y = 112,
				w = card_w - 24,
				h = 66,
				layer = 5
			})

			if enabled and c.on_click then
				table.insert(self._buttons, {
					panel = card,
					bg = bg,
					borders = { b_top, b_bot, b_left, b_right },
					base_bg = base_bg,
					hover_bg = hover_bg,
					base_border = base_border,
					hover_border = Color(1, 1, 0.85, 0.35),
					hotkey = tostring(c.hotkey or i),
					callback = c.on_click
				})
			end
		end
	end

	-- Bottom action buttons
	if #actions > 0 then
		local btn_w = 232
		local btn_h = 34
		local btn_gap = 14
		local total_w = #actions * btn_w + (#actions - 1) * btn_gap
		local bx = (box_w - total_w) * 0.5
		local by = box_h - pad - btn_h

		for _, act in ipairs(actions) do
			local bpanel = box:panel({
				x = bx,
				y = by,
				w = btn_w,
				h = btn_h,
				layer = 3
			})
			local is_danger = act.style == "danger"
			local is_primary = act.style == "primary"
			local base_bg = is_danger and Color(0.9, 0.32, 0.1, 0.1) or (is_primary and Color(0.9, 0.1, 0.28, 0.2) or Color(0.9, 0.14, 0.17, 0.22))
			local hover_bg = is_danger and Color(0.95, 0.48, 0.14, 0.14) or (is_primary and Color(0.95, 0.15, 0.42, 0.3) or Color(0.95, 0.22, 0.28, 0.36))
			local base_border = is_danger and Color(0.9, 0.9, 0.35, 0.35) or (is_primary and Color(0.9, 0.35, 0.9, 0.5) or Color(0.75, 0.45, 0.55, 0.7))

			local bg = bpanel:rect({ color = base_bg, w = btn_w, h = btn_h, layer = 0 })
			local b_top = bpanel:rect({ color = base_border, x = 0, y = 0, w = btn_w, h = 1, layer = 4 })
			local b_bot = bpanel:rect({ color = base_border, x = 0, y = btn_h - 1, w = btn_w, h = 1, layer = 4 })
			local b_left = bpanel:rect({ color = base_border, x = 0, y = 0, w = 1, h = btn_h, layer = 4 })
			local b_right = bpanel:rect({ color = base_border, x = btn_w - 1, y = 0, w = 1, h = btn_h, layer = 4 })

			bpanel:text({
				text = tostring(act.text or ""),
				font = tweak_data.menu.pd2_small_font,
				font_size = 15,
				color = Color.white,
				align = "center",
				vertical = "center",
				w = btn_w,
				h = btn_h,
				layer = 5
			})

			table.insert(self._buttons, {
				panel = bpanel,
				bg = bg,
				borders = { b_top, b_bot, b_left, b_right },
				base_bg = base_bg,
				hover_bg = hover_bg,
				base_border = base_border,
				hover_border = Color.white,
				hotkey = act.hotkey,
				callback = act.callback
			})
			bx = bx + btn_w + btn_gap
		end
	end

	-- Disable player controller while modal is open
	local player = managers.player and managers.player:player_unit()
	if alive(player) and player:base() and player:base().controller then
		local ctrl = player:base():controller()
		if ctrl and ctrl.set_enabled then
			ctrl:set_enabled(false)
		end
	end

	-- Mouse pointer
	self._mouse_id = managers.mouse_pointer:get_id()
	managers.mouse_pointer:use_mouse({
		id = self._mouse_id,
		mouse_move = callback(self, self, "_on_mouse_move"),
		mouse_press = callback(self, self, "_on_mouse_press"),
		mouse_release = function() end
	})

	-- Keyboard (ESC + 1/2/3/4 hotkeys)
	ws:connect_keyboard(Input:keyboard())
	panel:key_press(callback(self, self, "_on_key_press"))
end

function KeepersHostageModal:_on_mouse_move(o, x, y)
	if not alive(self._panel) then
		return
	end
	for _, btn in ipairs(self._buttons or {}) do
		if alive(btn.panel) then
			local inside = btn.panel:inside(x, y)
			btn.bg:set_color(inside and btn.hover_bg or btn.base_bg)
			local bcol = inside and btn.hover_border or btn.base_border
			for _, b in ipairs(btn.borders) do
				b:set_color(bcol)
			end
		end
	end
end

function KeepersHostageModal:_on_mouse_press(o, button, x, y)
	if not alive(self._panel) then
		return
	end
	if button == Idstring("1") then
		self:close()
		return
	end
	if button ~= Idstring("0") then
		return
	end
	for _, btn in ipairs(self._buttons or {}) do
		if alive(btn.panel) and btn.panel:inside(x, y) then
			local cb = btn.callback
			self:close()
			if cb then
				cb()
			end
			return
		end
	end
end

function KeepersHostageModal:_on_key_press(o, key)
	if not alive(self._panel) then
		return
	end
	if key == Idstring("esc") then
		self:close()
		return
	end
	for _, btn in ipairs(self._buttons or {}) do
		if btn.hotkey and (key == Idstring(btn.hotkey) or key == Idstring("num " .. btn.hotkey)) then
			local cb = btn.callback
			self:close()
			if cb then
				cb()
			end
			return
		end
	end
end
