require("strict")

local p = {}

-- ── Lookup tables ──────────────────────────────────────────────────────────

-- Wikitext content displayed inside any status element.
-- Recognised status values → display text (wikilink or plain).
local STATUS_DISPLAY = {
    ['operating']                    = '[[Operating]]',
    ['in production']                = '[[In production]]',
    ['under construction']           = '[[Under construction]]',
    ['under refurbishment']          = '[[Under refurbishment]]',
    ['in storage']                   = '[[In storage]]',
    ['standing but not operating']   = '[[Standing but not operating]]',
    ['planned']                      = '[[Planned]]',
    ['defunct']                      = '[[Defunct]]',
    ['discontinued']                 = '[[Discontinued]]',
    ['cancelled']                    = '[[Cancelled]]',
    ['unknown']                      = '[[Unknown]]',
    ['active']                       = '[[Active]]',
    ['in business']                  = '[[In business]]',
}

-- Lifecycle group behind the reserved status colours: live (green), transit
-- (orange), ended (red). This is the ONLY name→group map on the wiki —
-- .t-status--live / --transit / --ended in MediaWiki:Common.css is keyed on it,
-- and nothing else may restate it. Adding a status is one edit here.
--
-- A name absent from this table is not in the vocabulary, and the renderers
-- below leave it uncoloured rather than guessing: painting an arbitrary author
-- string red would assert a lifecycle nobody chose. p.group() still answers
-- 'ended' for the callers that need a total function.
local STATUS_GROUP = {
    ['operating']                    = 'live',
    ['active']                       = 'live',
    ['in business']                  = 'live',
    ['in production']                = 'live',
    ['under construction']           = 'transit',
    ['under refurbishment']          = 'transit',
    ['in storage']                   = 'transit',
    ['standing but not operating']   = 'transit',
    ['planned']                      = 'transit',
    ['defunct']                      = 'ended',
    ['discontinued']                 = 'ended',
    ['cancelled']                    = 'ended',
    ['unknown']                      = 'ended',
}

-- Statuses meaning the thing does not exist and never did. Deliberately not a
-- lifecycle group: 'cancelled' is correctly coloured ended -- the project is
-- over -- but nothing was built, so it is not a record holder and belongs in no
-- ranking, a "tallest ever" one included. Module:Records asks through
-- p.wasBuilt() rather than naming the status itself.
local NEVER_BUILT = {
    ['cancelled']                    = true,
}


-- ── Public functions ───────────────────────────────────────────────────────

--- Inline status text used in section rows and table cells.
--- Same lifecycle vocabulary as the pill, presented as coloured text: a pill in
--- the middle of a prose run is a box drawn around one word, so .t-status--text
--- strips the box and lets the group colour carry the state on its own.
---
--- Returns e.g. '<span class="t-status t-status--text t-status--live">…</span>',
--- or the bare display text for a status outside the vocabulary.
---
--- @param status string|nil
--- @return string|nil html
function p.get_status( status )
    if status == nil then return nil end
    local lcs     = mw.language.getContentLanguage():lc( status )
    local display = STATUS_DISPLAY[ lcs ] or status
    local group   = STATUS_GROUP[ lcs ]
    if not group then return display end
    return tostring(
        mw.html.create( 'span' )
            :addClass( 't-status' )
            :addClass( 't-status--text' )
            :addClass( 't-status--' .. group )
            :wikitext( display )
    )
end


--- Status pill — the lifecycle state as a chip, for an infobox header or any
--- row being scanned. Appearance is .t-status in MediaWiki:Common.css; this
--- module decides only which of the three lifecycle groups a name belongs to.
---
--- A status outside the vocabulary gets the neutral pill: shape and label, no
--- colour claim.
---
--- @param status string|nil
--- @return string|nil html
function p.get_pill( status )
    if status == nil then return nil end
    local lcs   = mw.language.getContentLanguage():lc( status )
    local group = STATUS_GROUP[ lcs ]
    local pill  = mw.html.create( 'span' ):addClass( 't-status' )
    if group then
        pill:addClass( 't-status--' .. group )
    end
    return tostring( pill:wikitext( STATUS_DISPLAY[ lcs ] or status ) )
end


--- Lifecycle group for a status name: 'live', 'transit' or 'ended'.
--- Callers append it to .t-status-- rather than deciding a colour themselves.
---
--- @param status string|nil
--- @return string group
function p.group( status )
    if status == nil or status == '' then return 'ended' end
    local lcs = mw.language.getContentLanguage():lc( status )
    return STATUS_GROUP[ lcs ] or 'ended'
end


--- Whether a status describes something that was actually built.
---
--- False only where the status means the thing does not and never did exist. A
--- ranking excludes those at every lifecycle, 'ended' and 'any' included: the
--- tallest ever built cannot be one nobody built. A status outside the
--- vocabulary answers true -- an unrecognised author string is not evidence
--- that the ride is imaginary.
---
--- @param status string|nil
--- @return boolean
function p.wasBuilt( status )
    if status == nil or status == '' then return true end
    local lcs = mw.language.getContentLanguage():lc( status )
    return not NEVER_BUILT[ lcs ]
end


--- Template entry point: {{#invoke:Status|status|<value>}}
function p.status( frame )
    return p.get_status( require('Module:Arguments').getArgs( frame )[ 1 ] )
end


return p
