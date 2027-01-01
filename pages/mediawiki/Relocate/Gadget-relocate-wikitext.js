/**
 * relocate-wikitext.js
 *
 * The pure half of the Relocate gadget: read an attraction's infobox out of
 * wikitext, and write the relocation back. No mw, no DOM, so the harness runs it
 * under plain node against real article source.
 *
 * The rule it enforces: nothing outside the params it was asked to change moves.
 * Params keep their order, their alignment padding and their line breaks; a new
 * param copies its neighbours' layout; the rest of the article is spliced, never
 * re-serialised.
 */

// The three single-location attraction infoboxes. Multitrack is left out on
// purpose: one article holds several tracks, and which of them moved is not a
// question this tool can answer.
const MAIN_NAMES = [ 'infobox ride', 'infobox roller coaster', 'infobox water slide' ];
const PAST_NAME  = 'infobox past';
const MULTITRACK = 'infobox coaster multitrack';

// Everything that describes WHERE the attraction is, in the order a new
// {{infobox past}} lists it. The name family is handled separately, since it is
// numbered. Each of these is a param Module:Infobox/past location reads.
const STINT_PARAMS = [
	'park', 'owner', 'location', 'state', 'country', 'coord_lat', 'coord_long',
	'section', 'subsection', 'opened', 'closed', 'cost', 'replaced', 'replacement',
	'construction'
];

// Written into a new past block even when empty, matching the blocks editors
// already write by hand, so the slot is there to fill in later.
const ALWAYS_WRITE = [ 'park', 'location', 'country', 'opened', 'closed', 'cost', 'replaced', 'replacement' ];

// nameN, nameNFrom, nameNTo — Module:Infobox/common.getHistoryData's family.
const NAME_FAMILY = /^name(\d+)(From|To)?$/;

function normName( name ) {
	return String( name ).replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).trim().toLowerCase();
}

/**
 * Index of the `}}` closing the template whose `{{` is at `start`, or -1.
 * Skips nested templates, parser functions, triple-brace params, links,
 * comments and nowiki, which is everything that can hide a `|` or `}}`.
 */
function templateEnd( text, start ) {
	let depth = 0;
	let i = start;
	while ( i < text.length ) {
		if ( text.startsWith( '<!--', i ) ) {
			const e = text.indexOf( '-->', i + 4 );
			if ( e === -1 ) { return -1; }
			i = e + 3;
			continue;
		}
		if ( /^<nowiki\b/i.test( text.substr( i, 8 ) ) ) {
			const m = /<\/nowiki\s*>/i.exec( text.slice( i ) );
			if ( !m ) { return -1; }
			i += m.index + m[ 0 ].length;
			continue;
		}
		const two = text.substr( i, 2 );
		if ( two === '{{' ) { depth++; i += 2; continue; }
		if ( two === '}}' ) {
			depth--;
			if ( depth === 0 ) { return i; }
			i += 2;
			continue;
		}
		i++;
	}
	return -1;
}

/**
 * Split a template body on its top-level pipes.
 * @return {Array<{start:number,end:number}>} spans into `text`
 */
function splitParts( text, from, to ) {
	const parts = [];
	let braces = 0;
	let links = 0;
	let partStart = from;
	let i = from;
	while ( i < to ) {
		if ( text.startsWith( '<!--', i ) ) {
			const e = text.indexOf( '-->', i + 4 );
			i = e === -1 ? to : e + 3;
			continue;
		}
		if ( /^<nowiki\b/i.test( text.substr( i, 8 ) ) ) {
			const m = /<\/nowiki\s*>/i.exec( text.slice( i, to ) );
			i = m ? i + m.index + m[ 0 ].length : to;
			continue;
		}
		const two = text.substr( i, 2 );
		if ( two === '{{' ) { braces++; i += 2; continue; }
		if ( two === '}}' ) { braces--; i += 2; continue; }
		if ( two === '[[' ) { links++; i += 2; continue; }
		if ( two === ']]' ) { if ( links > 0 ) { links--; } i += 2; continue; }
		if ( text[ i ] === '|' && braces === 0 && links === 0 ) {
			parts.push( { start: partStart, end: i } );
			partStart = i + 1;
		}
		i++;
	}
	parts.push( { start: partStart, end: to } );
	return parts;
}

/**
 * One template occurrence, parsed.
 *
 * Each named param keeps the exact text around its value — `lead` is
 * "park         = " and `trail` is the line break (plus any indent) before the
 * next pipe — so a value can be replaced without disturbing the layout.
 */
function parseTemplate( text, start ) {
	const end = templateEnd( text, start );
	if ( end === -1 ) { return null; }
	const spans = splitParts( text, start + 2, end );
	const head = text.slice( spans[ 0 ].start, spans[ 0 ].end );
	const params = [];
	spans.slice( 1 ).forEach( function ( s ) {
		const raw = text.slice( s.start, s.end );
		const eq = raw.indexOf( '=' );
		// An unnamed param in an infobox is a stray pipe. Kept as-is so it
		// round-trips; never read.
		const m = eq === -1 ? null : /^(\s*)([^=]*?)(\s*=[ \t]*)([\s\S]*?)(\s*)$/.exec( raw );
		if ( !m ) {
			params.push( { key: null, raw: raw } );
			return;
		}
		params.push( {
			key:   m[ 2 ],
			lead:  m[ 1 ] + m[ 2 ] + m[ 3 ],
			value: m[ 4 ],
			trail: m[ 5 ]
		} );
	} );
	return {
		start: start,
		end:   end + 2,
		name:  head.trim(),
		head:  head,
		params: params
	};
}

// `{{` positions at nesting depth 0 whose template name is in `names`.
function findTopLevel( text, names ) {
	const found = [];
	let i = 0;
	while ( i < text.length ) {
		const at = text.indexOf( '{{', i );
		if ( at === -1 ) { break; }
		const m = /^\{\{\s*([^|{}<\n]+?)\s*(?:\||\}\}|\n)/.exec( text.slice( at, at + 120 ) );
		const end = templateEnd( text, at );
		if ( end === -1 ) { break; }
		if ( m && names.indexOf( normName( m[ 1 ] ) ) !== -1 ) {
			found.push( at );
		}
		i = end + 2;
	}
	return found;
}

function getParam( tpl, key ) {
	for ( let i = tpl.params.length - 1; i >= 0; i-- ) {
		if ( tpl.params[ i ].key === key ) { return tpl.params[ i ].value; }
	}
	return undefined;
}

/**
 * Read an article's relocation-relevant state.
 * @return {Object} { error } or { main, pasts, mainName, stint, names }
 */
function read( text ) {
	if ( findTopLevel( text, [ MULTITRACK ] ).length ) {
		return { error: 'multitrack' };
	}
	const mains = findTopLevel( text, MAIN_NAMES );
	if ( !mains.length ) { return { error: 'noinfobox' }; }
	if ( mains.length > 1 ) { return { error: 'several' }; }
	const main = parseTemplate( text, mains[ 0 ] );
	const pasts = findTopLevel( text, [ PAST_NAME ] )
		.map( function ( at ) { return parseTemplate( text, at ); } );

	const stint = {};
	STINT_PARAMS.forEach( function ( k ) {
		const v = getParam( main, k );
		stint[ k ] = v === undefined ? '' : v;
	} );
	// |operator= is the alias. It is read as owner, and written back under
	// whichever key the article already uses.
	if ( !stint.owner ) { stint.owner = getParam( main, 'operator' ) || ''; }

	// The name family as written, in source order, so it moves across verbatim.
	const names = main.params.filter( function ( p ) {
		return p.key === 'name' || NAME_FAMILY.test( p.key || '' );
	} ).map( function ( p ) { return { key: p.key, value: p.value }; } );

	return {
		main:  main,
		pasts: pasts,
		infobox: main.name,
		status: getParam( main, 'status' ) || '',
		name: currentName( names ),
		names: names,
		stint: stint
	};
}

// Same answer as Module:Infobox/common.currentHistoryValue: the highest
// numbered name, else the bare |name=.
function currentName( names ) {
	let best = null;
	let bestN = -1;
	let bare = '';
	names.forEach( function ( p ) {
		if ( p.key === 'name' ) { bare = p.value; return; }
		const m = NAME_FAMILY.exec( p.key );
		if ( m && !m[ 2 ] && p.value.trim() && Number( m[ 1 ] ) > bestN ) {
			bestN = Number( m[ 1 ] );
			best = p.value;
		}
	} );
	return ( best !== null ? best : bare ).trim();
}

/**
 * Escape a value typed by a person so it cannot end the param or the template.
 * A top-level `|` becomes {{!}}; a `}}` that closes nothing becomes entities.
 * Links and nested templates pass through, since a park link is exactly that.
 */
function escapeValue( value ) {
	const src = String( value == null ? '' : value ).replace( /\s*\n\s*/g, ' ' ).trim();
	let out = '';
	let braces = 0;
	let links = 0;
	let i = 0;
	while ( i < src.length ) {
		const two = src.substr( i, 2 );
		if ( two === '{{' ) { braces++; out += two; i += 2; continue; }
		if ( two === '}}' ) {
			if ( braces > 0 ) { braces--; out += two; } else { out += '&#125;&#125;'; }
			i += 2;
			continue;
		}
		if ( two === '[[' ) { links++; out += two; i += 2; continue; }
		if ( two === ']]' ) { if ( links > 0 ) { links--; } out += two; i += 2; continue; }
		if ( src[ i ] === '|' && braces === 0 && links === 0 ) { out += '{{!}}'; i++; continue; }
		out += src[ i ];
		i++;
	}
	return out;
}

// The layout a new param should copy: how wide keys are padded, what follows
// the `=`, and what separates one param from the next.
function layoutOf( tpl ) {
	const named = tpl.params.filter( function ( p ) { return p.key; } );
	const sample = named.find( function ( p ) { return /\s=/.test( p.lead ); } ) || named[ 0 ];
	let width = 0;
	let indent = '';
	let afterEq = ' ';
	if ( sample ) {
		const m = /^(\s*)(.*?)(\s*)=([ \t]*)$/.exec( sample.lead );
		if ( m ) {
			indent = m[ 1 ];
			width = m[ 3 ].length ? m[ 2 ].length + m[ 3 ].length : 0;
			afterEq = m[ 4 ];
		}
	}
	// A separator from a param that is not the last, since the last one's trail
	// is the break before `}}` and carries no indent for a following pipe.
	const mid = named.length > 1 ? named[ 0 ].trail : ( named[ 0 ] ? named[ 0 ].trail : '\n' );
	return { width: width, indent: indent, afterEq: afterEq, sep: mid || '\n' };
}

function makeLead( layout, key ) {
	const pad = layout.width > key.length + 1 ? layout.width - key.length : ( layout.width ? 1 : 0 );
	return key + ' '.repeat( pad ) + '=' + layout.afterEq;
}

function serialise( tpl ) {
	let out = '{{' + tpl.head;
	tpl.params.forEach( function ( p ) {
		out += '|' + ( p.key === null ? p.raw : p.lead + p.value + p.trail );
	} );
	return out + '}}';
}

/**
 * Set a param in place, or add it. An empty value on a param the template does
 * not have is a no-op — nothing is gained by adding a blank.
 * @param {Object} tpl parsed template (mutated)
 * @param {string} key
 * @param {string} value already escaped
 * @param {Object} [opts] { after: key to insert after when adding }
 */
function setParam( tpl, key, value, opts ) {
	const existing = tpl.params.filter( function ( p ) { return p.key === key; } );
	if ( existing.length ) {
		// An empty slot's lead ends at the `=`: its space was read as trail.
		const afterEq = value !== '' ? layoutOf( tpl ).afterEq : '';
		existing.forEach( function ( p ) {
			if ( afterEq && p.value === '' && /=$/.test( p.lead ) ) { p.lead += afterEq; }
			p.value = value;
		} );
		return;
	}
	if ( value === '' ) { return; }
	const layout = layoutOf( tpl );
	let at = tpl.params.length;
	if ( opts && opts.after ) {
		for ( let i = tpl.params.length - 1; i >= 0; i-- ) {
			if ( tpl.params[ i ].key === opts.after ) { at = i + 1; break; }
		}
	}
	const param = { key: key, lead: makeLead( layout, key ), value: value, trail: layout.sep };
	if ( at === tpl.params.length && at > 0 ) {
		// Appending: the new param takes over the old last one's break before
		// `}}`, and the old last one gets an ordinary separator.
		const last = tpl.params[ at - 1 ];
		if ( last.key !== null ) {
			param.trail = last.trail;
			last.trail = layout.sep;
		}
	}
	tpl.params.splice( at, 0, param );
}

function removeParams( tpl, test ) {
	for ( let i = tpl.params.length - 1; i >= 0; i-- ) {
		const p = tpl.params[ i ];
		if ( p.key !== null && test( p.key ) ) {
			// Removing the last param hands its break before `}}` to the new last.
			if ( i === tpl.params.length - 1 && i > 0 && tpl.params[ i - 1 ].key !== null ) {
				tpl.params[ i - 1 ].trail = p.trail;
			}
			tpl.params.splice( i, 1 );
		}
	}
}

/**
 * The new {{infobox past}} for the location being left.
 *
 * Written in the layout of the article's existing past blocks when it has any,
 * so the page stays consistent; otherwise in the layout editors write by hand.
 */
function buildPastBlock( state, stint, closed ) {
	const template = state.pasts.length ? state.pasts[ 0 ] : null;
	const name = template ? template.name : 'infobox past';
	let layout = template ? layoutOf( template ) :
		{ width: 12, indent: ' ', afterEq: ' ', sep: '\n ' };
	if ( !layout.width ) { layout = Object.assign( {}, layout, { width: 12 } ); }

	const rows = [];
	// The name family moves verbatim: these are the names it carried HERE, and
	// the past block stores them as Name and in History at its own Ordering.
	state.names.forEach( function ( p ) {
		if ( p.value.trim() ) { rows.push( [ p.key, p.value ] ); }
	} );
	STINT_PARAMS.forEach( function ( k ) {
		const v = k === 'closed' ? closed : stint[ k ];
		if ( ( v && v.trim() ) || ALWAYS_WRITE.indexOf( k ) !== -1 ) {
			rows.push( [ k, v || '' ] );
		}
	} );
	const indent = layout.sep.replace( /^[^\n]*\n/, '' ) || '';
	let out = '{{' + name + '\n';
	rows.forEach( function ( r ) {
		out += indent + '|' + makeLead( layout, r[ 0 ] ) + r[ 1 ] + '\n';
	} );
	return out + '}}';
}

function parkLink( park ) {
	if ( !park || !park.page ) { return ''; }
	const label = park.name && park.name !== park.page ? park.name : '';
	return '[[' + park.page + ( label ? '|' + label : '' ) + ']]';
}

/**
 * Apply a relocation.
 *
 * @param {string} text article wikitext
 * @param {Object} move
 * @param {string} move.closed   when it left the old location (raw date text)
 * @param {Object} move.stint    the old location's values, as the dialog holds
 *                               them (seeded from read(), editable)
 * @param {Object} move.next     the new location: park, owner, location, state,
 *                               country, coord_lat, coord_long, opened (all
 *                               strings, already wikitext; `park` a link or '')
 * @param {string} move.name     the name it goes by now
 * @param {string} move.status   the main infobox's status after the move
 * @param {string} [move.lead]   replacement lead paragraph, or undefined to keep
 * @return {Object} { text } or { error }
 */
function apply( text, move ) {
	const state = read( text );
	if ( state.error ) { return state; }
	const main = state.main;
	const past = buildPastBlock( state, move.stint, move.closed || '' );

	// ── The main infobox now describes the new location ───────────────────
	const namesBefore = main.params.findIndex( function ( p ) {
		return p.key === 'name' || NAME_FAMILY.test( p.key || '' );
	} );
	const hadBare = main.params.some( function ( p ) { return p.key === 'name'; } );
	if ( hadBare ) {
		removeParams( main, function ( k ) { return NAME_FAMILY.test( k ); } );
		setParam( main, 'name', escapeValue( move.name ) );
	} else {
		removeParams( main, function ( k ) { return NAME_FAMILY.test( k ); } );
		const layout = layoutOf( main );
		const at = namesBefore === -1 ? 0 : Math.min( namesBefore, main.params.length );
		main.params.splice( at, 0, {
			key: 'name', lead: makeLead( layout, 'name' ), value: escapeValue( move.name ), trail: layout.sep
		} );
	}

	const next = move.next;
	const ownerKey = main.params.some( function ( p ) { return p.key === 'owner'; } ) ||
		!main.params.some( function ( p ) { return p.key === 'operator'; } ) ? 'owner' : 'operator';
	setParam( main, 'park',       next.park || '' );
	setParam( main, ownerKey,     next.owner || '', { after: 'park' } );
	setParam( main, 'location',   next.location || '', { after: 'park' } );
	setParam( main, 'coord_lat',  next.coord_lat || '', { after: 'location' } );
	setParam( main, 'coord_long', next.coord_long || '', { after: 'coord_lat' } );
	setParam( main, 'state',      next.state || '', { after: 'location' } );
	setParam( main, 'country',    next.country || '', { after: 'coord_long' } );
	setParam( main, 'opened',     next.opened || '', { after: 'status' } );
	setParam( main, 'status',     move.status || '' );
	// Facts about the old site only. Blanked rather than removed, so the slots
	// stay where an editor expects them.
	[ 'closed', 'section', 'subsection', 'cost', 'replaced', 'replacement', 'construction' ]
		.forEach( function ( k ) { setParam( main, k, '' ); } );
	if ( ownerKey === 'owner' ) {
		// Both keys set would read the alias as a second owner.
		removeParams( main, function ( k ) { return k === 'operator'; } );
	}

	// ── Splice: main infobox, then the new past block above the others ─────
	let out = text.slice( 0, main.start ) + serialise( main );
	const tail = text.slice( main.end );
	if ( state.pasts.length ) {
		const firstPast = state.pasts[ 0 ].start - main.end;
		out += tail.slice( 0, firstPast ) + past + '\n' + tail.slice( firstPast );
	} else {
		out += '\n' + past + tail;
	}

	if ( move.lead !== undefined ) {
		const lead = findLead( out );
		if ( lead ) {
			out = out.slice( 0, lead.start ) + move.lead.trim() + out.slice( lead.end );
		}
	}
	return { text: out, past: past };
}

/**
 * The opening paragraph: the first line of prose after the infoboxes.
 * Only a line starting with bold or a letter counts — a template, a table, a
 * heading or a category is not the lead.
 * @return {{start:number,end:number,text:string}|null}
 */
function findLead( text ) {
	const state = read( text );
	if ( state.error ) { return null; }
	let from = state.main.end;
	state.pasts.forEach( function ( p ) { if ( p.end > from ) { from = p.end; } } );
	const re = /^(?:'''|[A-Za-z0-9"(]).*$/m;
	const rest = text.slice( from );
	const m = re.exec( rest );
	if ( !m ) { return null; }
	// Paragraph continues until a blank line or a line that starts markup.
	let end = from + m.index + m[ 0 ].length;
	const after = text.slice( end );
	const cont = /^(\n(?![\n{|=[*#:<]).*)*/.exec( after );
	if ( cont ) { end += cont[ 0 ].length; }
	return { start: from + m.index, end: end, text: text.slice( from + m.index, end ) };
}

/**
 * Offer a rewritten lead for the common shapes, or null.
 *
 *   "… currently located at [[Old]] in Somewhere, UK."
 *   "… located at [[Old]]."
 *
 * Offered, never applied: prose is where a tool rewriting silently does harm.
 */
function suggestLead( lead, oldPark, nextSentence ) {
	if ( !lead || !oldPark ) { return null; }
	const esc = oldPark.replace( /[.*+?^${}()|[\]\\]/g, '\\$&' );
	const re = new RegExp( '(currently |now )?(located|operating|situated) (at|in) ' + esc +
		'(?: in [^.]*)?(?=\\.)' );
	if ( !re.test( lead ) ) { return null; }
	return lead.replace( re, nextSentence );
}

module.exports = {
	read: read,
	apply: apply,
	findLead: findLead,
	suggestLead: suggestLead,
	escapeValue: escapeValue,
	parkLink: parkLink,
	// exposed for the harness, and for Gadget:CoordPicker, which lists this
	// file on its own line to write coordinates the same way
	parseTemplate: parseTemplate,
	findTopLevel: findTopLevel,
	getParam: getParam,
	setParam: setParam,
	serialise: serialise
};
