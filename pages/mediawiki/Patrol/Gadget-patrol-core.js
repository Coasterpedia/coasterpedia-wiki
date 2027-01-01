/**
 * patrol-core.js — Gadget:PatrolCore
 *
 * Everything the patrol tool decides without the network: grouping edits into
 * runs, how long an edit has before Recent changes drops it, which upload lane
 * a file belongs in, whether an uploader's photos match each other, and how
 * two infoboxes compare. Pure functions; the offline harness runs them in node.
 */
'use strict';

const nw = require( './needs-work-wikitext.js' );
const VOCAB = require( './patrol-reasons.json' );

// $wgRCMaxAge. Not exposed by the API, so stated here; an unpatrolled edit
// older than this has left Recent changes and can no longer be patrolled.
const RC_MAX_AGE_DAYS = 90;
// Warn this many days before an edit drops out.
const EXPIRY_WARN_DAYS = 7;
// Shorter edge below this reads as low resolution.
const LOW_RES_PX = 1000;

const DAY = 86400000;

function labelOf( list, key ) {
	const hit = ( list || [] ).filter( function ( r ) { return r.key === key; } )[ 0 ];
	return hit ? hit.label : key;
}

function reasonLabel( key ) {
	return labelOf( VOCAB.reasons.concat( VOCAB.revertOnly, VOCAB.deleteArticle, VOCAB.deleteFile ), key );
}

/**
 * Group unpatrolled recent changes into runs: consecutive edits by one user to
 * one page, each building on the last. A run is what gets reviewed and
 * patrolled as a unit.
 *
 * @param {Array} rows list=recentchanges rows (formatversion=2)
 * @return {Array} runs, unsorted
 */
function groupRuns( rows ) {
	const byPage = {};
	rows.filter( function ( r ) {
		return r.type === 'edit' || r.type === 'new';
	} ).slice().sort( function ( a, b ) {
		return a.revid - b.revid;
	} ).forEach( function ( r ) {
		( byPage[ r.pageid ] = byPage[ r.pageid ] || [] ).push( r );
	} );
	const runs = [];
	Object.keys( byPage ).forEach( function ( pid ) {
		let run = null;
		byPage[ pid ].forEach( function ( r ) {
			const last = run && run.revs[ run.revs.length - 1 ];
			if ( run && r.user === run.user && r.old_revid === last.revid ) {
				run.revs.push( r );
			} else {
				run = { pageid: r.pageid, ns: r.ns, title: r.title, user: r.user, anon: !!r.anon, revs: [ r ] };
				runs.push( run );
			}
		} );
	} );
	runs.forEach( function ( run ) {
		const first = run.revs[ 0 ];
		const last = run.revs[ run.revs.length - 1 ];
		run.key = run.pageid + ':' + first.revid;
		run.isNew = first.type === 'new' || first.old_revid === 0;
		run.fromRev = first.old_revid;
		run.toRev = last.revid;
		run.firstTime = first.timestamp;
		run.lastTime = last.timestamp;
		run.bytes = run.revs.reduce( function ( s, r ) {
			return s + ( ( r.newlen || 0 ) - ( r.oldlen || 0 ) );
		}, 0 );
		run.size = last.newlen || 0;
	} );
	return runs;
}

// ── Rename batches ───────────────────────────────────────────────────────────

// A run Gadget:Rename made: tagged "rename", or, before the tag existed, every
// summary ending "with Rename".
const BATCH_TAG = 'rename';
const BATCH_SUMMARY = /,? with Rename$/;
// Two of one person's Rename runs further apart than this are two batches.
const BATCH_GAP_MS = 30 * 60000;

function isRenameEdit( r ) {
	return ( r.tags || [] ).indexOf( BATCH_TAG ) !== -1 || BATCH_SUMMARY.test( r.comment || '' );
}

function isRenameRun( run ) {
	return run.revs.every( isRenameEdit );
}

// A move log entry Rename made: the same test as an edit.
function isRenameMove( e ) {
	return isRenameEdit( e );
}

/**
 * How to put a batch back, newest first: undo each page's edits, then move
 * each page back. A page moved and then edited is undone where it is now,
 * before it moves. Category moves are reversed like pages, and their
 * members listed for a refresh, since an infobox files a page under the
 * category's name as it was when the page was last parsed.
 *
 * @param {Object} batch from groupBatches()
 * @param {Array} moves from batchMoves(), oldest first
 * @return {{undo: Array, back: Array, categories: Array<string>, titles: Array<string>}}
 *   titles: every page as it will be titled once it's all back
 */
function revertPlan( batch, moves ) {
	const undo = batch.runs.slice().sort( function ( a, b ) { return a.lastTime < b.lastTime ? 1 : -1; } );
	const back = moves.slice().reverse();
	// A title after the revert: what it was moved from, if it was.
	const was = {};
	moves.forEach( function ( m ) { was[ m.to ] = m.from; } );
	const titles = [];
	const add = function ( t ) { if ( t && titles.indexOf( t ) === -1 ) { titles.push( t ); } };
	batch.runs.forEach( function ( r ) { add( was[ r.title ] || r.title ); } );
	moves.forEach( function ( m ) { add( m.from ); } );
	return {
		undo: undo,
		back: back,
		categories: moves.filter( function ( m ) { return /^Category:/.test( m.to ); } ).map( function ( m ) { return m.to; } ),
		titles: titles
	};
}

/**
 * Pull Rename's runs out into batches: one person's, each within
 * BATCH_GAP_MS of the last. A run with any other edit in it stays a run.
 * A batch reads like a run (key, user, revs, firstTime, lastTime), so the
 * queue sorts and polls it the same way; its pages are in batch.runs.
 *
 * @param {Array} runs from groupRuns()
 * @return {{runs: Array, batches: Array}}
 */
function groupBatches( runs ) {
	const rest = [];
	const byUser = {};
	runs.forEach( function ( run ) {
		if ( isRenameRun( run ) ) {
			( byUser[ run.user ] = byUser[ run.user ] || [] ).push( run );
		} else {
			rest.push( run );
		}
	} );
	const batches = [];
	Object.keys( byUser ).forEach( function ( user ) {
		let batch = null;
		byUser[ user ].sort( function ( a, b ) { return Date.parse( a.firstTime ) - Date.parse( b.firstTime ); } ).forEach( function ( run ) {
			if ( !batch || Date.parse( run.firstTime ) - Date.parse( batch.lastTime ) > BATCH_GAP_MS ) {
				batch = { isBatch: true, user: user, anon: run.anon, runs: [] };
				batches.push( batch );
			}
			batch.runs.push( run );
			batch.lastTime = run.lastTime > ( batch.lastTime || '' ) ? run.lastTime : batch.lastTime;
		} );
	} );
	batches.forEach( function ( b ) {
		b.firstTime = b.runs[ 0 ].firstTime;
		b.key = 'batch:' + b.runs[ 0 ].key;
		b.revs = [].concat.apply( [], b.runs.map( function ( r ) { return r.revs; } ) );
		b.title = b.runs.length === 1 ? b.runs[ 0 ].title : b.runs.length + ' pages';
		// What was renamed, from the summaries: "Heinz Fahtz to Heinz Fähtz".
		b.names = b.revs.map( function ( r ) {
			const m = /^(?:Renamed|Corrected the (?:name|page title) from) (.+) to (.+?),? with Rename$/.exec( r.comment || '' );
			return m ? m[ 1 ] + ' → ' + m[ 2 ] : '';
		} ).filter( function ( n, i, a ) { return n && a.indexOf( n ) === i; } );
	} );
	return { runs: rest, batches: batches };
}

// Oldest edit in the run decides when it expires.
function sortRuns( runs, order ) {
	return runs.slice().sort( function ( a, b ) {
		const d = Date.parse( a.firstTime ) - Date.parse( b.firstTime );
		return order === 'oldest' ? d : -d;
	} );
}

// Whole days until `timestamp` leaves Recent changes, never below 0.
function daysLeft( timestamp, now ) {
	const age = ( now - Date.parse( timestamp ) ) / DAY;
	return Math.max( 0, Math.floor( RC_MAX_AGE_DAYS - age ) );
}

function expiresSoon( timestamp, now ) {
	return daysLeft( timestamp, now ) <= EXPIRY_WARN_DAYS;
}

// Midnight UTC of the day `t` falls on.
function utcDay( t ) {
	const d = new Date( t );
	return Date.UTC( d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() );
}

// "Today", "1 day", "23 days", in calendar days (UTC, like the wiki's
// timestamps): an edit at 23:00 is "1 day" old at 08:00 the next morning.
function ageLabel( timestamp, now ) {
	const days = Math.round( ( utcDay( now ) - utcDay( Date.parse( timestamp ) ) ) / DAY );
	if ( days <= 0 ) {
		return 'Today';
	}
	return days === 1 ? '1 day' : days + ' days';
}

// "just now", "4 minutes ago", "2 hours ago", then calendar days.
function sinceLabel( timestamp, now ) {
	const mins = Math.floor( ( now - Date.parse( timestamp ) ) / 60000 );
	if ( mins < 1 ) {
		return 'just now';
	}
	if ( mins < 60 ) {
		return mins === 1 ? '1 minute ago' : mins + ' minutes ago';
	}
	const hours = Math.floor( mins / 60 );
	if ( hours < 24 ) {
		return hours === 1 ? '1 hour ago' : hours + ' hours ago';
	}
	return ageLabel( timestamp, now ) + ' ago';
}

/**
 * What someone else has done to a run since the queue loaded, or null.
 *
 * @param {Object} run
 * @param {Object} state { missing, unpatrolled: revid → true, patrols: revid →
 *  { user, timestamp } from the patrol log, later: revisions after the run, newest first }
 * @param {string} me
 * @param {number} now
 * @return {Object|null} { kind, count, user, timestamp, mine }. kind is deleted,
 *  expired, handled (all patrolled), partial, edited (by someone else since) or
 *  again (the run's own editor carried on).
 */
function runConflict( run, state, me, now ) {
	if ( state.missing ) {
		return { kind: 'deleted', count: 0, user: '', timestamp: '', mine: false };
	}
	const patrols = state.patrols || {};
	const gone = run.revs.filter( function ( r ) { return !state.unpatrolled[ r.revid ]; } );
	if ( gone.length ) {
		const by = gone.map( function ( r ) { return patrols[ r.revid ]; } ).filter( Boolean ).sort( function ( a, b ) {
			return Date.parse( b.timestamp ) - Date.parse( a.timestamp );
		} )[ 0 ];
		// Nobody patrolled it and it's past $wgRCMaxAge: it left Recent changes.
		const aged = !by && gone.every( function ( r ) { return daysLeft( r.timestamp, now ) === 0; } );
		return {
			kind: aged ? 'expired' : gone.length === run.revs.length ? 'handled' : 'partial',
			count: gone.length,
			user: by ? by.user : '',
			timestamp: by ? by.timestamp : '',
			mine: !!by && by.user === me
		};
	}
	// Your own edits since (a quick fix, the editor) aren't news.
	const later = ( state.later || [] ).filter( function ( r ) { return r.revid > run.toRev && r.user !== me; } )[ 0 ];
	if ( later ) {
		return { kind: later.user === run.user ? 'again' : 'edited', count: 0, user: later.user, timestamp: later.timestamp, mine: false };
	}
	return null;
}

// Settled: there's nothing left to patrol, or someone else is part-way through it.
function isSettled( c ) {
	return !!c && [ 'deleted', 'expired', 'handled', 'partial' ].indexOf( c.kind ) !== -1;
}

// Identity of a conflict, so a "carry on" holds until something else happens.
function conflictKey( c ) {
	return c ? [ c.kind, c.count, c.user, c.timestamp ].join( '|' ) : '';
}

// The sentence over the run's actions.
function conflictLine( c, run, now ) {
	const n = run.revs.length;
	const what = n === 1 ? 'this edit' : 'these ' + n + ' edits';
	const when = c.timestamp ? ' ' + sinceLabel( c.timestamp, now ) : '';
	switch ( c.kind ) {
		case 'deleted':
			return 'The page has been deleted since the queue loaded.';
		case 'expired':
			return 'This has aged out of Recent changes, so it can no longer be patrolled.';
		case 'handled':
			return c.user ?
				( c.mine ? 'You' : c.user ) + ' patrolled ' + what + when + '.' :
				'Someone has already patrolled ' + what + ', with no patrol log entry (usually a rollback).';
		case 'partial':
			return ( c.mine ? 'You' : c.user || 'Someone' ) + ' patrolled ' + c.count + ' of ' + what + when + '.';
		case 'again':
			return c.user + ' has edited the page again' + when + '. Reload the queue to see all their edits together.';
		default:
			return c.user + ' edited the page' + when + ', after this change.';
	}
}

// The short form on the queue row.
function conflictTag( c, run ) {
	if ( !isSettled( c ) ) {
		return '';
	}
	const by = c.user ? ' by ' + ( c.mine ? 'you' : c.user ) : '';
	return {
		deleted: 'Page deleted',
		expired: 'Aged out',
		handled: 'Patrolled' + by,
		partial: c.count + ' of ' + run.revs.length + ' patrolled' + by
	}[ c.kind ];
}

// The wizard's direct sources: the file was fetched by the server, so its
// licence came from the source rather than from the uploader.
const FETCHED_SOURCES = [ 'imagewizard-commons', 'imagewizard-flickr', 'imagewizard-geograph' ];

function uploadLane( tags ) {
	tags = tags || [];
	const fetched = tags.indexOf( 'imagewizard-url' ) !== -1 &&
		FETCHED_SOURCES.some( function ( t ) { return tags.indexOf( t ) !== -1; } );
	return fetched ? 'fetched' : 'own';
}

// The wizard's provenance tags (SOURCE_TAGS in image-wizard-source.js).
const SOURCE_TAG_LABELS = {
	'imagewizard-commons': 'Commons',
	'imagewizard-flickr': 'Flickr',
	'imagewizard-geograph': 'Geograph',
	'imagewizard-geograph-de': 'Geograph Deutschland',
	'imagewizard-wikimapia': 'Wikimapia',
	'imagewizard-pa': 'PA-Community',
	'imagewizard-pexels': 'Pexels',
	'imagewizard-pxhere': 'Pxhere',
	'imagewizard-youtube': 'YouTube',
	'imagewizard-own': 'Own work',
	'imagewizard-unknown': 'Unknown origin',
	'imagewizard-other': 'Other source'
};

function sourceLabel( tags ) {
	tags = tags || [];
	const hit = tags.filter( function ( t ) { return SOURCE_TAG_LABELS[ t ]; } )[ 0 ];
	if ( hit ) { return SOURCE_TAG_LABELS[ hit ]; }
	if ( tags.indexOf( 'imagewizard' ) !== -1 ) { return 'Other source'; }
	return 'Uploaded directly';
}

// LICENCE_MAP labels in image-wizard-licences.js.
const LICENCE_LABELS = {
	'cc0': 'CC0 (public domain)',
	'cc-by-4.0': 'CC BY 4.0',
	'cc-by-3.0': 'CC BY 3.0',
	'cc-by-sa-4.0': 'CC BY-SA 4.0',
	'cc-by-sa-3.0': 'CC BY-SA 3.0',
	'cc-by-sa-2.0': 'CC BY-SA 2.0',
	'cc-by-nc-nd': 'CC BY-NC-ND'
};
// Notice cards that are a licence, for |license=custom (the card is the licence).
const LICENCE_CARD = /^(cc[-\s]|cc0|pd[-\s]|gfdl|attribution|copyrighted|public ?domain|fair ?use)/i;
// The wizard's catch-all labels, which say nothing a patroller can use.
const VAGUE_SOURCE = /^(other \/ not listed|unknown|other)$/i;

// "[[Linnanmäki|the park]] ''1975''" → "the park 1975"
function plainText( v ) {
	return String( v || '' )
		.replace( /\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/g, '$1' )
		.replace( /\[https?:\/\/[^\s\]]+\s+([^\]]*)\]/g, '$1' )
		.replace( /'{2,}/g, '' )
		.replace( /\s+/g, ' ' )
		.trim();
}

// "watch?v{{=}}abc" → "watch?v=abc". A pipe becomes %7C, so a URL match
// doesn't stop at it.
function unescapeMagic( s ) {
	return s.replace( /\{\{\s*=\s*\}\}/g, '=' ).replace( /\{\{\s*!\s*\}\}/g, '%7C' );
}

// "https://www.finna.fi/Record/…" → "finna.fi"
function hostOf( url ) {
	const m = /^https?:\/\/(?:www\.)?([^/?#:]+)/i.exec( url || '' );
	return m ? m[ 1 ].toLowerCase() : '';
}

/**
 * What a file page says about the file: its {{Image documentation}} (or an
 * imported {{Information}}) plus the notice cards beside it. A card-backed
 * source ({{Flickr|url}}) carries its link in the card, not in |url=.
 *
 * `claim` is what the patroller is judging: 'own' (the uploader says they took
 * it, or says nothing), 'found' (credited elsewhere) or 'unknown' (the uploader
 * didn't know).
 */
function fileDoc( text ) {
	text = text || '';
	const doc = nw.readTemplates( text, /\{\{\s*(?:[Ii]mage[ _]documentation|[Ii]nformation)\s*(?=[|}])/ )[ 0 ];
	const p = doc ? doc.params : {};
	// A card's unnamed URL escapes = and | as {{=}} and {{!}}; read them back.
	const rest = unescapeMagic( doc ? text.slice( 0, doc.start ) + text.slice( doc.end ) : text );
	const cardUrl = ( /https?:\/\/[^\s|}\]<]+/.exec( rest ) || [] )[ 0 ] || '';
	const cards = ( rest.match( /\{\{\s*[^{}|\n]+?\s*(?=[|}])/g ) || [] ).map( function ( c ) {
		return c.replace( /^\{\{\s*/, '' ).trim();
	} );
	const licenceKey = String( p.license || p.licence || '' ).trim().toLowerCase();
	const licenceCards = cards.filter( function ( c ) { return LICENCE_CARD.test( c ); } );
	const source = plainText( p.source );
	const attractions = String( p.attraction || '' ).split( '#' ).map( function ( a ) { return a.trim(); } ).filter( Boolean );
	const park = plainText( p.park );

	let claim = 'own';
	if ( /^unknown$/i.test( source ) || cards.indexOf( 'UnknownOrigin' ) !== -1 ) {
		claim = 'unknown';
	} else if ( source && !/^own work$/i.test( source ) ) {
		claim = 'found';
	}

	// The default caption repeats the subject; only a written one is news.
	const caption = plainText( p.description );
	const defaultCaption = [ attractions.join( ', ' ), park ].filter( Boolean ).join( ' at ' );

	return {
		claim: claim,
		source: VAGUE_SOURCE.test( source ) ? '' : source,
		sourceUrl: unescapeMagic( String( p.url || '' ) ).trim() || cardUrl,
		author: plainText( p.author ),
		licence: LICENCE_LABELS[ licenceKey ] || licenceCards.join( ', ' ) ||
			( licenceKey && licenceKey !== 'custom' && licenceKey !== 'unsure' ? p.license || p.licence : '' ),
		date: plainText( p.date ),
		attractions: attractions,
		park: park,
		caption: caption && caption !== defaultCaption ? caption : ''
	};
}

// imageinfo metadata ([{name,value}]) → the camera fields the file view shows.
function exif( metadata ) {
	const m = {};
	( metadata || [] ).forEach( function ( e ) {
		if ( e && e.name ) {
			m[ e.name ] = e.value;
		}
	} );
	const model = String( m.Model || '' ).trim();
	const make = String( m.Make || '' ).trim();
	const date = String( m.DateTimeOriginal || m.DateTime || '' ).trim();
	return {
		camera: model ? ( make && model.indexOf( make.split( ' ' )[ 0 ] ) === -1 ? make + ' ' + model : model ) : '',
		taken: date ? date.replace( /^(\d{4}):(\d\d):(\d\d)/, '$1-$2-$3' ) : '',
		gps: m.GPSLatitude !== undefined && m.GPSLongitude !== undefined
	};
}

function isLowRes( width, height ) {
	return Math.min( width || 0, height || 0 ) < LOW_RES_PX;
}

// Orientation-free size: 4000 × 6000 and 6000 × 4000 are the same camera.
function sizeKey( width, height ) {
	return Math.max( width, height ) + '×' + Math.min( width, height );
}

/**
 * The uploader's usual camera, from their recent files: the largest group
 * sharing a camera model and size. A file "matches" when it is in that group.
 *
 * @param {Array<{name, camera, width, height}>} files
 * @return {{camera:string, size:string, members:Array}|null} null when no
 *   group of two or more has a camera recorded
 */
function usualCamera( files ) {
	const groups = {};
	files.forEach( function ( f ) {
		if ( !f.camera ) {
			return;
		}
		const k = f.camera + '|' + sizeKey( f.width, f.height );
		( groups[ k ] = groups[ k ] || [] ).push( f );
	} );
	let best = null;
	Object.keys( groups ).forEach( function ( k ) {
		if ( groups[ k ].length >= 2 && ( !best || groups[ k ].length > best.members.length ) ) {
			best = { camera: k.split( '|' )[ 0 ], size: k.split( '|' )[ 1 ], members: groups[ k ] };
		}
	} );
	return best;
}

function matchesCamera( file, usual ) {
	return !!usual && file.camera === usual.camera && sizeKey( file.width, file.height ) === usual.size;
}

// Camera models across a set of files, most used first: [{camera, count}]
function cameraCounts( files ) {
	const c = {};
	files.forEach( function ( f ) {
		const k = f.camera || '';
		c[ k ] = ( c[ k ] || 0 ) + 1;
	} );
	return Object.keys( c ).map( function ( k ) {
		return { camera: k, count: c[ k ] };
	} ).sort( function ( a, b ) { return b.count - a.count; } );
}

/**
 * The first {{Infobox …}} in a page, as an ordered param list.
 * @return {{name:string, params:Object, order:Array<string>}|null}
 */
function readInfobox( text ) {
	const t = nw.readTemplates( text || '', /\{\{\s*[Ii]nfobox[ _](?!past)/ )[ 0 ];
	if ( !t ) {
		return null;
	}
	return { name: t.name, params: t.params, order: Object.keys( t.params ) };
}

// Fields worth comparing between a duplicate and the article it duplicates.
const SKIP_FIELDS = [ 'image', 'image2', 'image3', 'caption', 'units', 'video', 'video2', 'video3', 'logo', 'class' ];

/**
 * Rows for "anything only the new page has?": every field the new page fills,
 * against the existing article's value.
 *   only    the existing article has the field but leaves it blank — copyable
 *   missing the existing article's infobox has no such field
 *   same    equal after trimming
 *   differs both filled, different
 */
function compareInfoboxes( fresh, existing ) {
	if ( !fresh ) {
		return [];
	}
	const old = ( existing && existing.params ) || {};
	return fresh.order.filter( function ( k ) {
		return fresh.params[ k ] && SKIP_FIELDS.indexOf( k ) === -1 && !/^\d+$/.test( k );
	} ).map( function ( k ) {
		const a = fresh.params[ k ];
		let status;
		if ( !Object.prototype.hasOwnProperty.call( old, k ) ) {
			status = 'missing';
		} else if ( !old[ k ] ) {
			status = 'only';
		} else {
			status = old[ k ].replace( /\s+/g, ' ' ) === a.replace( /\s+/g, ' ' ) ? 'same' : 'differs';
		}
		return { key: k, value: a, existing: old[ k ] || '', status: status };
	} );
}

/**
 * Set one field in the first infobox, keeping the line's alignment.
 *
 * Only a field that is already there and sits on one line can be set: a
 * value spanning lines (a list, a nested template) is left to the editor.
 * With onlyBlank, a filled field is refused too — copying across never
 * overwrites what an article already says. Returns null when refused.
 */
function setParam( text, key, value, onlyBlank ) {
	const box = nw.readTemplates( text, /\{\{\s*[Ii]nfobox[ _](?!past)/ )[ 0 ];
	if ( !box ) {
		return null;
	}
	const current = box.params[ key.toLowerCase() ];
	if ( current === undefined || current.indexOf( '\n' ) !== -1 || ( onlyBlank && current ) ) {
		return null;
	}
	const body = text.slice( box.start, box.end );
	const esc = key.replace( /[.*+?^${}()|[\]\\\/]/g, '\\$&' );
	// The field's name, then everything up to the next field or the close.
	// Trailing spaces go with it, so "|product      = " doesn't keep one.
	const re = new RegExp( '(\\|[ \\t]*' + esc + '[ \\t]*=)([^\\n]*?)[ \\t]*(?=\\n|\\|(?![^[]*\\]\\])|\\}\\})', 'i' );
	const m = re.exec( body );
	if ( !m || m[ 2 ].trim() !== current ) {
		return null;
	}
	const at = box.start + m.index;
	const v = String( value ).replace( /\r?\n+/g, ' ' ).trim();
	return text.slice( 0, at ) + m[ 1 ] + ( v ? ' ' + v : '' ) + text.slice( at + m[ 0 ].length );
}

function setBlankParam( text, key, value ) {
	return setParam( text, key, value, true );
}

/**
 * Rename a field in the first infobox, value and all, keeping the "=" where
 * it was when the padding allows. Refused (null) when `to` is already there.
 */
function renameParam( text, from, to ) {
	const box = nw.readTemplates( text, /\{\{\s*[Ii]nfobox[ _](?!past)/ )[ 0 ];
	if ( !box || box.params[ from ] === undefined || box.params[ to ] !== undefined ) {
		return null;
	}
	const body = text.slice( box.start, box.end );
	const esc = from.replace( /[.*+?^${}()|[\]\\\/]/g, '\\$&' );
	const m = new RegExp( '(\\|[ \\t]*)' + esc + '([ \\t]*)=', 'i' ).exec( body );
	if ( !m ) {
		return null;
	}
	const pad = m[ 2 ] ? Math.max( 1, m[ 2 ].length + from.length - to.length ) : 0;
	const at = box.start + m.index;
	return text.slice( 0, at ) + m[ 1 ] + to + ' '.repeat( pad ) + '=' +
		text.slice( at + m[ 0 ].length );
}

// Fields whose value is normally a link to another page.
const LINK_FIELDS = [ 'park', 'manufacturer', 'product', 'designer', 'builder', 'owner', 'operator',
	'replaced', 'replacement', 'theme_manufacturer', 'train_manufacturer', 'onsite_construction' ];

function isLinkField( key ) {
	return LINK_FIELDS.indexOf( key ) !== -1;
}

// "Galaxi (product)" → "[[Galaxi (product)|Galaxi]]"; "SDC" → "[[SDC]]"
function linkTo( title ) {
	const base = String( title ).replace( /\s*\([^)]*\)\s*$/, '' );
	return base && base !== title ? '[[' + title + '|' + base + ']]' : '[[' + title + ']]';
}

/**
 * An edit summary for a set of field changes, in the house voice:
 * "Add product", "Add product and opening date; change country".
 * changes: [{ key, before, after }]
 */
function fixSummary( changes ) {
	const add = [], change = [], remove = [];
	changes.forEach( function ( c ) {
		const words = fieldWords( c.key );
		if ( !c.before ) {
			add.push( words );
		} else if ( !c.after ) {
			remove.push( words );
		} else {
			change.push( words );
		}
	} );
	function list( a ) {
		return a.length > 1 ? a.slice( 0, -1 ).join( ', ' ) + ' and ' + a[ a.length - 1 ] : a[ 0 ];
	}
	const parts = [];
	if ( add.length ) { parts.push( 'add ' + list( add ) ); }
	if ( change.length ) { parts.push( 'change ' + list( change ) ); }
	if ( remove.length ) { parts.push( 'remove ' + list( remove ) ); }
	const s = parts.join( '; ' );
	return s.charAt( 0 ).toUpperCase() + s.slice( 1 );
}

// ── coordinates ─────────────────────────────────────────────────────────────

// The infobox's own type, for its pin's fill. Past locations take the main one's.
const COORD_TYPES = [
	[ /coaster/, 'coaster' ], [ /water slide/, 'slide' ], [ /amusement park/, 'park' ], [ /ride/, 'ride' ]
];

function coordValue( v ) {
	const s = String( v || '' ).trim();
	return s && /^[-+]?\d+(\.\d+)?$/.test( s ) ? parseFloat( s ) : null;
}

/**
 * Every infobox's coordinate in a text, the current location and each
 * {{Infobox past}}. Keyed so one infobox pairs with itself across revisions:
 * the main one by order, a past one by its park.
 */
function readCoords( text ) {
	const seen = {};
	let type = '';
	return nw.readTemplates( text || '', /\{\{\s*[Ii]nfobox[ _]/ ).map( function ( t ) {
		const name = t.name.replace( /_/g, ' ' ).replace( /\s+/g, ' ' ).toLowerCase();
		const past = /^infobox past/.test( name );
		const park = past ? String( t.params.park || '' ).replace( /\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/g, '$1' ).trim() : '';
		if ( !past && !type ) {
			const hit = COORD_TYPES.filter( function ( c ) { return c[ 0 ].test( name ); } )[ 0 ];
			type = hit ? hit[ 1 ] : 'ride';
		}
		const base = past ? 'past:' + park.toLowerCase() : 'main';
		seen[ base ] = ( seen[ base ] || 0 ) + 1;
		const lat = String( t.params.coord_lat || '' ).trim();
		const lon = String( t.params.coord_long || '' ).trim();
		return { key: base + '#' + seen[ base ], past: past, park: park, lat: lat, lon: lon };
	} ).filter( function ( c ) {
		return c.lat || c.lon;
	} ).map( function ( c ) {
		return Object.assign( c, { type: type || 'ride' } );
	} );
}

// A coordinate as the map reads it, or null if it isn't one.
function coordPoint( c ) {
	const lat = coordValue( c.lat );
	const lon = coordValue( c.lon );
	return lat !== null && lon !== null && Math.abs( lat ) <= 90 && Math.abs( lon ) <= 180 ? { lat: lat, lon: lon } : null;
}

// Great-circle distance in metres.
function metresBetween( a, b ) {
	const r = Math.PI / 180;
	const dLat = ( b.lat - a.lat ) * r;
	const dLon = ( b.lon - a.lon ) * r;
	const h = Math.pow( Math.sin( dLat / 2 ), 2 ) +
		Math.cos( a.lat * r ) * Math.cos( b.lat * r ) * Math.pow( Math.sin( dLon / 2 ), 2 );
	return 2 * 6371008.8 * Math.asin( Math.min( 1, Math.sqrt( h ) ) );
}

/**
 * The coordinates a change added, moved or removed, one row per infobox.
 * A value rewritten without moving (51.50 → 51.500) is no change.
 *
 * @return {Array<{key, past, park, type, kind: 'added'|'moved'|'removed',
 *   before: ?{lat,lon}, after: ?{lat,lon}, beforeText, afterText, metres: ?number}>}
 *   before/after are null where a side has no coordinate or one the map can't read.
 */
function coordChanges( before, after ) {
	const old = {};
	readCoords( before ).forEach( function ( c ) { old[ c.key ] = c; } );
	const rows = [];
	const row = function ( a, b ) {
		const pa = a && coordPoint( a );
		const pb = b && coordPoint( b );
		const ta = a ? a.lat + ', ' + a.lon : '';
		const tb = b ? b.lat + ', ' + b.lon : '';
		if ( pa && pb ? pa.lat === pb.lat && pa.lon === pb.lon : ta === tb ) {
			return;
		}
		const c = b || a;
		rows.push( {
			key: c.key, past: c.past, park: c.park, type: c.type,
			kind: !a ? 'added' : !b ? 'removed' : 'moved',
			before: pa || null, after: pb || null, beforeText: ta, afterText: tb,
			metres: pa && pb ? Math.round( metresBetween( pa, pb ) ) : null
		} );
	};
	readCoords( after ).forEach( function ( c ) {
		row( old[ c.key ] || null, c );
		delete old[ c.key ];
	} );
	Object.keys( old ).forEach( function ( k ) { row( old[ k ], null ); } );
	return rows;
}

// 35 → "35 m", 1234 → "1.2 km", 152000 → "152 km"
function distanceLabel( m ) {
	if ( m < 1000 ) {
		return m + ' m';
	}
	return ( m < 10000 ? ( m / 1000 ).toFixed( 1 ) : Math.round( m / 1000 ).toLocaleString( 'en-GB' ) ) + ' km';
}

// An infobox field as words: "opened" → "opening date", "riders/train" → "riders per train".
const FIELD_WORDS = {
	opened: 'opening date', closed: 'closing date', opening: 'opening date', closing: 'closing date',
	'lift/launch': 'lift or launch', 'riders/train': 'riders per train', 'riders/hour': 'riders per hour',
	coord: 'coordinates'
};
function fieldWords( key ) {
	return FIELD_WORDS[ key ] || String( key ).replace( /[_\/]/g, ' ' ).replace( /(\D)(\d+)$/, '$1 $2' );
}

// Words for comparing names: lower case, accents off, no parenthetical.
function nameTokens( name ) {
	return String( name || '' )
		.replace( /\s*\([^)]*\)\s*$/, '' )
		.normalize( 'NFD' ).replace( /[̀-ͯ]/g, '' )
		.toLowerCase()
		.split( /[^a-z0-9]+/ )
		.filter( function ( w ) { return w && [ 'the', 'de', 'des', 'du', 'la', 'le', 'at', 'of' ].indexOf( w ) === -1; } );
}

// Share of the smaller name's words found in the other. 1 = one contains the other.
function nameOverlap( a, b ) {
	const ta = nameTokens( a ), tb = nameTokens( b );
	if ( !ta.length || !tb.length ) {
		return 0;
	}
	const small = ta.length <= tb.length ? ta : tb;
	const big = small === ta ? tb : ta;
	return small.filter( function ( w ) { return big.indexOf( w ) !== -1; } ).length / small.length;
}

// The heading the welcome goes under, by hand or from here. MediaWiki's own
// summary for a new section carries it, so a welcome can be told from a message.
const WELCOME_HEADING = 'Welcome to Coasterpedia';
const WELCOME_SUMMARY = /^\/\*\s*Welcome to Coasterpedia\s*\*\//i;
const WELCOME_DAYS = 90;

// Template:User welcome message is substituted, so its words are what's there
// to find; the heading is the poster's own.
function isWelcomed( text ) {
	return /^==\s*Welcome to Coasterpedia\s*==/im.test( text || '' ) || /Hello and welcome to Coasterpedia/i.test( text || '' );
}

/**
 * Whether to offer the welcome: never twice, and only to someone with no talk
 * page yet or a new account whose page holds other messages. An older page
 * without one may have had it archived.
 * o: { anon, registration, exists, text } of the user and their talk page
 */
function needsWelcome( o, now ) {
	if ( o.anon || isWelcomed( o.text ) ) {
		return false;
	}
	return !o.exists || ( !!o.registration && now - Date.parse( o.registration ) < WELCOME_DAYS * 86400000 );
}

/**
 * Earlier messages on a user talk page, from its revisions. The tool's own
 * messages carry "Patrol message: <reasons> (<page>)" in their summary, so the
 * reasons can be read back; anything else by someone other than the user is
 * listed as written by hand.
 *
 * @param {Array} revs prop=revisions rows, newest first (user, timestamp, comment, tags)
 * @param {string} owner the talk page's user
 */
function messageHistory( revs, owner ) {
	return ( revs || [] ).filter( function ( r ) {
		return r.user && r.user !== owner && !( r.tags || [] ).some( function ( t ) { return t === 'mw-reverted'; } );
	} ).map( function ( r ) {
		const m = /Patrol message: ([^()]*?)\s*(?:\((.*)\))?\s*$/.exec( r.comment || '' );
		if ( WELCOME_SUMMARY.test( r.comment || '' ) ) {
			return { user: r.user, timestamp: r.timestamp, tool: true, reasons: [ 'Welcome' ], page: '', summary: '' };
		}
		return {
			user: r.user,
			timestamp: r.timestamp,
			tool: !!m,
			reasons: m ? m[ 1 ].split( /\s*,\s*/ ).filter( Boolean ) : [],
			page: m ? ( m[ 2 ] || '' ) : '',
			summary: m ? '' : ( r.comment || '' ).replace( /^\/\*\s*(.*?)\s*\*\/\s*/, '$1 ' ).trim()
		};
	} );
}

// Does an earlier message share a reason with this one?
function sameReason( entry, labels ) {
	return entry.reasons.some( function ( r ) { return labels.indexOf( r ) !== -1; } );
}

// "Patrol message: Citation formatting, Parameter issue (Kettingmolen)"
function messageSummary( labels, page ) {
	return 'Patrol message: ' + labels.join( ', ' ) + ( page ? ' (' + page + ')' : '' );
}

// The patroller's own words for an "Other" reason, else the reason's label.
function reasonWords( o ) {
	return ( o.why || '' ).trim() || String( o.reasonLabel || '' ).toLowerCase();
}

// Fallback wording, used only when Template:Patrol message can't be expanded.
function fallbackDraft( o ) {
	const page = o.page ? '[[' + o.page + ']]' : 'the page';
	const why = o.note ? ' ' + o.note : '';
	if ( o.also ) {
		return alsoDraft( o, page ) + why;
	}
	switch ( o.kind ) {
		case 'revert':
			return 'Hi ' + o.user + ', I\'ve undone your edit to ' + page + ' (' + reasonWords( o ) + ').' + why +
				' If you have a source, add it in the article text next to the sentence it supports, then make the change again.';
		case 'fix':
			return 'Hi ' + o.user + ', thanks for your edit to ' + page + '. I\'ve made a correction (' + reasonWords( o ) + ').' + why;
		case 'delete':
			return 'Hi ' + o.user + ', I\'ve deleted ' + page + ' (' + reasonWords( o ) + ').' + why + ' Reply here if you have any questions.';
		case 'redirect':
			return 'Hi ' + o.user + ', thanks for writing about this. We already have an article on it, [[' + o.target + ']], so I\'ve made ' + page +
				' a redirect there.' + why + ' ' + ( o.revision ? '[[Special:PermanentLink/' + o.revision + '|Your version]]' : 'Your version' ) +
				' is still in the page history, and anything in it that\'s missing from [[' + o.target + ']] would be very welcome.';
		case 'draft':
			return 'Hi ' + o.user + ', thanks for starting ' + page + '. I\'ve moved it to Draft space so it can be finished before it goes live.' + why;
		case 'file':
			return 'Hi ' + o.user + ', I\'ve removed your upload ' + page + ' (' + reasonWords( o ) + ').' + why;
		default:
			return 'Hi ' + o.user + ', thanks for your edit to ' + page + '. It needs a little finishing (' + reasonWords( o ) + ').' + why +
				' I\'ve left a note on the article so anyone can help.';
	}
}

/*
 * A second message to the same person in one session joins the first, so it
 * skips the greeting and the sign-off already said above it. also: 'same'
 * when the reason matches the message before it, else 'yes'.
 */
function alsoDraft( o, page ) {
	const lead = {
		revert: 'I\'ve also undone your edit to ' + page,
		fix: 'I\'ve also made a small correction to ' + page,
		delete: 'I\'ve also removed ' + page,
		redirect: 'I\'ve also made ' + page + ' a redirect to [[' + o.target + ']]',
		draft: 'I\'ve also moved ' + page + ' to Draft space',
		file: 'I\'ve also removed your upload ' + page
	}[ o.kind ] || page + ' needs a little finishing too';
	if ( o.also === 'same' ) {
		return lead + ', for the same reason.';
	}
	if ( o.kind === 'delete' && o.why ) {
		return lead + ' (' + o.why.trim() + ').';
	}
	return lead + ( o.kind === 'delete' || o.kind === 'draft' || o.kind === 'redirect' ? '.' : ' (' + reasonWords( o ) + ').' );
}

/**
 * The heading once a section holds messages about several pages:
 * "Your edits to A and B", "Your edits to A and 3 other pages".
 */
function joinedHeading( pages ) {
	const files = pages.every( function ( p ) { return /^File:/.test( p ); } );
	const names = pages.map( function ( p ) { return p.replace( /^File:/, '' ); } );
	const lead = files ? 'Your uploads ' : 'Your edits to ';
	if ( names.length < 3 ) {
		return lead + names.join( ' and ' );
	}
	return lead + names[ 0 ] + ' and ' + ( names.length - 1 ) + ( files ? ' other files' : ' other pages' );
}

// ── Needs work notes ─────────────────────────────────────────────────────────

const MONTHS = [ 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December' ];
const SIGNED_AT = new RegExp( '(\\d\\d):(\\d\\d), (\\d{1,2}) (' + MONTHS.join( '|' ) + ') (\\d{4}) \\(UTC\\)', 'g' );
const USER_LINK = /\[\[\s*:?\s*(?:User(?:[ _]talk)?\s*:|Special:Contributions\/)\s*([^\]|#/]+)/gi;
const HEADING = /^(=+)[ \t]*([^=\n](?:[^\n]*[^=\n])?)[ \t]*\1[ \t]*$/mg;

function userName( v ) {
	const n = v.replace( /_/g, ' ' ).trim();
	return n.charAt( 0 ).toUpperCase() + n.slice( 1 );
}

/**
 * The signed comments in a stretch of talk page, in order. A note's own
 * signature, which sits straight after its box, is one with no text.
 * @return {Array<{user: string, time: string, text: string}>}
 */
function talkComments( text ) {
	const out = [];
	let from = 0, m;
	SIGNED_AT.lastIndex = 0;
	while ( ( m = SIGNED_AT.exec( text ) ) ) {
		const chunk = text.slice( from, m.index );
		from = SIGNED_AT.lastIndex;
		let user = '', sig = -1, u;
		USER_LINK.lastIndex = 0;
		const links = [];
		while ( ( u = USER_LINK.exec( chunk ) ) ) {
			links.push( { user: userName( u[ 1 ] ), at: u.index, page: /^\[\[\s*:?\s*User\s*:/i.test( u[ 0 ] ) } );
		}
		if ( links.length ) {
			// The signature starts at the signer's last user-page link; a link to
			// someone else before it is a mention, and belongs to the comment.
			user = links[ links.length - 1 ].user;
			const own = links.filter( function ( l ) { return l.user === user; } );
			const pages = own.filter( function ( l ) { return l.page; } );
			sig = ( pages.length ? pages[ pages.length - 1 ] : own[ own.length - 1 ] ).at;
		}
		out.push( {
			user: user,
			time: new Date( Date.UTC( +m[ 5 ], MONTHS.indexOf( m[ 4 ] ), +m[ 3 ], +m[ 1 ], +m[ 2 ] ) ).toISOString(),
			text: ( sig === -1 ? chunk : chunk.slice( 0, sig ) ).split( '\n' ).map( function ( l ) {
				return l.replace( /^[ \t]*[:*#]+[ \t]*/, '' ).trim();
			} ).filter( Boolean ).join( '\n' )
		} );
	}
	return out;
}

// A talk page cut at its headings: { heading, start, body, end }, the lead included.
function talkSections( text ) {
	const out = [ { heading: '', start: 0, body: 0, end: text.length } ];
	let m;
	HEADING.lastIndex = 0;
	while ( ( m = HEADING.exec( text ) ) ) {
		out[ out.length - 1 ].end = m.index;
		out.push( { heading: m[ 2 ].trim(), start: m.index, body: HEADING.lastIndex, end: text.length } );
	}
	return out;
}

function latest( rows, key ) {
	return rows.reduce( function ( a, b ) { return !a || Date.parse( b[ key ] ) >= Date.parse( a[ key ] ) ? b : a; }, null );
}

/**
 * Every open note on a talk page, with what's been said since.
 *
 * `base` is when a patroller last dealt with it: their newest comment under
 * the note, or the note itself. Anything an editor does after that is news,
 * so a patroller's reply is what clears it, for every patroller.
 *
 * @param {string} talk title
 * @param {string} text of the talk page
 * @param {function(string): boolean} isStaff patrollers, admins and bots
 */
function openNotes( talk, text, isStaff ) {
	const notes = nw.parseNotes( text );
	const sections = talkSections( text );
	const holds = function ( s, n ) { return n.start >= s.start && n.start < s.end; };
	return notes.filter( function ( n ) { return n.open; } ).map( function ( n ) {
		const ours = function ( user ) { return user === n.by || isStaff( user ); };
		const home = sections.filter( function ( s ) { return holds( s, n ); } )[ 0 ];
		// Two notes under one heading: each one's thread stops at the next box.
		const nextNote = notes.filter( function ( o ) { return o.start > n.start && holds( home, o ); } )[ 0 ];
		const thread = talkComments( text.slice( n.end, nextNote ? nextNote.start : home.end ) );
		const signed = thread[ 0 ] && !thread[ 0 ].text && thread[ 0 ].user === n.by ? thread[ 0 ].time : '';
		const noted = signed || ( /^\d{4}-\d\d-\d\d$/.test( n.date ) ? n.date + 'T00:00:00.000Z' : '1970-01-01T00:00:00.000Z' );
		const staffSaid = latest( thread.filter( function ( c ) { return ours( c.user ); } ), 'time' );
		const base = staffSaid && Date.parse( staffSaid.time ) > Date.parse( noted ) ? staffSaid.time : noted;

		// Comments under other headings count too, unless a patroller answered there.
		const elsewhere = [];
		sections.forEach( function ( s ) {
			if ( notes.some( function ( o ) { return holds( s, o ); } ) ) {
				return;
			}
			const said = talkComments( text.slice( s.body, s.end ) );
			const answered = latest( said.filter( function ( c ) { return ours( c.user ); } ), 'time' );
			const after = Math.max( Date.parse( base ), answered ? Date.parse( answered.time ) : 0 );
			said.forEach( function ( c ) {
				if ( c.text && !ours( c.user ) && Date.parse( c.time ) > after ) {
					elsewhere.push( Object.assign( { heading: s.heading }, c ) );
				}
			} );
		} );
		const fresh = thread.filter( function ( c ) { return c.text && !ours( c.user ) && Date.parse( c.time ) > Date.parse( base ); } );
		return {
			key: talk + ':' + n.index,
			talk: talk,
			note: n,
			noted: noted,
			base: base,
			thread: thread.filter( function ( c ) { return c.text; } ),
			elsewhere: elsewhere,
			reply: latest( fresh.concat( elsewhere ), 'time' ),
			edit: null
		};
	} );
}

// The newest edit an editor made to the article after `base`, leaving out
// patrollers, bots and edits that were reverted.
function editSince( revs, base, isStaff ) {
	return latest( revs.filter( function ( r ) {
		return Date.parse( r.timestamp ) > Date.parse( base ) && r.user && !isStaff( r.user ) &&
			( r.tags || [] ).indexOf( 'mw-reverted' ) === -1;
	} ), 'timestamp' );
}

/**
 * Which list a note belongs in: 'check' (an editor says it's fixed), 'since'
 * (they replied or edited after a patroller last dealt with it) or 'wait'.
 */
function workState( item ) {
	return item.note.reviewing ? 'check' : item.reply || item.edit || item.gone ? 'since' : 'wait';
}

// When the thing a patroller has to look at happened, or the note's own date.
function workTime( item ) {
	switch ( workState( item ) ) {
		case 'check':
			return item.reply && item.reply.user === item.note.fixedby ? item.reply.time :
				/^\d{4}-\d\d-\d\d$/.test( item.note.fixed ) ? item.note.fixed + 'T00:00:00.000Z' : item.noted;
		case 'since':
			return item.reply ? item.reply.time : item.edit ? item.edit.timestamp : item.noted;
		default:
			return item.noted;
	}
}

// The notes in their three lists, each oldest first.
function workLists( items ) {
	const out = { check: [], since: [], wait: [] };
	items.forEach( function ( it ) { out[ workState( it ) ].push( it ); } );
	Object.keys( out ).forEach( function ( k ) {
		out[ k ].sort( function ( a, b ) { return Date.parse( workTime( a ) ) - Date.parse( workTime( b ) ) || ( a.key < b.key ? -1 : 1 ); } );
	} );
	return out;
}

// The short line on a note's row.
function workLine( item ) {
	const n = item.note;
	switch ( workState( item ) ) {
		case 'check':
			return ( n.fixedby || 'An editor' ) + ' says it\'s fixed';
		case 'since':
			return item.reply ? item.reply.user + ' replied' : item.edit ? item.edit.user + ' edited it' : 'The article has gone';
		default:
			return n.user ? 'From ' + n.user + '\'s ' + ( /^0-/.test( n.revs ) ? 'page' : 'edits' ) : 'Noted by ' + n.by;
	}
}

/**
 * A comment's wikitext as plain pieces, some of them links: { text, page } for
 * a wiki link, { text, url } for a web one. Nothing here is ever HTML.
 */
function textBits( v ) {
	const src = String( v || '' ).replace( /\{\{!\}\}/g, '|' ).replace( /&#123;/g, '{' ).replace( /&#125;/g, '}' ).replace( /&#32;/g, ' ' ).replace( /'{2,}/g, '' );
	const re = /\[\[([^\]|]+)(?:\|([^\]]*))?\]\]|\[(https?:\/\/[^\s\]]+)(?:\s+([^\]]*))?\]|(https?:\/\/[^\s<>[\]]*[^\s<>[\].,;:!?)'"])/g;
	const out = [];
	let last = 0, m;
	while ( ( m = re.exec( src ) ) ) {
		if ( m.index > last ) {
			out.push( { text: src.slice( last, m.index ) } );
		}
		if ( m[ 1 ] ) {
			out.push( { text: ( m[ 2 ] || m[ 1 ].replace( /^:/, '' ) ).trim(), page: m[ 1 ].replace( /^\s*:/, '' ).trim() } );
		} else {
			out.push( { text: ( m[ 4 ] || m[ 3 ] || m[ 5 ] ).trim(), url: m[ 3 ] || m[ 5 ] } );
		}
		last = re.lastIndex;
	}
	if ( last < src.length ) {
		out.push( { text: src.slice( last ) } );
	}
	return out;
}

// ── Nominations for deletion ─────────────────────────────────────────────────

const DELETE_TAG = /\{\{\s*[Dd]elete\s*(?=[|}])/;
// The talk page heading a discussion is opened under, and how it's found again.
const DISCUSSION_HEADING = 'Deletion discussion';
// A discussion nobody has added to for this long goes back to the patrollers.
const DISCUSSION_DAYS = 14;
const NOT_ARTICLES = /^(?:user|user talk|talk|special|coasterpedia|help|file|category|template|mediawiki|module|wikipedia|w)\s*:/i;

/**
 * The Delete notice on a page: where it is and what reason it gives. The
 * reason is written as |reason= or unnamed; an unnamed one with an equals sign
 * in it (a link, say) parses as a made-up parameter, so it's read back whole.
 * @return {{start: number, end: number, reason: string}|null}
 */
function deleteTag( text ) {
	const t = nw.readTemplates( text || '', DELETE_TAG )[ 0 ];
	if ( !t ) {
		return null;
	}
	const inner = text.slice( t.start + 2, t.end - 2 );
	const bar = inner.indexOf( '|' );
	return { start: t.start, end: t.end, reason: t.params.reason || t.params[ 1 ] || ( t.params.reason === undefined && bar !== -1 ? inner.slice( bar + 1 ).trim() : '' ) };
}

// The page without its notice, or null when it has none.
function dropDeleteTag( text ) {
	const t = deleteTag( text );
	if ( !t ) {
		return null;
	}
	const before = text.slice( 0, t.start ), after = text.slice( t.end );
	if ( !before.trim() ) {
		return after.replace( /^\s+/, '' );
	}
	return after.trim() ? before + after.replace( /^[ \t]*\n?/, '' ) : before.replace( /\s+$/, '' );
}

/**
 * The revision that nominated the page: the oldest of the newest unbroken
 * stretch carrying the notice. `sure` is false when the stretch runs off the
 * end of what was read.
 * @param {Array} revs newest first, each { user, timestamp, revid, text }
 */
function nominatedIn( revs ) {
	let hit = null;
	for ( let i = 0; i < revs.length; i++ ) {
		if ( !deleteTag( revs[ i ].text ) ) {
			return { rev: hit, sure: true };
		}
		hit = revs[ i ];
	}
	return { rev: hit, sure: false };
}

/**
 * What Coasterpedia:Articles for deletion says about a page: the last bullet
 * that opens with it, without its signature. People often explain themselves
 * there and leave the notice blank.
 */
function afdEntry( text, title ) {
	let out = '';
	String( text || '' ).split( '\n' ).forEach( function ( line ) {
		const body = ( /^\*(?![*:#])\s*(.*)$/.exec( line ) || [] )[ 1 ];
		if ( !body ) {
			return;
		}
		const link = /^\[\[\s*:?\s*([^\]|#]+)[^\]]*\]\]/.exec( body );
		const bare = userName( body ).indexOf( title ) === 0;
		if ( !( link && userName( link[ 1 ] ) === title ) && !bare ) {
			return;
		}
		out = ( link ? body.slice( link[ 0 ].length ) : body.slice( title.length ) )
			.replace( /\[\[\s*(?:User(?:[ _]talk)?\s*:|Special:Contributions\/)[\s\S]*$/i, '' ).replace( /^[\s,:;.–—-]+/, '' ).trim();
	} );
	return out;
}

// The articles a reason links to, which is usually the one that should stay.
function linkedArticles( text, title ) {
	const out = [];
	const re = /\[\[\s*:?\s*([^\]|#]+)/g;
	let m;
	while ( ( m = re.exec( text || '' ) ) ) {
		const t = userName( m[ 1 ] );
		if ( t && t !== title && !NOT_ARTICLES.test( t ) && out.indexOf( t ) === -1 ) {
			out.push( t );
		}
	}
	return out;
}

/**
 * The discussion opened about a nomination on the page's talk page, or null.
 * One from before the page was nominated belongs to an earlier nomination.
 */
function deletionTalk( text, nominated, isStaff ) {
	const section = talkSections( text || '' ).filter( function ( s ) { return s.heading === DISCUSSION_HEADING; } ).pop();
	const said = section ? talkComments( text.slice( section.body, section.end ) ) : [];
	const last = said[ said.length - 1 ];
	if ( !last || ( nominated && Date.parse( last.time ) < Date.parse( nominated ) ) ) {
		return null;
	}
	return { comments: said, last: last, replied: !isStaff( last.user ) };
}

// 'talk' while other editors have been asked and there's nothing new to act
// on; otherwise 'decide'.
function nominationState( item, now ) {
	const d = item.discussion;
	return d && !d.replied && now - Date.parse( d.last.time ) < DISCUSSION_DAYS * DAY ? 'talk' : 'decide';
}

// Both lists, the longest-waiting nomination first.
function nominationLists( items, now ) {
	const out = { decide: [], talk: [] };
	items.forEach( function ( it ) { out[ nominationState( it, now ) ].push( it ); } );
	Object.keys( out ).forEach( function ( k ) {
		out[ k ].sort( function ( a, b ) { return Date.parse( a.nominated ) - Date.parse( b.nominated ) || ( a.title < b.title ? -1 : 1 ); } );
	} );
	return out;
}

// A nomination can wait for years: "24 days", "11 months", "5 years".
function longAge( timestamp, now ) {
	const days = ( now - Date.parse( timestamp ) ) / DAY;
	if ( days < 60 ) {
		return ageLabel( timestamp, now );
	}
	const months = Math.floor( days / 30.44 );
	const years = Math.floor( days / 365.25 );
	return years ? years + ( years === 1 ? ' year' : ' years' ) : months + ( months === 1 ? ' month' : ' months' );
}

// The short line on a nomination's row.
function nominationLine( item, now ) {
	const d = item.discussion;
	if ( d ) {
		return nominationState( item, now ) === 'talk' ? d.last.user + ' asked other editors' :
			d.replied ? d.last.user + ' replied: ' + plainText( d.last.text ) : 'No replies for two weeks';
	}
	return ( item.nominator ? item.nominator + ' · ' : '' ) + ( plainText( item.reason ) || 'No reason given' );
}

// "13 November 2026", in UTC like the wiki's own dates.
function longDate( iso ) {
	return new Date( iso ).toLocaleDateString( 'en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' } );
}

// ISO date for today in UTC, the form the note template stores.
function isoDate( now ) {
	return new Date( now ).toISOString().slice( 0, 10 );
}

module.exports = {
	VOCAB: VOCAB,
	RC_MAX_AGE_DAYS: RC_MAX_AGE_DAYS,
	LOW_RES_PX: LOW_RES_PX,
	reasonLabel: reasonLabel,
	labelOf: labelOf,
	groupRuns: groupRuns,
	groupBatches: groupBatches,
	isRenameRun: isRenameRun,
	isRenameMove: isRenameMove,
	revertPlan: revertPlan,
	sortRuns: sortRuns,
	daysLeft: daysLeft,
	expiresSoon: expiresSoon,
	ageLabel: ageLabel,
	sinceLabel: sinceLabel,
	runConflict: runConflict,
	isSettled: isSettled,
	conflictKey: conflictKey,
	conflictLine: conflictLine,
	conflictTag: conflictTag,
	uploadLane: uploadLane,
	sourceLabel: sourceLabel,
	fileDoc: fileDoc,
	hostOf: hostOf,
	exif: exif,
	isLowRes: isLowRes,
	sizeKey: sizeKey,
	usualCamera: usualCamera,
	matchesCamera: matchesCamera,
	cameraCounts: cameraCounts,
	readInfobox: readInfobox,
	compareInfoboxes: compareInfoboxes,
	coordChanges: coordChanges,
	distanceLabel: distanceLabel,
	setParam: setParam,
	setBlankParam: setBlankParam,
	renameParam: renameParam,
	isLinkField: isLinkField,
	linkTo: linkTo,
	fixSummary: fixSummary,
	fieldWords: fieldWords,
	nameTokens: nameTokens,
	nameOverlap: nameOverlap,
	messageHistory: messageHistory,
	WELCOME_HEADING: WELCOME_HEADING,
	isWelcomed: isWelcomed,
	needsWelcome: needsWelcome,
	sameReason: sameReason,
	messageSummary: messageSummary,
	fallbackDraft: fallbackDraft,
	joinedHeading: joinedHeading,
	isoDate: isoDate,
	longDate: longDate,
	talkComments: talkComments,
	openNotes: openNotes,
	editSince: editSince,
	workState: workState,
	workTime: workTime,
	workLists: workLists,
	workLine: workLine,
	textBits: textBits,
	DISCUSSION_HEADING: DISCUSSION_HEADING,
	deleteTag: deleteTag,
	dropDeleteTag: dropDeleteTag,
	nominatedIn: nominatedIn,
	afdEntry: afdEntry,
	linkedArticles: linkedArticles,
	deletionTalk: deletionTalk,
	nominationState: nominationState,
	nominationLists: nominationLists,
	nominationLine: nominationLine,
	longAge: longAge,
	plainText: plainText,
	nw: nw
};
