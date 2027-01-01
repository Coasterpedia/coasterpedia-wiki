/**
 * patrol-api.js — Gadget:PatrolCore
 *
 * Every read and write the patrol tool makes. Components never build API
 * parameters themselves; they call these and render what comes back.
 *
 * Writes carry the `patroltool` change tag when Special:Tags defines it. The
 * API rejects a whole write over one undefined tag, so the tag is intersected
 * with the wiki's own list first, as the image wizard does.
 */
'use strict';

const core = require( './patrol-core.js' );
const checks = require( './patrol-checks.js' );
const nw = core.nw;

const raw = new mw.Api( { parameters: { action: 'query', format: 'json', formatversion: 2 } } );

// mw.Api hands back jQuery promises whose failures carry (code, info). Across a
// native promise chain only the first argument survives, so every call is
// turned into a native promise here, rejecting with the wiki's own message.
// A request that never got an API answer is 'http', and its textStatus is a
// bare "error", so that case gets words of its own.
function failWords( code, info ) {
	if ( info && info.error && info.error.info ) {
		return info.error.info;
	}
	if ( code !== 'http' ) {
		return code || 'The request failed.';
	}
	const status = info && info.xhr ? info.xhr.status : 0;
	if ( info && info.textStatus === 'timeout' ) {
		return 'The wiki took too long to answer. Try again in a moment.';
	}
	if ( status === 429 ) {
		return 'The wiki is limiting how fast you can send requests. Wait a minute, then try again.';
	}
	if ( status >= 500 ) {
		return 'The wiki had a problem answering (error ' + status + '). Try again in a moment.';
	}
	return 'Couldn\'t reach the wiki. Check your connection, then try again.';
}

function native( jq ) {
	return new Promise( function ( resolve, reject ) {
		jq.then( resolve, function ( code, info ) {
			const e = new Error( failWords( code, info ) );
			e.code = code;
			reject( e );
		} );
	} );
}
const api = {
	get: function ( p ) { return native( raw.get( p ) ); },
	post: function ( p ) { return native( raw.post( p ) ); },
	postWithToken: function ( t, p ) { return native( raw.postWithToken( t, p ) ); },
	postWithEditToken: function ( p ) { return native( raw.postWithEditToken( p ) ); }
};
const TAG = 'patroltool';
// Never write three to five tildes in a row in this file: saving a .js page
// turns them into the saver's own signature, frozen into every message sent.
const SIG = '~'.repeat( 4 );
const QUEUE_CAP = 5000;

let tagsP = null;
function tags() {
	if ( !tagsP ) {
		tagsP = api.get( { action: 'query', list: 'tags', tgprop: 'defined', tglimit: 'max' } ).then( function ( d ) {
			return ( d.query.tags || [] ).some( function ( t ) { return t.name === TAG && t.defined; } ) ? [ TAG ] : [];
		}, function () { return []; } );
	}
	return tagsP;
}
function tagged( params ) {
	return tags().then( function ( t ) {
		if ( t.length ) {
			params.tags = t.join( '|' );
		}
		return params;
	} );
}

let rightsP = null;
function rights() {
	if ( !rightsP ) {
		rightsP = native( mw.user.getRights() );
	}
	return rightsP;
}

function me() {
	return mw.config.get( 'wgUserName' );
}

// Follow continuation until done or the cap.
function getAll( params, key ) {
	let rows = [];
	function step( cont ) {
		return api.get( Object.assign( {}, params, cont ) ).then( function ( d ) {
			rows = rows.concat( ( d.query && d.query[ key ] ) || [] );
			if ( d.continue && rows.length < QUEUE_CAP ) {
				return step( d.continue );
			}
			return rows;
		} );
	}
	return step( {} );
}

// ── queues ──────────────────────────────────────────────────────────────────

function fetchEdits() {
	return getAll( {
		action: 'query', list: 'recentchanges', rcshow: '!patrolled|!bot', rctype: 'edit|new',
		rcprop: 'title|ids|sizes|flags|user|timestamp|comment|tags', rclimit: 'max'
	}, 'recentchanges' ).then( core.groupRuns ).then( function ( runs ) {
		const ids = runs.map( function ( r ) { return r.pageid; } ).filter( function ( id, i, a ) { return a.indexOf( id ) === i; } );
		return currentTitles( ids ).then( function ( now ) {
			runs.forEach( function ( run ) {
				const title = now[ run.pageid ];
				if ( title && title !== run.title ) {
					run.movedFrom = run.title;
					run.title = title;
				}
			} );
			return runs;
		} );
	} );
}

// ── what other patrollers did ───────────────────────────────────────────────

// Revision ids still unpatrolled. Ids only: the queue polls this every minute.
function unpatrolledIds( range ) {
	return getAll( Object.assign( {
		action: 'query', list: 'recentchanges', rcshow: '!patrolled|!bot', rctype: 'edit|new', rcprop: 'ids', rclimit: 'max'
	}, range ), 'recentchanges' );
}

/**
 * revid → { user, timestamp } from the patrol log. A rollback patrols without
 * a log entry, so a patrolled edit can be missing from this.
 */
function patrolLog( params ) {
	return api.get( Object.assign( {
		action: 'query', list: 'logevents', letype: 'patrol', leprop: 'user|timestamp|details', lelimit: 'max'
	}, params ) ).then( function ( d ) {
		const out = {};
		( d.query.logevents || [] ).forEach( function ( e ) {
			const id = e.params && e.params.curid;
			if ( id && !out[ id ] ) {
				out[ id ] = { user: e.user, timestamp: e.timestamp };
			}
		} );
		return out;
	} );
}

// The page's revisions after `toRev`, newest first, by pageid so a move doesn't lose it.
function laterRevs( pageid, toRev ) {
	return api.get( {
		action: 'query', pageids: pageid, prop: 'revisions', rvprop: 'ids|user|timestamp', rvlimit: 20, rvendid: toRev
	} ).then( function ( d ) {
		const page = d.query.pages[ 0 ] || {};
		return {
			missing: !!page.missing,
			later: ( page.revisions || [] ).filter( function ( r ) { return r.revid > toRev; } )
		};
	} );
}

function idSet( rows ) {
	const out = {};
	rows.forEach( function ( r ) { out[ r.revid ] = true; } );
	return out;
}

// One run as it stands now, for core.runConflict, just before acting on it.
function runState( run ) {
	return Promise.all( [
		unpatrolledIds( { rcstart: run.lastTime, rcend: run.firstTime } ),
		patrolLog( { letitle: run.title, leend: run.firstTime } ).catch( function () { return {}; } ),
		laterRevs( run.pageid, run.toRev )
	] ).then( function ( res ) {
		return { unpatrolled: idSet( res[ 0 ] ), patrols: res[ 1 ], missing: res[ 2 ].missing, later: res[ 2 ].later };
	} );
}

/**
 * The whole queue's ids, the patrols logged since `since`, and the open run's
 * later revisions when there is one.
 */
function pollQueue( since, open ) {
	return Promise.all( [
		unpatrolledIds( {} ),
		patrolLog( { leend: since } ).catch( function () { return {}; } ),
		open ? laterRevs( open.pageid, open.toRev ).catch( function () { return null; } ) : null
	] ).then( function ( res ) {
		return { ids: res[ 0 ].map( function ( r ) { return r.revid; } ), patrols: res[ 1 ], open: res[ 2 ] };
	} );
}

/**
 * pageid → the page's title now. Recent changes keeps the title an edit was
 * made under, so after a move every read and write aimed at it misses the
 * page; the pageid survives the move.
 */
function currentTitles( pageids ) {
	const out = {};
	const batches = [];
	for ( let i = 0; i < pageids.length; i += 50 ) {
		batches.push( pageids.slice( i, i + 50 ) );
	}
	return batches.reduce( function ( p, batch ) {
		return p.then( function () {
			return api.get( { action: 'query', pageids: batch.join( '|' ), prop: 'info' } ).then( function ( d ) {
				( d.query.pages || [] ).forEach( function ( pg ) {
					if ( !pg.missing && pg.title ) {
						out[ pg.pageid ] = pg.title;
					}
				} );
			} );
		} );
	}, Promise.resolve() ).then( function () {
		return out;
	} );
}

// ── Rename batches ──────────────────────────────────────────────────────────

// Rename moves a page just before it edits it, and moves categories after;
// these margins around the batch's edits catch both.
const MOVE_BEFORE_MS = 10 * 60000;
const MOVE_AFTER_MS = 5 * 60000;
const PURGE_CHUNK = 10;

/**
 * The page and category moves a Rename batch made, oldest first, from the
 * move log: Recent changes never holds a move as unpatrolled, so the queue
 * doesn't have them. Only moves Rename made (its tag, or its summary).
 * @return {Promise<Array<{from, to, timestamp, comment}>>}
 */
function batchMoves( batch ) {
	return getAll( {
		action: 'query', list: 'logevents', letype: 'move', leuser: batch.user,
		lestart: new Date( Date.parse( batch.lastTime ) + MOVE_AFTER_MS ).toISOString(),
		leend: new Date( Date.parse( batch.firstTime ) - MOVE_BEFORE_MS ).toISOString(),
		leprop: 'title|details|timestamp|comment|tags', lelimit: 'max'
	}, 'logevents' ).then( function ( rows ) {
		return rows.filter( function ( e ) {
			return core.isRenameMove( e );
		} ).map( function ( e ) {
			return { from: e.title, to: e.params && e.params.target_title, timestamp: e.timestamp, comment: e.comment || '' };
		} ).filter( function ( m ) { return m.to; } ).reverse();
	} );
}

// A batch as it stands now, for core.runConflict: which of its edits are
// still unpatrolled, and who patrolled the rest.
function batchState( batch ) {
	return Promise.all( [
		unpatrolledIds( { rcstart: batch.lastTime, rcend: batch.firstTime } ),
		patrolLog( { leend: batch.firstTime } ).catch( function () { return {}; } )
	] ).then( function ( res ) {
		return { missing: false, unpatrolled: idSet( res[ 0 ] ), patrols: res[ 1 ], later: [] };
	} );
}

/**
 * Undo one of a batch's moves: the page goes back to its old title, over
 * the redirect the move left there. MediaWiki allows that only while the
 * redirect is untouched. Without suppressredirect a redirect stays at the
 * new title.
 */
function moveBack( move, reason ) {
	return rights().then( function ( r ) {
		return tagged( {
			action: 'move', from: move.to, to: move.from, reason: reason, movetalk: 1,
			noredirect: r.indexOf( 'suppressredirect' ) !== -1 ? 1 : undefined
		} );
	} ).then( function ( p ) {
		return api.postWithEditToken( p );
	} );
}

// What a category holds now: articles, files, templates, subcategories.
function categoryMembers( title ) {
	return getAll( {
		action: 'query', list: 'categorymembers', cmtitle: title, cmnamespace: '0|6|10|14', cmlimit: 'max'
	}, 'categorymembers' ).then( function ( rows ) {
		return rows.map( function ( r ) { return r.title; } );
	} );
}

/**
 * Purge with a links update, ten at a time, so infoboxes file pages under
 * the right categories again. Resolves with how many pages the wiki skipped.
 */
function refresh( titles ) {
	let missed = 0;
	const batches = [];
	for ( let i = 0; i < titles.length; i += PURGE_CHUNK ) {
		batches.push( titles.slice( i, i + PURGE_CHUNK ) );
	}
	return batches.reduce( function ( p, batch ) {
		return p.then( function () {
			return api.post( { action: 'purge', titles: batch.join( '|' ), forcelinkupdate: 1 } ).then( function ( d ) {
				missed += ( ( d && d.purge ) || [] ).filter( function ( pg ) { return !pg.missing && !pg.linkupdate; } ).length;
			}, function () {
				missed += batch.length;
			} );
		} );
	}, Promise.resolve() ).then( function () { return missed; } );
}

// Who moved `from` away and when, for a run whose page has moved since.
function lastMove( from ) {
	return api.get( {
		action: 'query', list: 'logevents', letype: 'move', letitle: from, lelimit: 1, leprop: 'user|timestamp|details'
	} ).then( function ( d ) {
		const e = ( d.query.logevents || [] )[ 0 ];
		return e ? { user: e.user, timestamp: e.timestamp } : null;
	}, function () { return null; } );
}

// Titles among `titles` that no longer exist, 50 per request.
function missingTitles( titles ) {
	const batches = [];
	for ( let i = 0; i < titles.length; i += 50 ) {
		batches.push( titles.slice( i, i + 50 ) );
	}
	const gone = {};
	return batches.reduce( function ( p, batch ) {
		return p.then( function () {
			return api.get( { action: 'query', titles: batch.join( '|' ), prop: 'info' } ).then( function ( d ) {
				( d.query.pages || [] ).forEach( function ( pg ) {
					if ( pg.missing ) {
						gone[ pg.title ] = true;
					}
				} );
			} );
		} );
	}, Promise.resolve() ).then( function () {
		return gone;
	} );
}

/**
 * Unpatrolled uploads, minus files deleted since. Deleting a page takes its
 * edits out of Recent changes, but deleting a file leaves its upload log entry
 * there, unpatrolled, until it ages out; on 2026-09-23 that was 143 of 273.
 *
 * The interface can't patrol those (the link is on the file page, which is
 * gone), but action=patrol takes an rcid and doesn't need the page, so the
 * tool offers to clear them. `deleted` is their rcids.
 *
 * @return {Promise<{items: Array, deleted: Array<number>}>}
 */
function fetchUploads() {
	return getAll( {
		action: 'query', list: 'recentchanges', rcshow: '!patrolled|!bot', rctype: 'log', rcnamespace: 6,
		rcprop: 'title|ids|user|timestamp|comment|tags|loginfo', rclimit: 'max'
	}, 'recentchanges' ).then( function ( rows ) {
		rows = rows.filter( function ( r ) {
			return r.logtype === 'upload';
		} );
		const titles = rows.map( function ( r ) { return r.title; } ).filter( function ( t, i, a ) { return a.indexOf( t ) === i; } );
		return missingTitles( titles ).then( function ( gone ) {
			const live = rows.filter( function ( r ) { return !gone[ r.title ]; } );
			const dead = rows.filter( function ( r ) { return gone[ r.title ]; } );
			return {
				items: live.map( uploadItem ),
				deleted: dead.map( function ( r ) { return r.rcid; } )
			};
		} );
	} );
}

function uploadItem( r ) {
	return {
		key: 'rc' + r.rcid,
		rcid: r.rcid,
		revid: r.revid || 0,
		title: r.title,
		user: r.user,
		timestamp: r.timestamp,
		tags: r.tags || [],
		lane: core.uploadLane( r.tags ),
		source: core.sourceLabel( r.tags ),
		overwrite: r.logaction === 'overwrite'
	};
}

// Done this session, so going back to a run doesn't offer them again.
const thanked = {};
const welcomed = {};

// ── context for one run ─────────────────────────────────────────────────────

function editorInfo( user ) {
	const since = new Date( Date.now() - 365 * 86400000 ).toISOString();
	// Unreadable means unknown, and then no welcome is offered.
	const talkP = pageText( 'User talk:' + user ).catch( function () { return null; } );
	return Promise.all( [ api.get( {
		action: 'query', list: 'users', ususers: user, usprop: 'editcount|registration|groups',
		prop: 'revisions', titles: 'User talk:' + user, rvprop: 'user|timestamp|comment|tags',
		rvlimit: 50, rvend: since
	} ), talkP ] ).then( function ( res ) {
		const d = res[ 0 ];
		const talk = res[ 1 ];
		const u = ( d.query.users || [] )[ 0 ] || {};
		const page = ( d.query.pages || [] )[ 0 ] || {};
		const anon = u.invalid || u.missing;
		return {
			user: user,
			editcount: u.editcount,
			registration: u.registration,
			anon: anon,
			needsWelcome: !!talk && !welcomed[ user ] && core.needsWelcome( {
				anon: anon, registration: u.registration, exists: talk.exists, text: talk.text
			}, Date.now() ),
			history: core.messageHistory( page.revisions || [], user )
		};
	} );
}

function talkTitle( title ) {
	const t = mw.Title.newFromText( title );
	const talk = t && t.getTalkPage();
	return talk ? talk.getPrefixedText() : null;
}

/**
 * The talk page of `title`: open notes, other threads, last change.
 */
function talkInfo( title ) {
	const talk = talkTitle( title );
	if ( !talk ) {
		return Promise.resolve( { title: null, exists: false, notes: [], threads: 0 } );
	}
	return api.get( {
		action: 'query', titles: talk, prop: 'revisions', rvprop: 'timestamp|content|user', rvslots: 'main'
	} ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ] || {};
		const rev = ( page.revisions || [] )[ 0 ];
		if ( page.missing || !rev ) {
			return { title: talk, exists: false, notes: [], threads: 0 };
		}
		const text = rev.slots.main.content || '';
		const notes = nw.parseNotes( text );
		// Note sections are not threads.
		const threads = Math.max( 0, ( text.match( /^==[^=].*==\s*$/mg ) || [] ).length - notes.length );
		return {
			title: talk,
			exists: true,
			text: text,
			notes: notes,
			open: notes.filter( function ( n ) { return n.open; } ),
			threads: threads,
			touched: rev.timestamp,
			lastUser: rev.user
		};
	} );
}

// ── Needs work ──────────────────────────────────────────────────────────────

const HISTORY_AT_ONCE = 4;

// Everyone whose edits and comments aren't news to a patroller. Without the
// list (the request failed) bots still go by name.
let staffP = null;
function staff() {
	if ( !staffP ) {
		staffP = getAll( {
			action: 'query', list: 'allusers', augroup: 'sysop|bureaucrat|patroller|bot', aulimit: 'max'
		}, 'allusers' ).catch( function () {
			staffP = null;
			return [];
		} ).then( function ( rows ) {
			const names = {};
			rows.forEach( function ( u ) { names[ u.name ] = true; } );
			names[ me() ] = true;
			return function ( user ) { return !!names[ user ] || /(?:^|[^a-z])bot$|B(?:ot|OT)$/.test( user ); };
		} );
	}
	return staffP;
}

function inChunks( list, size, fn ) {
	const chunks = [];
	for ( let i = 0; i < list.length; i += size ) {
		chunks.push( list.slice( i, i + size ) );
	}
	return chunks.reduce( function ( p, chunk ) {
		return p.then( function () { return fn( chunk ); } );
	}, Promise.resolve() );
}

/**
 * Every open {{Needs work}} note, from the hidden category the template files
 * talk pages in, with what an editor has said or changed since a patroller
 * last dealt with it. One request per 50 notes, and one more for each article
 * edited since.
 * @return {Promise<Array>} items for core.workLists()
 */
function fetchWork() {
	return Promise.all( [ staff(), getAll( {
		action: 'query', generator: 'categorymembers', gcmtitle: 'Category:' + core.VOCAB.category, gcmtype: 'page', gcmlimit: 50,
		prop: 'revisions', rvprop: 'content', rvslots: 'main'
	}, 'pages' ) ] ).then( function ( res ) {
		const isStaff = res[ 0 ];
		let items = [];
		const seen = {};
		res[ 1 ].forEach( function ( page ) {
			const rev = ( page.revisions || [] )[ 0 ];
			const t = mw.Title.newFromText( page.title );
			const subject = t && t.getSubjectPage();
			// A continued query lists a page again without its text.
			if ( !rev || !subject || seen[ page.title ] ) {
				return;
			}
			seen[ page.title ] = true;
			items = items.concat( core.openNotes( page.title, rev.slots.main.content || '', isStaff ).map( function ( it ) {
				return Object.assign( it, { title: subject.getPrefixedText(), gone: false, redirect: false } );
			} ) );
		} );
		const byTitle = {};
		items.forEach( function ( it ) { ( byTitle[ it.title ] = byTitle[ it.title ] || [] ).push( it ); } );
		const touched = [];
		return inChunks( Object.keys( byTitle ), 50, function ( titles ) {
			return api.get( { action: 'query', titles: titles.join( '|' ), prop: 'info|revisions', rvprop: 'ids|timestamp' } ).then( function ( d ) {
				( d.query.pages || [] ).forEach( function ( page ) {
					const mine = byTitle[ page.title ] || [];
					const rev = ( page.revisions || [] )[ 0 ];
					mine.forEach( function ( it ) {
						it.gone = !!page.missing;
						it.redirect = !!page.redirect;
					} );
					const since = mine.map( function ( it ) { return it.base; } ).sort()[ 0 ];
					if ( rev && Date.parse( rev.timestamp ) > Date.parse( since ) ) {
						touched.push( { title: page.title, since: since } );
					}
				} );
			} );
		} ).then( function () {
			return inChunks( touched, HISTORY_AT_ONCE, function ( pages ) {
				return Promise.all( pages.map( function ( p ) {
					return api.get( {
						action: 'query', titles: p.title, prop: 'revisions', rvprop: 'ids|user|timestamp|tags', rvlimit: 50, rvend: p.since
					} ).then( function ( d ) {
						const revs = ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [];
						byTitle[ p.title ].forEach( function ( it ) { it.edit = core.editSince( revs, it.base, isStaff ); } );
					} );
				} ) );
			} );
		} ).then( function () { return items; } );
	} );
}

/**
 * The article behind a note: as it stood when a patroller last dealt with the
 * note, and as it is now. `diff` is null when nothing has changed since.
 */
function workChange( item ) {
	return Promise.all( [
		api.get( { action: 'query', titles: item.title, prop: 'revisions', rvprop: 'ids|content', rvslots: 'main', rvlimit: 1, rvstart: item.base } ),
		api.get( { action: 'query', titles: item.title, prop: 'revisions', rvprop: 'ids|content', rvslots: 'main' } )
	] ).then( function ( res ) {
		const rev = res.map( function ( d ) { return ( ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [] )[ 0 ] || null; } );
		const before = rev[ 0 ], now = rev[ 1 ];
		const out = { from: before ? before.revid : 0, to: now ? now.revid : 0, diff: null, added: [] };
		if ( !now || !before || before.revid === now.revid ) {
			return out;
		}
		out.added = checks.addedLinks( before.slots.main.content || '', now.slots.main.content || '' );
		return diffHtml( { isNew: false, fromRev: before.revid, toRev: now.revid } ).then( function ( d ) {
			out.diff = d.html;
			return out;
		} );
	} );
}

// ── Nominations for deletion ────────────────────────────────────────────────

const NOMINATED = 'Category:Candidates for deletion';
const AFD_PAGE = 'Coasterpedia:Articles for deletion';
const CHANGED = 'The page has changed since this loaded. Reload to see it.';

// One page as it is, without following a redirect.
function pageNow( title ) {
	return api.get( { action: 'query', titles: title, prop: 'revisions', rvprop: 'ids|content|timestamp', rvslots: 'main' } ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ] || {};
		const rev = ( page.revisions || [] )[ 0 ];
		return rev ? { title: page.title, revid: rev.revid, text: rev.slots.main.content || '', timestamp: rev.timestamp } : null;
	} );
}

// Who put the notice on, and when. Reads back 20 revisions at a time.
function nominatedBy( title ) {
	let revs = [];
	function step( cont, left ) {
		return api.get( Object.assign( {
			action: 'query', titles: title, prop: 'revisions', rvprop: 'ids|user|timestamp|content', rvslots: 'main', rvlimit: 20
		}, cont ) ).then( function ( d ) {
			revs = revs.concat( ( ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [] ).map( function ( r ) {
				return { revid: r.revid, user: r.user || '', timestamp: r.timestamp, text: r.slots && r.slots.main.content || '' };
			} ) );
			const n = core.nominatedIn( revs );
			return !n.sure && d.continue && left ? step( d.continue, left - 1 ) : n.rev;
		} );
	}
	return step( {}, 4 );
}

/**
 * Every page carrying the Delete notice: who nominated it, when and why, and the
 * discussion on its talk page if one was opened. The notice's own reason comes
 * first, then what Articles for deletion says.
 * @return {Promise<Array>} items for core.nominationLists()
 */
function fetchNominations() {
	return Promise.all( [ staff(), getAll( {
		action: 'query', generator: 'categorymembers', gcmtitle: NOMINATED, gcmlimit: 50,
		prop: 'info|revisions', rvprop: 'ids|content', rvslots: 'main'
	}, 'pages' ), pageNow( AFD_PAGE ).catch( function () { return null; } ) ] ).then( function ( res ) {
		const isStaff = res[ 0 ];
		const afd = res[ 2 ] ? res[ 2 ].text : '';
		const items = [];
		const seen = {};
		res[ 1 ].forEach( function ( page ) {
			const rev = ( page.revisions || [] )[ 0 ];
			const text = rev && rev.slots.main.content || '';
			const tag = core.deleteTag( text );
			// Without a notice of its own, a page is only here through a template.
			if ( !tag || seen[ page.pageid ] || page.ns === 8 || page.ns === 828 ) {
				return;
			}
			seen[ page.pageid ] = true;
			const elsewhere = core.afdEntry( afd, page.title );
			items.push( {
				key: 'del' + page.pageid, title: page.title, ns: page.ns, revid: rev.revid, text: text,
				reason: tag.reason || elsewhere, afd: tag.reason ? elsewhere : '', fromAfd: !tag.reason && !!elsewhere,
				redirectTo: page.redirect ? ( /\[\[\s*:?([^\]|#]+)/.exec( text ) || [ '', '' ] )[ 1 ].trim() : '',
				talk: talkTitle( page.title ), nominator: '', nominated: '', discussion: null
			} );
		} );
		return inChunks( items, HISTORY_AT_ONCE, function ( some ) {
			return Promise.all( some.map( function ( it ) {
				return nominatedBy( it.title ).then( function ( rev ) {
					it.nominator = rev ? rev.user : '';
					it.nominated = rev ? rev.timestamp : new Date().toISOString();
				} );
			} ) );
		} ).then( function () {
			return inChunks( items.filter( function ( it ) { return it.talk; } ), 50, function ( some ) {
				return api.get( {
					action: 'query', titles: some.map( function ( it ) { return it.talk; } ).join( '|' ), prop: 'revisions', rvprop: 'content', rvslots: 'main'
				} ).then( function ( d ) {
					( d.query.pages || [] ).forEach( function ( page ) {
						const rev = ( page.revisions || [] )[ 0 ];
						some.forEach( function ( it ) {
							if ( rev && it.talk === page.title ) {
								it.discussion = core.deletionTalk( rev.slots.main.content || '', it.nominated, isStaff );
							}
						} );
					} );
				} );
			} );
		} ).then( function () { return items; } );
	} );
}

/**
 * What depends on a page: articles linking to it, redirects to it, and for a
 * category or file what's in it or uses it. `more` when the wiki stopped counting.
 */
function dependents( title, ns ) {
	return api.get( {
		action: 'query', titles: title,
		prop: 'linkshere|redirects' + ( ns === 14 ? '|categoryinfo' : ns === 6 ? '|fileusage' : '' ),
		lhnamespace: 0, lhshow: '!redirect', lhprop: 'title', lhlimit: 'max', rdprop: 'title', rdlimit: 'max',
		fulimit: ns === 6 ? 'max' : undefined, fuprop: ns === 6 ? 'title' : undefined
	} ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ] || {};
		return {
			links: ( page.linkshere || [] ).length,
			more: !!( d.continue && d.continue.lhcontinue ),
			redirects: ( page.redirects || [] ).map( function ( r ) { return r.title; } ),
			members: page.categoryinfo ? page.categoryinfo.size : 0,
			used: ( page.fileusage || [] ).length
		};
	} );
}

// Who made the page, for a discussion to mention. Empty when it can't be read.
function createdBy( title ) {
	return api.get( { action: 'query', titles: title, prop: 'revisions', rvprop: 'user', rvdir: 'newer', rvlimit: 1 } ).then( function ( d ) {
		return ( ( ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [] )[ 0 ] || {} ).user || '';
	}, function () { return ''; } );
}

// The page a nominated one might redirect to, past any redirect of its own.
function redirectTarget( title ) {
	return api.get( {
		action: 'query', titles: title, redirects: 1, prop: 'revisions', rvprop: 'ids|content', rvslots: 'main'
	} ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ] || {};
		const rev = ( page.revisions || [] )[ 0 ];
		return rev ? { title: page.title, ns: page.ns, revid: rev.revid, text: rev.slots.main.content || '' } : null;
	} );
}

// The nominated page as it is now, refused if anyone has touched it since.
function stillNominated( item ) {
	return pageNow( item.title ).then( function ( p ) {
		if ( !p ) {
			throw new Error( 'The page has been deleted since this loaded.' );
		}
		if ( p.revid !== item.revid ) {
			throw new Error( CHANGED );
		}
		return p;
	} );
}

// Run `fn` over titles one at a time; resolves with the ones that failed.
function eachTitle( titles, fn ) {
	const missed = [];
	return titles.reduce( function ( p, t ) {
		return p.then( function () {
			return fn( t ).catch( function () { missed.push( t ); } );
		} );
	}, Promise.resolve() ).then( function () { return missed; } );
}

/**
 * Turn a nominated page into a redirect, and point the redirects it already
 * had at the new page, since MediaWiki follows only one. Resolves with the
 * redirects that couldn't be changed.
 */
function redirectNominated( item, to, redirects ) {
	return stillNominated( item ).then( function () {
		return redirectPage( item.title, to, item.revid );
	} ).then( function () {
		return eachTitle( redirects, function ( t ) {
			return edit( { title: t, text: '#REDIRECT [[' + to + ']]', nocreate: 1, summary: '[[' + item.title + ']] now redirects to [[' + to + ']]' } );
		} );
	} );
}

// Delete a nominated page, and any redirects that would be left pointing at it.
function deleteNominated( item, reason, redirects ) {
	return stillNominated( item ).then( function () {
		return deletePage( item.title, reason );
	} ).then( function () {
		return eachTitle( redirects, function ( t ) {
			return deletePage( t, 'Redirect to a deleted page, ' + item.title );
		} );
	} );
}

// Take the notice off and say why the page stays.
function keepNominated( item, why ) {
	return stillNominated( item ).then( function ( p ) {
		return edit( {
			title: item.title, text: core.dropDeleteTag( p.text ), basetimestamp: p.timestamp, nocreate: 1,
			summary: 'Kept after a nomination for deletion: ' + why
		} );
	} );
}

// Ask other editors on the talk page, or add to the discussion already there.
function discussNomination( item, words ) {
	const text = words.replace( /\s*~{3,5}\s*$/, '' ).trim() + ' ' + SIG;
	return ( item.discussion ? sectionIndex( item.talk, core.DISCUSSION_HEADING ) : Promise.resolve( null ) ).then( function ( index ) {
		return edit( index ?
			{ title: item.talk, section: index, appendtext: '\n:' + text.replace( /\n+/g, ' ' ), summary: '/* ' + core.DISCUSSION_HEADING + ' */ Reply' } :
			{ title: item.talk, section: 'new', sectiontitle: core.DISCUSSION_HEADING, text: text } );
	} );
}

// The run's combined diff as MediaWiki's own diff table body.
function diffHtml( run ) {
	if ( run.isNew ) {
		return api.get( {
			action: 'parse', oldid: run.toRev, prop: 'text', disablelimitreport: 1, disableeditsection: 1
		} ).then( function ( d ) {
			return { kind: 'preview', html: d.parse.text };
		} );
	}
	return api.get( {
		action: 'compare', fromrev: run.fromRev, torev: run.toRev, prop: 'diff'
	} ).then( function ( d ) {
		return { kind: 'diff', html: d.compare.body || '' };
	} );
}

// A revision rendered as the reader sees it.
function previewHtml( revid ) {
	return api.get( {
		action: 'parse', oldid: revid, prop: 'text', disablelimitreport: 1, disableeditsection: 1
	} ).then( function ( d ) {
		return d.parse.text;
	} );
}

function pageText( title ) {
	return api.get( {
		action: 'query', titles: title, prop: 'revisions|info', rvprop: 'content|timestamp', rvslots: 'main', redirects: 1
	} ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ] || {};
		const rev = ( page.revisions || [] )[ 0 ];
		return {
			title: page.title,
			exists: !page.missing && !!rev,
			text: rev ? rev.slots.main.content : '',
			timestamp: rev ? rev.timestamp : null
		};
	} );
}

function revisionText( revid ) {
	return api.get( {
		action: 'query', revids: revid, prop: 'revisions', rvprop: 'content', rvslots: 'main'
	} ).then( function ( d ) {
		const page = ( d.query.pages || [] )[ 0 ] || {};
		const rev = ( page.revisions || [] )[ 0 ];
		return rev ? rev.slots.main.content : '';
	} );
}

// ── Cargo (needs runcargoqueries; every caller survives a refusal) ──────────

function cargo( params ) {
	return api.get( Object.assign( { action: 'cargoquery', limit: 50 }, params ) ).then( function ( d ) {
		return ( d.cargoquery || [] ).map( function ( r ) { return r.title; } );
	}, function () { return null; } );
}

function sqlEscape( v ) {
	return String( v == null ? '' : v ).replace( /\\/g, '\\\\' ).replace( /'/g, "\\'" );
}

// "[[Station de Métabief|Métabief]]" → "Station de Métabief"
function linkTarget( v ) {
	const m = /\[\[([^\]|#]+)/.exec( v || '' );
	return ( m ? m[ 1 ] : String( v || '' ) ).replace( /_/g, ' ' ).trim();
}

/**
 * Attractions at the same park whose names overlap the new page's, best first.
 * Empty when Cargo refuses or the infobox names no park.
 */
function duplicates( title, box ) {
	const park = box && linkTarget( box.params.park );
	const name = ( box && box.params.name ) || title;
	if ( !park ) {
		return Promise.resolve( [] );
	}
	const tables = [ 'Roller_Coasters', 'Rides', 'Water_Slides' ];
	return Promise.all( tables.map( function ( t ) {
		return cargo( {
			tables: t, fields: '_pageName=Page,Name,Opened',
			where: 'Park LIKE \'%' + sqlEscape( park ) + '%\' AND _pageName <> \'' + sqlEscape( title ) + '\''
		} );
	} ) ).then( function ( sets ) {
		const rows = [].concat.apply( [], sets.map( function ( s ) { return s || []; } ) );
		return rows.map( function ( r ) {
			return { page: r.Page, name: r.Name, score: Math.max( core.nameOverlap( name, r.Name ), core.nameOverlap( name, r.Page ) ) };
		} ).filter( function ( r ) { return r.score >= 0.5; } )
			.sort( function ( a, b ) { return b.score - a.score; } );
	} );
}

// { opened, closed } for an attraction page, or null.
function rideDates( page ) {
	if ( !page ) {
		return Promise.resolve( null );
	}
	const tables = [ 'Roller_Coasters', 'Rides', 'Water_Slides' ];
	return Promise.all( tables.map( function ( t ) {
		return cargo( { tables: t, fields: 'Opened,Closed', where: '_pageName = \'' + sqlEscape( page ) + '\'', limit: 1 } );
	} ) ).then( function ( sets ) {
		const row = [].concat.apply( [], sets.map( function ( s ) { return s || []; } ) )[ 0 ];
		return row ? { opened: row.Opened || '', closed: row.Closed || '' } : null;
	} );
}

// ── writes ──────────────────────────────────────────────────────────────────

// Patrol revisions one at a time; a burst would hit the rate limit.
function patrolRevs( revids ) {
	return revids.reduce( function ( p, revid ) {
		return p.then( function () {
			return tagged( { action: 'patrol', revid: revid } ).then( function ( params ) {
				return api.postWithToken( 'patrol', params );
			} );
		} );
	}, Promise.resolve() );
}

function patrolRcid( rcid ) {
	return tagged( { action: 'patrol', rcid: rcid } ).then( function ( params ) {
		return api.postWithToken( 'patrol', params );
	} );
}

function edit( params ) {
	return tagged( Object.assign( { action: 'edit' }, params ) ).then( function ( p ) {
		return api.postWithEditToken( p );
	} );
}

function longDate( iso ) {
	return new Date( iso + 'T12:00:00Z' ).toLocaleDateString( 'en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' } );
}

/**
 * Add a {{Needs work}} note to the talk page of `title`, as its own section.
 * Signed below the box, so DiscussionTools reads it as a topic with a Reply
 * link; a signature from inside the template wouldn't count.
 * fields: { reasons, note, user, revs }
 */
function addNote( title, fields ) {
	const talk = talkTitle( title );
	const date = core.isoDate( Date.now() );
	const text = nw.buildNote( Object.assign( {}, fields, { by: me(), date: date } ) );
	const labels = fields.reasons.map( core.reasonLabel );
	return edit( {
		title: talk,
		section: 'new',
		sectiontitle: 'Needs work (' + longDate( date ) + ')',
		text: text + '\n' + SIG,
		summary: 'Needs work: ' + labels.join( ', ' )
	} );
}

// Still the note the reader was looking at: notes are found by their place on
// the page, so one added or removed above would shift them all.
function sameNote( text, n ) {
	const now = nw.parseNotes( text )[ n.index ];
	return !!now && now.by === n.by && now.date === n.date && now.user === n.user && now.revs === n.revs;
}

/*
 * Change note `n` on a talk page as the page is now: read it, apply `mutate`,
 * save against that revision. Null from `mutate` means someone else changed
 * the note first.
 */
function changeNote( talk, n, mutate, summary ) {
	return api.get( {
		action: 'query', titles: talk, prop: 'revisions', rvprop: 'content|timestamp', rvslots: 'main'
	} ).then( function ( d ) {
		const rev = ( ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [] )[ 0 ];
		const text = rev ? rev.slots.main.content || '' : '';
		const out = rev && sameNote( text, n ) ? mutate( text ) : null;
		if ( out === null ) {
			return Promise.reject( new Error( 'The note changed since this loaded. Reload to see it.' ) );
		}
		return edit( { title: talk, text: out, basetimestamp: rev.timestamp, summary: summary } );
	} );
}

function reply( words, extra ) {
	const more = String( extra || '' ).replace( /\s*~{3,5}\s*$/, '' ).trim();
	return words + ( more ? ' ' + more : '' ) + ' ' + SIG;
}

// Mark done. `words` is the reply under the note, which notifies whoever
// follows it; empty means no reply.
function markDone( talk, n, words ) {
	const say = String( words || '' ).trim();
	return changeNote( talk, n, function ( text ) {
		const t = nw.markDone( text, n.index, core.isoDate( Date.now() ), me() );
		return t !== null && say ? nw.appendReply( t, n.index, reply( say ) ) : t;
	}, 'Needs work: done' );
}

// Send a note under review back: it's open again, with a reply saying why.
function notYet( talk, n, words ) {
	return changeNote( talk, n, function ( text ) {
		const t = nw.clearFixed( text, n.index );
		return t === null ? null : nw.appendReply( t, n.index, reply( 'Not fixed yet.', words ) );
	}, 'Needs work: not yet' );
}

// Say something under an open note and leave it open. A patroller's comment is
// also what takes the note off the "since" list.
function replyNote( talk, n, words ) {
	return changeNote( talk, n, function ( text ) {
		const now = nw.parseNotes( text )[ n.index ];
		return now.open ? nw.appendReply( text, n.index, reply( String( words ).trim() ) ) : null;
	}, 'Needs work: reply' );
}

// New reasons and wording for an open note.
function updateNote( talk, n, reasons, note ) {
	return changeNote( talk, n, function ( text ) {
		return nw.setNoteParams( text, n.index, [ [ 'reason', reasons.join( ', ' ) ], [ 'note', nw.escapeParam( note ) ] ] );
	}, 'Needs work: ' + reasons.map( core.reasonLabel ).join( ', ' ) );
}

// Messages sent this session, by user: { heading, pages, labels }. A second
// one to the same person joins the first rather than opening another section.
const session = {};

function sectionIndex( page, line ) {
	return api.get( { action: 'parse', page: page, prop: 'sections' } ).then( function ( d ) {
		// `line` comes back as HTML: "Fish &amp; Chips".
		const plain = function ( v ) {
			return v.replace( /<[^>]*>/g, '' ).replace( /&#0?39;/g, '\'' ).replace( /&quot;/g, '"' ).replace( /&amp;/g, '&' );
		};
		const hit = ( d.parse.sections || [] ).filter( function ( s ) {
			return plain( s.line ) === line;
		} ).pop();
		return hit ? hit.index : null;
	}, function () { return null; } );
}

/*
 * Add `body` to section `index`, renaming its heading to cover every page it
 * now talks about. One edit, so the reader gets one notification; the
 * DiscussionTools topic keeps its replies and subscription across a rename.
 */
function joinSection( page, index, heading, body, summary ) {
	return api.get( {
		action: 'query', titles: page, prop: 'revisions', rvprop: 'content|timestamp', rvslots: 'main', rvsection: index
	} ).then( function ( d ) {
		const rev = ( ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [] )[ 0 ];
		if ( !rev ) {
			return null;
		}
		const text = rev.slots.main.content.replace( /^==[^=\n].*==[ \t]*$/m, '== ' + heading + ' ==' ).replace( /\s*$/, '' );
		return edit( { title: page, section: index, text: text + '\n\n' + body, basetimestamp: rev.timestamp, summary: summary } );
	} );
}

/**
 * Post a message to a user talk page, signed. `join` adds it to the section
 * this session already opened for that user, when there is one.
 * o: { text, labels, page, heading, join }
 */
function sendMessage( user, o ) {
	const page = 'User talk:' + user;
	const body = o.text.replace( /\s*~{3,5}\s*$/, '' ) + ' ' + SIG;
	const summary = core.messageSummary( o.labels, o.page );
	const prior = session[ user ];
	const joinP = o.join !== false && prior ? sectionIndex( page, prior.heading ) : Promise.resolve( null );
	return joinP.then( function ( index ) {
		if ( index ) {
			const pages = prior.pages.indexOf( o.page ) === -1 ? prior.pages.concat( o.page ) : prior.pages;
			const heading = pages.length > 1 ? core.joinedHeading( pages ) : prior.heading;
			return joinSection( page, index, heading, body, summary ).then( function ( r ) {
				if ( r ) {
					session[ user ] = { heading: heading, pages: pages, labels: o.labels || [] };
					return r;
				}
				return null;
			} );
		}
		return null;
	} ).then( function ( joined ) {
		if ( joined ) {
			return joined;
		}
		return edit( { title: page, section: 'new', sectiontitle: o.heading, text: body, summary: summary } ).then( function ( r ) {
			// A message kept to itself isn't one for the next to join either.
			if ( o.join !== false ) {
				session[ user ] = { heading: o.heading, pages: [ o.page ], labels: o.labels || [] };
			}
			return r;
		} );
	} );
}

// The heading of this session's section for `user`, or null.
function joinsEarlier( user ) {
	return session[ user ] ? session[ user ].heading : null;
}

/**
 * How a new message to `user` should open: '' for a fresh section, 'same' to
 * follow one sent this session for the same reasons, 'yes' for different ones.
 */
function followUp( user, labels ) {
	const prior = session[ user ];
	if ( !prior ) {
		return '';
	}
	const a = prior.labels.slice().sort().join( '|' );
	const b = ( labels || [] ).slice().sort().join( '|' );
	return a && a === b ? 'same' : 'yes';
}

// Thank someone for a revision (Extension:Thanks). A second thanks for the
// same one succeeds without sending. The module takes no change tags.
function thank( revid ) {
	return api.postWithToken( 'csrf', { action: 'thank', rev: revid } ).then( function ( r ) {
		thanked[ revid ] = true;
		return r;
	} );
}

function isThanked( revid ) {
	return !!thanked[ revid ];
}

/**
 * Post the welcome, substituted and signed, as a section of its own. Reads the
 * page first, since another patroller may have got there. Resolves to whether
 * it posted. With no summary given, MediaWiki writes the one a hand-posted
 * welcome has.
 */
function postWelcome( user ) {
	const page = 'User talk:' + user;
	return pageText( page ).then( function ( p ) {
		if ( core.isWelcomed( p.text ) ) {
			return false;
		}
		// Split for the same reason as SIG: saving this page would expand it here.
		return edit( {
			title: page, section: 'new', sectiontitle: core.WELCOME_HEADING,
			text: '{{' + 'subst:User welcome message}} ' + SIG
		} ).then( function () { return true; } );
	} ).then( function ( posted ) {
		welcomed[ user ] = true;
		return posted;
	} );
}

/**
 * Undo a whole run: back to the revision before its first edit. Fails with
 * undofailure when later edits touch the same lines, or on any later edit at
 * all if the server has no diff3 to merge with.
 */
function undoRun( run, summary ) {
	return edit( {
		title: run.title,
		undo: run.toRev,
		undoafter: run.fromRev,
		summary: summary,
		nocreate: 1
	} ).catch( function ( e ) {
		if ( e.code === 'undofailure' ) {
			const n = new Error( 'The page has been edited since and the changes overlap, so this can\'t be undone automatically. Use “Revert in the editor instead” to make the change by hand.' );
			n.code = e.code;
			throw n;
		}
		throw e;
	} );
}

function deletePage( title, reason ) {
	return tagged( { action: 'delete', title: title, reason: reason } ).then( function ( p ) {
		return api.postWithEditToken( p );
	} );
}

// For a patroller without the delete right: the Delete notice at the top. Never
// write that template with its braces in these files, even in a comment.
function proposeDeletion( title, reason ) {
	return edit( {
		title: title,
		// Split, or saving this page would nominate it: its source is parsed for links.
		prependtext: '{{' + 'Delete|reason=' + nw.escapeParam( reason ) + '}}\n',
		summary: 'Proposed for deletion: ' + reason,
		nocreate: 1
	} );
}

// Overwrite a duplicate with a redirect, keeping its text in the history.
// baserevid makes a later edit by someone else a conflict, not a casualty.
function redirectPage( from, to, baseRev ) {
	return edit( {
		title: from, text: '#REDIRECT [[' + to + ']]', baserevid: baseRev, nocreate: 1,
		summary: 'Duplicate of [[' + to + ']]: redirected there. The earlier text is in the history'
	} );
}

/**
 * Move a new article to Draft:. Without suppressredirect a redirect is left in
 * the main namespace; it gets the Delete notice so an admin can clear it.
 */
function moveToDraft( title, reason ) {
	const to = 'Draft:' + title;
	return rights().then( function ( r ) {
		const quiet = r.indexOf( 'suppressredirect' ) !== -1;
		return tagged( {
			action: 'move', from: title, to: to, reason: reason, movetalk: 1, noredirect: quiet ? 1 : undefined
		} ).then( function ( p ) {
			return api.postWithEditToken( p );
		} ).then( function () {
			return quiet ? null : proposeDeletion( title, 'Redirect left by a move to [[' + to + ']]' );
		} ).then( function () {
			return to;
		} );
	} );
}

// Fill one blank infobox field on `target` with a value from `from`.
function copyField( target, key, value, from ) {
	return pageText( target ).then( function ( p ) {
		const out = core.setBlankParam( p.text, key, value );
		if ( out === null ) {
			return Promise.reject( new Error( 'The ' + key + ' field is no longer blank there.' ) );
		}
		return edit( {
			title: p.title, text: out, basetimestamp: p.timestamp,
			summary: 'Copied ' + key + ' from [[' + from + ']], a duplicate of this article'
		} );
	} );
}

// Article titles starting with `prefix`, for the link fields of a quick fix.
function searchPages( prefix ) {
	if ( !prefix.trim() ) {
		return Promise.resolve( [] );
	}
	return api.get( { action: 'query', list: 'prefixsearch', pssearch: prefix, psnamespace: 0, pslimit: 8 } ).then( function ( d ) {
		return ( d.query.prefixsearch || [] ).map( function ( r ) { return r.title; } );
	} );
}

/**
 * Apply several infobox field changes in one edit.
 * changes: [{ key, after }]; `timestamp` is the revision the form was built
 * from, so a concurrent edit is an edit conflict rather than a silent overwrite.
 */
function saveFields( title, text, timestamp, changes, summary ) {
	let out = text;
	for ( let i = 0; i < changes.length; i++ ) {
		const next = core.setParam( out, changes[ i ].key, changes[ i ].after );
		if ( next === null ) {
			return Promise.reject( new Error( 'Couldn\'t set ' + core.fieldWords( changes[ i ].key ) + ': the field has changed shape. Edit the page instead.' ) );
		}
		out = next;
	}
	return edit( { title: title, text: out, basetimestamp: timestamp, summary: summary, nocreate: 1 } );
}

/**
 * Apply the date and references fixes to the page as it is now, in one edit.
 * Resolves to what was fixed; rejects when nothing is left to fix.
 */
function fixChecks( title ) {
	return pageText( title ).then( function ( p ) {
		const out = checks.fixAll( p.text );
		if ( !out.done.length ) {
			return Promise.reject( new Error( 'Nothing left to fix. Someone may have got there first.' ) );
		}
		return edit( {
			title: p.title, text: out.text, basetimestamp: p.timestamp, nocreate: 1,
			summary: checks.fixSummary( out.done )
		} ).then( function () {
			return out.done;
		} );
	} );
}

// ── message drafts ──────────────────────────────────────────────────────────

let templateP = null;
function haveTemplate() {
	if ( !templateP ) {
		templateP = api.get( { action: 'query', titles: 'Template:Patrol message' } ).then( function ( d ) {
			return !( d.query.pages[ 0 ] || {} ).missing;
		}, function () { return false; } );
	}
	return templateP;
}

/**
 * A starting draft from Template:Patrol message, which anyone can edit, or the
 * built-in wording if that template doesn't exist.
 * o: { kind, reason, reasonLabel, user, page, note, target, also }
 */
function draftMessage( o ) {
	return haveTemplate().then( function ( has ) {
		if ( !has ) {
			return core.fallbackDraft( o );
		}
		const args = [ 'kind', 'reason', 'why', 'user', 'page', 'note', 'target', 'revision', 'also' ].map( function ( k ) {
			return '|' + k + '=' + nw.escapeParam( o[ k ] || '' );
		} ).join( '' );
		return api.get( {
			action: 'expandtemplates', prop: 'wikitext', title: o.page || 'Coasterpedia:Patrol',
			text: '{{Patrol message' + args + '}}'
		} ).then( function ( d ) {
			// &#32; keeps a space through a parser function; &#58; stops a leading
			// colon pushing the output onto a new line.
			const text = ( d.expandtemplates.wikitext || '' ).replace( /&#32;/g, ' ' ).replace( /&#58;/g, ':' ).replace( / {2,}/g, ' ' ).trim();
			return text || core.fallbackDraft( o );
		}, function () {
			return core.fallbackDraft( o );
		} );
	} );
}

// ── uploads ─────────────────────────────────────────────────────────────────

function fileRow( page ) {
	const ii = ( page.imageinfo || [] )[ 0 ] || {};
	const rev = ( page.revisions || [] )[ 0 ];
	const doc = core.fileDoc( rev ? rev.slots.main.content : '' );
	const e = core.exif( ii.metadata );
	return {
		title: page.title,
		missing: !!page.missing,
		url: ii.url,
		thumb: ii.thumburl || ii.url,
		descUrl: ii.descriptionurl,
		width: ii.width || 0,
		height: ii.height || 0,
		size: ii.size || 0,
		camera: e.camera,
		taken: e.taken,
		gps: e.gps,
		attraction: doc.attractions[ 0 ] || '',
		park: doc.park,
		doc: doc
	};
}

// Details for up to 50 files in one request.
function fileDetails( titles, width ) {
	if ( !titles.length ) {
		return Promise.resolve( {} );
	}
	return api.get( {
		action: 'query', titles: titles.slice( 0, 50 ).join( '|' ),
		prop: 'imageinfo|revisions', iiprop: 'url|size|metadata|timestamp|user', iiurlwidth: width || 320,
		iimetadataversion: 'latest', rvprop: 'content', rvslots: 'main'
	} ).then( function ( d ) {
		const out = {};
		( d.query.pages || [] ).forEach( function ( p ) {
			out[ p.title ] = fileRow( p );
		} );
		return out;
	} );
}

// The uploader's recent files, newest first, with camera and size.
function userFiles( user ) {
	return api.get( {
		action: 'query', list: 'allimages', aiuser: user, aisort: 'timestamp', aidir: 'descending',
		ailimit: 50, aiprop: 'url|size|metadata|timestamp', aiurlwidth: 160
	} ).then( function ( d ) {
		return ( d.query.allimages || [] ).map( function ( f ) {
			const e = core.exif( f.metadata );
			return {
				title: 'File:' + f.name.replace( /_/g, ' ' ),
				thumb: f.thumburl || f.url,
				width: f.width, height: f.height,
				timestamp: f.timestamp,
				camera: e.camera, taken: e.taken
			};
		} );
	} );
}

module.exports = {
	api: api,
	me: me,
	rights: rights,
	talkTitle: talkTitle,
	fetchEdits: fetchEdits,
	runState: runState,
	pollQueue: pollQueue,
	lastMove: lastMove,
	batchMoves: batchMoves,
	batchState: batchState,
	moveBack: moveBack,
	categoryMembers: categoryMembers,
	refresh: refresh,
	fetchUploads: fetchUploads,
	editorInfo: editorInfo,
	talkInfo: talkInfo,
	fetchWork: fetchWork,
	workChange: workChange,
	fetchNominations: fetchNominations,
	dependents: dependents,
	createdBy: createdBy,
	redirectTarget: redirectTarget,
	redirectNominated: redirectNominated,
	deleteNominated: deleteNominated,
	keepNominated: keepNominated,
	discussNomination: discussNomination,
	diffHtml: diffHtml,
	pageText: pageText,
	revisionText: revisionText,
	duplicates: duplicates,
	rideDates: rideDates,
	linkTarget: linkTarget,
	patrolRevs: patrolRevs,
	patrolRcid: patrolRcid,
	addNote: addNote,
	markDone: markDone,
	notYet: notYet,
	replyNote: replyNote,
	updateNote: updateNote,
	previewHtml: previewHtml,
	sendMessage: sendMessage,
	thank: thank,
	isThanked: isThanked,
	postWelcome: postWelcome,
	joinsEarlier: joinsEarlier,
	followUp: followUp,
	undoRun: undoRun,
	deletePage: deletePage,
	proposeDeletion: proposeDeletion,
	redirectPage: redirectPage,
	moveToDraft: moveToDraft,
	copyField: copyField,
	searchPages: searchPages,
	saveFields: saveFields,
	fixChecks: fixChecks,
	draftMessage: draftMessage,
	fileDetails: fileDetails,
	userFiles: userFiles
};
