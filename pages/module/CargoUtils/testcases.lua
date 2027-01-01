-- Module:CargoUtils/testcases
-- ScribuntoUnit test suite for Module:CargoUtils.
-- Run via [[Special:BlankPage/ScribuntoConsole]] or the ScribuntoUnit test runner.

local ScribuntoUnit = require("Module:ScribuntoUnit")
local suite         = ScribuntoUnit.new()
local cargoUtils     = require("Module:CargoUtils")

-- ---------------------------------------------------------------------------
-- Cargo mock
--
-- CargoUtils captures `mw.ext.cargo` as a local upvalue at require-time, so
-- a test cannot swap out `mw.ext.cargo` itself (that table reference is
-- already baked into the module under test). Instead, mockCargoQuery
-- replaces the .query FUNCTION on that same shared table, which the module
-- under test will pick up on its next call since it accesses
-- cargo.query(...) fresh every time rather than caching the function.
--
-- Always call restoreCargoQuery() after a test that installs a mock,
-- even on the failure path, so a mock from one test can't leak into
-- another. (Each test* function below does this in a pcall-protected
-- pattern — see runWithMock.)
-- ---------------------------------------------------------------------------

local realCargoQuery = mw.ext.cargo.query

--- Installs a fake mw.ext.cargo.query for the duration of fn, then restores
--- the real one — even if fn throws (e.g. a failed assertion).
-- @param mockFn    (function) Replacement for mw.ext.cargo.query.
-- @param fn        (function) The test body to run with the mock installed.
local function runWithMock(mockFn, fn)
    mw.ext.cargo.query = mockFn
    local ok, err = pcall(fn)
    mw.ext.cargo.query = realCargoQuery
    if not ok then error(err, 0) end
end

--- Builds a mock query function that returns `rows` whenever `where`
--- contains `whereContains` (a plain substring match), and an empty result
--- otherwise. Good enough for the single-row redirect lookups CargoUtils
--- performs; richer tests can pass their own mock function directly to
--- runWithMock instead of using this helper.
-- @param whereContains (string) Substring to match against args.where.
-- @param rows          (table)  Rows to return on a match.
local function mockRedirectLookup(whereContains, rows)
    return function(tableName, fields, args)
        assert(tableName == "_pageData",
            "expected a query against _pageData, got " .. tostring(tableName))
        if args.where and args.where:find(whereContains, 1, true) then
            return rows
        end
        return {}
    end
end

-- ---------------------------------------------------------------------------
-- 1. cleanParameter — input validation (no Cargo query should occur)
-- ---------------------------------------------------------------------------

function suite:test_cleanParameter_nilInput_returnsNil()
    runWithMock(function() error("Cargo should not be queried for nil input") end, function()
        self:assertEquals(nil, cargoUtils.cleanParameter(nil),
            "nil input should return nil without querying Cargo")
    end)
end

function suite:test_cleanParameter_plainText_returnsNil()
    runWithMock(function() error("Cargo should not be queried for non-link input") end, function()
        self:assertEquals(nil, cargoUtils.cleanParameter("Alton Towers"),
            "plain text with no [[wikilink]] should return nil without querying Cargo")
    end)
end

function suite:test_cleanParameter_emptyString_returnsNil()
    runWithMock(function() error("Cargo should not be queried for empty input") end, function()
        self:assertEquals(nil, cargoUtils.cleanParameter(""),
            "empty string should return nil without querying Cargo")
    end)
end

-- ---------------------------------------------------------------------------
-- 2. cleanParameter — redirect resolution (Cargo query mocked)
-- ---------------------------------------------------------------------------

function suite:test_cleanParameter_plainLink_redirectResolved()
    runWithMock(
        mockRedirectLookup("Alton Towers Resort", { { PageName = "Alton Towers" } }),
        function()
            self:assertEquals(
                "Alton Towers",
                cargoUtils.cleanParameter("[[Alton Towers Resort]]"),
                "a plain [[link]] to a redirect should resolve to the redirect target"
            )
        end
    )
end

function suite:test_cleanParameter_pipedLink_redirectResolved()
    -- Piped display text must be stripped before the page title is looked up.
    runWithMock(
        mockRedirectLookup("Alton Towers Resort", { { PageName = "Alton Towers" } }),
        function()
            self:assertEquals(
                "Alton Towers",
                cargoUtils.cleanParameter("[[Alton Towers Resort|the resort]]"),
                "a piped [[link|display text]] should resolve using the link target, not the display text"
            )
        end
    )
end

function suite:test_cleanParameter_noRedirectFound_returnsLinkTargetUnchanged()
    -- _pageData has no matching row (e.g. page doesn't exist, or isn't a
    -- redirect) -- the original link target should be returned as-is.
    runWithMock(
        mockRedirectLookup("nonexistent", {}),
        function()
            self:assertEquals(
                "Some Nonexistent Page",
                cargoUtils.cleanParameter("[[Some Nonexistent Page]]"),
                "with no matching _pageData row, the link target should be returned unchanged"
            )
        end
    )
end

function suite:test_cleanParameter_queriesPageNamespaceZero()
    -- Guards against a future edit accidentally dropping the namespace
    -- filter, which would let talk/user/etc. pages leak into the lookup.
    runWithMock(function(tableName, fields, args)
        self:assertStringContains("_pageNamespace = 0", args.where, true,
            "cleanParameter's Cargo query should filter to the main namespace")
        return {}
    end, function()
        cargoUtils.cleanParameter("[[Some Page]]")
    end)
end

function suite:test_cleanParameter_linkWithTrailingText_redirectResolved()
    -- cleanParameter is built on extractLinkTarget, so it inherits that
    -- function's tolerance for a single link plus surrounding text.
    runWithMock(
        mockRedirectLookup("Alton Towers Resort", { { PageName = "Alton Towers" } }),
        function()
            self:assertEquals(
                "Alton Towers",
                cargoUtils.cleanParameter("[[Alton Towers Resort]] (formerly known as this)"),
                "a single link plus trailing text should still resolve through to the redirect target"
            )
        end
    )
end

-- ---------------------------------------------------------------------------
-- 3. format_date
-- ---------------------------------------------------------------------------

function suite:test_formatDate_dayPrecision()
    local lang = mw.language.getContentLanguage()
    local expected = lang:formatDate("j F Y", "2020-01-15")
    self:assertEquals(expected, cargoUtils.format_date("2020-01-15", "1"),
        "precision '1' should format with full day/month/year")
end

function suite:test_formatDate_monthPrecision()
    local lang = mw.language.getContentLanguage()
    local expected = lang:formatDate("F Y", "2020-01-15")
    self:assertEquals(expected, cargoUtils.format_date("2020-01-15", "2"),
        "precision '2' should format with month/year only")
end

function suite:test_formatDate_yearPrecision()
    local lang = mw.language.getContentLanguage()
    local expected = lang:formatDate("Y", "2020-01-15")
    self:assertEquals(expected, cargoUtils.format_date("2020-01-15", "3"),
        "precision '3' should format with year only")
end

function suite:test_formatDate_unknownPrecision_returnsNil()
    self:assertEquals(nil, cargoUtils.format_date("2020-01-01", "9"),
        "an unrecognised precision flag should return nil rather than erroring")
end

-- ---------------------------------------------------------------------------
-- 4. resolvePageTitle — redirect resolution (Cargo query mocked)
--
-- This is the half of cleanParameter's logic that doesn't involve parsing
-- a wikilink first: it takes a bare page title and resolves it through
-- _pageData. Section 2 above already covers this behaviour indirectly via
-- cleanParameter; these tests cover it directly so it stays correct even
-- if cleanParameter's wikilink-parsing step changes independently.
-- ---------------------------------------------------------------------------

function suite:test_resolvePageTitle_redirectFound_returnsTarget()
    runWithMock(
        mockRedirectLookup("Alton Towers Resort", { { PageName = "Alton Towers" } }),
        function()
            self:assertEquals(
                "Alton Towers",
                cargoUtils.resolvePageTitle("Alton Towers Resort"),
                "a known redirect should resolve to its target"
            )
        end
    )
end

function suite:test_resolvePageTitle_noRedirectFound_returnsInputUnchanged()
    runWithMock(
        mockRedirectLookup("nonexistent", {}),
        function()
            self:assertEquals(
                "Some Random Page",
                cargoUtils.resolvePageTitle("Some Random Page"),
                "a title with no matching _pageData row should be returned unchanged"
            )
        end
    )
end

function suite:test_resolvePageTitle_queriesPageNamespaceZero()
    runWithMock(function(tableName, fields, args)
        self:assertStringContains("_pageNamespace = 0", args.where, true,
            "resolvePageTitle's Cargo query should filter to the main namespace")
        return {}
    end, function()
        cargoUtils.resolvePageTitle("Some Page")
    end)
end

-- ---------------------------------------------------------------------------
-- 5. extractLinkTarget — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_extractLinkTarget_plainLink()
    self:assertEquals("Alton Towers", cargoUtils.extractLinkTarget("[[Alton Towers]]"),
        "a plain [[link]] should return its target")
end

function suite:test_extractLinkTarget_pipedLink()
    self:assertEquals("Alton Towers", cargoUtils.extractLinkTarget("[[Alton Towers|the resort]]"),
        "a piped [[link|display]] should return the target, not the display text")
end

function suite:test_extractLinkTarget_plainText_returnsNil()
    self:assertEquals(nil, cargoUtils.extractLinkTarget("Just text"),
        "plain text with no wikilink should return nil")
end

function suite:test_extractLinkTarget_nilInput_returnsNil()
    self:assertEquals(nil, cargoUtils.extractLinkTarget(nil),
        "nil input should return nil")
end

function suite:test_extractLinkTarget_emptyInput_returnsNil()
    self:assertEquals(nil, cargoUtils.extractLinkTarget(""),
        "empty string input should return nil")
end

function suite:test_extractLinkTarget_multipleLinks_returnsNil()
    -- extractLinkTarget is documented as matching exactly one wikilink;
    -- multiple concatenated links should not silently return only the
    -- first one. extractLinkTargets (plural) is the right tool for that.
    self:assertEquals(nil, cargoUtils.extractLinkTarget("[[Vekoma]][[Intamin]]"),
        "a string containing more than one wikilink should return nil, not the first target")
end

function suite:test_extractLinkTarget_linkWithTrailingText_returnsTarget()
    -- Manufacturer/Product fields occasionally carry a trailing citation
    -- or qualifier alongside the link itself; a single link plus
    -- surrounding prose should still resolve to that link's target.
    self:assertEquals(
        "Vekoma",
        cargoUtils.extractLinkTarget("[[Vekoma]] (formerly Intamin, per source)"),
        "a single link followed by trailing prose should still return that link's target"
    )
end

function suite:test_extractLinkTarget_pipedLinkWithTrailingText_returnsTarget()
    self:assertEquals(
        "Vekoma",
        cargoUtils.extractLinkTarget("[[Vekoma|Vekoma Rides]], per source"),
        "a single piped link followed by trailing prose should return the link's target, not its display text"
    )
end

function suite:test_extractLinkTarget_linkWithLeadingText_returnsTarget()
    self:assertEquals(
        "Alton Towers",
        cargoUtils.extractLinkTarget("formerly known as [[Alton Towers]]"),
        "a single link preceded by other text should still return that link's target"
    )
end

function suite:test_extractLinkTarget_twoLinksWithSurroundingText_returnsNil()
    -- The leniency added for one link plus prose must not extend to text
    -- containing two or more links -- that ambiguity is unchanged.
    self:assertEquals(
        nil,
        cargoUtils.extractLinkTarget("[[Vekoma]] and [[Intamin]] both bid for this contract"),
        "text containing two links plus prose should still return nil, not guess which link to prefer"
    )
end

-- ---------------------------------------------------------------------------
-- 6. extractLinkTargets — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_extractLinkTargets_singlePlainLink()
    self:assertDeepEquals({ "Alton Towers" }, cargoUtils.extractLinkTargets("[[Alton Towers]]"),
        "a single plain link should return a one-element array of its target")
end

function suite:test_extractLinkTargets_singlePipedLink()
    self:assertDeepEquals({ "Alton Towers" }, cargoUtils.extractLinkTargets("[[Alton Towers|the resort]]"),
        "a single piped link should return a one-element array of its target, not the display text")
end

function suite:test_extractLinkTargets_twoPlainLinks()
    self:assertDeepEquals(
        { "Vekoma", "Intamin" },
        cargoUtils.extractLinkTargets("[[Vekoma]][[Intamin]]"),
        "two concatenated plain links should return both targets in order"
    )
end

function suite:test_extractLinkTargets_twoPipedLinksWithSeparator()
    -- Mirrors the " / " separator convention used for multi-product fields,
    -- e.g. "[[TurboTWISTER (ProSlide product)|TurboTWISTER]] / [[SkyBOX (ProSlide product)|SkyBOX]]"
    self:assertDeepEquals(
        { "Vekoma", "Intamin" },
        cargoUtils.extractLinkTargets("[[Vekoma|Vekoma Rides]] / [[Intamin|Intamin AG]]"),
        "two piped links separated by ' / ' should return both targets, ignoring display text and the separator"
    )
end

function suite:test_extractLinkTargets_plainText_returnsTextAsSingleElement()
    self:assertDeepEquals({ "Vekoma" }, cargoUtils.extractLinkTargets("Vekoma"),
        "plain text with no wikilink should be returned as a one-element array containing the trimmed text")
end

function suite:test_extractLinkTargets_plainTextWithWhitespace_isTrimmed()
    self:assertDeepEquals({ "Vekoma" }, cargoUtils.extractLinkTargets("  Vekoma  "),
        "plain text should be trimmed before being returned")
end

function suite:test_extractLinkTargets_nilInput_returnsEmptyArray()
    self:assertDeepEquals({}, cargoUtils.extractLinkTargets(nil),
        "nil input should return an empty array")
end

function suite:test_extractLinkTargets_emptyInput_returnsEmptyArray()
    self:assertDeepEquals({}, cargoUtils.extractLinkTargets(""),
        "empty string input should return an empty array")
end

function suite:test_extractLinkTargets_whitespaceOnlyInput_returnsEmptyArray()
    self:assertDeepEquals({}, cargoUtils.extractLinkTargets("   "),
        "whitespace-only input should return an empty array")
end

-- ---------------------------------------------------------------------------
-- 7. stripLink — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_stripLink_plainLink_returnsTarget()
    self:assertEquals("Alton Towers", cargoUtils.stripLink("[[Alton Towers]]"),
        "a plain [[link]] should return its target as display text")
end

function suite:test_stripLink_pipedLink_returnsDisplayText()
    self:assertEquals("the resort", cargoUtils.stripLink("[[Alton Towers|the resort]]"),
        "a piped [[link|display]] should return the display text, not the target")
end

function suite:test_stripLink_plainText_returnsUnchanged()
    self:assertEquals("Just text", cargoUtils.stripLink("Just text"),
        "plain text with no wikilink should be returned unchanged")
end

function suite:test_stripLink_nilInput_returnsNil()
    self:assertEquals(nil, cargoUtils.stripLink(nil),
        "nil input should return nil")
end

function suite:test_stripLink_emptyInput_returnsEmpty()
    self:assertEquals("", cargoUtils.stripLink(""),
        "empty string input should return an empty string unchanged")
end

function suite:test_stripLink_multipleLinks_returnsUnchanged()
    -- Like extractLinkTarget, stripLink only special-cases a single
    -- wikilink; text containing more than one link falls through to the
    -- "return unchanged" branch rather than guessing which link to prefer.
    self:assertEquals(
        "[[Vekoma]][[Intamin]]",
        cargoUtils.stripLink("[[Vekoma]][[Intamin]]"),
        "a string containing more than one wikilink should be returned unchanged"
    )
end

function suite:test_stripLink_linkWithTrailingText_substitutesDisplayInPlace()
    self:assertEquals(
        "Vekoma (formerly Intamin, per source)",
        cargoUtils.stripLink("[[Vekoma]] (formerly Intamin, per source)"),
        "a single link followed by trailing prose should have its markup replaced by its target, preserving the surrounding text"
    )
end

function suite:test_stripLink_pipedLinkWithTrailingText_substitutesDisplayInPlace()
    self:assertEquals(
        "Vekoma Rides, per source",
        cargoUtils.stripLink("[[Vekoma|Vekoma Rides]], per source"),
        "a single piped link followed by trailing prose should have its markup replaced by its display text, preserving the surrounding text"
    )
end

function suite:test_stripLink_linkWithLeadingText_substitutesDisplayInPlace()
    self:assertEquals(
        "formerly known as Alton Towers",
        cargoUtils.stripLink("formerly known as [[Alton Towers]]"),
        "a single link preceded by other text should have its markup replaced by its target, preserving the surrounding text"
    )
end

function suite:test_stripLink_twoLinksWithSurroundingText_returnsUnchanged()
    self:assertEquals(
        "[[Vekoma]] and [[Intamin]] both bid for this contract",
        cargoUtils.stripLink("[[Vekoma]] and [[Intamin]] both bid for this contract"),
        "text containing two links plus prose should be returned unchanged, not have one link arbitrarily substituted"
    )
end

-- ---------------------------------------------------------------------------
-- 8. findAllTitlesForPage — reverse redirect lookup (Cargo query mocked)
-- ---------------------------------------------------------------------------

function suite:test_findAllTitlesForPage_singleResult_returnsItself()
    -- A page with no redirects pointing at it: _pageNameOrRedirect still
    -- matches its own row, so exactly one title comes back.
    runWithMock(
        mockRedirectLookup("Alton Towers", { { PageTitle = "Alton Towers" } }),
        function()
            self:assertDeepEquals(
                { "Alton Towers" },
                cargoUtils.findAllTitlesForPage("Alton Towers"),
                "a page with no redirects should return itself as the only title"
            )
        end
    )
end

function suite:test_findAllTitlesForPage_withRedirects_returnsAllTitles()
    runWithMock(
        mockRedirectLookup("Alton Towers", {
            { PageTitle = "Alton Towers" },
            { PageTitle = "Alton Towers Resort" },
            { PageTitle = "Alton Towers Theme Park" },
        }),
        function()
            self:assertDeepEquals(
                { "Alton Towers", "Alton Towers Resort", "Alton Towers Theme Park" },
                cargoUtils.findAllTitlesForPage("Alton Towers"),
                "a page with redirects should return its own title plus every redirect"
            )
        end
    )
end

function suite:test_findAllTitlesForPage_noRowsFound_returnsInputAsOnlyElement()
    -- Page doesn't exist in _pageData at all (e.g. never indexed, or a
    -- typo) -- callers should still get back something safely iterable.
    runWithMock(
        mockRedirectLookup("nonexistent", {}),
        function()
            self:assertDeepEquals(
                { "Some Nonexistent Page" },
                cargoUtils.findAllTitlesForPage("Some Nonexistent Page"),
                "with no matching rows, the input should be returned as a one-element array"
            )
        end
    )
end

function suite:test_findAllTitlesForPage_queriesPageNamespaceZero()
    runWithMock(function(tableName, fields, args)
        self:assertStringContains("_pageNamespace = 0", args.where, true,
            "findAllTitlesForPage's Cargo query should filter to the main namespace")
        return {}
    end, function()
        cargoUtils.findAllTitlesForPage("Some Page")
    end)
end

-- ---------------------------------------------------------------------------
-- 9. buildWikilinkMatchClause — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_buildWikilinkMatchClause_singleTitle()
    self:assertEquals(
        '(COALESCE(Park,"") LIKE "%[[Alton Towers]]%" OR COALESCE(Park,"") LIKE "%[[Alton Towers|%")',
        cargoUtils.buildWikilinkMatchClause("Park", { "Alton Towers" }),
        "a single title should produce one OR'd pair of LIKE clauses, wrapped in parentheses"
    )
end

function suite:test_buildWikilinkMatchClause_multipleTitles()
    self:assertEquals(
        '(COALESCE(Park,"") LIKE "%[[Alton Towers]]%" OR COALESCE(Park,"") LIKE "%[[Alton Towers|%" OR COALESCE(Park,"") LIKE "%[[Alton Towers Resort]]%" OR COALESCE(Park,"") LIKE "%[[Alton Towers Resort|%")',
        cargoUtils.buildWikilinkMatchClause("Park", { "Alton Towers", "Alton Towers Resort" }),
        "multiple titles should each contribute a clause pair, OR'd together in order"
    )
end

function suite:test_buildWikilinkMatchClause_usesGivenColumn()
    self:assertStringContains("Operator", cargoUtils.buildWikilinkMatchClause("Operator", { "Merlin" }), true,
        "the supplied column name should be used in the generated clause")
end

function suite:test_buildWikilinkMatchClause_wrapsColumnInCoalesce()
    -- Without COALESCE, a genuinely NULL column value compared with LIKE
    -- resolves to SQL's NULL (the third value in three-valued logic), not
    -- a clean false. A WHERE clause treats NULL the same as false, so the
    -- common case is unaffected either way -- but if a future caller
    -- negates this clause with NOT(...), NOT (NULL) is itself NULL rather
    -- than true, silently excluding rows with no value in the column at
    -- all (rows that obviously shouldn't match any specific title, and
    -- so should pass a NOT filter). Wrapping in COALESCE(column, "")
    -- converts NULL to an empty string up front, so every comparison
    -- resolves to a definite true/false regardless of how the result is
    -- later combined.
    local result = cargoUtils.buildWikilinkMatchClause("Park", { "Alton Towers" })
    self:assertStringContains('COALESCE(Park,"")', result, true,
        "the column should be wrapped in COALESCE(column, \"\") for NULL-safety under later negation")
end

function suite:test_buildWikilinkMatchClause_doesNotProduceDoubledPercentSigns()
    -- Regression guard for a specific category of mistake: a format
    -- string using %%%% (four percent signs) where %% (two) was intended
    -- reduces to a literal "%%" in the output once passed through
    -- string.format, which MySQL interprets as two literal percent
    -- signs rather than a wildcard -- silently breaking every match.
    -- Every wildcard in the generated clause must be a single %.
    local result = cargoUtils.buildWikilinkMatchClause("Park", { "Alton Towers" })
    self:assertNotStringContains('%%', result, true,
        "the generated clause should never contain a doubled %% from a string.format mistake")
end

function suite:test_buildWikilinkMatchClause_escapesDoubleQuotes()
    local result = cargoUtils.buildWikilinkMatchClause("Park", { 'Towers "Resort" Park' })
    self:assertStringContains('\\"Resort\\"', result, true,
        "double quotes in a title should be backslash-escaped so they can't break out of the SQL string literal")
end

function suite:test_buildWikilinkMatchClause_escapesBackslashes()
    local result = cargoUtils.buildWikilinkMatchClause("Park", { 'Towers\\Resort' })
    self:assertStringContains('Towers\\\\Resort', result, true,
        "backslashes in a title should be escaped")
end

function suite:test_buildWikilinkMatchClause_emptyArray_returnsNil()
    self:assertEquals(nil, cargoUtils.buildWikilinkMatchClause("Park", {}),
        "an empty titles array should return nil so callers can skip adding a vacuous clause")
end

function suite:test_buildWikilinkMatchClause_nilTitles_returnsNil()
    self:assertEquals(nil, cargoUtils.buildWikilinkMatchClause("Park", nil),
        "nil titles should return nil")
end

function suite:test_buildWikilinkMatchClause_doesNotProduceUnterminatedPrefixMatch()
    -- Regression guard: the pattern this replaces (in
    -- ParkCounts.countAttractions) included an unterminated "LIKE
    -- '[[Title%'" clause that would also match longer titles sharing the
    -- same prefix (e.g. matching "Alton Towers Stunt Show" when searching
    -- for "Alton Towers"). Every clause this function generates must be
    -- properly terminated with either "]]" or "|".
    local result = cargoUtils.buildWikilinkMatchClause("Park", { "Alton Towers" })
    self:assertNotStringContains('[[Alton Towers%"', result, true,
        "no clause should be an unterminated prefix match with no closing ]] or |")
end

function suite:test_buildWikilinkMatchClause_escapesLiteralPercentInTitle()
    -- A page title containing a literal % must not have that % silently
    -- reinterpreted as a LIKE wildcard, which would make the clause match
    -- far more loosely than intended (e.g. "100% Wooden" matching any
    -- title containing "100", anything, then "Wooden").
    local result = cargoUtils.buildWikilinkMatchClause("Park", { "100% Wooden" })
    self:assertStringContains('100\\% Wooden', result, true,
        "a literal % in a title should be escaped so LIKE treats it literally, not as a wildcard")
end

function suite:test_buildWikilinkMatchClause_escapesLiteralUnderscoreInTitle()
    -- Same reasoning as the % case above: _ matches any single character
    -- in a LIKE pattern unless escaped.
    local result = cargoUtils.buildWikilinkMatchClause("Park", { "Go_Kart Track" })
    self:assertStringContains('Go\\_Kart Track', result, true,
        "a literal _ in a title should be escaped so LIKE treats it literally, not as a wildcard")
end

-- ---------------------------------------------------------------------------
-- 10. escapeSql — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_escapeSql_defaultsToDoubleQuote()
    self:assertEquals('Towers \\"Resort\\" Park', cargoUtils.escapeSql('Towers "Resort" Park'),
        "with no quoteChar argument, double quotes should be escaped (matching existing double-quoted call sites)")
end

function suite:test_escapeSql_singleQuoteMode()
    self:assertEquals("O\\'Brien", cargoUtils.escapeSql("O'Brien", "'"),
        "with quoteChar=\"'\", apostrophes should be escaped instead of double quotes")
end

function suite:test_escapeSql_singleQuoteMode_leavesDoubleQuotesAlone()
    self:assertEquals('Towers "Resort" Park', cargoUtils.escapeSql('Towers "Resort" Park', "'"),
        "in single-quote mode, double quotes are not the delimiter and should be left unescaped")
end

function suite:test_escapeSql_doubleQuoteMode_leavesApostrophesAlone()
    self:assertEquals("O'Brien", cargoUtils.escapeSql("O'Brien"),
        "in double-quote mode, apostrophes are not the delimiter and should be left unescaped")
end

function suite:test_escapeSql_escapesBackslashesInBothModes()
    self:assertEquals('Towers\\\\Resort', cargoUtils.escapeSql('Towers\\Resort'),
        "backslashes should be escaped regardless of quote mode")
    self:assertEquals('Towers\\\\Resort', cargoUtils.escapeSql('Towers\\Resort', "'"),
        "backslashes should be escaped regardless of quote mode")
end

function suite:test_escapeSql_plainStringUnchanged()
    self:assertEquals('Alton Towers', cargoUtils.escapeSql('Alton Towers'),
        "a string with no special characters should be returned unchanged")
end

-- ---------------------------------------------------------------------------
-- 10b. escapeSql — list field defusal
--
-- Cargo scans the raw WHERE string for the bare name of every list field in the
-- query's tables and does not skip string literals, so a title spelling one out
-- kills the whole query. escapeSql breaks the word with a backslash MySQL drops.
-- ---------------------------------------------------------------------------

function suite:test_escapeSql_defusesListFieldNameInATitle()
    self:assertEquals('Carousel (Needles Landmark Attr\\action)',
        cargoUtils.escapeSql('Carousel (Needles Landmark Attraction)'),
        "'Attraction' standing as a whole word in a title should be broken with a backslash")
end

function suite:test_escapeSql_defusalIsCaseSensitive()
    self:assertEquals('Zzz attraction test', cargoUtils.escapeSql('Zzz attraction test'),
        "Cargo's scan is case-sensitive, so a lowercase spelling needs no defusal")
end

function suite:test_escapeSql_leavesLongerWordsAlone()
    self:assertEquals('Zzz Attractions Test', cargoUtils.escapeSql('Zzz Attractions Test'),
        "Cargo's scan wants a non-word character after the name, so 'Attractions' is already safe")
end

function suite:test_escapeSql_defusesAListNameFromAnotherTable()
    -- One table's literal collides with any other table's list fields, so the
    -- defusal is not limited to the table being queried.
    self:assertEquals('Large attraction (Sega Pr\\oduct)',
        cargoUtils.escapeSql('Large attraction (Sega Product)'),
        "'Product' (Water_Slides) should be defused even in a literal built for another table")
end

function suite:test_escapeSql_defusesADerivedListName()
    self:assertEquals('A Pr\\oduct_Variant B', cargoUtils.escapeSql('A Product_Variant B'),
        "'Product_Variant' is a field name in its own right and must be defused as a whole word")
end

function suite:test_escapeSql_defusalNeverPrecedesAMysqlEscapeCharacter()
    -- \c is dropped by MySQL; \n, \t, \0 and friends are not, and would
    -- silently change the value being compared.
    local names = { 'Attraction', 'Type', 'Product', 'Product_Variant', 'Class',
                    'Track_Material', 'Support_Material', 'Lift_Launch', 'Restraints',
                    'Containment', 'Slide_Material', 'Riders_Tube', 'Element' }
    for _, name in ipairs(names) do
        local escaped = cargoUtils.escapeSql(name)
        local following = escaped:match('\\(.)')
        self:assertFalse(following == nil,
            name .. " should be defused")
        self:assertFalse(("0'\"bnrtZN\\%_"):find(following, 1, true) ~= nil,
            name .. " is defused in front of a MySQL escape character, which would change its value")
    end
end

function suite:test_escapeLikePattern_defusesToo()
    self:assertEquals('Go\\_Kart Attr\\action', cargoUtils.escapeLikePattern('Go_Kart Attraction'),
        "escapeLikePattern builds on escapeSql, so wildcard escaping and defusal both apply")
end

function suite:test_quoteList_defusesToo()
    self:assertEquals("'Needles Landmark Attr\\action','Alton Towers'",
        cargoUtils.quoteList({ 'Needles Landmark Attraction', 'Alton Towers' }),
        "an IN-list of titles goes into the same WHERE string and needs the same defusal")
end

-- ---------------------------------------------------------------------------
-- 11. escapeLikePattern — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_escapeLikePattern_escapesPercent()
    self:assertEquals('100\\% Wooden', cargoUtils.escapeLikePattern('100% Wooden'),
        "a literal % should be escaped to \\% so LIKE treats it as a literal character")
end

function suite:test_escapeLikePattern_escapesUnderscore()
    self:assertEquals('Go\\_Kart Track', cargoUtils.escapeLikePattern('Go_Kart Track'),
        "a literal _ should be escaped to \\_ so LIKE treats it as a literal character")
end

function suite:test_escapeLikePattern_escapesBothInOneValue()
    self:assertEquals("O'Brien\\_Park\\%", cargoUtils.escapeLikePattern("O'Brien_Park%"),
        "a value with both % and _ should have both escaped")
end

function suite:test_escapeLikePattern_alsoAppliesQuoteEscaping()
    -- escapeLikePattern builds on escapeSql, so quote/backslash escaping
    -- still applies in addition to the wildcard escaping.
    self:assertEquals('Vekoma\\"Rides', cargoUtils.escapeLikePattern('Vekoma"Rides'),
        "double-quote escaping (from escapeSql) should still apply")
end

function suite:test_escapeLikePattern_singleQuoteMode()
    self:assertEquals("O\\'Brien\\_Park", cargoUtils.escapeLikePattern("O'Brien_Park", "'"),
        "in single-quote mode, both the apostrophe and the underscore should be escaped")
end

function suite:test_escapeLikePattern_plainStringUnchanged()
    self:assertEquals('Alton Towers', cargoUtils.escapeLikePattern('Alton Towers'),
        "a string with no special characters should be returned unchanged")
end

-- ---------------------------------------------------------------------------
-- 12. buildValueMatchClause — pure string logic, no mocking required
-- ---------------------------------------------------------------------------

function suite:test_buildValueMatchClause_basicOutput()
    -- Verify the exact shape of the three-way OR clause for a simple value.
    self:assertEquals(
        '(Status = "defunct" OR Status LIKE "[[defunct]]" OR Status LIKE "[[defunct|%")',
        cargoUtils.buildValueMatchClause('Status', 'defunct'),
        "should produce equality, bare-wikilink, and piped-wikilink clauses OR'd together"
    )
end

function suite:test_buildValueMatchClause_usesSuppliedColumn()
    local result = cargoUtils.buildValueMatchClause('MyColumn', 'somevalue')
    self:assertStringContains('MyColumn', result, true,
        "the supplied column name should appear in all three clauses")
end

function suite:test_buildValueMatchClause_wrapsInParentheses()
    local result = cargoUtils.buildValueMatchClause('Status', 'operating')
    self:assertEquals('(', result:sub(1, 1),
        "result should open with '('")
    self:assertEquals(')', result:sub(-1),
        "result should close with ')'")
end

function suite:test_buildValueMatchClause_doesNotWrapColumnInLower()
    -- The wiki uses utf8mb4_unicode_ci collation, which makes = and LIKE
    -- case-insensitive, so LOWER() on the column is unnecessary.
    local result = cargoUtils.buildValueMatchClause('Status', 'defunct')
    self:assertNotStringContains('LOWER(', result, true,
        "LOWER() should not be applied to the column since utf8mb4_unicode_ci is already case-insensitive")
end

function suite:test_buildValueMatchClause_percentEscapedInLikeClausesOnly()
    -- % is a LIKE wildcard so must be escaped to \% in the two LIKE clauses.
    -- In the equality clause it's just a literal character in a SQL string
    -- literal, so it stays as %.
    local result = cargoUtils.buildValueMatchClause('Status', '100% confirmed')
    self:assertStringContains('Status = "100% confirmed"', result, true,
        "equality clause: % is a plain character in a SQL string literal, no escaping needed")
    self:assertStringContains('LIKE "[[100\\% confirmed]]"', result, true,
        "bare-wikilink LIKE clause: % must be escaped to \\% so it matches literally")
    self:assertStringContains('LIKE "[[100\\% confirmed|%"', result, true,
        "piped-wikilink LIKE clause: value % is escaped, trailing wildcard % is not")
end

function suite:test_buildValueMatchClause_escapesLiteralUnderscoreInLikeClauseOnly()
    -- _ must be escaped in the LIKE clause but left alone in the equality
    -- and bare-wikilink clauses, matching the same logic as % above.
    local result = cargoUtils.buildValueMatchClause('Status', 'foo_bar')
    self:assertStringContains('Status = "foo_bar"', result, true,
        "equality clause should leave _ unescaped (no pattern-matching here)")
    self:assertStringContains('foo\\_bar', result, true,
        "LIKE clause should escape _ so it matches the literal character, not any single character")
end

function suite:test_buildValueMatchClause_escapesDoubleQuotes()
    local result = cargoUtils.buildValueMatchClause('Status', 'foo"bar')
    self:assertStringContains('\\"', result, true,
        "a double quote in the value should be backslash-escaped so it can't break the SQL string delimiter")
end

function suite:test_buildValueMatchClause_doesNotProduceDoubledPercentSigns()
    -- Regression guard: a string.format mistake that produces %% in the
    -- output would make MySQL treat it as two literal % characters rather
    -- than a single wildcard, silently breaking the LIKE match.
    local result = cargoUtils.buildValueMatchClause('Status', 'defunct')
    self:assertNotStringContains('%%', result, true,
        "the generated clause should never contain %% from a string.format escaping mistake")
end

-- ---------------------------------------------------------------------------
-- splitList -- decomposing a Cargo list-field value
-- ---------------------------------------------------------------------------

function suite:test_splitList_usesConfiguredDelimiter()
    local result = cargoUtils.splitList('Chain lift#Vertical loop#Helix (element)', '#')
    self:assertEquals(3, #result)
    self:assertEquals('Chain lift', result[1])
    self:assertEquals('Helix (element)', result[3],
        'a parenthetical disambiguator is part of the value, not a separator')
end

function suite:test_splitList_defaultsToCommaAndTrims()
    local result = cargoUtils.splitList('A, B ,C')
    self:assertEquals(3, #result)
    self:assertEquals('B', result[2], 'surrounding whitespace should be trimmed')
end

function suite:test_splitList_handlesEmptyInput()
    self:assertEquals(0, #cargoUtils.splitList(nil, '#'))
    self:assertEquals(0, #cargoUtils.splitList('', '#'))
end

-- ---------------------------------------------------------------------------
-- quoteList -- IN (...) lists of trusted values
-- ---------------------------------------------------------------------------

function suite:test_quoteList_keepsSemicolon()
    -- Disambiguated page titles carry a semicolon; quoteList must NOT sanitise
    -- it away, or the literal would no longer equal the real _pageTitle and the
    -- page would silently vanish from an IN-list gather.
    self:assertEquals("'Wild Kitty (Frontier City; opened 2013)'",
        cargoUtils.quoteList({ 'Wild Kitty (Frontier City; opened 2013)' }),
        'a semicolon in a trusted value must survive into the literal')
end

function suite:test_quoteList_escapesApostropheAndJoins()
    self:assertEquals("'Greezed Lightnin\\'','Balder'",
        cargoUtils.quoteList({ "Greezed Lightnin'", 'Balder' }),
        'apostrophes are backslash-escaped and values are comma-joined')
end

function suite:test_quoteList_emptyListIsEmptyString()
    self:assertEquals('', cargoUtils.quoteList({}))
end

return suite
