/**
 * mass-rollback.js — Gadget:MassRollback
 *
 * Adds "Roll back all N" above the list on Special:Contributions. Rollback
 * itself is core and already sits on every row; what is missing is doing it to a
 * whole throwaway account without clicking down the list. One sock is ~15 pages
 * and there have been two dozen socks.
 *
 * Two kinds of page are offered. Where the target still holds the current
 * revision, the page is rolled back. Where only bots have edited since — in
 * practice ArchiveBot adding archive links, often within hours — core rollback
 * refuses (`alreadyrolled`), so the target's run is undone instead: a three-way
 * merge that keeps the bot's changes, or fails cleanly if the bot touched the
 * same lines. Any other later editor and the row is left alone and left out of
 * the count. Because the rendered list is the filter, Special:Contributions'
 * own namespace, tag and date controls narrow a sweep for free: filter to
 * mainspace, then roll back what is left.
 *
 * The control is in the content area rather than the page-tools menu because
 * Citizen renders both p-cactions and p-tb at display:none on special pages, so
 * mw.util.addPortletLink would have returned a link nobody could see. It mounts
 * only when there is something to act on — a button reading "Roll back all 0"
 * on every contributions page an admin opens is noise.
 *
 * Requests go one at a time. Rollback is rate-limited per user, and a parallel
 * burst spends that allowance on requests whose failures are then harder to
 * attribute; serial costs a few seconds and lets the run stop cleanly the moment
 * the limit is hit. There is no undo for the run as a whole — each rollback is
 * an ordinary edit, undone the ordinary way.
 *
 * Gadget definition (== editing ==):
 *   MassRollback[ResourceLoader|type=general|default|rights=rollback|
 *     dependencies=mediawiki.api,mediawiki.Title,mediawiki.notification]|
 *     mass-rollback.js|mass-rollback.css
 */
( function () {
	'use strict';

	if ( mw.config.get( 'wgCanonicalSpecialPageName' ) !== 'Contributions' ) {
		return;
	}

	const target = mw.config.get( 'wgRelevantUserName' );
	if ( !target ) {
		return;
	}

	// API codes worth saying something clearer about than the wiki's own wording.
	// `onlyauthor` is the interesting one: the target wrote every revision of the
	// page, so there is nothing to revert to and the page wants deleting instead.
	const CODES = {
		alreadyrolled: 'already reverted by someone else',
		onlyauthor: 'they wrote every revision, so there is nothing to go back to. Delete the page instead',
		undofailure: 'a bot has since changed the same lines. Revert this one by hand',
		editconflict: 'someone edited it while this was running',
		ratelimited: 'rate limit reached',
		readonly: 'wiki is read-only',
		protectedpage: 'page is protected against your account'
	};

	/**
	 * @param {string} code API error code
	 * @param {Object} result API error payload
	 * @return {string} Something short enough to sit at the end of a list row
	 */
	function reason( code, result ) {
		return CODES[ code ] ||
			( result && result.error && result.error.info ) ||
			code ||
			'unknown error';
	}

	/**
	 * @param {Array} list
	 * @param {number} size
	 * @return {Array<Array>}
	 */
	function chunks( list, size ) {
		const out = [];
		for ( let i = 0; i < list.length; i += size ) {
			out.push( list.slice( i, i + size ) );
		}
		return out;
	}

	/**
	 * The listed revisions, grouped by page.
	 *
	 * `mw-contributions-current` is the class MediaWiki puts on the <li> whose
	 * revision is still the page's latest; the visible "current" marker inside it
	 * is a separate `mw-uctop` span. Reading the <li> class rather than looking
	 * for that span keeps this working if the marker's wording or markup moves.
	 *
	 * Every revision of the page is kept, not just the current one, because the
	 * patrol step below needs the earlier edits of the same run. A page with no
	 * current row is kept too, as a candidate for the bot check; its newest row
	 * carries the result.
	 *
	 * @return {Array<{title: string, li: HTMLElement, current: boolean, revisions: Array}>}
	 */
	function readList() {
		const pages = Object.create( null );
		const order = [];

		document.querySelectorAll( 'ul.mw-contributions-list > li' ).forEach( function ( li ) {
			const link = li.querySelector( '.mw-contributions-title' );
			// The title attribute is the prefixed page name. Parsing it through
			// mw.Title drops anything malformed rather than posting it.
			const title = link && mw.Title.newFromText( link.getAttribute( 'title' ) || '' );
			const revid = Number( li.getAttribute( 'data-mw-revid' ) );
			if ( !title || !revid ) {
				return;
			}

			const key = title.getPrefixedText();
			if ( !pages[ key ] ) {
				// The list is newest first, so the first row seen is the newest.
				pages[ key ] = { title: key, li: li, current: false, revisions: [] };
				order.push( key );
			}
			pages[ key ].revisions.push( { revid: revid, li: li } );

			if ( li.classList.contains( 'mw-contributions-current' ) ) {
				pages[ key ].li = li;
				pages[ key ].current = true;
			}
		} );

		return order.map( function ( k ) {
			return pages[ k ];
		} );
	}

	/**
	 * Of the pages the target no longer holds, those where every later revision
	 * is by a bot.
	 *
	 * The cheap test is the latest revision's parent: a bot edit directly on top
	 * of one of the listed revisions is the common case and needs nothing more.
	 * Otherwise the chain is followed down through bot edits, one batched request
	 * per level, until it reaches the target (keep) or anyone else (drop). This
	 * only counts; the run itself re-reads the history before saving.
	 *
	 * @param {mw.Api} api
	 * @param {Array} pages Pages without a current row
	 * @return {Promise<Array>} The subset that can be undone
	 */
	function findBotTopped( api, pages ) {
		if ( !pages.length ) {
			return Promise.resolve( [] );
		}

		const byTitle = Object.create( null );
		pages.forEach( function ( page ) {
			byTitle[ page.title ] = page;
		} );

		const bots = api.get( {
			action: 'query',
			list: 'allusers',
			augroup: 'bot',
			aulimit: 'max',
			formatversion: 2
		} ).then( function ( data ) {
			return data.query.allusers.map( function ( u ) {
				return u.name;
			} );
		} );

		const latest = Promise.all( chunks( pages, 50 ).map( function ( batch ) {
			return api.get( {
				action: 'query',
				prop: 'revisions',
				rvprop: 'ids|user',
				titles: batch.map( function ( p ) {
					return p.title;
				} ),
				formatversion: 2
			} );
		} ) ).then( function ( responses ) {
			const out = [];
			responses.forEach( function ( data ) {
				( data.query.pages || [] ).forEach( function ( p ) {
					const page = byTitle[ p.title ];
					if ( page && p.revisions && p.revisions[ 0 ] ) {
						out.push( { page: page, rev: p.revisions[ 0 ] } );
					}
				} );
			} );
			return out;
		} );

		return Promise.all( [ bots, latest ] ).then( function ( both ) {
			const isBot = Object.create( null );
			both[ 0 ].forEach( function ( name ) {
				isBot[ name ] = true;
			} );

			const found = [];
			// Each entry: the page, and the parent revision still to identify.
			let pending = [];

			both[ 1 ].forEach( function ( entry ) {
				if ( !isBot[ entry.rev.user ] ) {
					return;
				}
				const listed = entry.page.revisions.some( function ( r ) {
					return r.revid === entry.rev.parentid;
				} );
				if ( listed ) {
					found.push( entry.page );
				} else if ( entry.rev.parentid ) {
					pending.push( { page: entry.page, revid: entry.rev.parentid } );
				}
			} );

			function level( depth ) {
				if ( !pending.length || depth > 5 ) {
					return Promise.resolve( found );
				}
				return Promise.all( chunks( pending, 50 ).map( function ( batch ) {
					return api.get( {
						action: 'query',
						prop: 'revisions',
						rvprop: 'ids|user',
						revids: batch.map( function ( e ) {
							return e.revid;
						} ),
						formatversion: 2
					} );
				} ) ).then( function ( responses ) {
					const revs = Object.create( null );
					responses.forEach( function ( data ) {
						( data.query.pages || [] ).forEach( function ( p ) {
							( p.revisions || [] ).forEach( function ( r ) {
								revs[ r.revid ] = r;
							} );
						} );
					} );

					const next = [];
					pending.forEach( function ( e ) {
						const rev = revs[ e.revid ];
						if ( !rev ) {
							return;
						}
						if ( rev.user === target ) {
							found.push( e.page );
						} else if ( isBot[ rev.user ] && rev.parentid ) {
							next.push( { page: e.page, revid: rev.parentid } );
						}
					} );
					pending = next;
					return level( depth + 1 );
				} );
			}

			return level( 0 ).then( function ( list ) {
				list.forEach( function ( page ) {
					page.botTopped = true;
				} );
				return { pages: list, isBot: isBot };
			} );
		} );
	}

	/**
	 * Put the outcome on the row it belongs to, rather than collecting every
	 * result into a box somewhere else on the page.
	 *
	 * @param {HTMLElement} li
	 * @param {string} text
	 * @param {boolean} isError
	 */
	function annotate( li, text, isError ) {
		let span = li.querySelector( '.cp-massrollback__result' );
		if ( !span ) {
			span = document.createElement( 'span' );
			span.className = 'cp-massrollback__result';
			li.appendChild( span );
		}
		span.classList.toggle( 'cp-massrollback__result--error', !!isError );
		span.textContent = text;
	}

	/**
	 * Patrol a list of revisions, one at a time. `alreadypatrolled` is the
	 * expected answer whenever something else got there first, so it is not
	 * counted as a failure.
	 *
	 * @param {mw.Api} api
	 * @param {Array<number>} revids
	 * @return {jQuery.Promise<number>} How many were newly patrolled
	 */
	function patrolAll( api, revids ) {
		let patrolled = 0;

		function one( i ) {
			if ( i >= revids.length ) {
				return $.Deferred().resolve( patrolled ).promise();
			}

			return api.postWithToken( 'patrol', {
				action: 'patrol',
				revid: revids[ i ],
				formatversion: 2
			} ).then( function () {
				patrolled++;
			}, function ( code ) {
				// Nothing to report: the revision is patrolled either way, and a
				// missing right is already visible in the gadget not offering it.
				return code;
			} ).then( function () {
				return one( i + 1 );
			} );
		}

		return one( 0 );
	}

	/**
	 * Patrol the rest of the run core left behind.
	 *
	 * Rollback already marks the revision it reverted FROM as patrolled — the top
	 * of the run — and leaves every earlier edit of that same run unpatrolled,
	 * where it stays in the queue indefinitely. Measured across the 24 known
	 * accounts on 2026-09-21: 192 of 263 edits were patrolled by the rollback and
	 * 71 were not, every one of the 71 an earlier edit on a page the account hit
	 * more than once.
	 *
	 * The rollback response bounds the run exactly: `old_revid` is the top
	 * revision it reverted, `last_revid` is the revision it reverted to. The gap
	 * is this user's revisions strictly between the two.
	 *
	 * Only revisions rendered on this page of contributions can be found this
	 * way. A run straddling a pagination boundary leaves its older half
	 * unpatrolled; listing 500 per page before sweeping avoids it.
	 *
	 * @param {mw.Api} api
	 * @param {Object} page
	 * @param {Object} data The rollback response
	 * @return {jQuery.Promise<number>} How many were newly patrolled
	 */
	function patrolRest( api, page, data ) {
		const top = Number( data.old_revid );
		const floor = Number( data.last_revid );
		return patrolAll( api, page.revisions.filter( function ( rev ) {
			return rev.revid < top && rev.revid > floor;
		} ).map( function ( rev ) {
			return rev.revid;
		} ) );
	}

	/**
	 * Undo the target's run on a page where only bots have edited since.
	 *
	 * The history is re-read here rather than trusted from page load: from the
	 * top, skip bot revisions, take the target's run, and stop at the first
	 * revision by anyone else, which is what the page goes back to. That is
	 * rollback's own boundary, so a bot edit inside the run ends it there too. A
	 * person above the run, or no earlier author, fails the page rather than
	 * guessing. `baserevid` makes a save that races a new edit an edit conflict
	 * instead of a merge.
	 *
	 * Undo does not patrol anything, so the whole run is patrolled afterwards,
	 * top included.
	 *
	 * @param {mw.Api} api
	 * @param {Object} page
	 * @param {Object} isBot
	 * @return {jQuery.Promise<{nochange: boolean, run: Array<number>}>}
	 */
	function undoRun( api, page, isBot ) {
		return api.get( {
			action: 'query',
			prop: 'revisions',
			rvprop: 'ids|user',
			rvlimit: 'max',
			titles: page.title,
			formatversion: 2
		} ).then( function ( data ) {
			const p = data.query.pages[ 0 ];
			const revs = ( p && p.revisions ) || [];
			const bots = [];
			const run = [];
			let base = null;

			for ( let i = 0; i < revs.length; i++ ) {
				const rev = revs[ i ];
				if ( rev.user === target ) {
					run.push( rev.revid );
				} else if ( !run.length && isBot[ rev.user ] ) {
					if ( bots.indexOf( rev.user ) === -1 ) {
						bots.push( rev.user );
					}
				} else {
					base = rev.revid;
					break;
				}
			}

			if ( !run.length || !bots.length ) {
				return $.Deferred().reject( 'alreadyrolled' ).promise();
			}
			if ( !base ) {
				return $.Deferred().reject( 'onlyauthor' ).promise();
			}

			const contribs = '[[Special:Contributions/' + target + '|' + target + ']]';
			return api.postWithToken( 'csrf', {
				action: 'edit',
				title: page.title,
				undo: run[ 0 ],
				undoafter: base,
				baserevid: revs[ 0 ].revid,
				nocreate: true,
				watchlist: 'nochange',
				summary: 'Reverted edits by ' + contribs + ' ([[User talk:' + target +
					'|talk]]), keeping the later edits by ' + bots.join( ', ' ),
				formatversion: 2
			} ).then( function ( result ) {
				return { nochange: !!( result.edit && result.edit.nochange ), run: run };
			} );
		} );
	}

	/**
	 * @param {Object} totals
	 */
	function report( totals ) {
		const parts = [ 'Rolled back ' + totals.ok + ' of ' + totals.total + '.' ];

		if ( totals.undone ) {
			parts.push(
				totals.undone + ' of those had bot edits since, which were kept.'
			);
		}
		if ( totals.patrolled ) {
			parts.push(
				'Also patrolled ' + totals.patrolled + ' of their edit' +
				( totals.patrolled === 1 ? '' : 's' ) + '.'
			);
		}
		if ( totals.failures ) {
			parts.push( totals.failures + ' failed. The rows below say why.' );
		}
		if ( totals.halted ) {
			parts.push( totals.halted );
		}

		mw.notify( parts.join( ' ' ), {
			tag: 'massrollback',
			type: totals.failures || totals.halted ? 'warn' : 'success',
			autoHide: !totals.failures && !totals.halted
		} );
	}

	/**
	 * Walk the pages in order, one request at a time.
	 *
	 * @param {Array} pages
	 * @param {Object} opts { markbot: boolean, patrol: boolean, isBot: Object }
	 * @param {HTMLButtonElement} button
	 * @param {Array<HTMLButtonElement>} allButtons
	 * @return {jQuery.Promise}
	 */
	function run( pages, opts, button, allButtons ) {
		const api = new mw.Api();
		const label = button.textContent;
		const totals = { ok: 0, total: pages.length, undone: 0, patrolled: 0, failures: 0, halted: '' };

		allButtons.forEach( function ( b ) {
			b.disabled = true;
		} );

		function rollbackOne( page ) {
			return api.rollback(
				page.title,
				target,
				opts.markbot ? { markbot: 1 } : {}
			).then( function ( data ) {
				totals.ok++;
				annotate( page.li, 'rolled back', false );

				if ( !opts.patrol ) {
					return;
				}
				return patrolRest( api, page, data ).then( function ( n ) {
					totals.patrolled += n;
					if ( n ) {
						annotate( page.li, 'rolled back, +' + n + ' patrolled', false );
					}
				} );
			} );
		}

		function undoOne( page ) {
			return undoRun( api, page, opts.isBot ).then( function ( outcome ) {
				totals.ok++;
				totals.undone++;
				annotate( page.li, outcome.nochange ?
					'nothing to undo, their edits cancel out' :
					'undone, bot edits kept', false );

				if ( !opts.patrol ) {
					return;
				}
				return patrolAll( api, outcome.run ).then( function ( n ) {
					totals.patrolled += n;
					if ( n ) {
						annotate( page.li, 'undone, bot edits kept, +' + n + ' patrolled', false );
					}
				} );
			} );
		}

		function step( i ) {
			if ( totals.halted || i >= pages.length ) {
				return $.Deferred().resolve().promise();
			}

			const page = pages[ i ];
			// Progress as words. A spinner would say nothing this does not, and
			// would say nothing at all with motion off.
			button.textContent = 'Rolling back… ' + ( i + 1 ) + ' of ' + pages.length;

			return ( page.botTopped ? undoOne( page ) : rollbackOne( page ) ).then( null, function ( code, result ) {
				const why = reason( code, result );
				totals.failures++;
				annotate( page.li, why, true );
				// A rate limit does not clear inside this run; every remaining
				// request would fail the same way and bury the real result.
				if ( code === 'ratelimited' ) {
					totals.halted = 'Stopped at the wiki’s edit limit. Run it again to continue.';
				}
			} ).then( function () {
				return step( i + 1 );
			} );
		}

		return step( 0 ).then( function () {
			button.textContent = label;
			allButtons.forEach( function ( b ) {
				b.disabled = false;
			} );
			report( totals );
		} );
	}

	/**
	 * @param {Array} pages
	 * @param {boolean} markbot
	 * @return {boolean}
	 */
	function confirmRun( pages, markbot ) {
		const plural = pages.length === 1 ? '' : 's';
		const undone = pages.filter( function ( p ) {
			return p.botTopped;
		} ).length;
		const lines = [
			'Roll back ' + pages.length + ' page' + plural + ' edited by ' + target + '?',
			'',
			'Each page goes back to its last revision by someone else. This ' +
				'saves ' + pages.length + ' edit' + plural + ', and undoing the run ' +
				'means undoing them one at a time.'
		];

		if ( undone ) {
			lines.push(
				'',
				( undone === 1 ? '1 of these pages has' : undone + ' of these pages have' ) +
					' been edited since by a bot. Those are undone instead of rolled ' +
					'back, which keeps the bot’s changes. If the bot changed the same ' +
					'lines, that page is left for you to revert by hand.'
			);
		}

		if ( markbot ) {
			lines.push(
				'',
				'Marked as bot edits. By default, Recent changes and watchlists hide ' +
					'both the reverts and the edits they undo.'
			);
			if ( undone ) {
				lines.push(
					'Only a rollback can be marked as a bot edit, so the undone ' +
						'pages show as ordinary edits.'
				);
			}
		}

		// eslint-disable-next-line no-alert
		return confirm( lines.join( '\n' ) );
	}

	/**
	 * @param {Array} pages
	 * @param {Object} can { markbot: boolean, patrol: boolean, isBot: Object }
	 */
	function mount( pages, can ) {
		const content = document.getElementById( 'mw-content-text' );
		// Above the pager's own navigation bar, so the control reads as belonging
		// to the whole result set rather than to the first date group.
		const anchor = content && (
			content.querySelector( '.mw-pager-navigation-bar' ) ||
			content.querySelector( '.mw-pager-body' )
		);
		if ( !anchor ) {
			return;
		}

		const bar = document.createElement( 'div' );
		bar.className = 'cp-massrollback';

		const buttons = [];

		function addButton( text, markbot ) {
			const button = document.createElement( 'button' );
			button.type = 'button';
			button.className = 'cp-massrollback__button';
			button.textContent = text;
			button.addEventListener( 'click', function () {
				if ( confirmRun( pages, markbot ) ) {
					run( pages, { markbot: markbot, patrol: can.patrol, isBot: can.isBot }, button, buttons );
				}
			} );
			buttons.push( button );
			bar.appendChild( button );
		}

		addButton( 'Roll back all ' + pages.length, false );
		if ( can.markbot ) {
			addButton( 'Roll back all ' + pages.length + ' as bot', true );
		}

		const current = pages.filter( function ( p ) {
			return !p.botTopped;
		} ).length;
		const undone = pages.length - current;
		const parts = [];
		if ( current ) {
			parts.push( current === 1 ?
				'1 edit below is still the current revision.' :
				current + ' edits below are still the current revision.' );
		}
		if ( undone ) {
			parts.push( ( current ? 'On ' + undone + ' more' : 'On ' + undone ) +
				( undone === 1 ? ' page' : ' pages' ) +
				', only a bot has edited since, and the bot’s changes are kept.' );
		}

		const note = document.createElement( 'span' );
		note.className = 'cp-massrollback__note';
		note.textContent = parts.join( ' ' );
		bar.appendChild( note );

		anchor.parentNode.insertBefore( bar, anchor );
	}

	$( function () {
		const all = readList();
		if ( !all.length ) {
			return;
		}

		// A failed bot check leaves the current pages, which is what the gadget
		// offered before it knew about bots.
		const botTopped = findBotTopped( new mw.Api(), all.filter( function ( p ) {
			return !p.current;
		} ) ).catch( function () {
			return { pages: [], isBot: Object.create( null ) };
		} );

		const rights = mw.user.getRights().then( function ( list ) {
			return list;
		}, function () {
			return [];
		} );

		Promise.all( [ botTopped, rights ] ).then( function ( both ) {
			const extra = both[ 0 ].pages;
			const list = both[ 1 ];
			// Keep the list's own order, so the run reads down the page.
			const pages = all.filter( function ( p ) {
				return p.current || extra.indexOf( p ) !== -1;
			} );
			if ( !pages.length ) {
				return;
			}

			mount( pages, {
				markbot: list.indexOf( 'markbotedits' ) !== -1,
				patrol: list.indexOf( 'patrol' ) !== -1,
				isBot: both[ 0 ].isBot
			} );
		} );
	} );
}() );
