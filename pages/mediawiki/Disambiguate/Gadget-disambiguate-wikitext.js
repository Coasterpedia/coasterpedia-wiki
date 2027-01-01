/**
 * disambiguate-wikitext.js — pure wikitext logic for Gadget:DisambiguateDialog
 *
 * No mw, no DOM: the harness runs it under node. Two jobs:
 *
 *   retarget()      rewrite every reference to the old title in one page's
 *                   wikitext — wikilinks, plus the few template parameters
 *                   that take a bare title — so it names the new one.
 *   suggestTitles() the title a page moves to: "Name (Park)" for an
 *                   attraction, "Name (Country)" for a park, "Name (Maker
 *                   product)" for a product, as the wiki already names them.
 */
'use strict';

// Template parameters holding a bare page title rather than a link. A link
// anywhere is caught by the wikilink pass; these are the values only a
// template turns into a link, so nothing else would find them.
//   named: parameter → list separator, or null for a single title
//   from:  every positional parameter from this one on is a title
const TEMPLATE_RULES = {
	'Image documentation': { named: { attraction: '#', Attraction: '#', park: null, Park: null, subject: null, Subject: null } },
	Main: { from: 1 },
	'See also': { from: 1 },
	For: { from: 2 }
};

const DISAMBIGUATION_TEXT = '{{Disambiguation page}}';

/** A title as MediaWiki stores it: spaces for underscores, first letter up. */
function normTitle( t ) {
	const s = String( t == null ? '' : t ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim();
	return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
}

function sameTitle( a, b ) {
	const na = normTitle( a );
	return na !== '' && na === normTitle( b );
}

// Text the parser never reads as links or templates. A match starting inside
// one of these is left alone.
function protectedRanges( text ) {
	const ranges = [];
	const re = /<!--[\s\S]*?(?:-->|$)|<(nowiki|pre|syntaxhighlight|source|math)\b[^>]*?(?:\/>|>[\s\S]*?(?:<\/\1\s*>|$))/gi;
	let m;
	while ( ( m = re.exec( text ) ) ) {
		ranges.push( [ m.index, m.index + m[ 0 ].length ] );
		if ( !m[ 0 ].length ) { re.lastIndex++; }
	}
	return ranges;
}

function inRanges( ranges, i ) {
	return ranges.some( function ( r ) { return i >= r[ 0 ] && i < r[ 1 ]; } );
}

/**
 * Every {{…}} in the text, nested ones included, as [start, end) offsets.
 * {{{…}}} parameters are tracked so their braces don't close a template.
 */
function templateSpans( text, ranges ) {
	const spans = [];
	const stack = [];
	let i = 0;
	while ( i < text.length ) {
		if ( inRanges( ranges, i ) ) { i++; continue; }
		if ( text.startsWith( '{{{', i ) ) { stack.push( { start: i, param: true } ); i += 3; continue; }
		if ( text.startsWith( '{{', i ) ) { stack.push( { start: i, param: false } ); i += 2; continue; }
		if ( stack.length && text.startsWith( '}}}', i ) && stack[ stack.length - 1 ].param ) {
			stack.pop(); i += 3; continue;
		}
		if ( stack.length && text.startsWith( '}}', i ) ) {
			const open = stack.pop();
			if ( !open.param ) { spans.push( [ open.start, i + 2 ] ); }
			i += 2;
			continue;
		}
		i++;
	}
	return spans;
}

/**
 * A template call's top-level pieces. Piece 0 is the name; each later one is
 * { key, value, valueStart, valueEnd } with absolute offsets, key null for a
 * positional parameter (index then counts from 1).
 */
function splitTemplate( text, span ) {
	const start = span[ 0 ] + 2;
	const end = span[ 1 ] - 2;
	const cuts = [ start ];
	let depth = 0;
	for ( let i = start; i < end; i++ ) {
		const two = text.substr( i, 2 );
		if ( two === '{{' || two === '[[' ) { depth++; i++; continue; }
		if ( ( two === '}}' || two === ']]' ) && depth > 0 ) { depth--; i++; continue; }
		if ( text[ i ] === '|' && depth === 0 ) { cuts.push( i + 1 ); }
	}
	const pieces = [];
	let positional = 0;
	cuts.forEach( function ( from, n ) {
		const to = n + 1 < cuts.length ? cuts[ n + 1 ] - 1 : end;
		const raw = text.slice( from, to );
		if ( n === 0 ) { pieces.push( { name: raw } ); return; }
		// A positional value can't hold a top-level "=": MediaWiki would read
		// it as a name. Brackets nest, so only the first "=" outside them counts.
		let eq = -1;
		let d = 0;
		for ( let i = 0; i < raw.length; i++ ) {
			const two = raw.substr( i, 2 );
			if ( two === '{{' || two === '[[' ) { d++; i++; continue; }
			if ( ( two === '}}' || two === ']]' ) && d > 0 ) { d--; i++; continue; }
			if ( raw[ i ] === '=' && d === 0 ) { eq = i; break; }
		}
		if ( eq === -1 ) {
			positional++;
			pieces.push( { key: null, index: positional, value: raw, valueStart: from, valueEnd: to } );
		} else {
			pieces.push( {
				key: raw.slice( 0, eq ).trim(), value: raw.slice( eq + 1 ),
				valueStart: from + eq + 1, valueEnd: to
			} );
		}
	} );
	return pieces;
}

function templateName( raw ) {
	return normTitle( String( raw ).replace( /^\s*(?:template|Template)\s*:/, '' ) );
}

// One value holding a single title, perhaps with a #section: the new title in
// its place, whitespace either side kept. Null when it names something else.
function swapSingle( value, oldTitle, newTitle ) {
	const lead = /^\s*/.exec( value )[ 0 ];
	const trail = /\s*$/.exec( value.slice( lead.length ) )[ 0 ];
	const core = value.slice( lead.length, value.length - trail.length );
	const hash = core.indexOf( '#' );
	const head = hash === -1 ? core : core.slice( 0, hash );
	if ( !sameTitle( head, oldTitle ) ) { return null; }
	return lead + newTitle + ( hash === -1 ? '' : core.slice( hash ) ) + trail;
}

function swapList( value, sep, oldTitle, newTitle ) {
	let hit = '';
	const out = value.split( sep ).map( function ( item ) {
		const lead = /^\s*/.exec( item )[ 0 ];
		const trail = /\s*$/.exec( item.slice( lead.length ) )[ 0 ];
		const core = item.slice( lead.length, item.length - trail.length );
		if ( !sameTitle( core, oldTitle ) ) { return item; }
		hit = core;
		return lead + newTitle + trail;
	} ).join( sep );
	return hit ? { text: out, item: hit } : null;
}

/**
 * Point a page's references to oldTitle at newTitle.
 *
 * [[Old]] becomes [[New|Old]], so the reader sees the same words; a piped
 * link keeps its label and a #section its section. With opts.redirect the
 * first link is written bare, as a redirect's target must be.
 *
 * @param {string} text
 * @param {string} oldTitle
 * @param {string} newTitle
 * @param {{redirect?: boolean, templates?: boolean}} [opts]
 *   templates: false skips the bare-title template parameters (a Template:
 *   page, where they are usually {{{parameters}}} rather than values)
 * @return {{text: string, changes: Array<{before: string, after: string}>}}
 */
function retarget( text, oldTitle, newTitle, opts ) {
	opts = opts || {};
	const src = String( text == null ? '' : text );
	const ranges = protectedRanges( src );
	const edits = [];

	const link = /\[\[(\s*:?)([^[\]|#\n]*)(#[^[\]|\n]*)?(\|[^[\]]*)?\]\]/g;
	let m;
	while ( ( m = link.exec( src ) ) ) {
		if ( inRanges( ranges, m.index ) || !sameTitle( m[ 2 ], oldTitle ) ) { continue; }
		const colon = m[ 1 ].trim();
		const frag = m[ 3 ] || '';
		let after;
		if ( m[ 4 ] ) {
			after = '[[' + colon + newTitle + frag + m[ 4 ] + ']]';
		} else if ( opts.redirect ) {
			after = '[[' + colon + newTitle + frag + ']]';
		} else {
			const shown = m[ 2 ].replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim() + frag;
			after = '[[' + colon + newTitle + frag + '|' + shown + ']]';
		}
		edits.push( { start: m.index, end: m.index + m[ 0 ].length, before: m[ 0 ], after: after } );
	}

	if ( opts.templates !== false ) {
		templateSpans( src, ranges ).forEach( function ( span ) {
			const pieces = splitTemplate( src, span );
			const rule = TEMPLATE_RULES[ templateName( pieces[ 0 ].name ) ];
			if ( !rule ) { return; }
			pieces.slice( 1 ).forEach( function ( p ) {
				const label = p.key === null ? '' : p.key + '=';
				let swapped = null;
				if ( p.key === null ) {
					if ( rule.from && p.index >= rule.from ) {
						swapped = swapSingle( p.value, oldTitle, newTitle );
					}
				} else if ( rule.named && Object.prototype.hasOwnProperty.call( rule.named, p.key ) ) {
					const sep = rule.named[ p.key ];
					if ( sep ) {
						// Shown as the one item that changed, not the whole list.
						const r = swapList( p.value, sep, oldTitle, newTitle );
						if ( r ) {
							edits.push( {
								start: p.valueStart, end: p.valueEnd,
								before: label + r.item, after: label + newTitle, replacement: r.text
							} );
						}
						return;
					}
					swapped = swapSingle( p.value, oldTitle, newTitle );
				}
				if ( swapped === null ) { return; }
				edits.push( {
					start: p.valueStart, end: p.valueEnd,
					before: label + p.value.trim(), after: label + swapped.trim(), replacement: swapped
				} );
			} );
		} );
	}

	edits.sort( function ( a, b ) { return a.start - b.start; } );
	// A value equal to the title holds no brackets, so the two passes can't
	// overlap; drop anything that somehow does rather than corrupt the page.
	const kept = edits.filter( function ( e, i ) {
		return i === 0 || e.start >= edits[ i - 1 ].end;
	} );
	let out = '';
	let at = 0;
	kept.forEach( function ( e ) {
		out += src.slice( at, e.start ) + ( e.replacement !== undefined ? e.replacement : e.after );
		at = e.end;
	} );
	out += src.slice( at );
	return {
		text: out,
		changes: kept.map( function ( e ) { return { before: e.before, after: e.after }; } )
	};
}

// ── the new title ────────────────────────────────────────────────────────────

/** A field's value as a reader sees it: link labels, no markup, no refs. */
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

/** The named parameters of the page's first infobox, raw. */
function infoboxParams( text ) {
	const src = String( text || '' );
	const ranges = protectedRanges( src );
	const box = templateSpans( src, ranges ).filter( function ( span ) {
		return /^\s*infobox\b/i.test( src.slice( span[ 0 ] + 2, span[ 1 ] ) );
	} ).sort( function ( a, b ) { return a[ 0 ] - b[ 0 ]; } )[ 0 ];
	const params = {};
	if ( !box ) { return params; }
	splitTemplate( src, box ).slice( 1 ).forEach( function ( p ) {
		if ( p.key !== null && !( p.key in params ) ) { params[ p.key ] = p.value.trim(); }
	} );
	return params;
}

function firstYear( value ) {
	const m = /\b(1[6-9]\d\d|20\d\d)\b/.exec( plain( value ) );
	return m ? m[ 1 ] : '';
}

/**
 * The titles to offer, best first. The first is the wiki's convention; the
 * second adds the opening year inside the brackets, as
 * "Freefall (Zolotaya Bukhta; opened 2009)" does, for when the first is taken.
 * Empty when the page gives nothing to qualify the name with.
 *
 * @param {string} title  the page's current title, which becomes the name part
 * @param {string} text   its wikitext
 * @param {'attraction'|'park'|'product'} kind
 * @return {string[]}
 */
function suggestTitles( title, text, kind ) {
	const base = normTitle( title );
	const p = infoboxParams( text );
	let qualifier = '';
	if ( kind === 'park' ) {
		qualifier = plain( p.country );
	} else if ( kind === 'product' ) {
		const maker = plain( p.manufacturer );
		qualifier = maker ? maker + ' product' : '';
	} else {
		// The park the article links, else the owner it links: which of the
		// two applies is a suggestion only, and the person can type over it.
		const linked = function ( v ) { return /\[\[/.test( v || '' ) ? plain( v ) : ''; };
		qualifier = linked( p.park ) || linked( p.owner ) || linked( p.operator );
	}
	if ( !qualifier ) { return []; }
	const out = [ base + ' (' + qualifier + ')' ];
	const year = firstYear( p.opened );
	if ( year && kind !== 'product' ) { out.push( base + ' (' + qualifier + '; opened ' + year + ')' ); }
	return out;
}

// Pages whose links are left as written unless the person ticks them: a
// discussion or someone's own page records what was said at the time.
function editByDefault( ns ) {
	return ns % 2 === 0 && ns !== 2;
}

module.exports = {
	DISAMBIGUATION_TEXT: DISAMBIGUATION_TEXT,
	normTitle: normTitle,
	sameTitle: sameTitle,
	retarget: retarget,
	suggestTitles: suggestTitles,
	infoboxParams: infoboxParams,
	plain: plain,
	editByDefault: editByDefault
};
