/**
 * needs-work-wikitext.js — shared by Gadget:NeedsWork and Gadget:PatrolCore
 *
 * Reads and writes {{Needs work}} notes on a talk page. A note is ordinary
 * wikitext, so everything here is splicing: find the template, read its
 * params, add |done= and |doneby=, and leave every other byte alone.
 *
 * Pure functions, no mw: the offline harness runs them under node.
 */
'use strict';

// {{Needs work …}} with either case of first letter and any spacing.
const OPEN = /\{\{\s*[Nn]eeds[ _]work\s*(?=[|}])/g;

// Index just past the "}}" that closes the template opening at `start`, or -1.
// Nested {{ }} and [[ ]] are skipped so a link or a {{!}} in the note can't end it.
function closeOf( text, start ) {
	let depth = 0;
	for ( let i = start; i < text.length - 1; i++ ) {
		const two = text.substr( i, 2 );
		if ( two === '{{' ) {
			depth++; i++;
		} else if ( two === '}}' ) {
			depth--; i++;
			if ( depth === 0 ) {
				return i + 1;
			}
		}
	}
	return -1;
}

// Split a template body on its top-level pipes.
function splitTop( body ) {
	const parts = [];
	let depthT = 0, depthL = 0, cur = '';
	for ( let i = 0; i < body.length; i++ ) {
		const two = body.substr( i, 2 );
		if ( two === '{{' ) { depthT++; cur += two; i++; continue; }
		if ( two === '}}' ) { depthT--; cur += two; i++; continue; }
		if ( two === '[[' ) { depthL++; cur += two; i++; continue; }
		if ( two === ']]' ) { depthL--; cur += two; i++; continue; }
		if ( body[ i ] === '|' && depthT === 0 && depthL === 0 ) {
			parts.push( cur ); cur = ''; continue;
		}
		cur += body[ i ];
	}
	parts.push( cur );
	return parts;
}

/**
 * Every template whose name matches `nameRe` (anchored at "{{"), with its
 * params. Positional params are keyed 1, 2, …
 *
 * @return {Array<{start:number,end:number,name:string,params:Object}>}
 */
function readTemplates( text, nameRe ) {
	const out = [];
	const re = new RegExp( nameRe.source, 'g' );
	let m;
	while ( ( m = re.exec( text ) ) ) {
		const start = m.index;
		const end = closeOf( text, start );
		if ( end === -1 ) {
			break;
		}
		const inner = text.slice( start + 2, end - 2 );
		const parts = splitTop( inner );
		const params = {};
		let pos = 1;
		parts.slice( 1 ).forEach( function ( p ) {
			const eq = p.indexOf( '=' );
			if ( eq === -1 ) {
				params[ String( pos++ ) ] = p.trim();
			} else {
				params[ p.slice( 0, eq ).trim().toLowerCase() ] = p.slice( eq + 1 ).trim();
			}
		} );
		out.push( { start: start, end: end, name: parts[ 0 ].trim(), params: params } );
		re.lastIndex = end;
	}
	return out;
}

// "citation, source" → [ 'citation', 'source' ]
function reasonKeys( value ) {
	return String( value || '' ).split( /\s*,\s*/ ).map( function ( s ) {
		return s.trim().toLowerCase();
	} ).filter( Boolean );
}

/**
 * The notes on a talk page, open and done, in page order.
 */
function parseNotes( text ) {
	return readTemplates( text, OPEN ).map( function ( t, i ) {
		const p = t.params;
		return {
			index: i,
			start: t.start,
			end: t.end,
			reasons: reasonKeys( p.reason ),
			note: p.note || '',
			user: p.user || '',
			revs: p.revs || '',
			by: p.by || '',
			date: p.date || '',
			done: p.done || '',
			doneby: p.doneby || '',
			fixed: p.fixed || '',
			fixedby: p.fixedby || '',
			open: !p.done,
			// The editor says it's fixed; a patroller hasn't checked yet.
			reviewing: !p.done && !!p.fixed
		};
	} );
}

// A value safe to put inside a template param: no pipes, no stray braces, one
// line. Links survive, since [[a|b]] pipes are nested and the splitter skips them.
function escapeParam( value ) {
	return String( value == null ? '' : value )
		.replace( /\r?\n+/g, ' ' )
		.replace( /\{\{/g, '&#123;&#123;' )
		.replace( /\}\}/g, '&#125;&#125;' )
		.replace( /\|(?![^[]*\]\])/g, '{{!}}' )
		.trim();
}

/**
 * The wikitext for a new note. Params in a fixed order, aligned, so the talk
 * page source reads like the rest of the wiki's templates.
 */
function buildNote( fields ) {
	const rows = [
		[ 'reason', ( fields.reasons || [] ).join( ', ' ) ],
		[ 'note', escapeParam( fields.note ) ],
		[ 'user', escapeParam( fields.user ) ],
		[ 'revs', fields.revs || '' ],
		[ 'by', escapeParam( fields.by ) ],
		[ 'date', fields.date || '' ]
	];
	return '{{Needs work\n' + rows.map( function ( r ) {
		return '|' + ( r[ 0 ] + '      ' ).slice( 0, 6 ) + ' = ' + r[ 1 ];
	} ).join( '\n' ) + '\n}}';
}

// Add params before a note's closing braces, in the note's own layout: one
// per line, aligned, when the note spans lines; inline when it doesn't.
function addParams( text, note, pairs ) {
	const closeAt = note.end - 2;
	const before = text.slice( note.start, closeAt );
	const multiline = before.indexOf( '\n' ) !== -1;
	const add = multiline ?
		( /\n\s*$/.test( before ) ? '' : '\n' ) + pairs.map( function ( kv ) {
			return '|' + ( kv[ 0 ] + '        ' ).slice( 0, Math.max( 7, kv[ 0 ].length + 1 ) ) + '= ' + kv[ 1 ];
		} ).join( '\n' ) + '\n' :
		pairs.map( function ( kv ) { return '|' + kv[ 0 ] + '=' + kv[ 1 ]; } ).join( '' );
	const trimmed = multiline ? before.replace( /[ \t]*$/, '' ) : before;
	return text.slice( 0, note.start ) + trimmed + add + text.slice( closeAt );
}

// Take params out of one note, leaving the rest of it byte for byte.
function removeParams( text, note, keys ) {
	let body = text.slice( note.start, note.end );
	keys.forEach( function ( k ) {
		body = body.replace( new RegExp( '\\n?[ \\t]*\\|[ \\t]*' + k + '[ \\t]*=[^|\\n}]*', 'i' ), '' );
	} );
	return text.slice( 0, note.start ) + body + text.slice( note.end );
}

/**
 * Set params on note `index`: a param already there keeps its place and its
 * spacing and only its value changes; a new one is added at the end. `pairs`
 * values must already be escaped. Null when the note is missing.
 */
function setNoteParams( text, index, pairs ) {
	let note = parseNotes( text )[ index ];
	if ( !note ) {
		return null;
	}
	const missing = [];
	pairs.forEach( function ( kv ) {
		const inner = text.slice( note.start + 2, note.end - 2 );
		const parts = splitTop( inner );
		let at = note.start + 2 + parts[ 0 ].length + 1;
		let hit = null;
		for ( let i = 1; i < parts.length; i++ ) {
			const eq = parts[ i ].indexOf( '=' );
			if ( eq !== -1 && parts[ i ].slice( 0, eq ).trim().toLowerCase() === kv[ 0 ] ) {
				hit = { start: at, part: parts[ i ], eq: eq };
				break;
			}
			at += parts[ i ].length + 1;
		}
		if ( !hit ) {
			missing.push( kv );
			return;
		}
		const raw = hit.part.slice( hit.eq + 1 );
		const lead = /^[ \t]*/.exec( raw )[ 0 ];
		const trail = /\s*$/.exec( raw )[ 0 ];
		const part = hit.part.slice( 0, hit.eq + 1 ) + lead + kv[ 1 ] + trail;
		text = text.slice( 0, hit.start ) + part + text.slice( hit.start + hit.part.length );
		note = parseNotes( text )[ index ];
	} );
	return missing.length ? addParams( text, note, missing ) : text;
}

/**
 * Close note number `index` (page order, counting done ones) by adding
 * |done= and |doneby= before its closing braces. Returns the new text, or null
 * when that note doesn't exist or is already done.
 */
function markDone( text, index, date, user ) {
	const note = parseNotes( text )[ index ];
	if ( !note || !note.open ) {
		return null;
	}
	return addParams( text, note, [ [ 'done', date ], [ 'doneby', escapeParam( user ) ] ] );
}

/**
 * An editor says note `index` is fixed: |fixed= and |fixedby=, so it reads as
 * being reviewed until a patroller marks it done or sends it back. Null when
 * the note is done, already waiting for review, or missing.
 */
function markFixed( text, index, date, user ) {
	const note = parseNotes( text )[ index ];
	if ( !note || !note.open || note.reviewing ) {
		return null;
	}
	return addParams( text, note, [ [ 'fixed', date ], [ 'fixedby', escapeParam( user ) ] ] );
}

// A patroller sends it back: the note is open again. Null unless it was waiting.
function clearFixed( text, index ) {
	const note = parseNotes( text )[ index ];
	if ( !note || !note.reviewing ) {
		return null;
	}
	return removeParams( text, note, [ 'fixedby', 'fixed' ] );
}

/**
 * A reply at the end of the note's section, indented one level, so
 * DiscussionTools threads it under the note and notifies whoever follows it.
 * `line` is the reply without its colon and with its signature.
 */
function appendReply( text, index, line ) {
	const note = parseNotes( text )[ index ];
	if ( !note ) {
		return null;
	}
	const next = /\n=+[^=\n][^\n]*=+[ \t]*(?=\n|$)/.exec( text.slice( note.end ) );
	const cut = next ? note.end + next.index : text.length;
	const head = text.slice( 0, cut ).replace( /\s*$/, '' );
	const reply = ':' + String( line ).replace( /\s*\n+\s*/g, ' ' ).trim();
	return head + '\n' + reply + ( cut < text.length ? '\n' + text.slice( cut ) : '' );
}

module.exports = {
	readTemplates: readTemplates,
	parseNotes: parseNotes,
	buildNote: buildNote,
	markDone: markDone,
	markFixed: markFixed,
	setNoteParams: setNoteParams,
	clearFixed: clearFixed,
	appendReply: appendReply,
	escapeParam: escapeParam,
	reasonKeys: reasonKeys
};
