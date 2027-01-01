/**
 * rename-wikitext.js — pure wikitext logic for Gadget:RenameDialog
 *
 * No mw, no DOM: the harness runs it under node. What a rename changes:
 *
 *   readAttraction()  the current name, opening year and park link, from the
 *                     article's main infobox.
 *   renameArticle()   the infobox's name family (the old name closed off, the
 *                     new one added as the next slot), the first line, and a
 *                     sentence saying when it was renamed.
 *   renamePark()      the same for the park's own article.
 *                     Either with correction: true fixes a name that was wrong:
 *                     the current slot and first line change, nothing is added.
 *   relinkArticle()   an attraction whose park was renamed: its infobox and
 *                     first line link the park as it is now.
 *   renameRows()      the park page's table rows, relabelled and put back in
 *                     A–Z order when the table was in it.
 *   suggestTitles()   the title it moves to; requalify() the same for
 *                     "Name (Park)" when only the park's name changed.
 *
 * Products and manufacturers go through the same functions with a profile
 * (PROFILES.manufacturer): a product is read like an attraction whose
 * "park" is its manufacturer= link, and a manufacturer like a park. Their
 * names are only ever corrected, and three more helpers follow them:
 *   makerCategories() the categories named after a manufacturer's title.
 *   recategorise()    [[Category:]] links and {{product category}} params
 *                     moved to the new category names.
 *   requalifyLinks()  "X (Old product)" links on the manufacturer's own page,
 *                     red links included.
 *
 * The infobox is edited with relocate-wikitext.js's splice helpers, so only
 * the name params move and everything else keeps its layout.
 */
'use strict';

const rw = require( './relocate-wikitext.js' );

// The infobox a rename edits: the one describing where the attraction is now.
// Its {{infobox past}} blocks keep the names it had at earlier parks.
const MAIN_NAMES = [ 'infobox ride', 'infobox roller coaster', 'infobox water slide', 'infobox coaster multitrack' ];
const PARK_INFOBOXES = [ 'infobox amusement park', 'infobox park', 'infobox water park' ];
const PRODUCT_INFOBOXES = [ 'infobox coaster product', 'infobox ride product', 'infobox water slide product' ];
const MAKER_INFOBOXES = [ 'infobox manufacturer' ];
const PAST_NAME = 'infobox past';

// What a row and its head are on each kind of page. suffix is what a title's
// qualifier adds after the head's name: "Twister (Heinz Fähtz product)".
const PROFILES = {
	park: { rowBoxes: MAIN_NAMES, headBoxes: PARK_INFOBOXES, param: 'park', suffix: '' },
	manufacturer: { rowBoxes: PRODUCT_INFOBOXES, headBoxes: MAKER_INFOBOXES, param: 'manufacturer', suffix: ' product' }
};
const NAME_FAMILY = /^name(\d+)(From|To)?$/;

const MONTHS = [ 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
	'September', 'October', 'November', 'December' ];

/** A title as MediaWiki compares them: underscores are spaces, first letter up. */
function titleKey( t ) {
	const s = String( t == null ? '' : t ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim();
	return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
}

/** A value as a reader sees it: link labels, no markup, no refs. */
function plain( value ) {
	return String( value || '' )
		.replace( /<ref\b[^>]*\/>/gi, '' )
		.replace( /<ref\b[\s\S]*?<\/ref\s*>/gi, '' )
		.replace( /<!--[\s\S]*?-->/g, '' )
		.replace( /\[\[(?:[^|\]]*\|)?([^\]]*)\]\]/g, '$1' )
		.replace( /\{\{[^{}]*\}\}/g, '' )
		.replace( /<[^>]+>/g, '' )
		.replace( /'{2,}/g, '' )
		.replace( /\s+/g, ' ' )
		.trim();
}

function sameName( a, b ) {
	return plain( a ).toLowerCase() === plain( b ).toLowerCase();
}

/** [[Target|Label]] → { target, label } for the first link in a value. */
function firstLink( value ) {
	const m = /\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/.exec( value || '' );
	if ( !m ) { return null; }
	return { target: titleKey( m[ 1 ] ), label: ( m[ 2 ] || m[ 1 ] ).trim(), text: m[ 0 ], index: m.index };
}

function yearOf( value ) {
	const m = /\b(1[6-9]\d\d|20\d\d)\b/.exec( plain( value ) );
	return m ? m[ 1 ] : '';
}

/**
 * The date as typed, read for the two places it goes: the year for the
 * infobox, the phrase for the sentence. Null when there's no year in it.
 *   "26 September 2026" → "On 26 September 2026"
 *   "September 2026"    → "In September 2026"
 *   "2026-09-26"        → "On 26 September 2026"
 *   "2026"              → "In 2026"
 */
function readDate( value ) {
	const v = plain( value );
	const iso = /^(\d{4})-(\d\d)(?:-(\d\d))?$/.exec( v );
	if ( iso ) {
		const month = MONTHS[ Number( iso[ 2 ] ) - 1 ];
		if ( !month ) { return null; }
		return iso[ 3 ] ?
			{ year: iso[ 1 ], phrase: 'On ' + Number( iso[ 3 ] ) + ' ' + month + ' ' + iso[ 1 ] } :
			{ year: iso[ 1 ], phrase: 'In ' + month + ' ' + iso[ 1 ] };
	}
	const year = yearOf( v );
	if ( !year ) { return null; }
	const monthRe = new RegExp( '\\b(' + MONTHS.join( '|' ) + ')\\b', 'i' );
	const mm = monthRe.exec( v );
	const day = /\b([0-3]?\d)(?:st|nd|rd|th)?\b/.exec( v.replace( year, '' ) );
	if ( mm ) {
		const month = MONTHS.filter( function ( x ) { return x.toLowerCase() === mm[ 1 ].toLowerCase(); } )[ 0 ];
		if ( day && Number( day[ 1 ] ) >= 1 && Number( day[ 1 ] ) <= 31 ) {
			return { year: year, phrase: 'On ' + Number( day[ 1 ] ) + ' ' + month + ' ' + year };
		}
		return { year: year, phrase: 'In ' + month + ' ' + year };
	}
	return { year: year, phrase: 'In ' + year };
}

// ── the article ──────────────────────────────────────────────────────────────

function mainInfobox( text, names ) {
	const at = rw.findTopLevel( text, names || MAIN_NAMES );
	if ( !at.length ) { return { error: 'noinfobox' }; }
	if ( at.length > 1 ) { return { error: 'several' }; }
	return { tpl: rw.parseTemplate( text, at[ 0 ] ) };
}

/**
 * The name family as slots, oldest first: { n, name, from, to, keys }.
 * A bare |name= is slot 1 when |name1= is absent, as
 * Module:Infobox/common.getHistoryData reads it; keys says which params hold
 * each part, so a value is written back where the article keeps it.
 */
function nameSlots( tpl ) {
	const slots = {};
	const slot = function ( n ) {
		if ( !slots[ n ] ) { slots[ n ] = { n: n, name: '', from: '', to: '', keys: {} }; }
		return slots[ n ];
	};
	let bare = null;
	tpl.params.forEach( function ( p ) {
		if ( !p.key ) { return; }
		if ( p.key === 'name' ) { bare = p.value; return; }
		const m = NAME_FAMILY.exec( p.key );
		if ( !m ) { return; }
		const s = slot( Number( m[ 1 ] ) );
		const part = m[ 2 ] === 'From' ? 'from' : m[ 2 ] === 'To' ? 'to' : 'name';
		s[ part ] = p.value.trim();
		s.keys[ part ] = p.key;
	} );
	if ( bare !== null && !( slots[ 1 ] && slots[ 1 ].keys.name ) ) {
		const s = slot( 1 );
		s.name = bare.trim();
		s.keys.name = 'name';
	}
	return Object.keys( slots ).map( Number ).sort( function ( a, b ) { return a - b; } )
		.map( function ( n ) { return slots[ n ]; } );
}

/** The slot in force now: the highest numbered one with a name. */
function currentSlot( slots ) {
	const named = slots.filter( function ( s ) { return s.name; } );
	return named.length ? named[ named.length - 1 ] : null;
}

/**
 * What a rename needs to know about an article.
 * @return {Object} { error } or { name, opened, park, placeholder }
 *   park: the infobox's park link as { target, label }, or null
 */
function readAttraction( text, profile ) {
	const pr = profile || PROFILES.park;
	const box = mainInfobox( text, pr.rowBoxes );
	if ( box.error ) { return box; }
	const cur = currentSlot( nameSlots( box.tpl ) );
	if ( !cur ) { return { error: 'noname' }; }
	const park = rw.getParam( box.tpl, pr.param );
	return {
		name: plain( cur.name ),
		opened: rw.getParam( box.tpl, 'opened' ) || '',
		park: park ? firstLink( park ) : null,
		// A product may credit two firms: every link, for finding the one renamed.
		links: allLinks( park ),
		placeholder: /\{\{\s*[Pp]laceholder title\s*[|}]/.test( text )
	};
}

function allLinks( value ) {
	const out = [];
	const re = /\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]/g;
	let m;
	while ( ( m = re.exec( value || '' ) ) ) {
		out.push( { target: titleKey( m[ 1 ] ), label: ( m[ 2 ] || m[ 1 ] ).trim(), text: m[ 0 ], index: m.index } );
	}
	return out;
}

/**
 * Close off the current name and add the new one as the next slot, the way
 * renamed articles already record it:
 *   |name      = Aqua Tube        (kept: the alias is slot 1)
 *   |name1From = 2013             (the opening year, when the slot had none)
 *   |name1To   = 2026
 *   |name2     = Spiral Tube
 *   |name2From = 2026
 *   |name2To   = present
 * A From or To already written is left alone, unless the To says "present".
 * @return {Array<string>} the params written, as "key = value"
 */
function addName( tpl, newName, year, openedYear ) {
	const slots = nameSlots( tpl );
	const cur = currentSlot( slots );
	const written = [];
	// Each new param goes after the last one of the family in the source, so
	// the family stays together however the article ordered it.
	// A |name= is part of it only when it is slot 1.
	const bareIsSlot = slots[ 0 ] && slots[ 0 ].keys.name === 'name';
	let last = null;
	tpl.params.forEach( function ( p ) {
		if ( p.key && ( ( p.key === 'name' && bareIsSlot ) || NAME_FAMILY.test( p.key ) ) ) { last = p.key; }
	} );
	const put = function ( key, value ) {
		const had = tpl.params.some( function ( p ) { return p.key === key; } );
		rw.setParam( tpl, key, value, had ? undefined : { after: last } );
		if ( !had ) { last = key; }
		written.push( key + ' = ' + value );
	};
	const n = cur.n;
	if ( !cur.from && n === 1 && openedYear ) { put( 'name1From', openedYear ); }
	if ( !cur.to || /^present$/i.test( cur.to ) ) { put( 'name' + n + 'To', year ); }
	const next = n + 1;
	put( 'name' + next, rw.escapeValue( newName ) );
	put( 'name' + next + 'From', year );
	put( 'name' + next + 'To', 'present' );
	// A |name= beside numbered slots isn't read, but a park often repeats its
	// current name there: kept in step so the source doesn't contradict itself.
	const bare = rw.getParam( tpl, 'name' );
	if ( !bareIsSlot && bare && sameName( bare, cur.name ) ) {
		rw.setParam( tpl, 'name', rw.escapeValue( newName ) );
		written.push( 'name = ' + newName );
	}
	return written;
}

/**
 * The first paragraph of prose after the infoboxes: a line starting with
 * bold or a letter. A template, file, table, heading or category is not it.
 * @return {?{start:number,end:number,text:string}}
 */
function findLead( text, from ) {
	let at = from;
	rw.findTopLevel( text, [ PAST_NAME ] ).forEach( function ( p ) {
		const t = rw.parseTemplate( text, p );
		if ( t && t.end > at ) { at = t.end; }
	} );
	const m = /^(?:'''|[A-Za-z0-9"(]).*$/m.exec( text.slice( at ) );
	if ( !m ) { return null; }
	const start = at + m.index;
	let end = start + m[ 0 ].length;
	const cont = /^(\n(?![\n{|=[*#:<]).*)*/.exec( text.slice( end ) );
	if ( cont ) { end += cont[ 0 ].length; }
	return { start: start, end: end, text: text.slice( start, end ) };
}

// "'''A'''", "'''A''' and '''B'''", "'''A''', '''B''' and '''C'''"
function joinNames( names ) {
	const bold = names.map( function ( n ) { return "'''" + n + "'''"; } );
	return bold.length < 2 ? bold.join( '' ) :
		bold.slice( 0, -1 ).join( ', ' ) + ' and ' + bold[ bold.length - 1 ];
}

function splitNames( list ) {
	return list.split( /\s*,\s*|\s+and\s+/ ).map( function ( s ) {
		return s.replace( /^'+|'+$/g, '' ).trim();
	} ).filter( Boolean );
}

/**
 * The lead with the new name in bold and the old one after it in brackets.
 * An earlier "(formerly …)" or ", formerly known as …," gains the old name,
 * newest first. With park, a link to park.from in the lead goes to park.to:
 * the lead says where it is now.
 * @return {{text: string, found: boolean, plural: boolean}}
 */
function renameLead( lead, oldName, newName, park ) {
	let out = lead;
	const bolds = [];
	const re = /'''(.+?)'''/g;
	let m;
	while ( ( m = re.exec( lead ) ) ) { bolds.push( { index: m.index, text: m[ 0 ], inner: m[ 1 ] } ); }
	const hit = bolds.filter( function ( b ) { return sameName( b.inner, oldName ); } )[ 0 ] ||
		( bolds[ 0 ] && bolds[ 0 ].index === 0 ? bolds[ 0 ] : null );
	let found = false;
	let plural = false;
	if ( hit ) {
		found = true;
		const after = lead.slice( hit.index + hit.text.length );
		const brackets = /^ \(formerly(?: known as)? ([^)]*)\)/.exec( after );
		const known = /^, formerly known as (.+?),/.exec( after );
		let rest = after;
		let former = [ plain( hit.inner ) ];
		let shape = 'brackets';
		if ( brackets ) {
			former = former.concat( splitNames( brackets[ 1 ] ) );
			rest = after.slice( brackets[ 0 ].length );
		} else if ( known ) {
			former = former.concat( splitNames( known[ 1 ] ) );
			rest = after.slice( known[ 0 ].length );
			shape = 'known';
		}
		plural = /^\s*(are|were)\b/.test( rest );
		const named = "'''" + newName + "'''" + ( shape === 'known' ?
			', formerly known as ' + joinNames( former ) + ',' :
			' (formerly ' + joinNames( former ) + ')' );
		out = lead.slice( 0, hit.index ) + named + rest;
	}
	if ( park ) { out = relinkLinks( out, park ); }
	return { text: out, found: found, plural: plural };
}

/**
 * The lead with the wrong name swapped for the right one: no "formerly", and
 * one already there stays. same: the lead already has the right name.
 * "The '''Reef'''" corrected to "The Reef" doesn't say "The" twice.
 * @return {{text: string, found: boolean, same: boolean}}
 */
function correctLead( lead, oldName, newName, park ) {
	const bolds = [];
	const re = /'''(.+?)'''/g;
	let m;
	while ( ( m = re.exec( lead ) ) ) { bolds.push( { index: m.index, text: m[ 0 ], inner: m[ 1 ] } ); }
	const hit = bolds.filter( function ( b ) { return sameName( b.inner, oldName ) || plain( b.inner ) === newName; } )[ 0 ] ||
		( bolds[ 0 ] && bolds[ 0 ].index === 0 ? bolds[ 0 ] : null );
	let out = lead;
	const same = !!hit && plain( hit.inner ) === newName;
	if ( hit && !same ) {
		const before = lead.slice( 0, hit.index );
		const start = /^the $/i.test( before ) && /^the\s/i.test( newName ) ? 0 : hit.index;
		out = lead.slice( 0, start ) + "'''" + newName + "'''" + lead.slice( hit.index + hit.text.length );
	}
	if ( park ) { out = relinkLinks( out, park ); }
	return { text: out, found: !!hit, same: same };
}

/** Whether a title is one the park went by: park.from is a title or a list. */
function isParkTitle( park, title ) {
	return [].concat( park.from ).some( function ( t ) { return titleKey( t ) === titleKey( title ); } );
}

// Every link to the park under an old title, as it is linked now.
function relinkLinks( s, park ) {
	return s.replace( /\[\[([^\]|#]+)(\|[^\]]*)?\]\]/g, function ( all, target ) {
		return isParkTitle( park, target ) ? parkLink( park.to ) : all;
	} );
}

/** [[Title]], or [[Title (Qualifier)|Title]] so the reader sees the name. */
function parkLink( title ) {
	const m = /^(.*?) \([^)]*\)$/.exec( title );
	return m ? '[[' + title + '|' + m[ 1 ] + ']]' : '[[' + title + ']]';
}

/**
 * The source as a ref, laid out as VisualEditor's citation tool writes it.
 * Never in the infobox (DR-008 §7): it goes on the sentence it supports.
 * @param {?Object} source { url, title, website, date, accessDate }
 */
function citation( source ) {
	const url = source && plain( source.url );
	if ( !url ) { return ''; }
	const parts = [ 'Cite web' ];
	const add = function ( key, value ) {
		const v = String( value || '' ).trim();
		if ( v ) { parts.push( key + '=' + rw.escapeValue( v ) ); }
	};
	add( 'date', source.date );
	add( 'title', source.title );
	add( 'url', url );
	add( 'access-date', source.accessDate );
	add( 'website', source.website );
	return '<ref>{{' + parts.join( ' |' ) + '}}</ref>';
}

/** Whether a source can be written: '' if so, else what to fix. */
function sourceProblem( source ) {
	const url = source && plain( source.url );
	if ( !url ) {
		return source && ( plain( source.title ) || plain( source.website ) ) ? 'Add the source’s address.' : '';
	}
	if ( !/^https?:\/\/[^\s/]+\.[^\s]+$/i.test( url ) ) { return 'The address should start with https://.'; }
	if ( !plain( source.title ) ) { return 'Add the source’s title, as the page itself gives it.'; }
	return '';
}

/**
 * "In 2026, Aqua Tube was renamed Spiral Tube as part of the park's rebrand."
 * The reason is the person's own words, finishing the sentence.
 */
function sentence( opts ) {
	const d = readDate( opts.date );
	if ( !d ) { return ''; }
	const reason = String( opts.reason || '' ).trim().replace( /[\s.]+$/, '' );
	return d.phrase + ', ' + opts.oldName + ' ' + ( opts.plural ? 'were' : 'was' ) + ' renamed ' +
		opts.newName + ( reason ? ' ' + reason : '' ) + '.' + citation( opts.source );
}

const HEADING = /^(={2,6})\s*(.+?)\s*\1\s*$/gm;

function headings( text ) {
	const out = [];
	let m;
	HEADING.lastIndex = 0;
	while ( ( m = HEADING.exec( text ) ) ) {
		out.push( { start: m.index, end: m.index + m[ 0 ].length, level: m[ 1 ].length, title: m[ 2 ] } );
	}
	return out;
}

/**
 * Add a paragraph where an article tells its story: at the end of its
 * History section, or, with none, at the end of the opening text before the
 * first heading.
 * @return {{text: string, where: 'history'|'intro'}}
 */
function addParagraph( text, para, from ) {
	const hs = headings( text ).filter( function ( h ) { return h.start >= from; } );
	const history = hs.filter( function ( h ) { return /^history$/i.test( plain( h.title ) ); } )[ 0 ];
	let at;
	let where = 'intro';
	if ( history ) {
		where = 'history';
		const next = hs.filter( function ( h ) { return h.start > history.start && h.level <= history.level; } )[ 0 ];
		at = next ? next.start : text.length;
	} else if ( hs.length ) {
		at = hs[ 0 ].start;
	} else {
		const tail = /^(?:\{\{\s*[Nn]avplate|\[\[\s*[Cc]ategory:|<references)/m.exec( text.slice( from ) );
		at = tail ? from + tail.index : text.length;
	}
	const before = text.slice( 0, at ).replace( /\s+$/, '' );
	const after = text.slice( at ).replace( /^\s+/, '' );
	return { text: before + '\n\n' + para + ( after ? '\n\n' + after : '\n' ), where: where };
}

/**
 * Everything one rename does to its article.
 *
 * @param {string} text
 * @param {Object} r
 * @param {string} r.newName
 * @param {string} r.date        as typed: "2026", "26 September 2026"
 * @param {string} [r.reason]    finishes the sentence: "as part of …"
 * @param {Object} [r.source]    for the sentence's ref
 * @param {Object} [r.park]      { from, to }: the park's old title, or a list
 *                               of them, and its title now
 * @param {boolean} [r.sentence] false leaves the sentence out
 * @param {boolean} [r.correction] the old name was a mistake: see correct()
 * @param {Object} [r.profile]   PROFILES.manufacturer for a product
 * @return {Object} { error } or { text, names, lead, leadSame, park, paragraph, where }
 *   names: params written; lead: { before, after } or null when the name
 *   wasn't found in it, or leadSame when it already reads right; park: whether
 *   the infobox link changed
 */
function renameArticle( text, r ) {
	const pr = r.profile || PROFILES.park;
	return rename( text, r, pr.rowBoxes, pr.param );
}

/** renameArticle() for the park's (or manufacturer's) own article. */
function renamePark( text, r ) {
	const pr = r.profile || PROFILES.park;
	return rename( text, Object.assign( {}, r, { park: null } ), pr.headBoxes, pr.param );
}

/**
 * The old name was a mistake, so it isn't history: the current slot takes the
 * right name, with no new slot, date or sentence. An article that already has
 * the right name comes back unchanged, for when only its title was wrong.
 */
function correct( text, r, infoboxes, param ) {
	const box = mainInfobox( text, infoboxes );
	if ( box.error ) { return box; }
	const tpl = box.tpl;
	const cur = currentSlot( nameSlots( tpl ) );
	if ( !cur ) { return { error: 'noname' }; }
	const oldName = plain( cur.name );
	const newName = String( r.newName || '' ).trim();
	if ( !newName ) { return { error: 'noname' }; }

	const names = [];
	if ( newName !== oldName ) {
		rw.setParam( tpl, cur.keys.name, rw.escapeValue( newName ) );
		names.push( cur.keys.name + ' = ' + newName );
		const bare = rw.getParam( tpl, 'name' );
		if ( cur.keys.name !== 'name' && bare && sameName( bare, cur.name ) ) {
			rw.setParam( tpl, 'name', rw.escapeValue( newName ) );
			names.push( 'name = ' + newName );
		}
	}
	const parkChanged = r.park ? relinkInfobox( tpl, r.park, param ) : false;
	const boxText = rw.serialise( tpl );
	let out = text.slice( 0, tpl.start ) + boxText + text.slice( tpl.end );

	let lead = null;
	let leadSame = false;
	const found = findLead( out, tpl.start + boxText.length );
	if ( found ) {
		const done = correctLead( found.text, oldName, newName, r.park );
		leadSame = done.same;
		if ( done.text !== found.text ) {
			lead = { before: found.text, after: done.text };
			out = out.slice( 0, found.start ) + done.text + out.slice( found.end );
		}
	}
	return { text: out, oldName: oldName, names: names, lead: lead, leadSame: leadSame, park: parkChanged,
		paragraph: '', where: '' };
}

function rename( text, r, infoboxes, param ) {
	if ( r.correction ) { return correct( text, r, infoboxes, param ); }
	const box = mainInfobox( text, infoboxes );
	if ( box.error ) { return box; }
	const tpl = box.tpl;
	const cur = currentSlot( nameSlots( tpl ) );
	if ( !cur ) { return { error: 'noname' }; }
	const d = readDate( r.date );
	if ( !d ) { return { error: 'nodate' }; }
	const oldName = plain( cur.name );
	const newName = String( r.newName || '' ).trim();
	if ( !newName ) { return { error: 'noname' }; }
	if ( sameName( oldName, newName ) ) { return { error: 'samename' }; }

	const names = addName( tpl, newName, d.year, yearOf( rw.getParam( tpl, 'opened' ) ) );
	let parkChanged = false;
	if ( r.park ) { parkChanged = relinkInfobox( tpl, r.park, param ); }
	let out = text.slice( 0, tpl.start ) + rw.serialise( tpl ) + text.slice( tpl.end );
	const boxEnd = tpl.start + rw.serialise( tpl ).length;

	let lead = null;
	let plural = false;
	const found = findLead( out, boxEnd );
	if ( found ) {
		const done = renameLead( found.text, oldName, newName, r.park );
		plural = done.plural;
		if ( done.found || done.text !== found.text ) {
			lead = done.found ? { before: found.text, after: done.text } : null;
			out = out.slice( 0, found.start ) + done.text + out.slice( found.end );
		}
	}

	let paragraph = '';
	let where = '';
	if ( r.sentence !== false ) {
		paragraph = sentence( { date: r.date, oldName: oldName, newName: newName, plural: plural,
			reason: r.reason, source: r.source } );
		const placed = addParagraph( out, paragraph, boxEnd );
		out = placed.text;
		where = placed.where;
	}
	return { text: out, oldName: oldName, names: names, lead: lead, park: parkChanged,
		paragraph: paragraph, where: where };
}

// The infobox's park= (or manufacturer=) links that use an old title.
// Anything else in the value stays, a second firm included.
function relinkInfobox( tpl, park, param ) {
	const key = param || 'park';
	const value = rw.getParam( tpl, key ) || '';
	const after = relinkLinks( value, park );
	if ( after === value ) { return false; }
	rw.setParam( tpl, key, after );
	return true;
}

/**
 * An attraction that keeps its name when its park is renamed: the infobox and
 * the first line link the park as it is now, since both say where it is.
 * The rest of the article is about what happened, so it is left alone.
 *
 * @param {string} text
 * @param {Object} park { from, to } as renameArticle() takes it
 * @param {Object} [profile] PROFILES.manufacturer for a product
 * @return {Object} { error } or { text, park, lead }
 *   park: whether the infobox link changed; lead: { before, after } or null
 */
function relinkArticle( text, park, profile ) {
	const pr = profile || PROFILES.park;
	const box = mainInfobox( text, pr.rowBoxes );
	if ( box.error ) { return box; }
	const tpl = box.tpl;
	const parkChanged = relinkInfobox( tpl, park, pr.param );
	const boxText = rw.serialise( tpl );
	let out = text.slice( 0, tpl.start ) + boxText + text.slice( tpl.end );
	let lead = null;
	const found = findLead( out, tpl.start + boxText.length );
	if ( found ) {
		const after = relinkLinks( found.text, park );
		if ( after !== found.text ) {
			lead = { before: found.text, after: after };
			out = out.slice( 0, found.start ) + after + out.slice( found.end );
		}
	}
	return { text: out, park: parkChanged, lead: lead };
}

// "Name (Qualifier)", and for a product "Name (Maker product)": the name and
// what names its head. "(Heinz Fähtz)" and "(ETF Product)" count too.
function splitQualifier( title, suffix ) {
	const m = suffix ? /^(.+) \((.+?)(?: [Pp]roduct)?\)$/.exec( titleKey( title ) ) :
		/^(.+) \(([^)]+)\)$/.exec( titleKey( title ) );
	return m ? { base: m[ 1 ], head: m[ 2 ] } : null;
}

function namesHead( names, qualifier ) {
	return names.some( function ( n ) {
		return sameName( n, qualifier ) || sameName( String( n ).replace( /\s*\([^)]*\)$/, '' ), qualifier );
	} );
}

/**
 * "Bombora (Raging Waters Sydney)" → "Bombora (Sydney Action Park)": the
 * title an attraction moves to when only its park's name changed. '' when
 * the title doesn't name the park. With PROFILES.manufacturer,
 * "Twister (Heinz Fahtz product)" → "Twister (Heinz Fähtz product)".
 * @param {string} title
 * @param {Array<string>} parkNames every title and name the park went by
 * @param {string} newParkName
 * @param {Object} [profile]
 */
function requalify( title, parkNames, newParkName, profile ) {
	const suffix = ( profile || PROFILES.park ).suffix;
	const q = splitQualifier( title, suffix );
	if ( !q || !plain( newParkName ) ) { return ''; }
	const to = q.base + ' (' + plain( newParkName ) + suffix + ')';
	return namesHead( parkNames, q.head ) && to !== titleKey( title ) ? to : '';
}

/** The name a park goes by now, from its infobox, else its title less any qualifier. */
function readParkName( text, page, profile ) {
	const at = rw.findTopLevel( text || '', ( profile || PROFILES.park ).headBoxes );
	const cur = at.length ? currentSlot( nameSlots( rw.parseTemplate( text, at[ 0 ] ) ) ) : null;
	return cur ? plain( cur.name ) : String( page || '' ).replace( /\s*\([^)]*\)$/, '' );
}

/**
 * readAttraction() for a park article.
 * @return {Object} { error } or { name, placeholder }
 */
function readPark( text, profile ) {
	const box = mainInfobox( text || '', ( profile || PROFILES.park ).headBoxes );
	if ( box.error ) { return box; }
	const cur = currentSlot( nameSlots( box.tpl ) );
	if ( !cur ) { return { error: 'noname' }; }
	return { name: plain( cur.name ), placeholder: /\{\{\s*[Pp]laceholder title\s*[|}]/.test( text ) };
}

// ── titles ───────────────────────────────────────────────────────────────────

/**
 * Titles to offer, best first: the bare name, then "Name (Park)" for when
 * it's taken, which is how the wiki tells same-named attractions apart.
 */
function suggestTitles( newName, parkName ) {
	const base = titleKey( newName );
	if ( !base ) { return []; }
	const out = [ base ];
	if ( parkName ) { out.push( base + ' (' + plain( parkName ) + ')' ); }
	return out;
}

/**
 * suggestTitles() for a product. One whose title has a qualifier keeps it,
 * written "(Maker product)", with the maker's new name when that is what it
 * names; one without is offered bare, then qualified.
 * @param {string} newName
 * @param {string} makerName  the manufacturer's name now (its new one, when renamed)
 * @param {string} oldTitle
 * @param {Array<string>} [makerNames] every title and name the maker went by
 */
function suggestProductTitles( newName, makerName, oldTitle, makerNames ) {
	const base = titleKey( newName );
	if ( !base ) { return []; }
	const q = splitQualifier( oldTitle, ' product' );
	if ( q ) {
		const head = makerName && namesHead( makerNames || [], q.head ) ? plain( makerName ) : q.head;
		return [ base + ' (' + head + ' product)' ];
	}
	return makerName ? [ base, base + ' (' + plain( makerName ) + ' product)' ] : [ base ];
}

// ── categories ───────────────────────────────────────────────────────────────

// The categories the infoboxes and category templates name after a
// manufacturer's title: Module:Infobox/ride, coaster and water slide, and
// {{product category}}'s "by product" parents.
const MAKER_CATEGORIES = [ '%', 'Rides manufactured by %', 'Roller coasters manufactured by %',
	'Powered coasters manufactured by %', 'Alpine coasters manufactured by %', 'Water slides manufactured by %',
	'Products manufactured by %', '% rides by product', '% roller coasters by product',
	'% powered coasters by product', '% alpine coasters by product', '% water slides by product' ];

/**
 * Each category named after the manufacturer's old title, and its name for
 * the new one. Whether each exists is the dialog's to ask.
 * @return {Array<{from: string, to: string}>} "Category:" titles
 */
function makerCategories( oldTitle, newTitle ) {
	return MAKER_CATEGORIES.map( function ( shape ) {
		return { from: 'Category:' + titleKey( shape.replace( '%', oldTitle ) ),
			to: 'Category:' + titleKey( shape.replace( '%', newTitle ) ) };
	} );
}

/**
 * A page's categories under their new names: [[Category:Old|sort]] keeps
 * its sort key, and a category page's {{product category}} names its
 * manufacturer and article as they are now.
 *
 * @param {string} text
 * @param {Object} ctx
 * @param {Array<{from, to}>} ctx.cats        "Category:" titles, old → new
 * @param {Object} [ctx.articles]             product title, old → new
 * @param {{from: Array<string>, to: string}} [ctx.maker] the maker's old titles and new title
 * @return {{text: string, changes: Array<{before, after}>}}
 */
function recategorise( text, ctx ) {
	const cats = {};
	( ctx.cats || [] ).forEach( function ( c ) { cats[ titleKey( c.from.replace( /^Category:/i, '' ) ) ] = c.to.replace( /^Category:/i, '' ); } );
	const changes = [];
	let out = String( text || '' ).replace( /<!--[\s\S]*?-->|\[\[(\s*:?\s*)[Cc]ategory\s*:([^\]|]+)(\|[^\]]*)?\]\]/g,
		function ( all, colon, name, sort ) {
			const to = name !== undefined && cats[ titleKey( name ) ];
			if ( !to || titleKey( to ) === titleKey( name ) ) { return all; }
			const after = '[[' + colon + 'Category:' + to + ( sort || '' ) + ']]';
			changes.push( { before: all, after: after } );
			return after;
		} );
	const articles = {};
	Object.keys( ctx.articles || {} ).forEach( function ( k ) { articles[ titleKey( k ) ] = ctx.articles[ k ]; } );
	const maker = ctx.maker;
	rw.findTopLevel( out, [ 'product category' ] ).reverse().forEach( function ( at ) {
		const tpl = rw.parseTemplate( out, at );
		const before = out.slice( tpl.start, tpl.end );
		const m = rw.getParam( tpl, 'manufacturer' );
		if ( maker && m && maker.from.some( function ( n ) { return titleKey( n ) === titleKey( m ); } ) &&
			titleKey( m ) !== titleKey( maker.to ) ) {
			rw.setParam( tpl, 'manufacturer', maker.to );
		}
		const a = rw.getParam( tpl, 'article' );
		if ( a && articles[ titleKey( a ) ] ) { rw.setParam( tpl, 'article', articles[ titleKey( a ) ] ); }
		const after = rw.serialise( tpl );
		if ( after !== before ) {
			changes.push( { before: before, after: after } );
			out = out.slice( 0, tpl.start ) + after + out.slice( tpl.end );
		}
	} );
	return { text: out, changes: changes };
}

/**
 * On a manufacturer's own page, every link to "X (Old product)" or
 * "X (Old)" goes to "X (New product)", red links included: its list of
 * products without articles is written that way. The label stays.
 * @return {{text: string, changes: Array<{before, after}>}}
 */
function requalifyLinks( text, oldNames, newName ) {
	const changes = [];
	const out = String( text || '' ).replace( /<!--[\s\S]*?-->|\[\[([^\]|#]+)(#[^\]|]*)?(\|[^\]]*)?\]\]/g,
		function ( all, target, anchor, label ) {
			// Categories are recategorise()'s, and files keep their names.
			if ( target === undefined || /^\s*:?\s*(category|file|image)\s*:/i.test( target ) ) { return all; }
			const to = requalify( target, oldNames, newName, PROFILES.manufacturer );
			if ( !to ) { return all; }
			const q = splitQualifier( target, ' product' );
			const after = '[[' + to + ( anchor || '' ) + ( label !== undefined ? label : '|' + q.base ) + ']]';
			changes.push( { before: all, after: after } );
			return after;
		} );
	return { text: out, changes: changes };
}

// ── the park page's tables ───────────────────────────────────────────────────

/** Top-level wikitables as { start, end }. */
function tables( text ) {
	const out = [];
	const re = /^\{\|.*$/gm;
	let m;
	while ( ( m = re.exec( text ) ) ) {
		const lineRe = /^(\{\||\|\}).*$/gm;
		lineRe.lastIndex = m.index;
		let depth = 0;
		let end = -1;
		let lm;
		while ( ( lm = lineRe.exec( text ) ) ) {
			depth += lm[ 1 ] === '{|' ? 1 : -1;
			if ( depth === 0 ) { end = lm.index + lm[ 0 ].length; break; }
		}
		if ( end === -1 ) { break; }
		out.push( { start: m.index, end: end } );
		re.lastIndex = end;
	}
	return out;
}

// Split on sep outside [[ ]] and {{ }}.
function splitTop( s, sep ) {
	const out = [];
	let depth = 0;
	let from = 0;
	for ( let i = 0; i < s.length; i++ ) {
		const two = s.substr( i, 2 );
		if ( two === '{{' || two === '[[' ) { depth++; i++; continue; }
		if ( ( two === '}}' || two === ']]' ) && depth > 0 ) { depth--; i++; continue; }
		if ( depth === 0 && s.substr( i, sep.length ) === sep ) {
			out.push( s.slice( from, i ) );
			from = i + sep.length;
			i += sep.length - 1;
		}
	}
	out.push( s.slice( from ) );
	return out;
}

/**
 * A table as its opener, a block per row (each with its own `|-`), and its
 * closer. A block holding `!` cells is a header.
 */
function blocks( tableText ) {
	const lines = tableText.split( '\n' );
	const opener = [ lines[ 0 ] ];
	let i = 1;
	while ( i < lines.length - 1 && /^\|\+/.test( lines[ i ] ) ) { opener.push( lines[ i++ ] ); }
	const out = [];
	let cur = null;
	for ( ; i < lines.length - 1; i++ ) {
		if ( /^\|-/.test( lines[ i ] ) || !cur ) {
			cur = { lines: [] };
			out.push( cur );
		}
		cur.lines.push( lines[ i ] );
	}
	out.forEach( function ( b ) {
		const body = b.lines.filter( function ( l ) { return !/^\|-/.test( l ); } );
		b.kind = body.some( function ( l ) { return /^!/.test( l ); } ) ? 'header' :
			body.some( function ( l ) { return /^\|/.test( l ); } ) ? 'row' : 'empty';
	} );
	return { opener: opener, blocks: out, closer: lines[ lines.length - 1 ] };
}

// Every cell of a block as { line, seg, content }: where it is, and its text
// after any attributes.
function cells( b, mark ) {
	const out = [];
	b.lines.forEach( function ( l, li ) {
		if ( l[ 0 ] !== mark || /^\|[-}+]/.test( l ) ) { return; }
		splitTop( l.slice( 1 ), mark + mark ).forEach( function ( seg, si ) {
			const parts = splitTop( seg, '|' );
			out.push( { line: li, seg: si, content: ( parts.length > 1 ? parts.slice( 1 ).join( '|' ) : parts[ 0 ] ).trim() } );
		} );
	} );
	return out;
}

// Replace text inside one cell, leaving its attributes and spacing.
function editCell( b, cell, mark, fn ) {
	const l = b.lines[ cell.line ];
	const segs = splitTop( l.slice( 1 ), mark + mark );
	const parts = splitTop( segs[ cell.seg ], '|' );
	if ( parts.length > 1 ) {
		parts[ parts.length - 1 ] = fn( parts.slice( 1 ).join( '|' ) );
		segs[ cell.seg ] = parts[ 0 ] + '|' + parts[ parts.length - 1 ];
	} else {
		segs[ cell.seg ] = fn( segs[ cell.seg ] );
	}
	b.lines[ cell.line ] = mark + segs.join( mark + mark );
}

function sortKey( label ) {
	return plain( label ).replace( /^the\s+/i, '' ).toLowerCase();
}

function rowLabel( b, nameAt ) {
	const c = cells( b, '|' )[ nameAt ];
	const link = c && firstLink( c.content );
	return link ? link.label : c ? plain( c.content ) : '';
}

function inOrder( rows, nameAt ) {
	for ( let i = 1; i < rows.length; i++ ) {
		if ( sortKey( rowLabel( rows[ i - 1 ], nameAt ) ) > sortKey( rowLabel( rows[ i ], nameAt ) ) ) { return false; }
	}
	return true;
}

function nameLink( title, name ) {
	return titleKey( title ) === titleKey( name ) ? '[[' + name + ']]' : '[[' + title + '|' + name + ']]';
}

/**
 * Every table row on the park page naming a renamed attraction, relabelled:
 * the Name cell's link goes to the new title with the new name, and anything
 * after the link in the cell stays. A table that was A–Z is put back in A–Z.
 *
 * @param {string} text
 * @param {Array<{from: string, to: string, name: string}>} renames
 *   from/to: titles before and after; name: the new name
 * @return {{text: string, changes: Array<{from, before, after}>, resorted: boolean}}
 *   resorted: a row moved to keep its table A–Z
 */
function renameRows( text, renames ) {
	const byTitle = {};
	renames.forEach( function ( r ) { byTitle[ titleKey( r.from ) ] = r; } );
	const changes = [];
	let resorted = false;
	let out = text;
	tables( text ).reverse().forEach( function ( t ) {
		const parsed = blocks( out.slice( t.start, t.end ) );
		const header = parsed.blocks.filter( function ( b ) { return b.kind === 'header'; } )[ 0 ];
		const heads = header ? cells( header, '!' ).map( function ( c ) { return plain( c.content ).toLowerCase(); } ) : [];
		const named = heads.findIndex( function ( h ) { return /^name/.test( h ); } );
		const nameAt = named === -1 ? 0 : named;
		const rows = parsed.blocks.filter( function ( b ) { return b.kind === 'row'; } );
		const sorted = rows.length > 1 && inOrder( rows, nameAt );
		const mine = [];
		rows.forEach( function ( b ) {
			const c = cells( b, '|' )[ nameAt ];
			const link = c && firstLink( c.content );
			const r = link && byTitle[ link.target ];
			if ( !r ) { return; }
			const after = nameLink( r.to, r.name );
			editCell( b, c, '|', function ( seg ) { return seg.replace( link.text, after ); } );
			mine.push( { from: r.from, before: link.text, after: after } );
		} );
		if ( !mine.length ) { return; }
		// Tables are worked from the last, so each one's rows go in front.
		Array.prototype.unshift.apply( changes, mine );
		if ( sorted ) {
			const order = rows.slice().sort( function ( a, b ) {
				const ka = sortKey( rowLabel( a, nameAt ) );
				const kb = sortKey( rowLabel( b, nameAt ) );
				return ka < kb ? -1 : ka > kb ? 1 : 0;
			} );
			resorted = resorted || order.some( function ( b, i ) { return b !== rows[ i ]; } );
			let k = 0;
			parsed.blocks = parsed.blocks.map( function ( b ) { return b.kind === 'row' ? order[ k++ ] : b; } );
			// The first row may have been written without its own |-.
			parsed.blocks.forEach( function ( b ) {
				if ( b.kind === 'row' && !/^\|-/.test( b.lines[ 0 ] ) ) { b.lines.unshift( '|-' ); }
			} );
		}
		const lines = parsed.opener.slice();
		parsed.blocks.forEach( function ( b ) { Array.prototype.push.apply( lines, b.lines ); } );
		lines.push( parsed.closer );
		out = out.slice( 0, t.start ) + lines.join( '\n' ) + out.slice( t.end );
	} );
	return { text: out, changes: changes, resorted: resorted };
}

/**
 * The links on a page that still go to oldTitle, as written: what's left for
 * a person to read and decide on once the rename is done. Comments skipped.
 */
function mentions( text, oldTitle ) {
	const key = titleKey( oldTitle );
	const src = String( text || '' ).replace( /<!--[\s\S]*?-->/g, '' );
	const out = [];
	const re = /\[\[([^\]|#]+)(?:#[^\]|]*)?(?:\|[^\]]*)?\]\]/g;
	let m;
	while ( ( m = re.exec( src ) ) ) {
		if ( titleKey( m[ 1 ] ) === key && out.indexOf( m[ 0 ] ) === -1 ) { out.push( m[ 0 ] ); }
	}
	return out;
}

/**
 * A page's links to renamed attractions, shown by their new names. Only a
 * link that shows the old name, or a bare link to the old title, changes;
 * one with other words keeps them and only gets the new title.
 *
 * @param {string} text
 * @param {Array<{from: string, to: string, oldName: string, name: string}>} renames
 * @return {{text: string, changes: Array<{before, after}>}}
 */
function relabel( text, renames ) {
	const byTitle = {};
	renames.forEach( function ( r ) { byTitle[ titleKey( r.from ) ] = r; } );
	const changes = [];
	const out = String( text || '' ).replace( /<!--[\s\S]*?-->|\[\[([^\]|#]+)(#[^\]|]*)?(?:\|([^\]]*))?\]\]/g,
		function ( all, target, anchor, label ) {
			const r = target && byTitle[ titleKey( target ) ];
			if ( !r ) { return all; }
			const shown = label === undefined ? target.trim() : label;
			const after = anchor ? '[[' + r.to + anchor + '|' + ( sameName( shown, r.oldName ) || sameName( shown, r.from ) ? r.name : shown ) + ']]' :
				sameName( shown, r.oldName ) || sameName( shown, r.from ) ? nameLink( r.to, r.name ) :
				'[[' + r.to + '|' + shown + ']]';
			changes.push( { before: all, after: after } );
			return after;
		} );
	return { text: out, changes: changes };
}

module.exports = {
	titleKey: titleKey,
	plain: plain,
	sameName: sameName,
	readDate: readDate,
	readAttraction: readAttraction,
	readParkName: readParkName,
	readPark: readPark,
	renameArticle: renameArticle,
	renamePark: renamePark,
	relinkArticle: relinkArticle,
	requalify: requalify,
	suggestTitles: suggestTitles,
	suggestProductTitles: suggestProductTitles,
	makerCategories: makerCategories,
	recategorise: recategorise,
	requalifyLinks: requalifyLinks,
	PROFILES: PROFILES,
	renameRows: renameRows,
	mentions: mentions,
	relabel: relabel,
	citation: citation,
	sourceProblem: sourceProblem,
	sentence: sentence,
	parkLink: parkLink,
	// exposed for the harness
	nameSlots: nameSlots,
	renameLead: renameLead,
	addParagraph: addParagraph
};
