/**
 * patrol-checks.js — Gadget:PatrolCore
 *
 * The common slips worth fixing on the way past, each with its fix:
 *
 *   dates  "21st of September" → "21 September". The Manual of Style also
 *          wants "September 21, 2024" for American rides and "21 September 2024"
 *          everywhere else, so the country decides the order. Citations and
 *          URLs are left alone: a source's own title is quoted as it is.
 *          "≥2001" and "≤2013" are spelled out: "2001 or later", "2013 or earlier".
 *   units  "2 meters" or "80 km/h" in the body → "{{metres|2}}", "{{km/h|80}}",
 *          so the reader's unit switch reaches it. Wrapped in the unit it was written in: converting
 *          would round a figure the source gave. A unit that disagrees with
 *          the article's system (|units=, else the country) is noted against
 *          the Manual of Style.
 *   bold   '''bold''' after the lead paragraph. The Manual of Style bolds the
 *          subject in the first sentence and nothing after it. Tables are left
 *          alone.
 *   refs   <ref> used but no References section: the heading, the tag, or both.
 *   the rest (otherItems): standard heading names, heading levels (start at
 *          2, step down one at a time; References and External links always
 *          2), References before External
 *          links, an RCDB citation gets {{RCDB}} under External links. Flagged
 *          only: trivia and popular-culture sections, a wiki cited as a
 *          source, "would be", italics after the lead, and a new page titled
 *          in capitals or with GmbH/Ltd.
 *   slot   the date in |opening= on a ride that has opened, or in |opened= on
 *          one still under construction or planned: moved to the other field.
 *
 * Pure text in, text out; patrol-run.vue shows them and patrol-api.js saves.
 */
'use strict';

const core = require( './patrol-core.js' );

const MONTHS = [ 'January', 'February', 'March', 'April', 'May', 'June', 'July',
	'August', 'September', 'October', 'November', 'December' ];
const M = '(' + MONTHS.join( '|' ) + ')';

// Capitalised months only, so "may" the verb never matches.
const DAY_FIRST = new RegExp( '(\\b[Tt]he )?\\b(\\d{1,2})(st|nd|rd|th)?( of)? ' + M + '\\b(,? (\\d{4})\\b)?', 'g' );
const MONTH_FIRST = new RegExp( '\\b' + M + ' (the )?(\\d{1,2})(st|nd|rd|th)?(?![\\d:])\\b(,? (\\d{4})\\b)?', 'g' );

// "≥2001" → "2001 or later", "≤ 21 June 2013" → "21 June 2013 or earlier".
const BOUND = new RegExp( '([≤≥])\\s?((?:\\d{1,2}(?:st|nd|rd|th)? )?(?:' + M + ' )?(?:\\d{1,2}(?:st|nd|rd|th)?, )?(1[89]|20)\\d\\ds?)(?![\\d])', 'g' );

const US = /^(the )?(usa|us|u\.s\.a?\.?|united states( of america)?)$/i;

function isUS( text ) {
	const box = core.readInfobox( text );
	const raw = box ? String( box.params.country || '' ) : '';
	const name = raw.replace( /\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/g, '$1' ).trim();
	return US.test( name );
}

// The infobox's |units= says which system the article is in; the country
// decides when it's blank, as it does for dates.
function isImperial( text ) {
	const box = core.readInfobox( text );
	const units = box ? String( box.params.units || '' ).replace( /<!--[\s\S]*?-->/g, '' ).trim().toLowerCase() : '';
	return units ? units === 'imperial' : isUS( text );
}

// Same length as the input, with the spans no check may touch blanked out.
function mask( text ) {
	const blank = function ( s ) { return s.replace( /[^\n]/g, ' ' ); };
	return text
		.replace( /<!--[\s\S]*?(?:-->|$)/g, blank )
		.replace( /<(nowiki|pre|syntaxhighlight|code)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, blank )
		.replace( /<ref\b[^>/]*\/>/gi, blank )
		.replace( /<ref\b[^>]*>[\s\S]*?<\/ref\s*>/gi, blank )
		.replace( /<gallery\b[^>]*>[\s\S]*?<\/gallery\s*>/gi, blank )
		.replace( /\{\{\s*[Cc]ite[^{}]*\}\}/g, blank )
		.replace( /\bhttps?:\/\/[^\s|\]}<]+/g, blank )
		// Link targets and file names: changing them breaks the link.
		.replace( /\[\[[^\]|\n]*/g, blank )
		.replace( /[^|=\n]*\.(?:jpe?g|png|gif|svg|webp|tiff?)\b/gi, blank );
}

function formatDate( day, month, year, us ) {
	if ( us ) {
		return month + ' ' + day + ( year ? ', ' + year : '' );
	}
	return day + ' ' + month + ( year ? ' ' + year : '' );
}

// "6th of October City" is a place. A day and month with no year, then a
// capitalised word, is taken as a name: "On 2nd June Merlin said" is missed
// too, which costs less than renaming a city.
function nameFollows( text, end ) {
	const next = text.charAt( end + 1 );
	return /[ \u00a0-]/.test( text.charAt( end ) ) && next !== next.toLowerCase();
}

// Every date that should be written differently: { at, found, fixed }.
function dateHits( text, us ) {
	const m = mask( text );
	const hits = [];
	const isName = function ( hit, year ) {
		return !year && nameFollows( text, hit.index + hit[ 0 ].length );
	};
	let r;
	DAY_FIRST.lastIndex = 0;
	while ( ( r = DAY_FIRST.exec( m ) ) ) {
		const day = +r[ 2 ];
		const year = r[ 7 ] || '';
		// Ordinal, "of" or "the" are always wrong; a plain "21 September 2024"
		// only for an American ride.
		const wrong = r[ 1 ] || r[ 3 ] || r[ 4 ] || ( us && year );
		if ( day >= 1 && day <= 31 && wrong && !isName( r, year ) ) {
			hits.push( { at: r.index, found: text.substr( r.index, r[ 0 ].length ), fixed: formatDate( day, r[ 5 ], year, us ) } );
		}
	}
	MONTH_FIRST.lastIndex = 0;
	while ( ( r = MONTH_FIRST.exec( m ) ) ) {
		const day = +r[ 3 ];
		const year = r[ 6 ] || '';
		const wrong = r[ 2 ] || r[ 4 ] || ( !us && year );
		// "May 2024" never reaches here; "in May 5 rides opened" has no year or
		// ordinal, so it isn't a date we can be sure of.
		if ( day >= 1 && day <= 31 && wrong && !isName( r, year ) ) {
			hits.push( { at: r.index, found: text.substr( r.index, r[ 0 ].length ), fixed: formatDate( day, r[ 1 ], year, us ) } );
		}
	}
	BOUND.lastIndex = 0;
	while ( ( r = BOUND.exec( m ) ) ) {
		hits.push( { at: r.index, found: text.substr( r.index, r[ 0 ].length ), fixed: r[ 2 ] + ( r[ 1 ] === '≤' ? ' or earlier' : ' or later' ) } );
	}
	let end = -1;
	return hits.filter( function ( h ) { return h.found !== h.fixed; } )
		.sort( function ( a, b ) { return a.at - b.at || b.found.length - a.found.length; } )
		.filter( function ( h ) {
			if ( h.at < end ) {
				return false;
			}
			end = h.at + h.found.length;
			return true;
		} );
}

// Every {{…}} blanked, nested ones included: a length already in a template
// is that template's business.
function maskTemplates( text ) {
	let out = '';
	let depth = 0;
	for ( let i = 0; i < text.length; i++ ) {
		if ( text[ i ] === '{' && text[ i + 1 ] === '{' ) {
			depth++;
			out += '  ';
			i++;
		} else if ( depth && text[ i ] === '}' && text[ i + 1 ] === '}' ) {
			depth--;
			out += '  ';
			i++;
		} else {
			out += depth && text[ i ] !== '\n' ? ' ' : text[ i ];
		}
	}
	return out;
}

// "30 metres", "1,200 ft", "a 15-foot drop", "2m", "80 km/h", "48-inch".
// Bare "m" only straight after the number or one space, and never before
// "/s", "ph" or a letter. "in" is never a unit: it's a word far more often.
const LENGTH = /(\d{1,3}(?:,\d{3})+|\d+)(\.\d+)?( |&nbsp;|\u00a0|-)?(metres|meters|metre|meter|feet|foot|ft|km\/h|kmh|kph|mph|cm|inches|inch|m)(?![A-Za-z0-9\/²³])/g;
// unit → [ template, template for one or adjectival use, metric? ].
// Only {{feet}}, {{foot}} and {{metre}} run their number through formatnum.
const UNITS = {
	metres: [ 'metres', 'metre', true ], meters: [ 'metres', 'metre', true ], m: [ 'metres', 'metre', true ],
	metre: [ 'metre', 'metre', true ], meter: [ 'metre', 'metre', true ],
	feet: [ 'feet', 'foot', false ], ft: [ 'feet', 'foot', false ], foot: [ 'foot', 'foot', false ],
	'km/h': [ 'km/h', 'km/h', true ], kmh: [ 'km/h', 'km/h', true ], kph: [ 'km/h', 'km/h', true ],
	mph: [ 'mph', 'mph', false ],
	cm: [ 'cm', 'cm', true ],
	inches: [ 'inches', 'inches', false ], inch: [ 'inches', 'inches', false ]
};
const FORMATNUM = { feet: true, foot: true, metre: true };

function lengthHits( text, imperial ) {
	const m = maskTemplates( mask( text ) );
	const hits = [];
	let r;
	LENGTH.lastIndex = 0;
	while ( ( r = LENGTH.exec( m ) ) ) {
		const before = m.slice( Math.max( 0, r.index - 4 ), r.index );
		// "£5m", "A320m", "10–15 metres", "2 × 3 m": money, names, ranges and
		// dimensions, where wrapping one number would say something else.
		if ( /[\w£$€¥.,]$/.test( before ) || /\d\s?[-–—x×]\s?$/.test( before ) ) {
			continue;
		}
		const unit = r[ 4 ];
		const value = r[ 1 ] + ( r[ 2 ] || '' );
		// "a 342m Suspended Family Coaster": glued to a name, it's a model, not a length.
		if ( !r[ 3 ] && /^\s+(\[\[|[A-Z])/.test( text.slice( r.index + r[ 0 ].length ) ) ) {
			continue;
		}
		// "1 inch" has no template that reads right; "a 3-m drop" is too rare to trust.
		if ( unit === 'm' && r[ 3 ] === '-' || unit === 'inch' && r[ 3 ] !== '-' ) {
			continue;
		}
		const u = UNITS[ unit ];
		const metric = u[ 2 ];
		// Adjectival ("a 15-foot drop") and one of anything take the singular.
		const tpl = r[ 3 ] === '-' || +value.replace( /,/g, '' ) === 1 ? u[ 1 ] : u[ 0 ];
		const n = FORMATNUM[ tpl ] ? value.replace( /,/g, '' ) : value;
		hits.push( {
			at: r.index,
			found: text.substr( r.index, r[ 0 ].length ),
			fixed: '{{' + tpl + '|' + n + '}}',
			mismatch: metric === !!imperial
		} );
	}
	return hits;
}

// Where the lead paragraph ends: the first run of prose lines, once the
// infobox and hatnotes (blanked by maskTemplates) are behind it.
function leadEnd( m ) {
	const lines = m.split( '\n' );
	let pos = 0;
	let started = false;
	for ( let i = 0; i < lines.length; i++ ) {
		const t = lines[ i ].trim();
		const prose = t && !/^(=|\{\||\||!|\[\[\s*(File|Image|Category):)/i.test( t );
		if ( started && !prose ) {
			return pos;
		}
		started = started || prose;
		pos += lines[ i ].length + 1;
	}
	return m.length;
}

// '''x''' → x, and '''''x''''' → ''x'' (the italics stay), one line at a time
// as MediaWiki reads them. A line that doesn't balance is left for a person.
const BOLD = /('''''|''')(?!')([^'\n]+?)\1(?!')/g;

function boldHits( text ) {
	// A page with no infobox is a glossary page (Station, Dive loop), where
	// bold marks the term each paragraph defines.
	if ( !core.readInfobox( text ) ) {
		return [];
	}
	const m = maskTemplates( mask( text ) );
	const from = leadEnd( m );
	const hits = [];
	let r;
	BOLD.lastIndex = from;
	while ( ( r = BOLD.exec( m ) ) ) {
		const lineStart = m.lastIndexOf( '\n', r.index ) + 1;
		// Table rows and cells, and headings, which are bold already.
		if ( /^\s*(\{\||\||!|=)/.test( m.slice( lineStart, r.index + 1 ) ) ) {
			continue;
		}
		const found = text.substr( r.index, r[ 0 ].length );
		const inner = text.substr( r.index + r[ 1 ].length, r[ 2 ].length );
		hits.push( { at: r.index, found: found, fixed: r[ 1 ].length === 5 ? "''" + inner + "''" : inner } );
	}
	return hits;
}

// ── sections ──────────────────────────────────────────────────────────────

// The Manual of Style's standard headings, in the case it writes them.
const STANDARD = [ 'History', 'Etymology', 'Design', 'Layout', 'Incident', 'Incidents', 'Images', 'See also',
	'References', 'External links', 'Operating', 'Defunct', 'Coasters', 'Attractions', 'Water slides' ];
[ 'Operating', 'Standing but not operating', 'Defunct' ].forEach( function ( a ) {
	[ 'coasters', 'rides', 'water slides' ].forEach( function ( b ) { STANDARD.push( a + ' ' + b ); } );
} );
const STANDARD_BY_KEY = {};
STANDARD.forEach( function ( h ) { STANDARD_BY_KEY[ h.toLowerCase() ] = h; } );
// Other spellings of a standard heading.
STANDARD_BY_KEY[ 'external link' ] = 'External links';
STANDARD_BY_KEY.reference = 'References';
STANDARD_BY_KEY.refs = 'References';

const HEADING = /^(=+)[ \t]*(.*?)[ \t]*\1[ \t]*$/gm;

// Every heading: { at, end, level, name, line, inner }; inner is where the
// closing ='s end, before trailing space or a comment.
function headings( text ) {
	const m = text.replace( /<!--[\s\S]*?(?:-->|$)/g, function ( c ) { return c.replace( /[^\n]/g, ' ' ); } );
	const out = [];
	let r;
	HEADING.lastIndex = 0;
	while ( ( r = HEADING.exec( m ) ) ) {
		out.push( { at: r.index, end: r.index + r[ 0 ].length, level: r[ 1 ].length, name: r[ 2 ], line: text.substr( r.index, r[ 0 ].length ),
			inner: r[ 0 ].replace( /[ \t]*$/, '' ).length } );
	}
	return out;
}

// References and External links close the article: never a subsection.
function isClosing( name ) {
	const want = STANDARD_BY_KEY[ name.toLowerCase() ];
	return want === 'References' || want === 'External links';
}

// A heading whose name is a standard one written another way.
function headingHits( text ) {
	return headings( text ).filter( function ( h ) {
		const want = STANDARD_BY_KEY[ h.name.toLowerCase() ];
		return ( h.level === 2 || isClosing( h.name ) ) && want && want !== h.name;
	} ).map( function ( h ) {
		const want = STANDARD_BY_KEY[ h.name.toLowerCase() ];
		return { at: h.at, found: h.line, fixed: h.line.replace( h.name, want ), name: h.name, want: want };
	} );
}

function fixHeadings( text ) {
	const hits = headingHits( text );
	let out = text;
	for ( let i = hits.length - 1; i >= 0; i-- ) {
		out = out.slice( 0, hits[ i ].at ) + hits[ i ].fixed + out.slice( hits[ i ].at + hits[ i ].found.length );
	}
	return out;
}

/**
 * Headings at the wrong level: { at, found, fixed, name, from, to }.
 * The outline starts at level 2 and steps down one level at a time, keeping
 * the page's own nesting ("===A=== ====B====" → 2, 3); References and External
 * links are always level 2, and close whatever was open above them.
 */
function levelHits( text ) {
	const open = []; // { level, to } of the headings still open, outermost first
	const hits = [];
	headings( text ).forEach( function ( h ) {
		const closing = isClosing( h.name );
		while ( open.length && ( closing || open[ open.length - 1 ].level >= h.level ) ) {
			open.pop();
		}
		const to = Math.min( open.length ? open[ open.length - 1 ].to + 1 : 2, 6 );
		open.push( { level: h.level, to: to } );
		if ( to !== h.level ) {
			const eq = '='.repeat( to );
			hits.push( { at: h.at, found: h.line, name: h.name, from: h.level, to: to,
				fixed: eq + h.line.slice( h.level, h.inner - h.level ) + eq + h.line.slice( h.inner ) } );
		}
	} );
	return hits;
}

function fixLevels( text ) {
	const hits = levelHits( text );
	let out = text;
	for ( let i = hits.length - 1; i >= 0; i-- ) {
		out = out.slice( 0, hits[ i ].at ) + hits[ i ].fixed + out.slice( hits[ i ].at + hits[ i ].found.length );
	}
	return out;
}

// { refs, ext } level-2 sections, each { start, end } up to the next level-2
// heading; the page's closing navplates and categories belong to no section.
function sectionSpans( text ) {
	const hs = headings( text ).filter( function ( h ) { return h.level === 2; } );
	const lines = text.split( '\n' );
	let tail = lines.length;
	while ( tail > 0 && TAIL_LINE.test( lines[ tail - 1 ] ) && !/^==/.test( lines[ tail - 1 ] ) ) {
		tail--;
	}
	const tailAt = lines.slice( 0, tail ).join( '\n' ).length;
	const span = function ( re ) {
		const i = hs.findIndex( function ( h ) { return re.test( h.name ); } );
		if ( i === -1 ) {
			return null;
		}
		const next = hs[ i + 1 ] ? hs[ i + 1 ].at : Math.max( tailAt, hs[ i ].end );
		return { start: hs[ i ].at, end: next };
	};
	return { refs: span( /^references$/i ), ext: span( /^external links?$/i ) };
}

function orderIssue( text ) {
	const s = sectionSpans( text );
	return !!( s.refs && s.ext && s.ext.start < s.refs.start );
}

// References moved up to sit just before External links.
function fixOrder( text ) {
	if ( !orderIssue( text ) ) {
		return text;
	}
	const s = sectionSpans( text );
	const block = text.slice( s.refs.start, s.refs.end ).replace( /\s+$/, '' );
	const head = text.slice( 0, s.refs.start );
	const rest = text.slice( s.refs.end ).replace( /^\s+/, '' );
	// What stood between the section before and References now stands before the rest.
	const without = head.replace( /\s+$/, '' ) + ( rest ? /\s*$/.exec( head )[ 0 ] + rest : '\n' );
	const gap = /\n\n$/.test( text.slice( 0, s.ext.start ) ) ? '\n\n' : '\n';
	return without.slice( 0, s.ext.start ) + block + gap + without.slice( s.ext.start );
}

// Sections the Manual of Style has no place for.
function offTopicSections( text ) {
	return headings( text ).filter( function ( h ) {
		return /^(trivia|(fun |other )?facts?|(in )?popular culture)$/i.test( h.name.trim() );
	} ).map( function ( h ) { return h.name.trim(); } );
}

// ── citations ─────────────────────────────────────────────────────────────

const WIKI_HOST = /(^|\.)(wikipedia\.org|fandom\.com|wikia\.(com|org)|wikiwand\.com|miraheze\.org|coasterpedia\.net)$/i;

function refBodies( text ) {
	return ( text.replace( /<!--[\s\S]*?(?:-->|$)/g, '' ).match( /<ref\b[^>/]*>[\s\S]*?<\/ref\s*>/gi ) || [] );
}

function hostOfUrl( u ) {
	return ( ( /^https?:\/\/([^/?#:]+)/i.exec( u ) || [] )[ 1 ] || '' ).toLowerCase().replace( /^www\./, '' );
}

// Hosts of wikis cited as sources, one entry per citation.
function wikiCites( text ) {
	const out = [];
	refBodies( text ).forEach( function ( ref ) {
		const hosts = links( ref ).map( hostOfUrl ).filter( function ( h ) { return WIKI_HOST.test( h ); } );
		if ( hosts.length ) {
			out.push( hosts[ 0 ] );
		} else if ( /\[\[\s*(w|wikipedia)\s*:/i.test( ref ) ) {
			out.push( 'wikipedia.org' );
		}
	} );
	return out;
}

// RCDB pages cited as sources.
function rcdbCites( text ) {
	const out = [];
	refBodies( text ).forEach( function ( ref ) {
		links( ref ).forEach( function ( u ) {
			if ( /(^|\.)rcdb\.com$/.test( hostOfUrl( u ) ) ) {
				out.push( u );
			}
		} );
	} );
	return out;
}

function hasRcdbLink( text ) {
	return /\{\{\s*[Rr]CDB\s*[|}]/.test( text );
}

// The {{RCDB}} line to add: only for one ride page, and only when the
// article doesn't link RCDB already. The citation itself stays: taking it out
// leaves the sentence unsourced, and that's for the patroller to decide.
function rcdbAddition( text ) {
	const pages = rcdbCites( text ).filter( function ( u ) { return /rcdb\.com\/\d+\.htm$/i.test( u ); } )
		.map( function ( u ) { return u.replace( /^http:/, 'https:' ).replace( '//www.', '//' ); } )
		.filter( function ( u, i, a ) { return a.indexOf( u ) === i; } );
	return pages.length === 1 && !hasRcdbLink( text ) ? '{{RCDB|link=' + pages[ 0 ] + '}}' : '';
}

function fixRcdb( text ) {
	const line = rcdbAddition( text );
	if ( !line ) {
		return text;
	}
	const ext = /^==[ \t]*External links?[ \t]*==[ \t]*$/mi.exec( text );
	if ( ext ) {
		const at = ext.index + ext[ 0 ].length;
		return text.slice( 0, at ) + '\n' + line + text.slice( at );
	}
	const block = '==External links==\n' + line;
	const at = insertAt( text );
	if ( at === -1 ) {
		return text.replace( /\s*$/, '' ) + '\n\n' + block + '\n';
	}
	const gap = /\n\n$/.test( text.slice( 0, at ) ) ? '\n\n' : '\n';
	return text.slice( 0, at ) + block + gap + text.slice( at );
}

// ── wording ───────────────────────────────────────────────────────────────

// Prose only: no templates, citations, tables or headings.
function prose( text ) {
	return maskTemplates( mask( text ) ).split( '\n' ).map( function ( l ) {
		return /^\s*(\{\||\||!|=)/.test( l ) ? '' : l;
	} ).join( '\n' );
}

function wouldBe( text ) {
	return ( prose( text ).match( /\bwould be\b/gi ) || [] ).length;
}

// ''x'' after the lead paragraph, not part of bold. Words, one per use.
function italicsAfterLead( text ) {
	const m = prose( text );
	const tail = m.slice( leadEnd( m ) ).replace( /'''''|'''/g, '   ' );
	// A single apostrophe inside is part of the words ("Peter Pan's Flight").
	return ( tail.match( /''(?!')((?:[^'\n]|'(?!'))+?)''(?!')/g ) || [] ).map( function ( i ) {
		return i.slice( 2, -2 ).replace( /[[\]]/g, '' ).replace( /\s+/g, ' ' ).trim();
	} ).filter( Boolean );
}

// ── new page titles ───────────────────────────────────────────────────────

const COMPANY_SUFFIX = /(,?\s+(GmbH|AG|Co\.?,? ?Ltd\.?|Ltd\.?|Limited|Inc\.?|LLC|S\.?p\.?A\.?|B\.V\.|BV|S\.A\.|S\.r\.l\.|Srl|Pty\.? Ltd\.?|Co\.))$/;

// What the naming convention says about a new page's title: [ string ].
function titleIssues( title ) {
	const name = String( title || '' ).replace( /\s*\([^)]*\)\s*$/, '' );
	const letters = name.replace( /[^A-Za-zÀ-ÖØ-öø-ÿ]/g, '' );
	const out = [];
	if ( letters.length >= 4 && letters === letters.toUpperCase() && letters !== letters.toLowerCase() ) {
		out.push( '“' + name + '” is in capitals. Unless it\'s an acronym, the title is written normally, and the styling goes in the first sentence ("stylised as …").' );
	}
	const suffix = COMPANY_SUFFIX.exec( name );
	if ( suffix ) {
		out.push( '“' + name + '” ends in “' + suffix[ 2 ] + '”. Titles leave out GmbH, Co., Ltd and similar.' );
	}
	return out;
}

function countBy( hits ) {
	const out = {};
	hits.forEach( function ( h ) { out[ h.found ] = ( out[ h.found ] || 0 ) + 1; } );
	return out;
}

// { refs, tag, heading } or null when the page cites nothing.
function refState( text ) {
	const m = text.replace( /<!--[\s\S]*?(?:-->|$)/g, '' ).replace( /<nowiki>[\s\S]*?<\/nowiki>/gi, '' );
	const refs = ( m.match( /<ref[\s>/]/gi ) || [] ).length;
	if ( !refs ) {
		return null;
	}
	return {
		refs: refs,
		tag: /<references\b|\{\{\s*[Rr]eflist\b/.test( m ),
		heading: /^==\s*(References|Notes|Footnotes|Sources)\s*==\s*$/mi.test( m )
	};
}

function refIssue( text ) {
	const s = refState( text );
	if ( !s || ( s.tag && s.heading ) ) {
		return null;
	}
	return { refs: s.refs, missing: !s.tag && !s.heading ? 'both' : !s.tag ? 'tag' : 'heading' };
}

// |opening= is the plan and |opened= the fact, so which one is filled has to
// agree with the status. The infobox hides the dates row when both are set.
const HAS_OPENED = [ 'operating', 'under refurbishment', 'standing but not operating', 'defunct' ];
const NOT_YET = [ 'under construction', 'planned' ];

function plain( v ) {
	return String( v || '' ).replace( /\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/g, '$1' ).trim();
}

/**
 * The date in the wrong slot for the status, or null.
 *   { status, from, to, value, drop, stale }
 * from → to is the move. With drop the target is already filled, so `from`
 * is only cleared. stale: the year contradicts the status too ("opened 2019"
 * while under construction), so the status is as likely wrong as the field
 * and there is no fix to offer.
 */
function slotIssue( text, year ) {
	const box = core.readInfobox( text );
	if ( !box ) {
		return null;
	}
	const p = box.params;
	const status = plain( p.status ).toLowerCase();
	let from, to;
	if ( HAS_OPENED.indexOf( status ) !== -1 && p.opening ) {
		from = 'opening'; to = 'opened';
	} else if ( NOT_YET.indexOf( status ) !== -1 && p.opened && !p.closed ) {
		from = 'opened'; to = 'opening';
	} else {
		return null;
	}
	const y = +( /\b(\d{4})\b/.exec( p[ from ] ) || [] )[ 1 ];
	return {
		status: status, from: from, to: to, value: p[ from ], drop: !!p[ to ],
		stale: !y || ( from === 'opening' ? y > year : y < year )
	};
}

function fixSlot( text, year ) {
	const s = slotIssue( text, year );
	if ( !s || s.stale ) {
		return text;
	}
	if ( s.drop ) {
		return core.setParam( text, s.from, '' ) || text;
	}
	// No |opened= line at all: rename the key rather than add a field.
	if ( core.readInfobox( text ).params[ s.to ] === undefined ) {
		return core.renameParam( text, s.from, s.to ) || text;
	}
	const moved = core.setBlankParam( text, s.to, s.value );
	return ( moved && core.setParam( moved, s.from, '' ) ) || text;
}

/**
 * What's worth fixing in the page as it is now, and where each slip came from.
 * The list is `current`'s, so it matches what fixAll will do: something
 * fixed since the run isn't offered. origin says which text first has it:
 *   page   already in `before`
 *   edit   brought in by the run (`after`)
 *   since  added by a later edit
 * `before` is '' for a new page; `current` defaults to `after`, and `year`
 * (for tests) to this year. `title` is checked against the naming
 * convention when the run created the page.
 *
 * items are the rest, one row each: { key, what, line, origin, fixable }.
 * A row with no fix is only listed when the run or a later edit brought it
 * in: on an old page, a list of what was always there buries the change.
 */
function check( before, after, year, current, title ) {
	before = before || '';
	current = current === undefined ? after : current;
	year = year || new Date().getFullYear();
	const us = isUS( current );
	const was = countBy( dateHits( before, us ) );
	const had = countBy( dateHits( after, us ) );
	const seen = {};
	const dates = [];
	dateHits( current, us ).forEach( function ( h ) {
		if ( seen[ h.found ] ) {
			seen[ h.found ].count++;
			return;
		}
		seen[ h.found ] = { found: h.found, fixed: h.fixed, count: 1 };
		dates.push( seen[ h.found ] );
	} );
	dates.forEach( function ( d ) {
		const b = was[ d.found ] || 0, a = had[ d.found ] || 0;
		d.origin = d.count <= b ? 'page' : a > b ? 'edit' : 'since';
	} );
	const imperial = isImperial( current );
	const lengthsWas = countBy( lengthHits( before, imperial ) );
	const lengthsHad = countBy( lengthHits( after, imperial ) );
	const lengthSeen = {};
	const lengths = [];
	lengthHits( current, imperial ).forEach( function ( h ) {
		if ( lengthSeen[ h.found ] ) {
			lengthSeen[ h.found ].count++;
			return;
		}
		lengthSeen[ h.found ] = { found: h.found, fixed: h.fixed, mismatch: h.mismatch, count: 1 };
		lengths.push( lengthSeen[ h.found ] );
	} );
	lengths.forEach( function ( d ) {
		const b = lengthsWas[ d.found ] || 0, a = lengthsHad[ d.found ] || 0;
		d.origin = d.count <= b ? 'page' : a > b ? 'edit' : 'since';
	} );
	function origin( test ) {
		return test( before ) ? 'page' : test( after ) ? 'edit' : 'since';
	}
	const boldWas = countBy( boldHits( before ) );
	const boldHad = countBy( boldHits( after ) );
	const boldSeen = {};
	const bold = [];
	boldHits( current ).forEach( function ( h ) {
		if ( boldSeen[ h.found ] ) {
			boldSeen[ h.found ].count++;
			return;
		}
		boldSeen[ h.found ] = { found: h.found, fixed: h.fixed, count: 1 };
		bold.push( boldSeen[ h.found ] );
	} );
	bold.forEach( function ( d ) {
		const b = boldWas[ d.found ] || 0, a = boldHad[ d.found ] || 0;
		d.origin = d.count <= b ? 'page' : a > b ? 'edit' : 'since';
	} );
	const refs = refIssue( current );
	if ( refs ) {
		refs.origin = origin( refIssue );
	}
	const slot = slotIssue( current, year );
	if ( slot ) {
		slot.origin = origin( function ( t ) { return slotIssue( t, year ); } );
		slot.fixable = fixSlot( current, year ) !== current;
	}
	const items = otherItems( before, after, current, title );
	const itemsFixable = items.filter( function ( i ) { return i.fixable; } ).length;
	const fixable = dates.length + lengths.length + ( bold.length ? 1 : 0 ) + ( refs ? 1 : 0 ) + ( slot && slot.fixable ? 1 : 0 ) + itemsFixable;
	return {
		us: us, imperial: imperial, dates: dates, lengths: lengths, bold: bold, refs: refs, slot: slot, items: items,
		fixable: fixable, count: fixable + ( slot && !slot.fixable ? 1 : 0 ) + items.length - itemsFixable
	};
}

// Which text first has more of it than the one before.
function originOf( measure, before, after, current ) {
	const b = measure( before ), a = measure( after ), c = measure( current );
	return c <= b ? 'page' : a > b ? 'edit' : 'since';
}

function quoteList( words ) {
	const seen = {};
	words.forEach( function ( w ) { seen[ w ] = ( seen[ w ] || 0 ) + 1; } );
	return Object.keys( seen ).map( function ( w ) {
		return '“' + w + '”' + ( seen[ w ] > 1 ? ' (' + seen[ w ] + ' times)' : '' );
	} ).join( ', ' );
}

function otherItems( before, after, current, title ) {
	const items = [];
	const count = function ( f ) { return function ( t ) { return f( t ).length; }; };
	const add = function ( key, what, line, origin, fixable ) {
		if ( fixable || origin !== 'page' ) {
			items.push( { key: key, what: what, line: line, origin: origin, fixable: !!fixable } );
		}
	};

	const lv = levelHits( current );
	if ( lv.length ) {
		add( 'levels', 'Headings', 'Sections start at level 2 (==) and go down one level at a time' +
			( lv.some( function ( h ) { return isClosing( h.name ); } ) ? '; References and External links are always level 2' : '' ) + ': ' +
			lv.map( function ( h ) { return '“' + h.name + '” should be level ' + h.to + ', not ' + h.from; } ).join( ', ' ) + '.',
		originOf( count( levelHits ), before, after, current ), true );
	}
	const hs = headingHits( current );
	if ( hs.length ) {
		add( 'headings', 'Headings', hs.map( function ( h ) { return '“' + h.name + '” should be “' + h.want + '”'; } ).join( ', ' ) + '.',
			originOf( count( headingHits ), before, after, current ), true );
	}
	if ( orderIssue( current ) ) {
		add( 'order', 'Sections', 'References comes before External links. Move it up.',
			originOf( function ( t ) { return orderIssue( t ) ? 1 : 0; }, before, after, current ), true );
	}
	offTopicSections( current ).forEach( function ( name ) {
		const pop = /culture/i.test( name );
		add( 'section:' + name, 'Sections', '“' + name + '”: ' + ( pop ?
			'films and other media that use the ride are out of scope here.' :
			'work these into the rest of the article. The Manual of Style has no trivia sections.' ),
		originOf( function ( t ) { return offTopicSections( t ).indexOf( name ) !== -1 ? 1 : 0; }, before, after, current ), false );
	} );

	const wikis = wikiCites( current );
	if ( wikis.length ) {
		add( 'wiki', 'Citation', 'Cites ' + quoteList( wikis ) + '. A wiki isn\'t a source. Cite the sources its article uses instead.',
			originOf( count( wikiCites ), before, after, current ), false );
	}
	const rcdb = rcdbCites( current );
	if ( rcdb.length ) {
		const line = rcdbAddition( current );
		add( 'rcdb', 'Citation', 'Cites RCDB' + ( rcdb.length > 1 ? ' ' + rcdb.length + ' times' : '' ) + '. Link it with {{RCDB}} under External links instead' +
			( line ? ': the fix adds ' + line + ', and the citation stays until the sentence has another source.' : hasRcdbLink( current ) ? ' (already there), and cite another source.' : '.' ),
		originOf( count( rcdbCites ), before, after, current ), !!line );
	}

	const would = wouldBe( current );
	if ( would ) {
		add( 'would', 'Wording', '“would be”' + ( would > 1 ? ' (' + would + ' times)' : '' ) + ': the Manual of Style asks for plainer wording ("was", "is").',
			originOf( wouldBe, before, after, current ), false );
	}
	const italics = italicsAfterLead( current );
	if ( italics.length ) {
		add( 'italics', 'Italics', quoteList( italics ) + ': after the first sentence, italics are only for titles of works, like a film or a book.',
			originOf( count( italicsAfterLead ), before, after, current ), false );
	}

	if ( !before && title ) {
		titleIssues( title ).forEach( function ( line, i ) {
			add( 'title' + i, 'Title', line, 'edit', false );
		} );
	}
	return items;
}

// Where a References section goes: before External links, else before the
// closing navplates and categories, else at the end. Only footer templates
// count as closing: {{Attractions by product}} is a section's content, and
// going above it split it from its heading.
const TAIL_LINE = /^(\s*|\[\[\s*[Cc]ategory:.*|\{\{\s*DEFAULTSORT.*|\{\{\s*(?:[Nn]avplate|[Nn]avbox|[^{}|]*[Ff]ooter\s*(?=[|}]))[^{}]*\}\}\s*|__[A-Z]+__\s*)$/;

function insertAt( text ) {
	const ext = /^==\s*External links\s*==[ \t]*$/mi.exec( text );
	if ( ext ) {
		return ext.index;
	}
	const lines = text.split( '\n' );
	let i = lines.length;
	while ( i > 0 && TAIL_LINE.test( lines[ i - 1 ] ) ) {
		i--;
	}
	// Step forward over blank lines so the section lands after the prose's gap.
	while ( i < lines.length && !lines[ i ].trim() ) {
		i++;
	}
	return i >= lines.length ? -1 : lines.slice( 0, i ).join( '\n' ).length + ( i ? 1 : 0 );
}

function insertBlock( text, block ) {
	const at = insertAt( text );
	if ( at === -1 ) {
		return text.replace( /\s*$/, '' ) + '\n\n' + block + '\n';
	}
	// Match the spacing the page already uses between sections.
	const gap = /\n\n$/.test( text.slice( 0, at ) ) ? '\n\n' : '\n';
	return text.slice( 0, at ) + block + gap + text.slice( at );
}

// A tag alone on its line, as VisualEditor leaves it: among the categories or
// under External links (Meow Wolf's Kaleidoscape).
const BARE_TAG = /^[ \t]*(<references\b[^>]*\/>|\{\{\s*[Rr]eflist\b[^{}]*\}\})[ \t]*(?:\n|$)/m;

function fixRefs( text ) {
	const issue = refIssue( text );
	if ( !issue ) {
		return text;
	}
	if ( issue.missing === 'heading' ) {
		// A bare tag past where the section belongs moves there, with its heading.
		const bare = BARE_TAG.exec( text );
		if ( bare ) {
			const end = bare.index + bare[ 0 ].length;
			let rest = text.slice( 0, bare.index ) + text.slice( end );
			if ( end >= text.length ) {
				rest = rest.replace( /\n$/, '' );
			}
			const at = insertAt( rest );
			if ( at !== -1 && bare.index > at ) {
				return insertBlock( rest, '==References==\n' + bare[ 1 ] );
			}
		}
		return text.replace( /^([^\n]*?)(<references\b|\{\{\s*[Rr]eflist\b)/m, function ( all, lead, tag ) {
			return ( lead.trim() ? lead + '\n' : lead ) + '==References==\n' + tag;
		} );
	}
	if ( issue.missing === 'tag' ) {
		// The heading is there: the tag goes straight under it.
		return text.replace( /^(==\s*(?:References|Notes|Footnotes|Sources)\s*==[ \t]*)(\n|$)/mi, function ( all, heading, nl ) {
			return heading + '\n<references />' + nl;
		} );
	}
	return insertBlock( text, '==References==\n<references />' );
}

function fixLengths( text ) {
	const hits = lengthHits( text, isImperial( text ) );
	let out = text;
	for ( let i = hits.length - 1; i >= 0; i-- ) {
		const h = hits[ i ];
		out = out.slice( 0, h.at ) + h.fixed + out.slice( h.at + h.found.length );
	}
	return out;
}

function fixBold( text ) {
	const hits = boldHits( text );
	let out = text;
	for ( let i = hits.length - 1; i >= 0; i-- ) {
		const h = hits[ i ];
		out = out.slice( 0, h.at ) + h.fixed + out.slice( h.at + h.found.length );
	}
	return out;
}

function fixDates( text ) {
	const hits = dateHits( text, isUS( text ) );
	let out = text;
	for ( let i = hits.length - 1; i >= 0; i-- ) {
		const h = hits[ i ];
		out = out.slice( 0, h.at ) + h.fixed + out.slice( h.at + h.found.length );
	}
	return out;
}

/**
 * Apply every fix to the page as it is now.
 * @return {{text: string, done: string[]}} done: what changed, for the summary
 */
function fixAll( text, year ) {
	const done = [];
	let out = fixDates( text );
	if ( out !== text ) {
		done.push( 'date format' );
	}
	const withLengths = fixLengths( out );
	if ( withLengths !== out ) {
		done.push( 'unit templates' );
	}
	out = withLengths;
	const withBold = fixBold( out );
	if ( withBold !== out ) {
		done.push( 'bold' );
	}
	out = withBold;
	// Levels first: the name and order fixes read level-2 headings.
	const withLevels = fixLevels( out );
	if ( withLevels !== out ) {
		done.push( 'heading levels' );
	}
	out = withLevels;
	const withHeadings = fixHeadings( out );
	if ( withHeadings !== out ) {
		done.push( 'heading names' );
	}
	out = withHeadings;
	const withOrder = fixOrder( out );
	if ( withOrder !== out ) {
		done.push( 'section order' );
	}
	out = withOrder;
	const withRefs = fixRefs( out );
	if ( withRefs !== out ) {
		done.push( 'references section' );
	}
	const withRcdb = fixRcdb( withRefs );
	if ( withRcdb !== withRefs ) {
		done.push( 'RCDB link' );
	}
	const withSlot = fixSlot( withRcdb, year || new Date().getFullYear() );
	if ( withSlot !== withRcdb ) {
		done.push( 'opening date field' );
	}
	return { text: withSlot, done: done };
}

// [ 'a', 'b', 'c' ] → "a, b and c"
function andList( words ) {
	return words.length > 1 ? words.slice( 0, -1 ).join( ', ' ) + ' and ' + words[ words.length - 1 ] : words.join( '' );
}

function fixSummary( done ) {
	return done.length ? 'Fix ' + andList( done ) : '';
}

// Every external link in wikitext, in order, trailing punctuation trimmed.
function links( text ) {
	return ( String( text || '' ).match( /\bhttps?:\/\/[^\s|\]}<>"]+/g ) || [] ).map( function ( u ) {
		return u.replace( /[.,;:!?)']+$/, '' );
	} );
}

/**
 * Links the run added, so a patroller can open the source without copying it
 * out of the diff. An archive.org copy is marked, and listed after the rest.
 * @return {Array<{url:string, host:string, archive:boolean}>}
 */
function addedLinks( before, after ) {
	const had = {};
	links( before ).forEach( function ( u ) { had[ u ] = true; } );
	const seen = {};
	const out = links( after ).filter( function ( u ) {
		if ( had[ u ] || seen[ u ] ) {
			return false;
		}
		seen[ u ] = true;
		return true;
	} ).map( function ( u ) {
		const host = ( /^https?:\/\/([^/?#]+)/.exec( u ) || [ '', u ] )[ 1 ].replace( /^www\./, '' );
		return { url: u, host: host, archive: /(^|\.)archive\.(org|today|ph|is)$/.test( host ) };
	} );
	return out.filter( function ( l ) { return !l.archive; } ).concat( out.filter( function ( l ) { return l.archive; } ) );
}

module.exports = {
	addedLinks: addedLinks,
	isUS: isUS,
	dateHits: dateHits,
	lengthHits: lengthHits,
	boldHits: boldHits,
	fixBold: fixBold,
	fixLengths: fixLengths,
	refIssue: refIssue,
	slotIssue: slotIssue,
	fixSlot: fixSlot,
	check: check,
	fixDates: fixDates,
	fixRefs: fixRefs,
	fixAll: fixAll,
	fixSummary: fixSummary,
	andList: andList,
	headingHits: headingHits,
	fixHeadings: fixHeadings,
	levelHits: levelHits,
	fixLevels: fixLevels,
	fixOrder: fixOrder,
	fixRcdb: fixRcdb,
	wikiCites: wikiCites,
	italicsAfterLead: italicsAfterLead,
	titleIssues: titleIssues
};
