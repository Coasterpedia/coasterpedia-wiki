/**
 * needs-work.js — Gadget:NeedsWork (package)
 *
 * What logged-in editors see of the patrol notes. No Vue: one request on an
 * article view, and only for signed-in readers.
 *
 *   On an article: a line under the title for each open {{Needs work}} note on
 *   its talk page. Any editor can say "I've fixed it", which puts the note
 *   under review; patrollers and admins "Mark done" or send it back ("Not
 *   yet"). No note, no strip. Recent talk-page activity is a dot on the
 *   Discussion button.
 *
 *   On Coasterpedia:Articles needing work: the list, from the hidden category
 *   the template files talk pages in, with a filter per reason.
 *
 * Readers who aren't signed in see neither: the notes are working notes.
 */
'use strict';

const nw = require( './needs-work-wikitext.js' );
const VOCAB = require( './patrol-reasons.json' );

const api = new mw.Api( { parameters: { action: 'query', format: 'json', formatversion: 2 } } );
const TAG = 'patroltool';

function label( key ) {
	const hit = VOCAB.reasons.filter( function ( r ) { return r.key === key; } )[ 0 ];
	return hit ? hit.label : key;
}

function el( tag, cls, text ) {
	const e = document.createElement( tag );
	if ( cls ) {
		e.className = cls;
	}
	if ( text !== undefined ) {
		e.textContent = text;
	}
	return e;
}

function longDate( iso ) {
	const d = new Date( ( /^\d{4}-\d\d-\d\d$/.test( iso ) ? iso + 'T12:00:00Z' : iso ) );
	return isNaN( d ) ? iso : d.toLocaleDateString( 'en-GB', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' } );
}

/*
 * Calendar days between `iso` and `now`, in UTC like the dates the notes
 * store. Not elapsed time: a note dated yesterday is "Yesterday" at 9am today,
 * though fewer than 24 hours have passed.
 */
function daysAgo( iso, now ) {
	const day = function ( v ) {
		const d = new Date( /^\d{4}-\d\d-\d\d$/.test( v ) ? v + 'T00:00:00Z' : v );
		return isNaN( d ) ? NaN : Date.UTC( d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() );
	};
	return Math.round( ( day( new Date( now || Date.now() ).toISOString() ) - day( iso ) ) / 86400000 );
}

function ago( iso, now ) {
	const days = daysAgo( iso, now );
	if ( isNaN( days ) ) {
		return '';
	}
	return days <= 0 ? 'Today' : days === 1 ? 'Yesterday' : days + ' days ago';
}

/**
 * A note's text, which is wikitext, as DOM: links become links and everything
 * else stays text. No HTML from the note ever reaches innerHTML.
 */
function renderInline( text ) {
	const frag = document.createDocumentFragment();
	const src = String( text || '' ).replace( /\{\{!\}\}/g, '|' ).replace( /&#123;/g, '{' ).replace( /&#125;/g, '}' );
	const re = /\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/g;
	let last = 0, m;
	while ( ( m = re.exec( src ) ) ) {
		frag.appendChild( document.createTextNode( src.slice( last, m.index ) ) );
		const a = el( 'a', '', ( m[ 2 ] || m[ 1 ] ).trim() );
		a.href = mw.util.getUrl( m[ 1 ].trim() );
		frag.appendChild( a );
		last = re.lastIndex;
	}
	frag.appendChild( document.createTextNode( src.slice( last ) ) );
	return frag;
}

let tagsP = null;
function tags() {
	if ( !tagsP ) {
		tagsP = api.get( { list: 'tags', tgprop: 'defined', tglimit: 'max' } ).then( function ( d ) {
			return ( d.query.tags || [] ).some( function ( t ) { return t.name === TAG && t.defined; } ) ? TAG : undefined;
		}, function () { return undefined; } );
	}
	return tagsP;
}

// ── On an article ──────────────────────────────────────────────────────────

const TALK_RECENT_DAYS = 30;

/*
 * Open notes get a strip above the article; nothing else does. Talk-page
 * activity goes on the Discussion button instead, so it never pushes the
 * article down on the pages (most of them) that have no note.
 */
function articleStrip() {
	const page = mw.config.get( 'wgPageName' );
	const title = mw.Title.newFromText( page );
	const talk = title && title.getTalkPage();
	const content = document.getElementById( 'mw-content-text' );
	const tab = document.getElementById( 'ca-talk' );
	const tabLink = tab && ( tab.tagName === 'A' ? tab : tab.querySelector( 'a' ) );
	if ( !talk || !content ) {
		return;
	}
	// A red Discussion link: there's no talk page, so nothing to ask for.
	if ( ( tab && tab.classList.contains( 'new' ) ) || ( tabLink && tabLink.classList.contains( 'new' ) ) ) {
		return;
	}
	const talkName = talk.getPrefixedText();

	api.get( {
		titles: talkName, prop: 'revisions', rvprop: 'timestamp|content|user', rvslots: 'main'
	} ).then( function ( d ) {
		const p = ( d.query.pages || [] )[ 0 ] || {};
		const rev = ( p.revisions || [] )[ 0 ];
		if ( p.missing || !rev ) {
			return;
		}
		const text = rev.slots.main.content || '';
		const notes = nw.parseNotes( text );
		const open = notes.filter( function ( n ) { return n.open; } );
		// Each note sits under its own heading, done or not; those aren't threads.
		const threads = Math.max( 0, ( text.match( /^==[^=].*==\s*$/mg ) || [] ).length - notes.length );

		if ( threads && tabLink ) {
			talkMarker( tabLink, rev );
		}
		if ( !open.length ) {
			return;
		}
		mw.user.getRights().then( function ( rights ) {
			const canReview = rights.indexOf( 'patrol' ) !== -1;
			const box = el( 'div', 'nw-strip' );
			box.setAttribute( 'role', 'note' );
			open.forEach( function ( n ) {
				box.appendChild( noteRow( n, canReview, talkName ) );
			} );
			content.insertBefore( box, content.firstChild );
		} );
	} );
}

/*
 * A dot on the Discussion button when someone else changed the talk page in
 * the last 30 days, with the words for screen readers and on hover.
 */
function talkMarker( link, rev ) {
	const days = daysAgo( rev.timestamp );
	if ( isNaN( days ) || days > TALK_RECENT_DAYS || rev.user === mw.config.get( 'wgUserName' ) ) {
		return;
	}
	const when = ago( rev.timestamp ).toLowerCase();
	const words = 'Talk page changed ' + when + ' by ' + rev.user;
	link.appendChild( el( 'span', 'nw-talk-dot' ) ).setAttribute( 'aria-hidden', 'true' );
	link.appendChild( el( 'span', 'nw-visually-hidden', ' (' + words + ')' ) );
	link.title = link.title ? link.title + ' · ' + words : words;
}

// Never three to five tildes in a row in this file: saving it would sign them.
const SIG = '~'.repeat( 4 );

function today() {
	return new Date().toISOString().slice( 0, 10 );
}

/*
 * Change the talk page as it is now, not as it was when the article loaded:
 * each action re-reads it, so a second action never conflicts with the first.
 */
function saveTalk( talkName, mutate, summary ) {
	return api.get( {
		titles: talkName, prop: 'revisions', rvprop: 'content|timestamp', rvslots: 'main'
	} ).then( function ( d ) {
		const rev = ( ( ( d.query.pages || [] )[ 0 ] || {} ).revisions || [] )[ 0 ];
		const out = rev ? mutate( rev.slots.main.content || '' ) : null;
		if ( out === null ) {
			return $.Deferred().reject( 'stale' ).promise();
		}
		return tags().then( function ( tag ) {
			return api.postWithEditToken( {
				action: 'edit', title: talkName, text: out, basetimestamp: rev.timestamp, summary: summary, tags: tag
			} );
		} );
	} );
}

function errorWords( code ) {
	return code === 'stale' ? 'Someone got there first. Reload to see it' :
		code === 'editconflict' ? 'The talk page changed. Reload' : 'Couldn\'t save. Try again';
}

function reply( words, extra ) {
	const more = String( extra || '' ).replace( /\s*~{3,5}\s*$/, '' ).trim();
	return words + ( more ? ' ' + more : '' ) + ' ' + SIG;
}

/*
 * One note. Anyone signed in can say they've fixed it; a patroller or admin
 * marks it done or sends it back. While it waits it reads "Being reviewed".
 */
function noteRow( n, canReview, talkName ) {
	const me = mw.config.get( 'wgUserName' );
	const row = el( 'div', 'nw-note' );

	function draw() {
		row.textContent = '';
		row.classList.toggle( 'nw-note--reviewing', n.reviewing );
		const body = el( 'div', 'nw-note__body' );
		const head = el( 'div', 'nw-note__head' );
		head.appendChild( el( 'span', 'nw-note__title', n.reviewing ? ( VOCAB.reviewing || 'Being reviewed' ) : 'Needs work' ) );
		n.reasons.forEach( function ( r ) {
			head.appendChild( el( 'span', 't-chip', label( r ) ) );
		} );
		body.appendChild( head );
		if ( n.note ) {
			const note = el( 'div', 'nw-note__text' );
			note.appendChild( renderInline( n.note ) );
			body.appendChild( note );
		}
		if ( n.reviewing ) {
			body.appendChild( el( 'div', 'nw-note__review',
				'Fixed by ' + ( n.fixedby === me ? 'you' : n.fixedby ) + ' on ' + longDate( n.fixed ) + '.' +
				( canReview ? '' : ' A patroller will check it and mark it done.' ) ) );
		}
		body.appendChild( metaLine( n ) );
		row.appendChild( body );

		const actions = el( 'div', 'nw-note__actions' );
		const discuss = el( 'a', 'nw-btn', 'Discuss' );
		discuss.href = mw.util.getUrl( talkName );
		actions.appendChild( discuss );
		if ( canReview ) {
			if ( n.reviewing ) {
				actions.appendChild( button( 'Not yet', function () {
					ask( 'What\'s still needed? (optional)', 'Send back', function ( words ) {
						return saveTalk( talkName, function ( text ) {
							const t = nw.clearFixed( text, n.index );
							return t === null ? null : nw.appendReply( t, n.index, reply( 'Not fixed yet.', words ) );
						}, 'Needs work: not yet' ).then( function () {
							n.reviewing = false;
							n.fixed = n.fixedby = '';
							draw();
						} );
					} );
				} ) );
			}
			actions.appendChild( button( 'Mark done', function ( b ) {
				if ( n.reviewing ) {
					// The reply is what notifies the fixer, so they see it before it goes.
					ask( 'Reply to ' + n.fixedby, 'Mark done', markDone, {
						value: 'Done, thanks.',
						hint: 'Posted under the note on ' + talkName + ', signed with your name, and it notifies ' +
							n.fixedby + '. Leave it empty to mark done without a reply.',
						goWords: function ( v ) { return v.trim() ? 'Mark done and reply' : 'Mark done'; }
					} );
					return;
				}
				b.disabled = true;
				b.textContent = 'Saving…';
				markDone( '' ).then( null, function ( code ) {
					b.disabled = false;
					b.textContent = errorWords( code );
				} );
			}, true ) );
		} else if ( !n.reviewing ) {
			actions.appendChild( button( 'I\'ve fixed it', function () {
				ask( 'What did you change? (optional)', 'Send for review', function ( words ) {
					return saveTalk( talkName, function ( text ) {
						const t = nw.markFixed( text, n.index, today(), me );
						return t === null ? null : nw.appendReply( t, n.index, reply( 'Fixed, ready for review.', words ) );
					}, 'Needs work: fixed, ready for review' ).then( function () {
						n.reviewing = true;
						n.fixed = today();
						n.fixedby = me;
						draw();
					} );
				} );
			}, true ) );
		}
		row.appendChild( actions );
	}

	function markDone( words ) {
		const say = String( words || '' ).trim();
		return saveTalk( talkName, function ( text ) {
			const t = nw.markDone( text, n.index, today(), me );
			return t !== null && n.reviewing && say ? nw.appendReply( t, n.index, reply( say ) ) : t;
		}, 'Needs work: done' ).then( function () {
			const form = row.querySelector( '.nw-form' );
			if ( form ) {
				form.remove();
			}
			row.classList.add( 'nw-note--done' );
			row.querySelector( '.nw-note__actions' ).textContent = 'Marked done';
		} );
	}

	/*
	 * The follow-up goes below the note, not in a box round it.
	 * opts: { value, hint, goWords( value ) } — a starting answer, a line on
	 * where it goes, and a submit label that follows what's typed.
	 */
	function ask( prompt, go, send, opts ) {
		opts = opts || {};
		if ( row.querySelector( '.nw-form' ) ) {
			return;
		}
		const form = el( 'form', 'nw-form' );
		const id = 'nw-form-' + n.index;
		const lab = el( 'label', 'nw-form__label', prompt );
		lab.htmlFor = id;
		const input = el( 'input', 'nw-input' );
		input.id = id;
		input.type = 'text';
		input.autocomplete = 'off';
		input.value = opts.value || '';
		const submit = el( 'button', 'nw-btn nw-btn--primary', opts.goWords ? opts.goWords( input.value ) : go );
		submit.type = 'submit';
		const cancel = button( 'Cancel', function () { form.remove(); } );
		const status = el( 'span', 'nw-form__status' );
		status.setAttribute( 'role', 'status' );
		const controls = el( 'div', 'nw-form__controls' );
		[ input, submit, cancel, status ].forEach( function ( x ) { controls.appendChild( x ); } );
		form.appendChild( lab );
		if ( opts.hint ) {
			const hint = el( 'div', 'nw-form__hint', opts.hint );
			hint.id = id + '-hint';
			input.setAttribute( 'aria-describedby', hint.id );
			form.appendChild( hint );
		}
		if ( opts.goWords ) {
			input.addEventListener( 'input', function () {
				submit.textContent = opts.goWords( input.value );
			} );
		}
		form.appendChild( controls );
		form.addEventListener( 'submit', function ( e ) {
			e.preventDefault();
			submit.disabled = cancel.disabled = input.disabled = true;
			status.textContent = 'Saving…';
			send( input.value ).then( null, function ( code ) {
				submit.disabled = cancel.disabled = input.disabled = false;
				status.textContent = errorWords( code );
			} );
		} );
		row.appendChild( form );
		input.focus();
		if ( opts.value ) {
			// Enter keeps it; typing replaces it.
			input.select();
		}
	}

	draw();
	return row;
}

function button( text, onClick, primary ) {
	const b = el( 'button', 'nw-btn' + ( primary ? ' nw-btn--primary' : '' ), text );
	b.type = 'button';
	b.addEventListener( 'click', function () { onClick( b ); } );
	return b;
}

function metaLine( n ) {
	const meta = el( 'div', 'nw-note__meta' );
	const parts = [];
	if ( n.by ) {
		parts.push( n.by );
	}
	if ( n.date ) {
		parts.push( longDate( n.date ) );
	}
	meta.textContent = parts.join( ' · ' );
	if ( n.user ) {
		meta.appendChild( document.createTextNode( ( parts.length ? ' · ' : '' ) + 'from ' + n.user + '\'s ' ) );
		const revs = /^(\d+)-(\d+)$/.exec( n.revs || '' );
		if ( revs ) {
			const link = el( 'a', '', revs[ 1 ] === '0' ? 'page' : 'edits' );
			link.href = mw.util.getUrl( revs[ 1 ] === '0' ? 'Special:PermanentLink/' + revs[ 2 ] : 'Special:Diff/' + revs[ 1 ] + '/' + revs[ 2 ] );
			meta.appendChild( link );
		} else {
			meta.appendChild( document.createTextNode( 'edits' ) );
		}
	}
	meta.appendChild( document.createTextNode( ' · shown to logged-in editors only' ) );
	return meta;
}

// ── Coasterpedia:Articles needing work ─────────────────────────────────────

function listPage( mount ) {
	mount.textContent = 'Loading the list…';
	const rows = [];
	function members( cont ) {
		return api.get( Object.assign( {
			list: 'categorymembers', cmtitle: 'Category:' + VOCAB.category, cmprop: 'title', cmlimit: 'max'
		}, cont ) ).then( function ( d ) {
			const titles = ( d.query.categorymembers || [] ).map( function ( m ) { return m.title; } );
			return d.continue ? members( d.continue ).then( function ( more ) { return titles.concat( more ); } ) : titles;
		} );
	}
	function contents( titles ) {
		const batches = [];
		for ( let i = 0; i < titles.length; i += 50 ) {
			batches.push( titles.slice( i, i + 50 ) );
		}
		return batches.reduce( function ( p, batch ) {
			return p.then( function () {
				return api.get( { titles: batch.join( '|' ), prop: 'revisions', rvprop: 'content', rvslots: 'main' } ).then( function ( d ) {
					( d.query.pages || [] ).forEach( function ( pg ) {
						const rev = ( pg.revisions || [] )[ 0 ];
						if ( !rev ) {
							return;
						}
						const subject = mw.Title.newFromText( pg.title ).getSubjectPage().getPrefixedText();
						nw.parseNotes( rev.slots.main.content || '' ).filter( function ( n ) { return n.open; } ).forEach( function ( n ) {
							rows.push( { subject: subject, talk: pg.title, note: n } );
						} );
					} );
				} );
			} );
		}, Promise.resolve() );
	}
	members( {} ).then( contents ).then( function () {
		rows.sort( function ( a, b ) { return ( b.note.date || '' ).localeCompare( a.note.date || '' ); } );
		renderList( mount, rows );
	}, function () {
		mount.textContent = 'The list didn\'t load. Reload the page to try again.';
	} );
}

function renderList( mount, rows ) {
	mount.textContent = '';
	if ( !rows.length ) {
		mount.appendChild( el( 'p', 'nw-empty', 'Nothing needs work right now.' ) );
		return;
	}
	let filter = '';
	const facets = el( 'div', 'nw-facets' );
	facets.setAttribute( 'role', 'group' );
	facets.setAttribute( 'aria-label', 'Filter by reason' );
	const counts = {};
	rows.forEach( function ( r ) {
		r.note.reasons.forEach( function ( k ) { counts[ k ] = ( counts[ k ] || 0 ) + 1; } );
	} );
	const REVIEW = '__review';
	const reviewing = rows.filter( function ( r ) { return r.note.reviewing; } ).length;
	const options = [ { key: '', label: 'All', count: rows.length } ].concat(
		reviewing ? [ { key: REVIEW, label: VOCAB.reviewing || 'Being reviewed', count: reviewing } ] : [],
		VOCAB.reasons.filter( function ( r ) { return counts[ r.key ]; } ).map( function ( r ) {
			return { key: r.key, label: r.label, count: counts[ r.key ] };
		} )
	);
	const buttons = options.map( function ( o ) {
		const b = el( 'button', 't-facet' );
		b.type = 'button';
		b.appendChild( document.createTextNode( o.label + ' ' ) );
		b.appendChild( el( 'span', 't-facet__count', String( o.count ) ) );
		b.addEventListener( 'click', function () {
			filter = o.key;
			draw();
		} );
		facets.appendChild( b );
		return { key: o.key, el: b };
	} );
	mount.appendChild( facets );

	const table = el( 'table', 'nw-table' );
	const thead = el( 'thead' );
	const hr = el( 'tr' );
	[ 'Flagged', 'Article', 'Needs', 'Note', 'By' ].forEach( function ( h ) { hr.appendChild( el( 'th', '', h ) ); } );
	thead.appendChild( hr );
	table.appendChild( thead );
	const tbody = el( 'tbody' );
	table.appendChild( tbody );
	mount.appendChild( table );

	function draw() {
		buttons.forEach( function ( b ) { b.el.setAttribute( 'aria-pressed', b.key === filter ? 'true' : 'false' ); } );
		tbody.textContent = '';
		rows.filter( function ( r ) {
			return !filter || ( filter === REVIEW ? r.note.reviewing : r.note.reasons.indexOf( filter ) !== -1 );
		} ).forEach( function ( r ) {
			const tr = el( 'tr' );
			tr.appendChild( el( 'td', 'nw-table__age', r.note.date ? ago( r.note.date ) : '' ) );
			const tdA = el( 'td', 'nw-table__article' );
			const a = el( 'a', '', r.subject );
			a.href = mw.util.getUrl( r.subject );
			tdA.appendChild( a );
			tr.appendChild( tdA );
			const tdR = el( 'td', 'nw-table__reasons' );
			r.note.reasons.forEach( function ( k ) { tdR.appendChild( el( 'span', 't-chip', label( k ) ) ); } );
			tr.appendChild( tdR );
			const tdN = el( 'td', 'nw-table__note' );
			if ( r.note.reviewing ) {
				tdN.appendChild( el( 'div', 'nw-note__review', 'Fixed by ' + r.note.fixedby + ', waiting for review' ) );
			}
			tdN.appendChild( renderInline( r.note.note ) );
			tr.appendChild( tdN );
			const tdB = el( 'td', 'nw-table__by' );
			// On a phone the column heading is gone, so the cell says what it is.
			tdB.appendChild( el( 'span', 'nw-table__by-label', 'Flagged by ' ) );
			tdB.appendChild( document.createTextNode( r.note.by ) );
			tr.appendChild( tdB );
			tbody.appendChild( tr );
		} );
	}
	draw();
}

// ── Start ──────────────────────────────────────────────────────────────────

if ( mw.config.get( 'wgUserName' ) ) {
	$( function () {
		const list = document.getElementById( 'cp-needs-work-list' );
		if ( list ) {
			listPage( list );
		} else if ( mw.config.get( 'wgNamespaceNumber' ) === 0 && mw.config.get( 'wgIsArticle' ) &&
			mw.config.get( 'wgAction' ) === 'view' && !mw.config.get( 'wgIsMainPage' ) && !mw.config.get( 'wgIsRedirect' ) &&
			mw.config.get( 'wgRevisionId' ) === mw.config.get( 'wgCurRevisionId' ) ) {
			articleStrip();
		}
	} );
}
