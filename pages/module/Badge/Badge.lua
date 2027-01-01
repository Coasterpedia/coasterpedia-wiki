require('strict')

--- Lua interface for building a badge.

local Icon = require('Module:Icon')

--- Appearance is .t-badge in the primitives block of MediaWiki:Common.css, which loads
--- site-wide — this module ships no stylesheet of its own. It used to, and that
--- copy redefined the bare .t-badge from inside TemplateStyles: injected inline
--- in the body, it beat the primitive on every page that rendered a badge, so
--- the shared class quietly meant two different things (DR-001 §4.1).
---
--- The error/success/warning variants are gone with it (DR-001 §2.1). Tinted
--- maintenance state describes the *document*, not the subject, and belongs to
--- Mbox and the infobox indicators; a badge is a single icon-led fact.
---
--- @class BadgeProps
--- @field text string
--- @field color string            Literal CSS colour — see the note on p.render
--- @field backgroundColor string  Literal CSS background — see the note on p.render
--- @field icon string
--- @field mask boolean             Render the icon as a currentColor mask (matches the badge colour)
--- @field iconSize string          CSS size of the icon; 16px when unset. Set inline, so a stylesheet cannot change it
--- @field link string             Wrap the whole badge in a link to this page
--- @field class string

local p = {}

--- `color` and `backgroundColor` write literal CSS onto the element, so they are
--- the one place a caller can leave the design system. Keep them for colours the
--- author genuinely owns — a manufacturer's brand colour on its own badge — and
--- never for a colour that encodes meaning: status is green/orange/red and
--- reserved, and everything else neutral is what .t-badge already gives you.
---
--- @param props BadgeProps
--- @return string
function p.render(props)
	local root = mw.html.create('span'):addClass('t-badge')

	if type(props.class) == 'string' then
		root:addClass(props.class)
	end

	if type(props.color) == 'string' then
		root:css('color', props.color)
	end

	if type(props.backgroundColor) == 'string' then
		root:css('background-color', props.backgroundColor)
	end

	if type(props.icon) == 'string' then
		root:wikitext(Icon.render({
			icon = props.icon,
			size = props.iconSize or '16px',
			mask = props.mask,
			class = 't-badge__icon',
		}))
	end

	root:tag('span'):addClass('t-badge__text'):wikitext(props.text)

	-- The badge itself needs no stylesheet: .t-badge is in the primitives gadget,
	-- which loads on every page. Module:Icon still ships its own — the mask mode
	-- needs rules TemplateStyles has to carry — so pull it in only when there is
	-- an icon to paint.
	local styles = ''
	if type(props.icon) == 'string' then
		styles = mw.getCurrentFrame():extensionTag({
			name = 'templatestyles',
			args = { src = 'Module:Icon/styles.css' },
		})
	end

	local badge = tostring(root)
	-- Wrap the whole badge in one anchor so all of it is the link, not just its
	-- text. Any templatestyles tag stays outside the link label. The anchor ends
	-- up OUTSIDE .t-badge, so its underline is suppressed by the primitive's
	-- display: inline-flex — text-decoration does not propagate into a flex box —
	-- rather than by a text-decoration rule, which a descendant cannot undo.
	if type(props.link) == 'string' and props.link ~= '' then
		badge = string.format('[[%s|%s]]', props.link, badge)
	end

	return styles .. badge
end

--- Wikitext entry point for the module
---
--- Accepts shorthand argument names for the most common props:
--- - first positional argument is the badge text
--- - `bg` is an alias for `backgroundColor`
---
--- @param frame mw.frame
--- @return string
function p.main(frame)
	local getArgs = require('Module:Arguments').getArgs
	local args = getArgs(frame)

	if args.text == nil then
		args.text = args[1]
	end

	if args.backgroundColor == nil then
		args.backgroundColor = args.bg
	end

	if args.mask ~= nil then
		args.mask = require('Module:Yesno')(args.mask)
	end

	return p.render(args)
end

return p
