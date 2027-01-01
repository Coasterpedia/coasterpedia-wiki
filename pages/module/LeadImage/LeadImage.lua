--[[
	Module:LeadImage

	The one photo that represents each of a set of pages, for any surface
	showing a row or a card per page.

	An Image= on the article wins, because it is the photo the article itself
	leads with -- unless it resolves to no file or looks like a logo, which makes
	a poor card. Everything else goes through Module:ImageGallery's lead cascade,
	the helper the infobox uses, so a thumbnail and the article agree about which
	photo represents the subject.

	Lifted 2026-09-12 from Module:MainPage and Module:NewAndUpcoming, which each
	held a copy, when Module:ParkTally became a third caller.

	Render-free. Never raises: a missing photo costs a card its picture, never
	the page.

	See design-system/DR-004-scoped-aggregates.md §11.
]]

require('strict')

local checkType = require('libraryUtil').checkType
local cargo = mw.ext.cargo
local cargoUtils = require('Module:CargoUtils')

local LeadImage = {}

--- An Image= value as _pageData stores the title: no namespace, spaces not
--- underscores. The infobox takes "File:Beast (Kings Island) 2004 03.jpg" as
--- happily as the bare name, and 89 coasters write it that way, so a value
--- compared as written matched nothing and the photo was dropped.
--- @param image string
--- @return string
local function fileTitle(image)
	local title = image:gsub('_', ' '):match('^%s*(.-)%s*$')
	local prefix, rest = title:match('^(%a+)%s*:%s*(.*)$')
	if prefix and (prefix:lower() == 'file' or prefix:lower() == 'image') then
		title = rest
	end
	return title
end

--- Map each Image= to its File page, dropping the ones that are not a file or
--- look like a logo. One query for the whole set.
---
--- The logo test is carried over verbatim, OR and all -- which files count as
--- logos is a separate question from where a photo comes from.
local function resolveManual(images)
	local resolved = {}
	if #images == 0 then return resolved end

	local rows = cargo.query('_pageData', '_pageTitle=PageTitle,_pageName=PageName', {
		where = '_pageTitle IN (' .. cargoUtils.quoteList(images) .. ')'
			.. ' AND _pageNamespace = 6'
			.. ' AND (_categories HOLDS NOT LIKE "%logo%" OR _pageName NOT LIKE "%logo%")',
		groupBy = '_pageTitle',
		limit = #images,
	}) or {}

	for _, row in ipairs(rows) do
		if row.PageTitle and row.PageTitle ~= '' and row.PageName and row.PageName ~= '' then
			resolved[row.PageTitle] = row.PageName
		end
	end
	return resolved
end

--- @param rows table[]	 `{ page, image, kind }`; `kind` is 'park' or anything
---		   else for an attraction. A park's lead is a photo OF the park, a
---		   different question the cascade answers only when asked.
--- @param opts table|nil  `{ rescue = true }` sends a row whose Image= resolves
---		   to nothing on to the cascade; off by default, since that is a second
---		   round of queries for rows whose article says it has no usable photo.
--- @return table<string, string>  page -> 'File:…'
function LeadImage.forRows(rows, opts)
	checkType('Module:LeadImage.forRows', 1, rows, 'table')
	opts = opts or {}

	local manual, cascade = {}, { park = {}, attraction = {} }
	for _, row in ipairs(rows) do
		if row.image and row.image ~= '' then
			table.insert(manual, fileTitle(row.image))
		elseif row.page and row.page ~= '' then
			table.insert(cascade[row.kind == 'park' and 'park' or 'attraction'], row.page)
		end
	end

	local resolved = {}
	local ok, found = pcall(resolveManual, manual)
	if ok and type(found) == 'table' then resolved = found end

	local files = {}
	for _, row in ipairs(rows) do
		if row.page and row.image and row.image ~= '' then
			files[row.page] = resolved[fileTitle(row.image)]
			if not files[row.page] and opts.rescue then
				table.insert(cascade[row.kind == 'park' and 'park' or 'attraction'], row.page)
			end
		end
	end

	-- The two kinds are asked apart so one failing does not cost the other.
	for kind, titles in pairs(cascade) do
		if #titles > 0 then
			local got, leads = pcall(function()
				return require('Module:ImageGallery/data').leadFilesFor(titles, { kind = kind })
			end)
			if got and type(leads) == 'table' then
				for title, file in pairs(leads) do files[title] = file end
			end
		end
	end

	return files
end

return LeadImage
