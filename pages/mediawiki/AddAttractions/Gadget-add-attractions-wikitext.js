/**
 * add-attractions-wikitext.js
 *
 * The pure half of Gadget:AddAttractions: read a park page, write each new
 * attraction's article, and add its row to the park's table. No mw, no DOM, so
 * the harness runs it under plain node against real park source.
 *
 * Water slides only for now. The table and section handling is written per
 * type so coasters and rides slot in as further TYPES entries.
 *
 * Template parsing is Relocate's (relocate-wikitext.js, listed on this
 * gadget's line too), so all three gadgets read an infobox the same way.
 */
const rw = require( './relocate-wikitext.js' );

const PARK_INFOBOXES = [ 'infobox amusement park', 'infobox park', 'infobox water park' ];

// Fallbacks for when TemplateData can't be read. The live lists come from the
// infobox's own TemplateData (see vocabulary()), so the module stays the one
// place they are declared.
const SLIDE_VALUES = {
	class: [ 'Body', 'Tube', 'Mat', 'Sled' ],
	type: [ 'Bowl', 'Drop', 'Funnel', 'Half Pipe', 'Interactive', 'Kiddie Slide',
		'Launched Water Slide', 'Looping', 'Racer', 'Rapids', 'Speed Slide', 'Sphere',
		'Standing', 'Trapdoor', 'Virtual Reality Slide', 'Wall', 'Water Coaster',
		'Water Play Structure', 'Wheel', 'Wide' ],
	containment: [ 'Open', 'Partially enclosed', 'Enclosed' ],
	exit: [ 'Pool', 'Runout' ],
	environment: [ 'Outdoors', 'Indoors', 'Mixed' ]
};

// TemplateData param -> our field. `Multi` is legacy (the module keeps it
// legal only until the pages using it are converted), so it is never offered.
const TD_PARAMS = { class1: 'class', category1: 'type', containment: 'containment',
	exit: 'exit', environment: 'environment' };
const RETIRED = { class: [ 'Multi' ] };

// The order a person scans these in, not TemplateData's.
const PREFERRED_ORDER = {
	class: [ 'Body', 'Tube', 'Mat', 'Sled' ],
	containment: [ 'Open', 'Partially enclosed', 'Enclosed' ],
	environment: [ 'Outdoors', 'Indoors', 'Mixed' ]
};

const US = /^(usa|us|united states( of america)?)$/i;

// category1…category6 on Module:Infobox/water slide.
const MAX_TYPES = 6;

// ── vocabulary ───────────────────────────────────────────────────────────────

/**
 * The dropdown lists, from TemplateData's params when given, else the
 * fallbacks. A list TemplateData leaves empty also falls back.
 * @param {?Object} tdParams action=templatedata's `params` for the infobox
 */
function vocabulary( tdParams ) {
	const out = {};
	Object.keys( SLIDE_VALUES ).forEach( function ( k ) { out[ k ] = SLIDE_VALUES[ k ].slice(); } );
	if ( !tdParams ) { return out; }
	Object.keys( TD_PARAMS ).forEach( function ( p ) {
		const field = TD_PARAMS[ p ];
		const values = tdParams[ p ] && tdParams[ p ].suggestedvalues;
		if ( !Array.isArray( values ) || !values.length ) { return; }
		let list = values.filter( function ( v ) { return ( RETIRED[ field ] || [] ).indexOf( v ) === -1; } );
		const order = PREFERRED_ORDER[ field ];
		if ( order ) {
			list = order.filter( function ( v ) { return list.indexOf( v ) !== -1; } )
				.concat( list.filter( function ( v ) { return order.indexOf( v ) === -1; } ) );
		}
		out[ field ] = list;
	} );
	return out;
}

// ── reading the park ─────────────────────────────────────────────────────────

function clean( value ) {
	return String( value == null ? '' : value ).replace( /<!--[\s\S]*?-->/g, '' ).trim();
}

/**
 * The park's own facts, from its infobox.
 * @return {?Object} { page, name, location, state, country, lat, lon, status,
 *   closed } or null
 */
function readPark( text, page ) {
	const at = rw.findTopLevel( text, PARK_INFOBOXES );
	if ( !at.length ) { return null; }
	const tpl = rw.parseTemplate( text, at[ 0 ] );
	const get = function ( k ) { return clean( rw.getParam( tpl, k ) ); };
	const lat = parseFloat( get( 'coord_lat' ) );
	const lon = parseFloat( get( 'coord_long' ) );
	return {
		page: page,
		// name1 is the park's first name; the current one is the highest
		// numbered, as Module:Infobox/common reads the family.
		name: currentName( tpl ) || page.replace( /\s*\([^)]*\)$/, '' ),
		location: get( 'location' ),
		state: get( 'state' ),
		country: get( 'country' ),
		lat: isFinite( lat ) ? lat : null,
		lon: isFinite( lon ) ? lon : null,
		status: get( 'status' ).toLowerCase(),
		closed: get( 'closed' )
	};
}

/** A closed park: nothing at it is operating, whatever its table's heading says. */
function parkClosed( park ) {
	return !!park && park.status === 'defunct';
}

function currentName( tpl ) {
	let best = null;
	let bestN = 0;
	tpl.params.forEach( function ( p ) {
		const m = p.key && /^name(\d*)$/.exec( p.key );
		const v = m && clean( p.value );
		if ( !v ) { return; }
		const n = m[ 1 ] ? Number( m[ 1 ] ) : 1;
		if ( n >= bestN ) { best = v; bestN = n; }
	} );
	return best;
}

// ── headings and tables ──────────────────────────────────────────────────────

const HEADING = /^(={2,6})\s*(.+?)\s*\1\s*$/gm;

function headings( text ) {
	const out = [];
	let m;
	HEADING.lastIndex = 0;
	while ( ( m = HEADING.exec( text ) ) ) {
		out.push( { level: m[ 1 ].length, title: m[ 2 ].replace( /<!--[\s\S]*?-->/g, '' ).trim(),
			start: m.index, end: m.index + m[ 0 ].length } );
	}
	return out;
}

// The nearest heading above a position.
function ownHeading( hs, pos ) {
	return hs.filter( function ( h ) { return h.start < pos; } ).pop() || null;
}

// The heading path above a position: each enclosing level's title.
function pathAt( hs, pos ) {
	const path = [];
	hs.forEach( function ( h ) {
		if ( h.start >= pos ) { return; }
		while ( path.length && path[ path.length - 1 ].level >= h.level ) { path.pop(); }
		path.push( h );
	} );
	return path.map( function ( h ) { return h.title; } );
}

// Token tests over a heading path (DR-008 §6: match words, never whole
// headings, so order, level and combined forms all fall out).
const WORDS = {
	present: /\b(operating|present|current|existing|open)\b/i,
	past: /\b(defunct|former|past|closed|removed|demolished|relocated|standing but not operating|sbno|storage|under construction|upcoming|planned)\b/i,
	sbno: /\b(standing but not operating|sbno)\b/i,
	storage: /\b(in storage|stored|storage)\b/i,
	upcoming: /\b(under construction|upcoming|planned|future|coming soon)\b/i,
	former: /\b(defunct|former|past|closed|removed|demolished|relocated)\b/i,
	slide: /\bwater\s*slides?\b|\bslides\b/i,
	other: /\bcoasters?\b|\brides\b|\battractions\b|\bflat rides\b/i
};

/**
 * What a table's heading path says its slides are, most specific first.
 * Upcoming tables are not read: their slides have no opening yet.
 * @return {?string} 'present' | 'sbno' | 'storage' | 'former' | 'upcoming' | null
 */
function tableKind( joined ) {
	if ( WORDS.sbno.test( joined ) ) { return 'sbno'; }
	if ( WORDS.storage.test( joined ) ) { return 'storage'; }
	if ( WORDS.upcoming.test( joined ) ) { return 'upcoming'; }
	if ( WORDS.former.test( joined ) ) { return 'former'; }
	if ( WORDS.present.test( joined ) ) { return 'present'; }
	return null;
}

const KIND_STATUS = { present: 'operating', sbno: 'standing but not operating', storage: 'in storage' };

/**
 * A former slide's status, from its Fate cell (DR-008 §5). "Past" describes
 * the park, not the slide, so only what the Fate says is taken; anything
 * else is asked. A move elsewhere is not a status at all (DR-006).
 * @return {{ status: string, relocated: boolean }}
 */
function fateStatus( fate ) {
	const f = String( fate || '' ).replace( /\[\[(?:[^|\]]*\|)?([^\]]*)\]\]/g, '$1' ).toLowerCase();
	if ( /relocat|moved to|travell?ing|sold to/.test( f ) ) { return { status: '', relocated: true }; }
	if ( /standing but not operating|\bsbno\b/.test( f ) ) { return { status: 'standing but not operating', relocated: false }; }
	if ( /\bstor(ed|age)\b/.test( f ) ) { return { status: 'in storage', relocated: false }; }
	if ( /scrap|demolish|destroy|dismantl|removed|replaced|fire|burn/.test( f ) ) { return { status: 'defunct', relocated: false }; }
	return { status: '', relocated: false };
}

/** Top-level wikitables, each with its line span. */
function tables( text ) {
	const out = [];
	const re = /^\{\|.*$/gm;
	let m;
	while ( ( m = re.exec( text ) ) ) {
		const start = m.index;
		let depth = 0;
		const lineRe = /^(\{\||\|\}).*$/gm;
		lineRe.lastIndex = start;
		let lm;
		let end = -1;
		while ( ( lm = lineRe.exec( text ) ) ) {
			if ( lm[ 1 ] === '{|' ) { depth++; } else { depth--; }
			if ( depth === 0 ) { end = lm.index + lm[ 0 ].length; break; }
		}
		if ( end === -1 ) { break; }
		out.push( { start: start, end: end } );
		re.lastIndex = end;
	}
	return out;
}

/**
 * Split a table into blocks: the opener, then one block per `|-` (a block's
 * lines include its own `|-`), then the closer. Each block is classed as
 * header (has `!` lines), row (has `|` cells) or empty.
 */
function blocks( tableText ) {
	const lines = tableText.split( '\n' );
	const opener = [ lines[ 0 ] ];
	let i = 1;
	// A caption belongs with the opener.
	while ( i < lines.length - 1 && /^\|\+/.test( lines[ i ] ) ) { opener.push( lines[ i++ ] ); }
	const out = [];
	let cur = null;
	for ( ; i < lines.length - 1; i++ ) {
		const line = lines[ i ];
		if ( /^\|-/.test( line ) || !cur ) {
			cur = { lines: [] };
			out.push( cur );
		}
		cur.lines.push( line );
	}
	out.forEach( function ( b ) {
		const body = b.lines.filter( function ( l ) { return !/^\|-/.test( l ); } );
		if ( body.some( function ( l ) { return /^!/.test( l ); } ) ) {
			b.kind = 'header';
		} else if ( body.some( function ( l ) { return /^\|/.test( l ) || l.trim(); } ) ) {
			b.kind = 'row';
		} else {
			b.kind = 'empty';
		}
	} );
	return { opener: opener, blocks: out, closer: lines[ lines.length - 1 ] };
}

// Split on `sep` at the top level only: not inside [[ ]] or {{ }}.
function splitTop( s, sep ) {
	const out = [];
	let depthB = 0;
	let depthL = 0;
	let from = 0;
	for ( let i = 0; i < s.length; i++ ) {
		const two = s.substr( i, 2 );
		if ( two === '{{' ) { depthB++; i++; continue; }
		if ( two === '}}' ) { depthB--; i++; continue; }
		if ( two === '[[' ) { depthL++; i++; continue; }
		if ( two === ']]' ) { depthL--; i++; continue; }
		if ( depthB === 0 && depthL === 0 && s.substr( i, sep.length ) === sep ) {
			out.push( s.slice( from, i ) );
			from = i + sep.length;
			i += sep.length - 1;
		}
	}
	out.push( s.slice( from ) );
	return out;
}

// A cell's content: after its attributes, if it has any.
function cellContent( raw ) {
	const parts = splitTop( raw, '|' );
	return ( parts.length > 1 ? parts.slice( 1 ).join( '|' ) : parts[ 0 ] ).trim();
}

function cellsOf( b, mark ) {
	const out = [];
	b.lines.forEach( function ( l ) {
		if ( l[ 0 ] !== mark || /^\|[-}+]/.test( l ) ) { return; }
		splitTop( l.slice( 1 ), mark + mark ).forEach( function ( c ) { out.push( cellContent( c ) ); } );
	} );
	return out;
}

function columnKey( header ) {
	const h = header.replace( /<[^>]+>/g, '' ).replace( /\[\[(?:[^|\]]*\|)?([^\]]*)\]\]/g, '$1' )
		.trim().toLowerCase();
	if ( /^name/.test( h ) ) { return 'name'; }
	if ( /manufacturer|builder/.test( h ) ) { return 'manufacturer'; }
	if ( /^class/.test( h ) ) { return 'class'; }
	if ( /^type|^category/.test( h ) ) { return 'type'; }
	if ( /^open/.test( h ) ) { return 'opened'; }
	if ( /^clos/.test( h ) ) { return 'closed'; }
	if ( /^fate/.test( h ) ) { return 'fate'; }
	if ( /^status/.test( h ) ) { return 'status'; }
	return h;
}

/**
 * Every table on the park page that lists operating water slides.
 * @return {Array} { start, end, path, columns, rows: [{ cells }] }
 */
function slideTables( text ) {
	const hs = headings( text );
	return tables( text ).map( function ( t ) {
		const path = pathAt( hs, t.start );
		const joined = path.join( ' › ' );
		const parsed = blocks( text.slice( t.start, t.end ) );
		const header = parsed.blocks.filter( function ( b ) { return b.kind === 'header'; } )[ 0 ];
		const columns = header ? cellsOf( header, '!' ).map( columnKey ) : [];
		const rows = parsed.blocks.filter( function ( b ) { return b.kind === 'row'; } )
			.map( function ( b ) { return { cells: cellsOf( b, '|' ) }; } );
		const isSlide = WORDS.slide.test( joined ) ||
			( columns.indexOf( 'class' ) !== -1 && !WORDS.other.test( joined ) );
		const kind = tableKind( joined );
		const own = ownHeading( hs, t.start );
		return { start: t.start, end: t.end, path: path, columns: columns, rows: rows,
			slide: isSlide, kind: kind, present: kind === 'present', heading: own,
			// "Operating water slides" says its status in its own heading, so
			// it can be renamed; ==Operating== over ===Water slides=== can't
			// without renaming every table under it.
			ownStatus: !!own && WORDS.present.test( own.title ) && !WORDS.past.test( own.title ) };
	} ).filter( function ( t ) {
		return t.slide && t.kind && t.kind !== 'upcoming' && t.columns.indexOf( 'name' ) !== -1;
	} );
}

// [[Target|Label]] → { target, label }; the first link in a cell.
function firstLink( cell ) {
	const m = /\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/.exec( cell || '' );
	if ( !m ) { return null; }
	const target = m[ 1 ].replace( /_/g, ' ' ).trim();
	return { target: target, label: ( m[ 2 ] || m[ 1 ] ).trim() };
}

// Every link's target in a cell, in order: "[[Wide]] / [[Kiddie Slide|Kiddie]]"
// is two types.
function linkTargets( cell ) {
	const out = [];
	const re = /\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|[^\]]*)?\]\]/g;
	let m;
	while ( ( m = re.exec( cell || '' ) ) ) { out.push( m[ 1 ].replace( /_/g, ' ' ).trim() ); }
	return out;
}

// A cell's plain value: a link's target (the vocabulary word), nothing for
// the placeholders.
function cellValue( cell ) {
	const c = clean( cell );
	if ( !c || /^\{\{\s*(unknown|n\/a|na|tba|tbc|\?)\s*\}\}$/i.test( c ) || c === '?' ) { return ''; }
	const link = firstLink( c );
	if ( link && c.replace( /\[\[[^\]]*\]\]/, '' ).trim() === '' ) { return link.target; }
	return c;
}

/**
 * The attractions the park's slide tables already link to, as rows the
 * dialog can prefill. The dialog decides which are red links.
 *
 * At a closed park an operating table is out of date, not a status: its rows
 * come in defunct, closed when the park did, and `converted` says the table
 * will be turned into a defunct one (see convertTable()).
 * @param {string} text
 * @param {?Object} park readPark()'s result
 * @return {Array} { title, name, manufacturer, class, types, opened, kind,
 *   status, relocated, closed, fate, replacement, converted }
 */
function tableEntries( text, park ) {
	const out = [];
	const seen = {};
	const shut = parkClosed( park );
	slideTables( text ).forEach( function ( t ) {
		const converted = shut && t.kind === 'present';
		const kind = converted ? 'former' : t.kind;
		t.rows.forEach( function ( r ) {
			const get = function ( key ) {
				const i = t.columns.indexOf( key );
				return i === -1 ? '' : r.cells[ i ] || '';
			};
			const link = firstLink( get( 'name' ) );
			if ( !link || seen[ link.target ] ) { return; }
			seen[ link.target ] = true;
			const manufacturer = firstLink( get( 'manufacturer' ) );
			const fate = clean( get( 'fate' ) );
			const fromFate = t.kind === 'former' ? fateStatus( fate ) : { status: '', relocated: false };
			// "Replaced by [[X]]" names the slide that took its place.
			const replacement = /replac/i.test( fate ) ? firstLink( fate ) : null;
			out.push( {
				title: link.target,
				name: link.label,
				manufacturer: manufacturer ? manufacturer.target : cellValue( get( 'manufacturer' ) ),
				class: cellValue( get( 'class' ) ),
				types: linkTargets( get( 'type' ) ),
				opened: cellValue( get( 'opened' ) ),
				kind: kind,
				status: converted ? 'defunct' : KIND_STATUS[ t.kind ] || fromFate.status,
				relocated: fromFate.relocated,
				closed: converted ? park.closed : t.kind === 'former' ? cellValue( get( 'closed' ) ) : '',
				fate: t.kind === 'former' ? fate : '',
				replacement: replacement ? { page: replacement.target, name: replacement.label } : null,
				converted: converted
			} );
		} );
	} );
	return out;
}

/**
 * What happens to a closed park's operating table on Create: 'convert' when
 * its own heading says "operating" (it becomes "Defunct …" with Closed and
 * Fate columns), 'manual' when the status is in a parent heading, else ''.
 */
function closedParkTable( text, park ) {
	if ( !parkClosed( park ) ) { return ''; }
	const t = slideTables( text ).filter( function ( x ) { return x.kind === 'present'; } )[ 0 ];
	if ( !t ) { return ''; }
	return t.ownStatus ? 'convert' : 'manual';
}

const CITES = [ 'cite web', 'cite news', 'cite magazine', 'cite journal' ];

/**
 * Every {{Cite web}}-family source the park page cites, as source objects the
 * dialog offers to reuse. The park's own lead usually cites what an
 * attraction's closing needs.
 * @return {Array} { url, title, transTitle, website, language, date,
 *   archiveUrl, archiveDate, urlStatus, accessDate }
 */
function parkRefs( text ) {
	const out = [];
	const seen = {};
	const re = /<ref\b[^>]*?(?:\/>|>([\s\S]*?)<\/ref>)/gi;
	let m;
	while ( ( m = re.exec( text ) ) ) {
		const inner = m[ 1 ] || '';
		const at = rw.findTopLevel( inner, CITES );
		if ( !at.length ) { continue; }
		const tpl = rw.parseTemplate( inner, at[ 0 ] );
		if ( !tpl ) { continue; }
		const get = function ( k ) { return clean( rw.getParam( tpl, k ) ); };
		const url = get( 'url' );
		if ( !url || seen[ url ] ) { continue; }
		seen[ url ] = true;
		out.push( {
			url: url, title: get( 'title' ), transTitle: get( 'trans-title' ),
			website: get( 'website' ) || get( 'work' ) || get( 'publisher' ),
			language: get( 'language' ), date: get( 'date' ),
			archiveUrl: get( 'archive-url' ), archiveDate: get( 'archive-date' ),
			urlStatus: get( 'url-status' ), accessDate: get( 'access-date' )
		} );
	}
	return out;
}


// ── writing the article ──────────────────────────────────────────────────────

function pad( key ) {
	return '|' + ( key.length < 12 ? key + ' '.repeat( 12 - key.length ) : key ) + ' = ';
}

/**
 * A link with the label lower-cased for running text: [[Speed Slide|speed slide]].
 * Plural always pipes: [[speed slides]] would not reach Speed Slide.
 */
function proseLink( word, plural ) {
	const lower = word.toLowerCase();
	if ( plural ) { return '[[' + word + '|' + lower + 's]]'; }
	// MediaWiki folds only the first letter, so [[body]] reaches Body but
	// [[speed slide]] would not reach Speed Slide.
	if ( lower.slice( 1 ) === word.slice( 1 ) ) { return '[[' + lower + ']]'; }
	return '[[' + word + '|' + lower + ']]';
}

// A link to a name the person typed, unless they linked it themselves.
function asLink( value ) {
	const v = clean( value );
	if ( !v || /\[\[|\{\{/.test( v ) ) { return v; }
	return '[[' + v + ']]';
}

function article( phrase ) {
	// "an 8-lane", "an 11-lane", "an 18-lane"; otherwise by the first letter.
	if ( /^(8|11|18)\b|^8\d*\b/.test( phrase ) ) { return 'an'; }
	return /^[aeiou]/i.test( phrase.replace( /^\[\[(?:[^|\]]*\|)?/, '' ) ) ? 'an' : 'a';
}

// Types that are themselves the noun ("a speed slide", "a water coaster"),
// rather than a kind of water slide ("a racer water slide").
const NOUN_TYPE = /(slide|coaster|structure)$/i;

const NUMBER_WORDS = [ '', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten' ];

/**
 * Several slides under one name. Lanes on a racer are one slide ("a 4-lane
 * racer"); anything else with more than one is a set of slides ("a pair of
 * body water slides"), and the sentences after the lead say "they".
 */
function isSet( slide ) {
	const n = parseInt( slide.lanes, 10 );
	return n > 1 && !typesOf( slide ).some( function ( t ) { return /^racer$/i.test( t ); } );
}

/** The lead sentence, and what follows it. */
function lead( slide, park ) {
	const n = parseInt( slide.lanes, 10 );
	const set = isSet( slide );
	const words = [];
	if ( n > 1 && !set ) { words.push( n + '-lane' ); }
	if ( slide.class ) { words.push( proseLink( slide.class ) ); }
	// Kinds of water slide ("racer") come first; a type that is the thing
	// itself ("speed slide") is the noun, else "water slide" is.
	const types = typesOf( slide );
	const kinds = types.filter( function ( t ) { return !NOUN_TYPE.test( t ); } ).map( function ( t ) { return proseLink( t ); } );
	const nouns = types.filter( function ( t ) { return NOUN_TYPE.test( t ); } ).map( function ( t ) { return proseLink( t, set ); } );
	if ( kinds.length ) { words.push( andList( kinds ) ); }
	words.push( nouns.length ? andList( nouns ) : set ? 'water slides' : 'water slide' );
	const phrase = words.join( ' ' );
	const what = set ? ( n === 2 ? 'a pair of ' : 'a set of ' + ( NUMBER_WORDS[ n ] || n ) + ' ' ) + phrase :
		article( phrase ) + ' ' + phrase;
	const where = [ park.location, park.state, park.country ].filter( Boolean ).join( ', ' );
	const status = slide.status || 'operating';
	// Gone from the park: was. Still standing there, running or not: is.
	const verb = PRESENT_TENSE[ status ] ? ' is ' : ' was ';
	const after = afterword( slide, status, set );
	// The closing's source goes on the sentence that tells it, or on the
	// lead when nothing does; never twice when it is the lead's own source.
	const closedRef = sameSource( slide.closedSource, slide.source ) ? '' : citation( slide.closedSource );
	return "'''" + slide.name + "'''" + verb + what +
		' at ' + rw.parkLink( park ) + ( where ? ' in ' + where : '' ) + '.' + citation( slide.source ) +
		( after.closing ? '' : closedRef ) +
		after.sentences.map( function ( s, i ) {
			return ' ' + s + ( i === after.closing - 1 ? closedRef : '' );
		} ).join( '' );
}

const PRESENT_TENSE = { operating: true, 'standing but not operating': true };

// A date that reads as one in a sentence: "closed in ''2004 or earlier''" doesn't.
function plainDate( value ) {
	const v = clean( value );
	return v && !/''|\{\{/.test( v ) ? v : '';
}

/**
 * What happened to it, from the facts the row has.
 * @return {{ sentences: string[], closing: number }} closing is the 1-based
 *   index of the sentence that tells the closing, or 0
 */
function afterword( slide, status, set ) {
	const it = set ? 'They' : 'It';
	const out = [];
	let closing = 0;
	if ( status === 'standing but not operating' ) {
		out.push( it + ( set ? ' are' : ' is' ) + ' standing but not operating.' );
	}
	if ( slide.replaced && slide.replaced.page ) { out.push( it + ' replaced ' + productLink( slide.replaced ) + '.' ); }
	if ( !PRESENT_TENSE[ status ] ) {
		const opened = plainDate( slide.opened );
		const closed = plainDate( slide.closed );
		const by = slide.replacement && slide.replacement.page ?
			( set ? 'were' : 'was' ) + ' replaced by ' + productLink( slide.replacement ) : '';
		const clauses = [];
		if ( opened ) { clauses.push( 'opened in ' + opened ); }
		if ( closed || by ) { clauses.push( 'closed' + ( closed ? ' in ' + closed : '' ) ); }
		if ( by ) { clauses.push( by ); }
		if ( clauses.length ) {
			out.push( it + ' ' + andList( clauses ) + '.' );
			if ( closed || by ) { closing = out.length; }
		}
		if ( status === 'in storage' ) { out.push( it + ( set ? ' are' : ' is' ) + ' in storage.' ); }
	}
	return { sentences: out, closing: closing };
}

/**
 * A Wayback Machine address, split as {{Cite web}} wants it: the page it
 * archived, the copy, and the copy's date. A closed park's own site usually
 * survives only there, so that is what gets pasted.
 * @return {?Object} { url, archiveUrl, archiveDate }
 */
function archiveParts( url ) {
	const m = /^https?:\/\/(?:web\.)?archive\.org\/web\/(\d{4})(\d\d)(\d\d)\d*[a-z_]*\/(.+)$/i.exec( clean( url ) );
	if ( !m ) { return null; }
	const original = /^https?:\/\//i.test( m[ 4 ] ) ? m[ 4 ] : 'http://' + m[ 4 ];
	return { url: original, archiveUrl: clean( url ), archiveDate: m[ 1 ] + '-' + m[ 2 ] + '-' + m[ 3 ] };
}

function sameSource( a, b ) {
	const u = a && clean( a.url );
	return !!u && !!b && u === clean( b.url );
}

/**
 * The source as a ref on the sentence it supports. Never in the infobox: its
 * params are typed and an appended ref fails validation (DR-008 §7). Laid out
 * as VisualEditor's citation tool writes it, which is the house style. An
 * archived copy is cited as dead with no access date, as editors cite them.
 * @param {?Object} source { url, title, transTitle, website, language, date,
 *   accessDate, archiveUrl, archiveDate, urlStatus }
 * @return {string} '' when there is no URL
 */
function citation( source ) {
	const raw = source && clean( source.url );
	if ( !raw ) { return ''; }
	const given = clean( source.archiveUrl ) ?
		{ url: raw, archiveUrl: source.archiveUrl, archiveDate: source.archiveDate } : null;
	const pasted = given ? null : archiveParts( raw );
	const arch = given || pasted;
	const parts = [ 'Cite web' ];
	const add = function ( key, value ) {
		const v = clean( value );
		if ( v ) { parts.push( key + '=' + rw.escapeValue( v ) ); }
	};
	add( 'date', source.date );
	add( 'title', source.title );
	add( 'trans-title', source.transTitle );
	add( 'url', arch ? arch.url : raw );
	if ( arch ) {
		add( 'url-status', source.urlStatus || 'dead' );
		add( 'archive-url', arch.archiveUrl );
		add( 'archive-date', arch.archiveDate );
	}
	if ( !pasted ) { add( 'access-date', source.accessDate ); }
	add( 'website', source.website );
	add( 'language', source.language );
	return '<ref>{{' + parts.join( ' |' ) + '}}</ref>';
}

/** Whether a source is complete enough to write; '' if so, else what's missing. */
function sourceProblem( source ) {
	const url = source && clean( source.url );
	if ( !url ) {
		return source && ( clean( source.title ) || clean( source.website ) ) ? 'Add the source’s address.' : '';
	}
	if ( !/^https?:\/\/[^\s/]+\.[^\s]+$/i.test( url ) ) { return 'The address should start with https://.'; }
	if ( !clean( source.title ) ) { return 'Add the source’s title, as the page itself gives it.'; }
	return '';
}

// The measurements and limits: infobox param, and the units each is given in
// (the module reads feet and inches at a US park, metres and centimetres
// elsewhere; units=imperial is written there).
const FACTS = [
	{ key: 'height', param: 'height', label: 'Height', metric: 'm', imperial: 'ft' },
	{ key: 'length', param: 'length', label: 'Length', metric: 'm', imperial: 'ft' },
	{ key: 'minHeight', param: 'min_height', label: 'Min. height', metric: 'cm', imperial: 'in' },
	{ key: 'minAge', param: 'min_age', label: 'Min. age', metric: '', imperial: '' },
	{ key: 'maxAge', param: 'max_age', label: 'Max. age', metric: '', imperial: '' }
];

/** Whether the measurements are numbers; '' if so, else what's wrong. */
function factProblem( slide ) {
	const bad = FACTS.filter( function ( f ) {
		const v = clean( slide && slide[ f.key ] );
		return v && !/^\d+(\.\d+)?$/.test( v );
	} )[ 0 ];
	return bad ? bad.label + ' should be a number.' : '';
}

function isUS( park ) {
	return US.test( ( park && park.country ) || '' );
}

/** The product as the infobox links it: [[Page|Name]], or [[Page]] when they agree. */
function productLink( product ) {
	const page = clean( product && product.page );
	if ( !page ) { return ''; }
	const name = clean( product.name );
	return '[[' + page + ( name && name !== page ? '|' + name : '' ) + ']]';
}

// "a", "a and b", "a, b and c".
function andList( xs ) {
	return xs.length < 2 ? xs.join( '' ) : xs.slice( 0, -1 ).join( ', ' ) + ' and ' + xs[ xs.length - 1 ];
}

// A slide's types, as a list; `type` alone is read too, as drafts saved
// before the list existed have it.
function typesOf( slide ) {
	const list = Array.isArray( slide.types ) ? slide.types : [ slide.type ];
	return list.map( function ( t ) { return clean( t ); } ).filter( Boolean );
}

function formatCoord( n ) {
	return String( Number( Number( n ).toFixed( 6 ) ) );
}

/**
 * The year of a date the categories can file it under: a plain year or a
 * plain date. "''2004 or earlier''", "1990s" or "c. 2005" is no year.
 */
function yearOf( value ) {
	const v = clean( value );
	if ( !v || /''|\{\{|\[\[|\bor\b|before|after|earlier|later|circa|\bc\.|\?|\d0s\b|~/i.test( v ) ) { return ''; }
	const years = v.match( /\b(1[89]\d\d|2\d\d\d)\b/g );
	return years && years.length === 1 ? years[ 0 ] : '';
}

/**
 * The year categories editors file water slides under. The infobox doesn't
 * add them, so every page carries them by hand.
 */
function yearCategories( slide ) {
	const out = [];
	const opened = yearOf( slide.opened );
	const closed = PRESENT_TENSE[ slide.status || 'operating' ] ? '' : yearOf( slide.closed );
	if ( opened ) { out.push( '[[Category:Water slides opened in ' + opened + ']]' ); }
	if ( closed ) { out.push( '[[Category:Water slides closed in ' + closed + ']]' ); }
	return out;
}

/**
 * The new article. Only what is known is written (DR-008 §4: ten params, not
 * forty); TemplateData offers the rest in either editor.
 * @param {Object} slide { name, placeholder, class, type, lanes, environment,
 *   containment, exit, section, manufacturer, products: [{ page, name,
 *   variant }], opened, source, closedSource, lat, lon, height, length,
 *   minHeight, minAge, maxAge }
 * @param {Object} park readPark()'s result
 */
function buildArticle( slide, park ) {
	// A descriptive name ("Orange Slide") for one whose real name isn't known.
	// Same spot editors put it by hand: the first thing on the page.
	const lines = [ ( slide.placeholder ? '{{Placeholder title}}' : '' ) + '{{Infobox water slide' ];
	const add = function ( key, value ) {
		const v = value == null ? '' : String( value ).trim();
		if ( v ) { lines.push( pad( key ) + rw.escapeValue( v ) ); }
	};
	const fact = function ( key ) {
		const f = FACTS.filter( function ( x ) { return x.key === key; } )[ 0 ];
		add( f.param, slide[ key ] );
	};
	add( 'name', slide.name );
	add( 'park', rw.parkLink( park ) );
	add( 'location', park.location );
	add( 'state', park.state );
	add( 'country', park.country );
	if ( slide.lat != null && slide.lon != null ) {
		add( 'coord_lat', formatCoord( slide.lat ) );
		add( 'coord_long', formatCoord( slide.lon ) );
	}
	add( 'status', slide.status || 'operating' );
	add( 'section', slide.section );
	add( 'opened', slide.opened );
	add( 'closed', slide.closed );
	add( 'replaced', slide.replaced && productLink( slide.replaced ) );
	add( 'replacement', slide.replacement && productLink( slide.replacement ) );
	add( 'manufacturer', asLink( slide.manufacturer ) );
	// Paired numbered slots, bare name for the first (Module:Infobox/water
	// slide §10.2): a slide built from several products takes one per slot.
	( slide.products || [] ).filter( function ( pr ) { return pr && clean( pr.page ); } )
		.forEach( function ( pr, i ) {
			const n = i === 0 ? '' : String( i + 1 );
			add( 'product' + n, productLink( pr ) );
			add( 'product_variant' + n, pr.variant );
		} );
	add( 'class', slide.class );
	typesOf( slide ).slice( 0, MAX_TYPES ).forEach( function ( t, i ) { add( 'category' + ( i + 1 ), t ); } );
	add( 'number_of_slides', parseInt( slide.lanes, 10 ) > 1 ? String( parseInt( slide.lanes, 10 ) ) : '' );
	fact( 'height' );
	fact( 'length' );
	add( 'environment', slide.environment );
	add( 'containment', slide.containment );
	add( 'exit', slide.exit );
	fact( 'minHeight' );
	fact( 'minAge' );
	fact( 'maxAge' );
	if ( isUS( park ) ) { add( 'units', 'imperial' ); }
	lines.push( '}}' );
	const cats = yearCategories( slide );
	return lines.join( '\n' ) + '\n' + lead( slide, park ) +
		'\n\n==References==\n<references />\n\n{{Navplate park}}\n' +
		( cats.length ? '\n' + cats.join( '\n' ) + '\n' : '' );
}

/**
 * An existing slide's page with `key` (replaced / replacement) set to `link`,
 * so a pair made in two runs still point at each other. Null when the page
 * has no water slide infobox or already names one: what an editor wrote wins.
 */
function linkBack( text, key, link ) {
	const at = rw.findTopLevel( text, [ 'infobox water slide' ] );
	if ( !at.length || !link ) { return null; }
	const tpl = rw.parseTemplate( text, at[ 0 ] );
	if ( !tpl || clean( rw.getParam( tpl, key ) ) ) { return null; }
	const after = [ 'replacement', 'replaced', 'closed', 'opened', 'status' ].filter( function ( k ) {
		return k !== key && rw.getParam( tpl, k ) !== undefined;
	} )[ 0 ];
	rw.setParam( tpl, key, link, after ? { after: after } : undefined );
	return text.slice( 0, tpl.start ) + rw.serialise( tpl ) + text.slice( tpl.end );
}

/** The page title a new slide gets unless the person changes it. */
function defaultTitle( name, park ) {
	return name.trim() + ' (' + park.name + ')';
}

// ── writing the park's table ─────────────────────────────────────────────────

function sortKey( s ) {
	return String( s || '' ).replace( /^the\s+/i, '' ).toLowerCase();
}

function rowSortKey( b ) {
	const first = cellsOf( b, '|' )[ 0 ] || '';
	const link = firstLink( first );
	return sortKey( link ? link.label : cleanCell( first ) );
}

function cleanCell( c ) {
	return c.replace( /\[\[(?:[^|\]]*\|)?([^\]]*)\]\]/g, '$1' ).trim();
}

// A title as MediaWiki compares them: underscores are spaces, the first
// letter's case doesn't count.
function titleKey( t ) {
	const s = String( t || '' ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim();
	return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
}

/**
 * How the page's tables label each type: "[[Kiddie Slide|Kiddie]]" at a park
 * that shortens it, so the rows written here match the ones beside them.
 * @return {Object} type page → label
 */
function typeLabels( text ) {
	const out = {};
	slideTables( text ).forEach( function ( t ) {
		const i = t.columns.indexOf( 'type' );
		if ( i === -1 ) { return; }
		t.rows.forEach( function ( r ) {
			const re = /\[\[([^\]|#]+)\|([^\]]+)\]\]/g;
			let m;
			while ( ( m = re.exec( r.cells[ i ] || '' ) ) ) {
				const target = titleKey( m[ 1 ] );
				if ( !( target in out ) ) { out[ target ] = m[ 2 ].trim(); }
			}
		} );
	} );
	return out;
}

const STATUS_FATE = { 'standing but not operating': 'Standing but not operating', 'in storage': 'Stored' };

/** One cell's wikitext for a column. */
function cellFor( key, slide, labels ) {
	switch ( key ) {
		case 'name':
			return slide.title === slide.name ? '[[' + slide.name + ']]' :
				'[[' + slide.title + '|' + slide.name + ']]';
		case 'manufacturer':
			return asLink( slide.manufacturer ) || '{{Unknown}}';
		case 'class':
			return slide.class ? '[[' + slide.class + ']]' : '{{Unknown}}';
		case 'type':
			// A plain slide has no type, which is not the same as not knowing it.
			return typesOf( slide ).map( function ( t ) {
				const label = labels && labels[ titleKey( t ) ];
				return '[[' + t + ( label && label !== t ? '|' + label : '' ) + ']]';
			} ).join( ' / ' ) || '{{N/A}}';
		case 'opened':
			return clean( slide.opened ) || '{{Unknown}}';
		case 'closed':
			return clean( slide.closed ) || '{{Unknown}}';
		case 'fate':
			return clean( slide.fate ) || STATUS_FATE[ slide.status ] || '{{Unknown}}';
		case 'status': {
			const st = slide.status || 'operating';
			return st.charAt( 0 ).toUpperCase() + st.slice( 1 );
		}
		default:
			return '';
	}
}

// How the table's existing cells are written: "|value" or "| value".
function cellStyle( parsed ) {
	const row = parsed.blocks.filter( function ( b ) { return b.kind === 'row'; } )[ 0 ];
	const line = row && row.lines.filter( function ( l ) { return /^\|[^-}+]/.test( l ); } )[ 0 ];
	return line && /^\| /.test( line ) ? '| ' : '|';
}

function rowBlock( columns, slide, style, labels ) {
	return { kind: 'row', fresh: true, key: sortKey( slide.name ),
		lines: [ '|-' ].concat( columns.map( function ( c ) { return style + cellFor( c, slide, labels ); } ) ) };
}

function serialiseTable( parsed ) {
	const lines = parsed.opener.slice();
	parsed.blocks.forEach( function ( b ) { b.lines.forEach( function ( l ) { lines.push( l ); } ); } );
	lines.push( parsed.closer );
	return lines.join( '\n' );
}

/**
 * Rows added into an existing table, each at its place A–Z. Existing rows keep
 * their order and their text; a lone `|-` with no cells (the Manual of Style's
 * empty-table template) is dropped once there are rows.
 */
function insertIntoTable( tableText, columns, slides, labels ) {
	const parsed = blocks( tableText );
	const style = cellStyle( parsed );
	const fresh = slides.map( function ( s ) { return rowBlock( columns, s, style, labels ); } )
		.sort( function ( a, b ) { return a.key < b.key ? -1 : a.key > b.key ? 1 : 0; } );
	const lastHeader = parsed.blocks.reduce( function ( at, b, i ) { return b.kind === 'header' ? i : at; }, -1 );
	const head = parsed.blocks.slice( 0, lastHeader + 1 );
	const rest = parsed.blocks.slice( lastHeader + 1 ).filter( function ( b ) { return b.kind !== 'empty'; } );
	// A header written without its own `|-` before the first row: keep a
	// separator in front of every row, which is what the existing ones have.
	const merged = [];
	let f = 0;
	rest.forEach( function ( b ) {
		const key = rowSortKey( b );
		while ( f < fresh.length && fresh[ f ].key < key ) { merged.push( fresh[ f++ ] ); }
		merged.push( b );
	} );
	while ( f < fresh.length ) { merged.push( fresh[ f++ ] ); }
	const lines = parsed.opener.slice();
	head.concat( merged ).forEach( function ( b ) {
		if ( b.kind === 'row' && !/^\|-/.test( b.lines[ 0 ] ) ) { lines.push( '|-' ); }
		b.lines.forEach( function ( l ) { lines.push( l ); } );
	} );
	lines.push( parsed.closer );
	return lines.join( '\n' );
}

// ── editing cells in place ──

// A cell segment with its content replaced; its attributes and the spacing
// around the content are kept.
function withContent( seg, content ) {
	const parts = splitTop( seg, '|' );
	const attrs = parts.length > 1 ? parts[ 0 ] + '|' : '';
	const body = parts.length > 1 ? parts.slice( 1 ).join( '|' ) : parts[ 0 ];
	const m = /^(\s*)[\s\S]*?(\s*)$/.exec( body );
	return attrs + m[ 1 ] + content + m[ 2 ];
}

/** Replace the content of a row's index-th cell. False when it has no such cell. */
function setCell( b, index, content, mark ) {
	const m = mark || '|';
	let n = 0;
	for ( let li = 0; li < b.lines.length; li++ ) {
		const l = b.lines[ li ];
		if ( l[ 0 ] !== m || /^\|[-}+]/.test( l ) ) { continue; }
		const segs = splitTop( l.slice( 1 ), m + m );
		if ( index < n + segs.length ) {
			segs[ index - n ] = withContent( segs[ index - n ], content );
			b.lines[ li ] = m + segs.join( m + m );
			return true;
		}
		n += segs.length;
	}
	return false;
}

/** Add cells at the end of a row or header, in the row's own layout. */
function appendCells( b, contents, mark ) {
	const cellLines = b.lines.filter( function ( l ) { return l[ 0 ] === mark && !/^\|[-}+]/.test( l ); } );
	const last = cellLines[ cellLines.length - 1 ];
	if ( !last ) { return; }
	const style = new RegExp( '^\\' + mark + ' ' ).test( last ) ? mark + ' ' : mark;
	const inline = cellLines.some( function ( l ) { return splitTop( l.slice( 1 ), mark + mark ).length > 1; } );
	if ( inline ) {
		const i = b.lines.lastIndexOf( last );
		b.lines[ i ] = last + contents.map( function ( c ) { return ' ' + mark + mark + ' ' + c; } ).join( '' );
	} else {
		const i = b.lines.lastIndexOf( last ) + 1;
		b.lines.splice.apply( b.lines, [ i, 0 ].concat( contents.map( function ( c ) { return style + c; } ) ) );
	}
}

function replaceTable( text, t, fn ) {
	const parsed = blocks( text.slice( t.start, t.end ) );
	fn( parsed );
	return text.slice( 0, t.start ) + serialiseTable( parsed ) + text.slice( t.end );
}

// A table's row for a page, by the first link in its Name cell.
function rowFor( t, parsed, title ) {
	const at = t.columns.indexOf( 'name' );
	return parsed.blocks.filter( function ( b ) {
		if ( b.kind !== 'row' ) { return false; }
		const link = firstLink( cellsOf( b, '|' )[ at ] );
		return !!link && titleKey( link.target ) === titleKey( title );
	} )[ 0 ] || null;
}

/**
 * A closed park's operating table, made a defunct one: "Operating water
 * slides" → "Defunct water slides", with Closed (when the park closed) and
 * Fate columns. Only where the table's own heading says operating.
 */
function convertTable( text, park ) {
	if ( !parkClosed( park ) ) { return text; }
	const t = slideTables( text ).filter( function ( x ) { return x.kind === 'present' && x.ownStatus; } )[ 0 ];
	if ( !t ) { return text; }
	const has = function ( k ) { return t.columns.indexOf( k ) !== -1; };
	const add = [ has( 'closed' ) ? null : 'closed', has( 'fate' ) ? null : 'fate' ].filter( Boolean );
	let out = replaceTable( text, t, function ( parsed ) {
		parsed.blocks.forEach( function ( b ) {
			if ( b.kind === 'header' ) {
				appendCells( b, add.map( function ( k ) { return k === 'closed' ? 'Closed' : 'Fate'; } ), '!' );
			} else if ( b.kind === 'row' ) {
				appendCells( b, add.map( function ( k ) {
					return k === 'closed' ? clean( park.closed ) || '{{Unknown}}' : '{{Unknown}}';
				} ), '|' );
			}
		} );
	} );
	const h = t.heading;
	const title = h.title.replace( WORDS.present, function ( w ) {
		return w.charAt( 0 ) === w.charAt( 0 ).toUpperCase() ? 'Defunct' : 'defunct';
	} );
	const marks = '='.repeat( h.level );
	out = out.slice( 0, h.start ) + marks + title + marks + out.slice( h.end );
	return out;
}

// Dialog field → the column it fills.
const SYNC_COLUMNS = { class: 'class', types: 'type', opened: 'opened', manufacturer: 'manufacturer',
	closed: 'closed', fate: 'fate' };

/**
 * The park's rows for slides the table already listed, brought into line
 * with what was changed in the dialog. Only the fields named in each slide's
 * `changed` are written, so a cell the person never touched keeps its text.
 */
function syncRows( text, slides, labels ) {
	let out = text;
	slides.forEach( function ( s ) {
		const fields = ( s.changed || [] ).filter( function ( f ) { return SYNC_COLUMNS[ f ]; } );
		if ( !fields.length ) { return; }
		const t = slideTables( out ).filter( function ( x ) {
			return x.rows.some( function ( r ) {
				const link = firstLink( r.cells[ x.columns.indexOf( 'name' ) ] );
				return !!link && titleKey( link.target ) === titleKey( s.title );
			} );
		} )[ 0 ];
		if ( !t ) { return; }
		out = replaceTable( out, t, function ( parsed ) {
			const b = rowFor( t, parsed, s.title );
			if ( !b ) { return; }
			fields.forEach( function ( f ) {
				const i = t.columns.indexOf( SYNC_COLUMNS[ f ] );
				if ( i !== -1 ) { setCell( b, i, cellFor( SYNC_COLUMNS[ f ], s, labels ) ); }
			} );
		} );
	} );
	return out;
}

/**
 * Every link to `from` on the page pointed at `to`, its label kept: the page
 * a table row named is being made under another title.
 */
function retarget( text, from, to ) {
	const key = titleKey( from );
	return text.replace( /\[\[([^\]|#]+)(#[^\]|]*)?(?:\|([^\]]*))?\]\]/g, function ( all, target, anchor, label ) {
		if ( titleKey( target ) !== key ) { return all; }
		const shown = label !== undefined ? label : target.trim();
		return '[[' + to + ( anchor || '' ) + ( shown === to ? '' : '|' + shown ) + ']]';
	} );
}

const SLIDE_COLUMNS = [ 'name', 'manufacturer', 'class', 'type', 'opened' ];
const SLIDE_HEADERS = [ 'Name', 'Manufacturer', 'Class', 'Type', 'Opened' ];
const FORMER_COLUMNS = SLIDE_COLUMNS.concat( [ 'closed', 'fate' ] );
const FORMER_HEADERS = SLIDE_HEADERS.concat( [ 'Closed', 'Fate' ] );

function newTable( slides, former, labels ) {
	const headers = former ? FORMER_HEADERS : SLIDE_HEADERS;
	const head = '{| class="wikitable sortable"\n' + headers.map( function ( h ) { return '!' + h; } ).join( '\n' ) + '\n|}';
	return insertIntoTable( head, former ? FORMER_COLUMNS : SLIDE_COLUMNS, slides, labels );
}

// Headings that come after operating water slides in the Manual of Style's
// order, so a new section goes in front of the first of them.
const LATER = /standing but not operating|sbno|defunct|former|past|closed|removed|relocated|storage|references|notes|external links|see also|gallery/i;
const END = /references|notes|external links|see also|gallery|sources|further reading/i;

/**
 * Where a new water slide section goes, and at what level.
 * @return {{ at: number, level: number, title: string }}
 */
function sectionPlace( text ) {
	const hs = headings( text );
	// The two-level form: ==Operating== with the types under it.
	const parent = hs.filter( function ( h ) {
		return h.level === 2 && WORDS.present.test( h.title ) && !WORDS.past.test( h.title ) &&
			!WORDS.slide.test( h.title ) && !WORDS.other.test( h.title );
	} )[ 0 ];
	if ( parent ) {
		const next = hs.filter( function ( h ) { return h.start > parent.start && h.level <= 2; } )[ 0 ];
		return { at: next ? next.start : footerAt( text ), level: 3, title: 'Water slides' };
	}
	const later = hs.filter( function ( h ) { return h.level === 2 && LATER.test( h.title ); } )[ 0 ];
	return { at: later ? later.start : footerAt( text ), level: 2, title: 'Operating water slides' };
}

/**
 * Where a new defunct water slide section goes: under ==Defunct== in the
 * two-level form, else after the last past-tense section, else before the
 * references.
 */
function formerPlace( text ) {
	const hs = headings( text );
	const parent = hs.filter( function ( h ) {
		return h.level === 2 && WORDS.former.test( h.title ) && !WORDS.slide.test( h.title ) && !WORDS.other.test( h.title );
	} )[ 0 ];
	const endOf = function ( h ) {
		const next = hs.filter( function ( x ) { return x.start > h.start && x.level <= h.level; } )[ 0 ];
		return next ? next.start : footerAt( text );
	};
	if ( parent ) { return { at: endOf( parent ), level: 3, title: 'Water slides' }; }
	const past = hs.filter( function ( h ) { return h.level === 2 && WORDS.former.test( h.title ) && !END.test( h.title ); } ).pop();
	if ( past ) { return { at: endOf( past ), level: 2, title: 'Defunct water slides' }; }
	const end = hs.filter( function ( h ) { return h.level === 2 && END.test( h.title ); } )[ 0 ];
	return { at: end ? end.start : footerAt( text ), level: 2, title: 'Defunct water slides' };
}

// Where the page's content ends: before {{Park footer}}, categories and the
// like, else at the very end.
function footerAt( text ) {
	const m = /^(\{\{\s*(park footer|navplate|navbox|reflist|DEFAULTSORT)|\[\[\s*category\s*:)/im.exec( text );
	return m ? m.index : text.length;
}

// Which table a new slide's row belongs in, by its status.
function tableKindFor( slide ) {
	const st = slide.status || 'operating';
	if ( st === 'operating' ) { return 'present'; }
	if ( st === 'standing but not operating' ) { return 'sbno'; }
	if ( st === 'in storage' ) { return 'storage'; }
	return 'former';
}

function insertSection( text, place, block ) {
	const marks = '='.repeat( place.level );
	let before = text.slice( 0, place.at ).replace( /\s*$/, '' );
	const after = text.slice( place.at ).replace( /^\s*/, '' );
	before = before ? before + '\n\n' : '';
	return before + marks + place.title + marks + '\n' + block + ( after ? '\n\n' + after : '\n' );
}

/**
 * Add new slides' rows to the park page: an operating one into its operating
 * water slides table, a former one into its defunct (or standing, or stored)
 * table; a missing table is made, in its own section.
 * @return {string} the whole page
 */
function addToPark( text, slides, labels ) {
	if ( !slides.length ) { return text; }
	const lab = labels || typeLabels( text );
	const groups = { present: [], former: [], sbno: [], storage: [] };
	slides.forEach( function ( s ) { groups[ tableKindFor( s ) ].push( s ); } );
	let out = text;
	[ 'present', 'sbno', 'storage', 'former' ].forEach( function ( kind ) {
		const list = groups[ kind ];
		if ( !list.length ) { return; }
		const all = slideTables( out );
		const t = all.filter( function ( x ) { return x.kind === kind; } )[ 0 ] ||
			( kind === 'sbno' || kind === 'storage' ? all.filter( function ( x ) { return x.kind === 'former'; } )[ 0 ] : null );
		if ( t ) {
			out = out.slice( 0, t.start ) +
				insertIntoTable( out.slice( t.start, t.end ), t.columns, list, lab ) + out.slice( t.end );
			return;
		}
		const former = kind !== 'present';
		out = insertSection( out, former ? formerPlace( out ) : sectionPlace( out ), newTable( list, former, lab ) );
	} );
	return out;
}

/**
 * Everything one Create does to the park page, in order: links to rows made
 * under another title follow them, a closed park's operating table becomes a
 * defunct one, rows already there take what was changed in the dialog, and
 * new slides get rows.
 * @param {string} text
 * @param {Array} slides every slide made: { title, tableTitle, fromTable,
 *   changed, … }
 * @param {Object} park readPark()'s result
 * @return {string} the whole page
 */
function updatePark( text, slides, park ) {
	let out = text;
	slides.forEach( function ( s ) {
		if ( s.fromTable && s.tableTitle && titleKey( s.tableTitle ) !== titleKey( s.title ) ) {
			out = retarget( out, s.tableTitle, s.title );
		}
	} );
	out = convertTable( out, park );
	const labels = typeLabels( out );
	out = syncRows( out, slides.filter( function ( s ) { return s.fromTable; } ), labels );
	return addToPark( out, slides.filter( function ( s ) { return !s.fromTable; } ), labels );
}

module.exports = {
	vocabulary: vocabulary,
	readPark: readPark,
	parkClosed: parkClosed,
	tableEntries: tableEntries,
	closedParkTable: closedParkTable,
	parkRefs: parkRefs,
	buildArticle: buildArticle,
	linkBack: linkBack,
	productLink: productLink,
	defaultTitle: defaultTitle,
	addToPark: addToPark,
	updatePark: updatePark,
	formatCoord: formatCoord,
	sourceProblem: sourceProblem,
	factProblem: factProblem,
	archiveParts: archiveParts,
	isUS: isUS,
	FACTS: FACTS,
	MAX_TYPES: MAX_TYPES,
	fateStatus: fateStatus,
	titleKey: titleKey,
	// exposed for the harness
	lead: lead,
	citation: citation,
	slideTables: slideTables,
	insertIntoTable: insertIntoTable,
	sectionPlace: sectionPlace,
	formerPlace: formerPlace,
	convertTable: convertTable,
	syncRows: syncRows,
	retarget: retarget,
	typeLabels: typeLabels,
	yearOf: yearOf
};
