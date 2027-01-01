<template>
	<cdx-dialog
		class="dg-dialog"
		:open="isOpen"
		title="Disambiguate"
		:subtitle="page"
		close-button-label="Close"
		:use-close-button="phase !== 'running'"
		:primary-action="primaryAction"
		:default-action="defaultAction"
		@primary="onPrimary"
		@default="onDefault"
		@update:open="onToggle"
	>
		<cdx-message v-if="fatal" type="error">{{ fatal }}</cdx-message>
		<p v-else-if="loading" class="dg-status">Reading what links to {{ page }}…</p>
		<template v-else>
			<p class="dg-intro">
				Moves this {{ kindWord }} to a title that says which one it is, makes
				“{{ page }}” a disambiguation page listing everything with the name, and
				points every link at the new title.
			</p>

			<label class="dg-field">
				<span class="dg-field__label">New title</span>
				<cdx-text-input
					v-model="newTitle"
					:disabled="phase !== 'review'"
					:status="titleProblem ? 'error' : 'default'"
					:placeholder="page + ' (Park)'"
				></cdx-text-input>
				<span v-if="titleProblem" class="dg-problem">{{ titleProblem }}</span>
				<span v-else-if="!newTitle.trim()" class="dg-hint">
					The page doesn’t say where it is. Add what tells it apart, in brackets.
				</span>
				<span v-else-if="titleNote" class="dg-hint">{{ titleNote }}</span>
			</label>

			<cdx-message v-if="moveError" type="error" class="dg-message">{{ moveError }}</cdx-message>
			<cdx-message v-if="phase === 'review' && editCount > MANY" type="notice" :inline="true" class="dg-message">
				That’s {{ editCount }} edits, made one after another. Keep this tab open until it finishes.
			</cdx-message>

			<ol class="dg-steps">
				<li class="dg-step">
					<div class="dg-step__line">
						<span class="dg-step__text">
							Move this page{{ talkExists ? ' and its talk page' : '' }} to
							<strong>{{ target || '…' }}</strong>
						</span>
						<span class="dg-state" :class="stateClass( steps.move )">{{ stateText( steps.move ) }}</span>
					</div>
					<p v-if="!canSuppress" class="dg-hint">
						Your account can’t move without leaving a redirect, so the redirect is
						overwritten by the disambiguation page.
					</p>
				</li>

				<li class="dg-step">
					<div class="dg-step__line">
						<span class="dg-step__text">Make “{{ page }}” a disambiguation page</span>
						<span class="dg-state" :class="stateClass( steps.disambig )">{{ stateText( steps.disambig ) }}</span>
					</div>
				</li>

				<li v-if="edits.length" class="dg-step">
					<div class="dg-step__line">
						<span class="dg-step__text">
							Fix the links on {{ editCount }} {{ editCount === 1 ? 'page' : 'pages' }}
						</span>
						<span class="dg-state" :class="stateClass( steps.edits )">{{ stateText( steps.edits ) }}</span>
					</div>
					<details class="dg-more" :open="edits.length <= 8 || null">
						<summary class="dg-more__summary">Pages whose wikitext links to it</summary>
						<ul class="dg-list">
							<li v-for="item in edits" :key="item.id" class="dg-item">
								<cdx-checkbox v-model="item.selected" :disabled="phase !== 'review'" class="dg-item__check">
									<a :href="pageUrl( item.title )" target="_blank" rel="noopener">{{ item.title }}</a>
									<template #description>
										<span v-if="!editByDefault( item.ns ) && phase === 'review'" class="dg-item__why">
											Left as written unless you tick it, because a discussion records what was said at the time.
										</span>
										<span v-for="( c, i ) in uniqueChanges( item )" :key="i" class="dg-change">
											<code>{{ c.before }}</code> → <code>{{ c.after }}</code>
										</span>
									</template>
								</cdx-checkbox>
								<span class="dg-state" :class="stateClass( item.state )">{{ stateText( item.state, item.error ) }}</span>
							</li>
						</ul>
					</details>
				</li>

				<li v-if="redirects.length" class="dg-step">
					<div class="dg-step__line">
						<span class="dg-step__text">
							Point {{ redirectCount }} {{ redirectCount === 1 ? 'redirect' : 'redirects' }} at the new title
						</span>
						<span class="dg-state" :class="stateClass( steps.redirects )">{{ stateText( steps.redirects ) }}</span>
					</div>
					<ul class="dg-list">
						<li v-for="item in redirects" :key="item.id" class="dg-item">
							<cdx-checkbox v-model="item.selected" :disabled="phase !== 'review'" class="dg-item__check">
								<a :href="pageUrl( item.title, true )" target="_blank" rel="noopener">{{ item.title }}</a>
							</cdx-checkbox>
							<span class="dg-state" :class="stateClass( item.state )">{{ stateText( item.state, item.error ) }}</span>
						</li>
					</ul>
				</li>

				<li v-if="purges.length" class="dg-step">
					<div class="dg-step__line">
						<span class="dg-step__text">
							Refresh {{ purges.length }} {{ purges.length === 1 ? 'page' : 'pages' }} whose link comes from a
							template, such as the park navplate
						</span>
						<span class="dg-state" :class="stateClass( steps.purge )">{{ stateText( steps.purge ) }}</span>
					</div>
					<details class="dg-more">
						<summary class="dg-more__summary">Show them</summary>
						<p class="dg-names">{{ purges.map( function ( p ) { return p.title; } ).join( ', ' ) }}</p>
					</details>
				</li>

				<li v-if="!edits.length && !redirects.length && !purges.length" class="dg-step">
					<span class="dg-step__text dg-hint">No other page links to it.</span>
				</li>

				<li class="dg-step">
					<div class="dg-step__line">
						<span class="dg-step__text">Check that nothing still links to “{{ page }}”</span>
						<span class="dg-state" :class="stateClass( steps.check )">{{ stateText( steps.check ) }}</span>
					</div>
				</li>
			</ol>

			<template v-if="phase === 'done'">
				<cdx-message v-if="!leftover.length && !failed" type="success" class="dg-message">
					Done. “{{ page }}” is a disambiguation page and nothing links to it by mistake.
				</cdx-message>
				<cdx-message v-else type="warning" class="dg-message">
					<p v-if="failed" class="dg-message__line">
						{{ failed }} {{ failed === 1 ? 'step' : 'steps' }} failed, marked above.
					</p>
					<template v-if="leftover.length">
						<p class="dg-message__line">
							{{ leftover.length === 1 ? 'This page still links' : 'These pages still link' }} to
							“{{ page }}”. Usually that’s a template parameter the gadget doesn’t know, so
							change it by hand. If it’s a page fixed above, the wiki hasn’t caught up yet:
							check again in a minute.
						</p>
						<ul class="dg-leftover">
							<li v-for="t in leftover" :key="t">
								<a :href="editUrl( t )" target="_blank" rel="noopener">{{ t }}</a>
							</li>
						</ul>
						<button type="button" class="dg-link" :disabled="checking" @click="recheck">
							{{ checking ? 'Checking…' : 'Check again' }}
						</button>
					</template>
				</cdx-message>
				<p v-if="keptAsWritten.length" class="dg-hint">
					Left as written, as you chose: {{ keptAsWritten.join( ', ' ) }}.
				</p>
			</template>
		</template>
	</cdx-dialog>
</template>

<script>
// One article, one Disambiguate: everything Alex did by hand for Multifom on
// 2026-10-04, in the order he did it.
//
//   1. move the article to "Name (Park)", leaving no redirect where the
//      account may suppress one;
//   2. write {{Disambiguation page}} at the old title (it lists itself from
//      Cargo, so the page needs nothing else);
//   3. rewrite every page whose wikitext links to the old title, including
//      the bare titles in {{Image documentation|attraction=}};
//   4. point redirects to the old title at the new one;
//   5. purge, with a links update, every page whose link came from a
//      template — navplates are parse-time Cargo lists, and until they are
//      re-parsed they send readers to the disambiguation page;
//   6. ask the wiki again what links to the old title, and list what's left.
//
// Nothing runs until the person presses Disambiguate, and the list of pages
// it will edit is in front of them first, each one with a tickbox.
const { defineComponent, ref, reactive, computed, watch } = require( 'vue' );
const { CdxDialog, CdxMessage, CdxTextInput, CdxCheckbox } = require( '@wikimedia/codex' );
const wt = require( './disambiguate-wikitext.js' );

const api = new mw.Api();

// MediaWiki's rate limits count per minute.
const RATE_WAIT_MS = 30000;
const RATE_RETRIES = 4;
// A purge with forcelinkupdate re-parses every page in it.
const PURGE_CHUNK = 10;
// The purge's links update runs after its response is sent; give it a moment
// before asking what still links.
const SETTLE_MS = 3000;
const MANY = 60;

const KIND_WORDS = { attraction: 'attraction', park: 'park', product: 'product' };

// jQuery promise → native, keeping the API's error code.
function settle( jq ) {
	return new Promise( function ( resolve, reject ) {
		jq.then( resolve, function ( code, data ) { reject( { code: code, data: data } ); } );
	} );
}

function wait( ms ) {
	return new Promise( function ( r ) { setTimeout( r, ms ); } );
}

function chunks( list, size ) {
	const out = [];
	for ( let i = 0; i < list.length; i += size ) { out.push( list.slice( i, i + size ) ); }
	return out;
}

// A long run can meet the account's rate limit: wait it out and carry on,
// rather than failing everything after it.
function withRetry( fn, onWait ) {
	const attempt = function ( n ) {
		return fn().catch( function ( err ) {
			if ( err && err.code === 'ratelimited' && n < RATE_RETRIES ) {
				if ( onWait ) { onWait( true ); }
				return wait( RATE_WAIT_MS ).then( function () {
					if ( onWait ) { onWait( false ); }
					return attempt( n + 1 );
				} );
			}
			throw err;
		} );
	};
	return attempt( 0 );
}

function errorText( err, what ) {
	const code = err && err.code;
	if ( code === 'assertuserfailed' || code === 'assertnameduserfailed' ) {
		return 'You’ve been signed out. Sign in again in another tab.';
	}
	if ( code === 'articleexists' ) { return 'A page with that title exists now. Pick another.'; }
	if ( code === 'editconflict' ) { return 'Someone edited it at the same moment. Fix it by hand.'; }
	const info = err && err.data && err.data.error && err.data.error.info;
	return 'Couldn’t ' + what + ( info ? ': ' + info : '.' );
}

/** Every page linking to a title, redirects included but not followed. */
function backlinks( title ) {
	const out = [];
	const more = function ( cont ) {
		return settle( api.get( Object.assign( {
			action: 'query', list: 'backlinks', bltitle: title, bllimit: 'max', formatversion: 2
		}, cont || {} ) ) ).then( function ( d ) {
			Array.prototype.push.apply( out, ( d.query && d.query.backlinks ) || [] );
			return d.continue ? more( d.continue ) : out;
		} );
	};
	return more();
}

/** Current wikitext of each page id, 50 to a request. */
function contents( ids ) {
	const map = {};
	return chunks( ids, 50 ).reduce( function ( p, chunk ) {
		return p.then( function () {
			return settle( api.get( {
				action: 'query', pageids: chunk.join( '|' ), prop: 'revisions',
				rvprop: 'content', rvslots: 'main', formatversion: 2
			} ) ).then( function ( d ) {
				( ( d.query && d.query.pages ) || [] ).forEach( function ( pg ) {
					const rev = pg.revisions && pg.revisions[ 0 ];
					map[ pg.pageid ] = rev && rev.slots && rev.slots.main ? rev.slots.main.content : '';
				} );
			} );
		} );
	}, Promise.resolve() ).then( function () { return map; } );
}

module.exports = exports = defineComponent( {
	name: 'DisambiguateDialog',
	components: { CdxDialog, CdxMessage, CdxTextInput, CdxCheckbox },

	setup() {
		const isOpen = ref( false );
		const loading = ref( true );
		const fatal = ref( '' );
		const page = ref( '' );
		const kind = ref( 'attraction' );
		const phase = ref( 'review' ); // review → running → done
		const moveError = ref( '' );

		const newTitle = ref( '' );
		const suggestions = ref( [] );
		const exists = ref( {} ); // title → true/false, as the wiki last said
		const talkExists = ref( false );
		const canSuppress = ref( false );

		const items = ref( [] );
		const steps = reactive( { move: '', disambig: '', edits: '', redirects: '', purge: '', check: '' } );
		const leftover = ref( [] );
		const checking = ref( false );

		let openSeq = 0;
		let existsTimer = null;
		let nextId = 1;
		const movedTo = ref( '' );

		const kindWord = computed( function () { return KIND_WORDS[ kind.value ] || 'page'; } );
		const target = computed( function () { return wt.normTitle( newTitle.value ); } );

		const edits = computed( function () {
			return items.value.filter( function ( i ) { return i.kind === 'edit'; } );
		} );
		const redirects = computed( function () {
			return items.value.filter( function ( i ) { return i.kind === 'redirect'; } );
		} );
		const purges = computed( function () {
			return items.value.filter( function ( i ) { return i.kind === 'purge'; } );
		} );
		const editCount = computed( function () {
			return edits.value.filter( function ( i ) { return i.selected; } ).length;
		} );
		const redirectCount = computed( function () {
			return redirects.value.filter( function ( i ) { return i.selected; } ).length;
		} );
		const keptAsWritten = computed( function () {
			return items.value.filter( function ( i ) { return i.kind !== 'purge' && !i.selected; } )
				.map( function ( i ) { return i.title; } );
		} );
		const failed = computed( function () {
			return Object.keys( steps ).filter( function ( k ) { return steps[ k ] === 'failed'; } ).length;
		} );

		const titleProblem = computed( function () {
			const t = target.value;
			if ( !t ) { return ''; }
			const parsed = mw.Title.newFromText( t );
			if ( !parsed ) { return 'That isn’t a valid title.'; }
			if ( parsed.getNamespaceId() !== 0 ) { return 'Keep it an article, with no namespace prefix.'; }
			if ( t === page.value ) { return 'That’s the title it has now.'; }
			if ( exists.value[ t ] ) { return 'A page with this title already exists.'; }
			return '';
		} );

		const titleNote = computed( function () {
			const t = target.value;
			if ( suggestions.value.length > 1 && t === suggestions.value[ 1 ] && exists.value[ suggestions.value[ 0 ] ] ) {
				return suggestions.value[ 0 ] + ' is taken, so the opening year tells them apart.';
			}
			return '';
		} );

		function checkTitle() {
			const t = target.value;
			if ( !t || t in exists.value || !mw.Title.newFromText( t ) ) { return; }
			settle( api.get( { action: 'query', titles: t, formatversion: 2 } ) ).then( function ( d ) {
				const pg = d.query && d.query.pages && d.query.pages[ 0 ];
				const next = Object.assign( {}, exists.value );
				next[ t ] = !!pg && !pg.missing && !pg.invalid;
				exists.value = next;
			} ).catch( function () {} );
		}

		watch( newTitle, function () {
			clearTimeout( existsTimer );
			existsTimer = setTimeout( checkTitle, 350 );
		} );

		const ready = computed( function () {
			return phase.value === 'review' && !loading.value && !fatal.value && !!target.value &&
				!titleProblem.value && exists.value[ target.value ] === false;
		} );

		const primaryAction = computed( function () {
			if ( phase.value === 'done' && movedTo.value ) {
				return { label: 'Go to ' + movedTo.value, actionType: 'progressive' };
			}
			return {
				label: phase.value === 'running' ? 'Working…' : 'Disambiguate',
				actionType: 'progressive',
				disabled: !ready.value
			};
		} );

		const defaultAction = computed( function () {
			if ( phase.value === 'done' && steps.disambig === 'done' ) {
				return { label: 'View the disambiguation page' };
			}
			return { label: phase.value === 'done' ? 'Close' : 'Cancel', disabled: phase.value === 'running' };
		} );

		// ── reading ──────────────────────────────────────────────────────────

		function open( payload ) {
			const seq = ++openSeq;
			isOpen.value = true;
			loading.value = true;
			fatal.value = '';
			moveError.value = '';
			phase.value = 'review';
			page.value = wt.normTitle( payload.page );
			kind.value = payload.kind || 'attraction';
			newTitle.value = '';
			suggestions.value = [];
			exists.value = {};
			items.value = [];
			leftover.value = [];
			movedTo.value = '';
			Object.keys( steps ).forEach( function ( k ) { steps[ k ] = ''; } );

			const talk = new mw.Title( page.value ).getTalkPage();
			const talkTitle = talk ? talk.getPrefixedText() : '';

			Promise.all( [
				settle( api.get( {
					action: 'query', titles: [ page.value, talkTitle ].filter( Boolean ).join( '|' ),
					prop: 'revisions', rvprop: 'content', rvslots: 'main', formatversion: 2
				} ) ),
				backlinks( page.value ),
				mw.user.getRights()
			] ).then( function ( got ) {
				if ( seq !== openSeq ) { return; }
				const pages = ( got[ 0 ].query && got[ 0 ].query.pages ) || [];
				const own = pages.filter( function ( pg ) { return pg.title === page.value; } )[ 0 ];
				if ( !own || own.missing ) { throw new Error( 'missing' ); }
				const text = own.revisions[ 0 ].slots.main.content;
				talkExists.value = pages.some( function ( pg ) { return pg.title === talkTitle && !pg.missing; } );
				canSuppress.value = got[ 2 ].indexOf( 'suppressredirect' ) !== -1;

				suggestions.value = wt.suggestTitles( page.value, text, kind.value );
				const links = got[ 1 ];
				return Promise.all( [
					suggestions.value.length ?
						settle( api.get( { action: 'query', titles: suggestions.value.join( '|' ), formatversion: 2 } ) ) :
						Promise.resolve( null ),
					contents( links.map( function ( l ) { return l.pageid; } ) )
				] ).then( function ( more ) {
					if ( seq !== openSeq ) { return; }
					const known = {};
					( ( more[ 0 ] && more[ 0 ].query && more[ 0 ].query.pages ) || [] ).forEach( function ( pg ) {
						known[ pg.title ] = !pg.missing && !pg.invalid;
					} );
					exists.value = known;
					const free = suggestions.value.filter( function ( s ) { return known[ s ] === false; } )[ 0 ];
					newTitle.value = free || suggestions.value[ 0 ] || '';

					items.value = links.map( function ( l ) {
						const isRedirect = !!l.redirect;
						const r = wt.retarget( more[ 1 ][ l.pageid ] || '', page.value, page.value + ' (…)',
							{ redirect: isRedirect } );
						const found = r.changes.length > 0;
						return {
							id: nextId++,
							title: l.title,
							ns: l.ns,
							kind: !found ? 'purge' : isRedirect ? 'redirect' : 'edit',
							text: more[ 1 ][ l.pageid ] || '',
							selected: !found || wt.editByDefault( l.ns ),
							state: '',
							error: ''
						};
					} ).sort( function ( a, b ) {
						return a.ns - b.ns || ( a.title < b.title ? -1 : a.title > b.title ? 1 : 0 );
					} );
					loading.value = false;
				} );
			} ).catch( function ( e ) {
				if ( seq !== openSeq ) { return; }
				loading.value = false;
				fatal.value = e && e.message === 'missing' ?
					'Couldn’t read this page. Reload it and try again.' :
					'Something went wrong reading what links here. Check your connection and try again.';
			} );
		}

		// What the page will look like, shown against the title being typed.
		function uniqueChanges( item ) {
			const r = wt.retarget( item.text, page.value, target.value || page.value + ' (…)',
				{ redirect: item.kind === 'redirect' } );
			const seen = {};
			return r.changes.filter( function ( c ) {
				const k = c.before + '\n' + c.after;
				if ( seen[ k ] ) { return false; }
				seen[ k ] = true;
				return true;
			} );
		}

		// ── running ──────────────────────────────────────────────────────────

		function move( from, to ) {
			const params = {
				action: 'move', from: from, to: to, formatversion: 2,
				reason: 'Making way for a disambiguation page at [[' + from + ']], with Disambiguate'
			};
			if ( talkExists.value ) { params.movetalk = 1; }
			if ( canSuppress.value ) { params.noredirect = 1; }
			return settle( api.postWithToken( 'csrf', params ) );
		}

		function writeDisambig( title, overRedirect ) {
			const params = {
				action: 'edit', title: title, text: wt.DISAMBIGUATION_TEXT, formatversion: 2, assert: 'user',
				summary: 'Disambiguation page: more than one page is called ' + title + ', with Disambiguate'
			};
			// A redirect left by the move is ours to overwrite; anything else
			// that appeared at the title in the meantime is not.
			if ( !overRedirect ) { params.createonly = 1; }
			return settle( api.postWithEditToken( params ) );
		}

		function fix( item, from, to ) {
			// A page that linked to itself moved with the page.
			const title = item.title === from ? to : item.title;
			const isRedirect = item.kind === 'redirect';
			return withRetry( function () {
				return settle( api.edit( title, function ( rev ) {
					return {
						text: wt.retarget( rev.content, from, to, { redirect: isRedirect } ).text,
						summary: isRedirect ?
							'Redirect to [[' + to + ']]: [[' + from + ']] is a disambiguation page now, with Disambiguate' :
							'Links to [[' + from + ']] now go to [[' + to + ']], with Disambiguate',
						minor: true,
						watchlist: 'nochange',
						assert: 'user'
					};
				} ) );
			}, function ( waiting ) { item.state = waiting ? 'waiting' : 'working'; } );
		}

		function runItems( list, stepKey, from, to ) {
			const todo = list.filter( function ( i ) { return i.selected; } );
			if ( !todo.length ) { return Promise.resolve(); }
			steps[ stepKey ] = 'working';
			let bad = 0;
			return todo.reduce( function ( chain, item ) {
				return chain.then( function () {
					item.state = 'working';
					return fix( item, from, to ).then( function () {
						item.state = 'done';
					}, function ( err ) {
						bad++;
						item.state = 'failed';
						item.error = errorText( err, 'edit it' );
					} );
				} );
			}, Promise.resolve() ).then( function () {
				steps[ stepKey ] = bad ? 'failed' : 'done';
			} );
		}

		function purge( titles ) {
			steps.purge = 'working';
			let bad = false;
			return chunks( titles, PURGE_CHUNK ).reduce( function ( p, chunk ) {
				return p.then( function () {
					return withRetry( function () {
						return settle( api.post( {
							action: 'purge', titles: chunk.join( '|' ), forcelinkupdate: 1, formatversion: 2
						} ) );
					}, function ( waiting ) { steps.purge = waiting ? 'waiting' : 'working'; } )
						.catch( function () { bad = true; } );
				} );
			}, Promise.resolve() ).then( function () {
				steps.purge = bad ? 'failed' : 'done';
			} );
		}

		function check( from ) {
			steps.check = 'working';
			const chose = keptAsWritten.value;
			return backlinks( from ).then( function ( links ) {
				leftover.value = links.map( function ( l ) { return l.title; } ).filter( function ( t ) {
					return t !== from && chose.indexOf( t ) === -1;
				} );
				steps.check = leftover.value.length ? 'warn' : 'done';
			}, function () {
				steps.check = 'failed';
			} );
		}

		function recheck() {
			checking.value = true;
			check( page.value ).then( function () { checking.value = false; } );
		}

		function run() {
			if ( !ready.value ) { return; }
			const from = page.value;
			const to = target.value;
			phase.value = 'running';
			moveError.value = '';
			steps.move = 'working';

			move( from, to ).then( function ( res ) {
				steps.move = 'done';
				movedTo.value = to;
				const leftRedirect = !!( res && res.move && res.move.redirectcreated );
				steps.disambig = 'working';
				return writeDisambig( from, leftRedirect ).then( function () {
					steps.disambig = 'done';
				}, function ( err ) {
					steps.disambig = 'failed';
					moveError.value = errorText( err, 'write the disambiguation page' );
				} ).then( function () {
					return runItems( edits.value, 'edits', from, to );
				} ).then( function () {
					return runItems( redirects.value, 'redirects', from, to );
				} ).then( function () {
					// The moved page too: its own navplate still names the old title.
					return purge( purges.value.map( function ( i ) { return i.title; } )
						.filter( function ( t ) { return t !== from; } ).concat( [ to ] ) );
				} ).then( function () {
					return wait( SETTLE_MS );
				} ).then( function () {
					return check( from );
				} ).then( function () {
					phase.value = 'done';
				} );
			}, function ( err ) {
				// Nothing has changed yet: back to the form.
				steps.move = '';
				phase.value = 'review';
				moveError.value = errorText( err, 'move the page' );
				if ( err && err.code === 'articleexists' ) {
					const next = Object.assign( {}, exists.value );
					next[ to ] = true;
					exists.value = next;
				}
			} );
		}

		// ── display ──────────────────────────────────────────────────────────

		const STATE_TEXT = { working: 'Working…', waiting: 'Waiting for the wiki’s limit…', done: 'Done', failed: 'Failed', warn: 'See below' };

		function stateText( state, error ) {
			if ( state === 'failed' && error ) { return error; }
			return STATE_TEXT[ state ] || '';
		}

		function stateClass( state ) {
			return state ? 'dg-state--' + state : '';
		}

		function pageUrl( title, noRedirect ) {
			return mw.util.getUrl( title, noRedirect ? { redirect: 'no' } : undefined );
		}

		function editUrl( title ) {
			return mw.util.getUrl( title, { action: 'edit' } );
		}

		function close() {
			if ( phase.value === 'running' ) { return; }
			openSeq++;
			clearTimeout( existsTimer );
			isOpen.value = false;
			// This URL is the disambiguation page now.
			if ( phase.value === 'done' ) { window.location.reload(); }
		}

		function onPrimary() {
			if ( phase.value === 'done' && movedTo.value ) {
				window.location.href = mw.util.getUrl( movedTo.value );
				return;
			}
			run();
		}

		function onDefault() {
			close();
		}

		function onToggle( value ) {
			if ( !value ) { close(); }
		}

		return {
			MANY,
			isOpen, loading, fatal, page, kindWord, phase, moveError,
			newTitle, target, titleProblem, titleNote, talkExists, canSuppress,
			edits, redirects, purges, editCount, redirectCount, keptAsWritten, failed,
			steps, leftover, checking,
			primaryAction, defaultAction,
			uniqueChanges, stateText, stateClass, pageUrl, editUrl, editByDefault: wt.editByDefault,
			open, recheck, onPrimary, onDefault, onToggle
		};
	}
} );
</script>
