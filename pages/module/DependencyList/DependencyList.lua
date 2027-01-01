require("strict");

local p = {}
local libraryUtil = require( 'libraryUtil' )
local arr = require( 'Module:Array' )
local yn = require( 'Module:Yesno' )
local param = require( 'Module:Paramtest' )
local dpl = require( 'Module:DPLlua' )
local userError = require("Module:User error")
local icon = require( 'Module:Icon' )
local mbox = require( 'Module:Mbox' )
local parse = require( 'Module:DependencyList/Parse' )
local MAX_DYNAMIC_REQUIRE_LIST_LENGTH = 30
local dynamicRequireListQueryCache = {}

local builtins = {
	["libraryUtil"] = {
		link = "mw:Special:MyLanguage/Extension:Scribunto/Lua reference manual#libraryUtil",
		categories = {},
	},
	["strict"] = {
		link = "mw:Special:MyLanguage/Extension:Scribunto/Lua reference manual#strict",
		categories = { "Strict mode modules" },
	},
};

--- Used in case 'require( varName )' is found. Attempts to find a string value stored in 'varName'.
---@param content string    The content of the module to search in
---@param varName string
---@return string
local function substVarValue( content, varName )
    local res = content:match( varName .. '%s*=%s*(%b""%s-%.*)' ) or content:match( varName .. "%s*=%s*(%b''%s-%.*)" ) or ''
    if res:find( '^(["\'])[Mm]odule:[%S]+%1' ) and not res:find( '%.%.' ) and not res:find( '%%%a' ) then
        return mw.text.trim( res )
    else
        return ''
    end
end

---@param capture string
---@param content string    The content of the module to search in
---@return string
local function extractModuleName( capture, content )
    capture = capture:gsub( '^%(%s*(.-)%s*%)$', '%1' )

    if capture:find( '^(["\']).-%1$' ) then -- Check if it is already a pure string
        return capture
    elseif capture:find( '^[%a_][%w_]*$' ) then -- Check if if is a single variable
        return substVarValue( content, capture )
    end

    return capture
end

---@param str string
---@return string
local function formatPageName( str )
    local name = mw.text.trim(str)
        :gsub( '^([\'\"])(.-)%1$', function(_, x) return x end ) -- Only remove quotes at start and end of string if both are the same type
        :gsub( '_', ' ' )
        :gsub( '^.', string.upper )
        :gsub( ':.', string.upper )

    return name
end

---@param str string
---@return string
local function formatModuleName( str, allowBuiltins )
	if allowBuiltins then
		local name = mw.text.trim(str)
			-- Only remove quotes at start and end of string if both are the same type
			:gsub([[^(['"])(.-)%1$]], function(_, x) return x end);

		local builtin = builtins[name];
		if builtin then
			return builtin.link .. "|" .. name, builtin;
		end
	end

    local module = formatPageName( str )

    if not string.find( module, '^[Mm]odule:' ) then
        module = 'Module:' .. module
    end

    return module
end

local function dualGmatch( str, pat1, pat2 )
    local f1 = string.gmatch( str, pat1 )
    local f2 = string.gmatch( str, pat2 )
    return function()
        return f1() or f2()
    end
end

--- Used in case a construct like 'require( "Module:wowee/" .. isTheBest )' is found.
--- Will return a list of pages which satisfy this pattern where 'isTheBest' can take any value.
---@param query string
---@return string[]     Sequence of strings
local function getDynamicRequireList( query )
	local isDynamic = true;

    if query:find( '%.%.' ) then
        query = mw.text.split( query, '..', true )
        query = arr.map( query, function(x) return mw.text.trim(x) end )
        query = arr.map( query, function(x) return (x:match('^[\'\"](.-)[\'\"]$') or '%') end )
        query = table.concat( query )
    else
        local _; _, query = query:match( '(["\'])(.-)%1' )

        if query == nil then
			return {}, isDynamic
        end
        
        local replacements;
        query, replacements = query:gsub( '%%%a', '%%' )
		if replacements == 0 then
			isDynamic = false;
		end
    end
    query = query:gsub( '^[Mm]odule:', '' )
    
    if query:find( '^[Dd]ata/' ) then
        return { 'Module:' .. query }, isDynamic;   -- This format will later be used by formatDynamicQueryLink()
    end

    if dynamicRequireListQueryCache[ query ] then
        return dynamicRequireListQueryCache[ query ], isDynamic;
    end

    local list = dpl.ask{
        namespace = 'Module',
        titlematch = query,
        nottitlematch = '%/doc|'..query..'/%',
        distinct = 'strict',
        ordermethod = 'title',
        count = MAX_DYNAMIC_REQUIRE_LIST_LENGTH + 1,
        skipthispage = 'no',
        allowcachedresults = true,
        cacheperiod = 604800 -- One week
    }

    if #list > MAX_DYNAMIC_REQUIRE_LIST_LENGTH then
        list = { 'Module:' .. query }
    end

    dynamicRequireListQueryCache[ query ] = list

    return list, isDynamic;
end

--- Returns a list of modules loaded and required by module 'moduleName'.
---@param moduleName string
---@param searchForUsedTemplates boolean
---@return string[], string[], string[], string[]
local function getRequireList( moduleName, searchForUsedTemplates )
    local content = mw.title.new( moduleName ):getContent()
    local requireList = arr{}
    local loadDataList = arr{}
    local usedTemplateList = arr{}
    local dynamicRequirelist = arr{}
    local dynamicLoadDataList = arr{}
    local extraCategories = arr{}

    assert( content ~= nil, string.format( '%s does not exist', moduleName ) )

    content = content:gsub( '%-%-%[(=-)%[.-%]%1%]', '' ):gsub( '%-%-[^\n]*', '' ) -- Strip comments

    for match in dualGmatch( content, 'require%s*(%b())', 'require%s*((["\'])%s*[Mm]odule:.-%2)' ) do
        match = mw.text.trim( match )
        match = extractModuleName( match, content )

        if match:find( '%.%.' ) or match:find( '%%%a' ) then
            for _, x in ipairs( getDynamicRequireList( match ) ) do
                table.insert( dynamicRequirelist, x )
            end
        elseif match ~= '' then
        	local builtin;
            match, builtin = formatModuleName( match, true )
            if not builtin then
                table.insert( requireList, match )
            end
            
			if builtin then
				local builtinCategories = builtin.categories;
				if type(builtinCategories) == "table" then
					for _, x in ipairs(builtinCategories) do
						table.insert(extraCategories, x);
					end
				end
			end
        end
    end

    for match in dualGmatch( content, 'mw%.loadData%s*(%b())', 'mw%.loadData%s*((["\'])%s*[Mm]odule:.-%2)' ) do
        match = mw.text.trim( match )
        match = extractModuleName( match, content )

        if match:find( '%.%.' ) or match:find( '%%%a' ) then
            for _, x in ipairs( getDynamicRequireList( match ) ) do
                table.insert( dynamicLoadDataList, x )
            end
        elseif match ~= '' then
            match = formatModuleName( match, true )
            table.insert( loadDataList, match )
        end
    end
    
    for match in dualGmatch( content, 'mw%.loadJsonData%s*(%b())', 'mw%.loadJsonData%s*((["\'])%s*[Mm]odule:.-%2)' ) do
        match = mw.text.trim( match )
        match = extractModuleName( match, content )

        if match:find( '%.%.' ) or match:find( '%%%a' ) then
            for _, x in ipairs( getDynamicRequireList( match ) ) do
                table.insert( dynamicLoadDataList, x )
            end
        elseif match ~= '' then
            match = formatModuleName( match, true )
            table.insert( loadDataList, match )
        end
    end

    for func, match in string.gmatch( content, 'pcall%s*%(([^,]+),([^%),]+)' ) do
        func = mw.text.trim( func )
        match = mw.text.trim( match )

		local dynList, isDynamic;
        if func == 'require' then
			dynList, isDynamic = getDynamicRequireList(match);
			if (isDynamic == false and #dynList == 1) then
				table.insert(requireList, dynList[1]);
			else for _, x in ipairs(dynList) do
                table.insert( dynamicRequirelist, x )
			end end
        elseif func == 'mw.loadData' then
			dynList, isDynamic = getDynamicRequireList(match);
			if (isDynamic == false and #dynList == 1) then
				table.insert(loadDataList, dynList[1]);
			else for _, x in ipairs(dynList) do
                table.insert( dynamicLoadDataList, x )
			end end
        end
    end

    if searchForUsedTemplates then
        for preprocess in string.gmatch( content, ':preprocess%s*(%b())' ) do
            local function recursiveGMatch( str, pat )
                local list = {}
                local i = 0
                repeat
                    for match in string.gmatch( list[i] or str, pat ) do
                        table.insert( list, match )
                    end
                    i =  i + 1
                until i > #list or i > 100

                i = 0
                return function()
                    i = i + 1
                    return list[i]
                end
            end

            for template in recursiveGMatch( preprocess, '{(%b{})}' ) do
                local name = string.match( template, '{(.-)[|{}]' )
                if name ~= '' then
                    if name:find( ':' ) then
                        local ns = name:match( '^(.-):' )
                        if arr.contains( {'', 'template', 'user'}, ns:lower() ) then
                            table.insert( usedTemplateList, name )
                        elseif ns == ns:upper() then
                            table.insert( usedTemplateList, ns ) -- Probably a magic word
                        end
                    else
                        if name:match( '^%u+$' ) or name == '!' then
                            table.insert( usedTemplateList, name ) -- Probably a magic word
                        else
                            table.insert( usedTemplateList, 'Template:'..name )
                        end
                    end
                end
            end
        end
    end

    requireList = requireList .. dynamicRequirelist:reject( loadDataList )
    requireList = requireList:unique()
    loadDataList = loadDataList .. dynamicLoadDataList:reject( requireList )
    loadDataList = loadDataList:unique()
    usedTemplateList = usedTemplateList:unique()
    extraCategories = extraCategories:unique()
    table.sort( requireList )
    table.sort( loadDataList )
    table.sort( usedTemplateList )
    table.sort( extraCategories )

    return requireList, loadDataList, usedTemplateList, extraCategories
end

--- Creates a link to [[Special:Search]] showing all pages found by getDynamicRequireList() in case it found more than MAX_DYNAMIC_REQUIRE_LIST_LENGTH pages.
---@param query string      @This will be in a format like 'Module:Wowee/%' or 'Module:Wowee/%/data'
---@return string
local function formatDynamicQueryLink( query )
    local prefix = query:match( '^([^/]+)' )
    local linkText = query:gsub( '%%', '&lt; ... &gt;' )

    query = query:gsub( '^Module:',  '' )

    query = query:gsub( '([^/]+)/?', function ( match )
        if match == '%' then
            return '\\/[^\\/]+'
        else
            return '\\/"' .. match .. '"'
        end
    end )

    query = query:gsub( '^\\/', '' )

    query = string.format(
        'intitle:/%s%s/i -intitle:/%s\\/""/i -intitle:doc prefix:"%s"',
        query,
        query:find( '"$' ) and '' or '""',
        query,
        prefix
    )

    return string.format( '<span class="plainlinks">[%s %s]</span>', tostring( mw.uri.fullUrl( 'Special:Search', { search = query } ) ), linkText )
end

--- The layout below is adapted from Module:Dependencies on the Star Citizen Wiki.
--- Copyright (c) 2026 StarCitizen.tools, MIT licence:
--- https://github.com/StarCitizenTools/wiki-tools/blob/main/LICENSE

--- @class DependencyGroup
--- @field label string
--- @field items string[]  Wikitext. Every page has to be a real [[link]]: "Used by"
---                        on the other page is found from this page's links.
--- @field pages string[]  The pages behind the items, for the count in the header.
--- @field note? string    A line under the items.

---@param text string
---@return string
local function code( text )
    -- nowiki: a function name can be a template parameter, and the box parses its text.
    return '<code>' .. mw.text.nowiki( text ) .. '</code>'
end

--- A page as its row shows it: without the namespace the row implies, and the
--- documented page's own subpages as "/styles.css".
---@param name string
---@param pageName string  The documented page.
---@param namespace string  e.g. "Module:"
---@return string
local function pageLink( name, pageName, namespace )
    if name:find( '%%' ) then
        return formatDynamicQueryLink( name )
    end
    local text = name
    if name:sub( 1, #pageName + 1 ) == pageName .. '/' then
        text = name:sub( #pageName + 1 )
    elseif name:sub( 1, #namespace ) == namespace then
        text = name:sub( #namespace + 1 )
    end
    return text == name and '[[' .. name .. ']]' or '[[' .. name .. '|' .. text .. ']]'
end

---@param label string
---@param names string[]
---@param pageName string
---@param namespace string
---@return DependencyGroup
local function pageGroup( label, names, pageName, namespace )
    local group = { label = label, items = {}, pages = {} }
    for _, name in ipairs( names ) do
        table.insert( group.pages, name )
        table.insert( group.items, pageLink( name, pageName, namespace ) )
    end
    return group
end

--- Pages with the functions called beside each. When every page calls the same
--- single function, a note names it once instead.
---@param label string
---@param calls table[]  { page=, func= }, in the order to show them
---@param pageName string
---@param namespace string
---@return DependencyGroup
local function callGroup( label, calls, pageName, namespace )
    local names, functions = {}, {}
    for _, call in ipairs( calls ) do
        if not functions[ call.page ] then
            functions[ call.page ] = {}
            table.insert( names, call.page )
        end
        table.insert( functions[ call.page ], code( call.func ) )
    end
    local group = pageGroup( label, names, pageName, namespace )

    local shared = names[ 1 ] and functions[ names[ 1 ] ][ 1 ]
    for _, name in ipairs( names ) do
        if #functions[ name ] ~= 1 or functions[ name ][ 1 ] ~= shared then
            shared = nil
            break
        end
    end
    if shared then
        group.note = ( #names > 1 and 'All via ' or 'Via ' ) .. shared
    else
        for i, name in ipairs( names ) do
            group.items[ i ] = group.items[ i ] .. ' ' .. table.concat( functions[ name ], ', ' )
        end
    end
    return group
end

---@param moduleName string
---@param templates string[]  Templates that link to the module.
---@param modules string[]    Modules that link to the module.
---@return DependencyGroup[] invokedBy, requiredBy, loadedBy
local function getUsedBy( moduleName, templates, modules )
    local function isThis( name )
        return name:lower() == moduleName:lower()
    end

    local calls, requiredBy, loadedBy = {}, {}, {}
    for _, name in ipairs( templates ) do
        for _, call in ipairs( parse.invokes( mw.title.new( name ):getContent() ) ) do
            if isThis( call.module ) then
                table.insert( calls, { page = name, func = call.func } )
            end
        end
    end
    for _, name in ipairs( modules ) do
        local requireList, loadDataList = getRequireList( name )
        if arr.any( requireList, isThis ) then table.insert( requiredBy, name ) end
        if arr.any( loadDataList, isThis ) then table.insert( loadedBy, name ) end
    end
    return {
        callGroup( 'Invoked by', calls, moduleName, 'Template:' ),
        pageGroup( 'Required by', requiredBy, moduleName, 'Module:' ),
        pageGroup( 'Loaded by', loadedBy, moduleName, 'Module:' )
    }
end

---@param names string[]
---@return DependencyGroup
local function templateGroup( names )
    local group = { label = 'Templates', items = {}, pages = {} }
    for _, name in ipairs( names ) do
        table.insert( group.pages, name )
        -- A magic word has no page to link to.
        table.insert( group.items, name:find( ':' ) and pageLink( name, '', 'Template:' ) or
            '<code>&#123;&#123;' .. name .. '&#125;&#125;</code>' )
    end
    return group
end

--- The image files a page names, its own stylesheet's included.
---@param pageName string
---@param files table   From Module:DependencyList/Parse.
---@param styles string[]
---@return DependencyGroup
local function fileGroup( pageName, files, styles )
    local names = arr{}
    for _, name in ipairs( files.names ) do table.insert( names, name ) end

    local own = pageName .. '/styles.css'
    local stylesheet = arr.contains( styles, own ) and mw.title.new( own )
    for _, name in ipairs( stylesheet and parse.stylesheetFiles( stylesheet:getContent() ).names or {} ) do
        table.insert( names, name )
    end
    names = arr.unique( names )
    table.sort( names )

    local group = { label = 'Files', items = {}, pages = {} }
    for _, name in ipairs( names ) do
        table.insert( group.pages, 'File:' .. name )
        table.insert( group.items, '[[:File:' .. name .. '|' .. name .. ']]' )
    end
    -- A name built while the module runs: "Flag-….svg".
    for _, pattern in ipairs( files.dynamic ) do
        table.insert( group.pages, 'File:' .. pattern )
        table.insert( group.items, code( pattern ) )
    end
    return group
end

--- How many different pages some groups name between them.
---@param groups DependencyGroup[]
---@return number
local function countPages( groups )
    local seen, count = {}, 0
    for _, group in ipairs( groups ) do
        for _, page in ipairs( group.pages ) do
            if not seen[ page ] then
                seen[ page ] = true
                count = count + 1
            end
        end
    end
    return count
end

---@param items string[]
---@return table mw.html
local function listHtml( items )
    local ul = mw.html.create( 'ul' ):addClass( 'dependency-list__items' )
    for _, item in ipairs( items ) do
        ul:tag( 'li' ):wikitext( item )
    end
    return ul
end

---@param groups DependencyGroup[]
---@return string
local function groupsHtml( groups )
    local root = mw.html.create( 'div' ):addClass( 'dependency-list__groups' )
    for _, group in ipairs( groups ) do
        if #group.items > 0 then
            root:tag( 'div' )
                :addClass( 'dependency-list__sublabel' )
                :wikitext( group.label .. ' ' )
                :tag( 'span' ):addClass( 't-chip' ):wikitext( #group.items )
            local body = root:tag( 'div' ):node( listHtml( group.items ) )
            if group.note then
                body:tag( 'div' ):addClass( 'dependency-list__note' ):wikitext( group.note )
            end
        end
    end
    return tostring( root )
end

---@param moduleName string
---@return string|nil
local function functionsHtml( moduleName )
    local content = mw.title.new( moduleName ):getContent()
    local items = {}
    for _, func in ipairs( content and require( 'Module:Module toc' ).functions( content ) or {} ) do
        table.insert( items, string.format( '[[%s#L-%d|%s]] <span class="dependency-list__line">L%d</span>',
            moduleName, func.line, mw.text.nowiki( func.name ), func.line ) )
    end
    return #items > 0 and tostring( listHtml( items ):addClass( 'dependency-list__items--code' ) ) or nil
end

--- The folded box. Its closed header carries the facts as plain text: a link
--- there would be followed instead of opening the box.
---@param facts string[]
---@param rows table[]  { label=, icon=, content= }; a row with no content is left out
---@param isUnused boolean
---@return string
local function renderPanel( facts, rows, isUnused )
    local body = mw.html.create( 'div' ):addClass( 'dependency-list' )
    local shown = 0
    for _, row in ipairs( rows ) do
        if row.content then
            shown = shown + 1
            local div = body:tag( 'div' ):addClass( 'dependency-list__row' )
            div:tag( 'div' ):addClass( 'dependency-list__label' )
                :wikitext( icon.render{ icon = row.icon, mask = true, size = '1em', class = 'dependency-list__icon' } )
                :wikitext( row.label )
            div:tag( 'div' ):addClass( 'dependency-list__content' ):wikitext( row.content )
        end
    end
    if shown == 0 then
        return ''
    end

    local title = mw.html.create( 'span' ):addClass( 'dependency-list__summary' )
    title:tag( 'span' ):wikitext( 'Technical details' )
    if #facts > 0 then
        title:tag( 'span' ):addClass( 'dependency-list__facts' )
            :wikitext( mw.getContentLanguage():ucfirst( table.concat( facts, ' · ' ) ) )
    end
    return mw.getCurrentFrame():extensionTag{
        name = 'templatestyles', args = { src = 'Module:DependencyList/styles.css' }
    } .. mbox.render{
        title = tostring( title ),
        text = tostring( body ),
        type = isUnused and 'warning' or 'notice',
        icon = isUnused and 'WikimediaUI-Alert.svg' or 'WikimediaUI-Code.svg',
        class = 'dependency-list-box'
    }
end

---@param addCategories boolean
---@param conditions table[]  { condition, category name }
---@return string
local function categories( addCategories, conditions )
    local out = {}
    for _, entry in ipairs( addCategories and conditions or {} ) do
        if entry[ 1 ] then
            table.insert( out, '[[Category:' .. entry[ 2 ] .. ']]' )
        end
    end
    return table.concat( out )
end

function p.main( frame )
    local args = frame:getParent().args
    return p._main( args[1], args.category, args.isUsed )
end

--- What uses a module or template, what it uses and the functions it defines,
--- folded into one Module:Mbox, followed by the page's categories.
---@param currentPageName string|nil
---@param addCategories boolean|string|nil
---@param isUsed boolean|string|nil  Never report the module as unused.
---@param sources table[]|nil  From Module:Documentation: where the page came from, as
---                            { fact = plain text for the header, text = wikitext }.
---@return string
function p._main( currentPageName, addCategories, isUsed, sources )
    libraryUtil.checkType( 'Module:DependencyList._main', 1, currentPageName, 'string', true )
    libraryUtil.checkTypeMulti( 'Module:DependencyList._main', 2, addCategories, {'boolean', 'string', 'nil'} )
    libraryUtil.checkTypeMulti( 'Module:DependencyList._main', 3, isUsed, {'boolean', 'string', 'nil'} )

    local title = mw.title.getCurrentTitle()

    -- Leave early if not in module or template namespace
    if param.is_empty( currentPageName ) and
        ( not arr.contains( {'Module', 'Template'}, title.nsText ) ) then
        return ''
    end

    currentPageName = param.default_to( currentPageName, title.fullText )
    currentPageName = string.gsub( currentPageName, '/[Dd]oc$', '' )
    currentPageName = formatPageName( currentPageName )
    addCategories = yn( param.default_to( addCategories, title.subpageText~='doc' ) )

    local facts, sourceLines = {}, {}
    for _, source in ipairs( sources or {} ) do
        table.insert( facts, source.fact )
        table.insert( sourceLines, '<div>' .. source.text .. '</div>' )
    end
    local sourceRow = {
        label = 'Source', icon = 'CdxIconReference.svg',
        content = #sourceLines > 0 and table.concat( sourceLines ) or nil
    }
    local function usesRow( groups )
        local count = countPages( groups )
        if count > 0 then
            table.insert( facts, 'uses&nbsp;' .. count )
        end
        return { label = 'Uses', icon = 'WikimediaUI-ArrowNext-ltr.svg', content = count > 0 and groupsHtml( groups ) or nil }
    end

    if currentPageName:find( '^Template:' ) then
        local content = mw.title.new( currentPageName ):getContent()
        if not content then
            return userError( currentPageName .. ' does not exist' )
        end
        local calls = {}
        for _, call in ipairs( parse.invokes( content ) ) do
            table.insert( calls, { page = call.module, func = call.func } )
        end
        local styles = parse.styles( content )
        return renderPanel( facts, { sourceRow, usesRow{
            callGroup( 'Invokes', calls, currentPageName, 'Module:' ),
            pageGroup( 'Styles', styles, currentPageName, 'Template:' ),
            fileGroup( currentPageName, parse.files( content ), styles )
        } }, false ) .. categories( addCategories, { { #calls > 0, 'Lua-based templates' } } )
    end

    local whatTemplatesLinkHere, whatModulesLinkHere = dpl.ask( {
        namespace = 'Template',
        linksto = currentPageName,
        distinct = 'strict',
        ordermethod = 'title',
        allowcachedresults = true,
        cacheperiod = 604800 -- One week
    }, {
        namespace = 'Module',
        linksto = currentPageName,
        nottitlematch = '%/doc%|' .. currentPageName:gsub( 'Module:', '' ),
        distinct = 'strict',
        ordermethod = 'title',
        allowcachedresults = true,
        cacheperiod = 604800 -- One week
    } )

    local ok, requireList, loadDataList, usedTemplateList, extraCategories = pcall( getRequireList, currentPageName, true )
    if not ok then
        return userError( requireList )
    end

    local usedBy = getUsedBy( currentPageName, whatTemplatesLinkHere, whatModulesLinkHere )
    local usedByCount = countPages( usedBy )
    -- A sandbox is never reported as unused.
    local isUnused = usedByCount == 0 and not yn( param.default_to( isUsed, false ) ) and
        not title.text:lower():find( 'sandbox' )
    local usedByContent
    if isUnused then
        table.insert( facts, 'unused' )
        usedByContent = 'Nothing. If a template or module does use it, add <code>&#123;&#123;[[Template:Documentation|Documentation]]&#125;&#125;</code> to that page\'s documentation, because this list is built from the links it adds.'
    elseif usedByCount > 0 then
        table.insert( facts, 'used by&nbsp;' .. usedByCount )
        usedByContent = groupsHtml( usedBy )
    end

    local content = mw.title.new( currentPageName ):getContent()
    local styles = parse.luaStyles( content )
    local uses = {
        pageGroup( 'Requires', requireList, currentPageName, 'Module:' ),
        pageGroup( 'Loads', loadDataList, currentPageName, 'Module:' ),
        templateGroup( usedTemplateList ),
        pageGroup( 'Styles', styles, currentPageName, 'Module:' ),
        fileGroup( currentPageName, parse.luaFiles( content ), styles )
    }

    local conditions = {
        { isUnused, 'Unused modules' },
        { #usedBy[ 1 ].items > 0, 'Template invoked modules' },
        { #requireList > 0, 'Modules requiring modules' },
        { #loadDataList > 0, 'Modules using data' },
        { #usedBy[ 2 ].items > 0, 'Modules required by modules' },
        { #usedBy[ 3 ].items > 0, 'Module data' }
    }
    for _, name in ipairs( extraCategories ) do
        table.insert( conditions, { true, name } )
    end

    return renderPanel( facts, {
        sourceRow,
        { label = 'Used by', icon = 'WikimediaUI-ArrowPrevious-ltr.svg', content = usedByContent },
        usesRow( uses ),
        { label = 'Functions', icon = 'CdxIconFunction.svg', content = functionsHtml( currentPageName ) }
    }, isUnused ) .. categories( addCategories, conditions )
end

return p
-- </nowiki>
