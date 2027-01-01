local p = {}

function p.unknown()
	return {
		text = 'Unknown',
		attr = { ["data-sort-value"] = 'zzzzzzz' },
		css = {
			["background"] = '#ececec',
			["vertical-align"] = 'middle',
			["text-align"] = 'center'
		},
		class = "unknown table-unknown"
	}
end

return p
