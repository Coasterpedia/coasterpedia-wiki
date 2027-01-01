<template>
	<section class="pt-run pt-batch" :aria-busy="busy ? 'true' : 'false'">
		<header class="pt-run__head">
			<h2 class="pt-run__title">{{ heading }}</h2>
			<p class="pt-run__meta">
				<a :href="contribsUrl" target="_blank" rel="noopener">{{ batch.user }}</a>
				· made with Rename
				· {{ pagesLabel }}
				· {{ when }}
			</p>
			<patrol-greet :user="batch.user" :revid="newestRev"></patrol-greet>
		</header>

		<p class="pt-hint">
			Rename moved these pages and made these edits in one go, so they’re reviewed together.
			Patrolling patrols every edit here. Reverting puts every page back, edits first, then titles.
		</p>

		<!-- ── Moves ─────────────────────────────────────────────────── -->
		<div class="pt-batch__group">
			<h3 class="pt-label">{{ moves && moves.length ? moves.length + ( moves.length === 1 ? ' move' : ' moves' ) : 'Moves' }}</h3>
			<p v-if="!moves" class="pt-hint">{{ movesError || 'Reading the move log…' }}</p>
			<p v-else-if="!moves.length" class="pt-hint">No pages moved. Only the text changed.</p>
			<ul v-else class="pt-list pt-batch__list">
				<li v-for="( m, i ) in moves" :key="'m' + i" class="pt-batch__row">
					<span class="pt-batch__move">
						{{ m.from }} → <a :href="url( m.to )" target="_blank" rel="noopener">{{ m.to }}</a>
					</span>
					<span v-if="states[ 'm' + i ]" class="pt-batch__state" :class="'pt-batch__state--' + states[ 'm' + i ].kind">{{ states[ 'm' + i ].words }}</span>
				</li>
			</ul>
		</div>

		<!-- ── Edits ─────────────────────────────────────────────────── -->
		<div class="pt-batch__group">
			<h3 class="pt-label">{{ batch.runs.length + ( batch.runs.length === 1 ? ' page edited' : ' pages edited' ) }}</h3>
			<ul class="pt-list pt-batch__list">
				<li v-for="r in batch.runs" :key="r.key" class="pt-batch__item">
					<div class="pt-batch__row">
						<span class="pt-batch__what">
							<a :href="url( r.title )" target="_blank" rel="noopener">{{ r.title }}</a>
							<span class="pt-hint">{{ summary( r ) }} · {{ bytes( r.bytes ) }}</span>
						</span>
						<span v-if="states[ r.key ]" class="pt-batch__state" :class="'pt-batch__state--' + states[ r.key ].kind">{{ states[ r.key ].words }}</span>
						<cdx-button weight="quiet" @click="toggle( r )">{{ shown[ r.key ] ? 'Hide changes' : 'Show changes' }}</cdx-button>
					</div>
					<template v-if="shown[ r.key ]">
						<p v-if="!diffs[ r.key ]" class="pt-hint">Loading the change…</p>
						<div v-else class="pt-diff">
							<table class="diff">
								<colgroup>
									<col class="diff-marker">
									<col class="diff-content">
									<col class="diff-marker">
									<col class="diff-content">
								</colgroup>
								<tbody v-html="diffs[ r.key ]"></tbody>
							</table>
						</div>
					</template>
				</li>
			</ul>
		</div>

		<cdx-message v-if="pending" type="warning" :inline="true">
			{{ conflictLine }}
		</cdx-message>
		<cdx-message v-if="error" type="error" :inline="true">{{ error }}</cdx-message>
		<cdx-message v-if="failed" type="warning" :inline="true">
			{{ failed === 1 ? 'One step' : failed + ' steps' }} didn’t work, marked above. Put {{ failed === 1 ? 'it' : 'them' }} right by hand,
			then mark the batch patrolled.
		</cdx-message>

		<!-- ── Revert ────────────────────────────────────────────────── -->
		<div v-if="mode === 'revert'" class="pt-panel">
			<p>
				This undoes {{ batch.runs.length === 1 ? 'the edit' : 'all ' + batch.runs.length + ' pages’ edits' }}<template v-if="moves && moves.length">,
				moves {{ moves.length === 1 ? 'the page' : moves.length + ' pages and categories' }} back to {{ moves.length === 1 ? 'its old title' : 'their old titles' }}</template>,
				refreshes the pages so their categories follow, and patrols the edits. A page someone has edited since may not undo, and is left for you.
			</p>
			<cdx-field>
				<template #label>Why (optional)</template>
				<template #help-text>Goes in each edit summary, after “Reverted the rename by {{ batch.user }}”.</template>
				<cdx-text-input v-model="why" :disabled="busy"></cdx-text-input>
			</cdx-field>
			<p v-if="!moves" class="pt-hint">Waiting for the move log, so nothing is left out.</p>
		</div>

		<div class="pt-actions">
			<template v-if="pending">
				<cdx-button action="progressive" @click="$emit( 'skip' )">Next in the queue <kbd>J</kbd></cdx-button>
				<cdx-button v-if="canCarryOn" weight="quiet" @click="carryOn">Carry on anyway</cdx-button>
			</template>
			<template v-else-if="mode === 'revert'">
				<cdx-button action="destructive" weight="primary" :disabled="busy || !moves" @click="revert">
					{{ busy ? 'Reverting…' : 'Revert it all' }}
				</cdx-button>
				<cdx-button :disabled="busy" @click="mode = ''">Cancel</cdx-button>
			</template>
			<template v-else>
				<cdx-button action="progressive" weight="primary" :disabled="busy" @click="doPatrol">
					{{ busy ? 'Patrolling…' : 'Mark all ' + batch.revs.length + ' patrolled' }}
				</cdx-button>
				<cdx-button :disabled="busy || reverted" @click="mode = 'revert'">Revert all…</cdx-button>
				<a class="pt-batch__talk" :href="talkUrl" target="_blank" rel="noopener">Message {{ batch.user }} ↗</a>
				<span class="pt-actions__spacer"></span>
				<cdx-button weight="quiet" :disabled="busy" @click="$emit( 'skip' )">Skip <kbd>J</kbd></cdx-button>
			</template>
		</div>
	</section>
</template>

<script>
// One Rename batch: the moves and edits one person made with Gadget:Rename in
// one sitting (core.groupBatches), reviewed, patrolled or reverted as one.
// The edits come from the queue; the moves from the move log, since a move is
// never left unpatrolled here.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage, CdxField, CdxTextInput } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const PatrolGreet = require( './patrol-greet.vue' );

module.exports = exports = defineComponent( {
	name: 'PatrolBatch',
	components: { CdxButton, CdxMessage, CdxField, CdxTextInput, PatrolGreet },
	props: {
		batch: { type: Object, required: true },
		rights: { type: Array, default: function () { return []; } }
	},
	emits: [ 'done', 'skip', 'seen' ],
	data: function () {
		return {
			moves: null, movesError: '', shown: {}, diffs: {}, states: {},
			mode: '', why: '', busy: false, error: '', failed: 0, reverted: false,
			pending: null, acked: ''
		};
	},
	computed: {
		heading: function () {
			return this.batch.names && this.batch.names.length ? this.batch.names.join( ', ' ) : 'Rename by ' + this.batch.user;
		},
		pagesLabel: function () {
			const n = this.batch.runs.length;
			const e = this.batch.revs.length;
			return ( n === 1 ? '1 page' : n + ' pages' ) + ', ' + ( e === 1 ? '1 edit' : e + ' edits' );
		},
		when: function () {
			return core.sinceLabel( this.batch.lastTime, Date.now() );
		},
		newestRev: function () {
			return Math.max.apply( null, this.revids() );
		},
		contribsUrl: function () {
			return mw.util.getUrl( 'Special:Contributions/' + this.batch.user );
		},
		talkUrl: function () {
			return mw.util.getUrl( 'User talk:' + this.batch.user, { action: 'edit', section: 'new' } );
		},
		// As on a run: anything but a batch that's gone can still be acted on,
		// a revert after someone else's patrol included.
		canCarryOn: function () {
			const c = this.batch.seen;
			return !c || ( c.kind !== 'deleted' && c.kind !== 'expired' );
		},
		conflictLine: function () {
			return this.batch.seen ? core.conflictLine( this.batch.seen, this.batch, Date.now() ) : '';
		}
	},
	mounted: function () {
		const self = this;
		api.batchMoves( this.batch ).then( function ( m ) {
			self.moves = m;
		}, function ( e ) {
			self.movesError = 'Couldn’t read the move log: ' + e.message;
		} );
	},
	methods: {
		url: function ( t ) { return mw.util.getUrl( t ); },
		summary: function ( r ) {
			const c = ( r.revs[ r.revs.length - 1 ].comment || '' ).replace( /,? with Rename$/, '' );
			return r.revs.length > 1 ? r.revs.length + ' edits: ' + c : c;
		},
		bytes: function ( b ) { return ( b >= 0 ? '+' : '−' ) + Math.abs( b ).toLocaleString( 'en-GB' ); },
		toggle: function ( r ) {
			const self = this;
			this.shown = Object.assign( {}, this.shown, { [ r.key ]: !this.shown[ r.key ] } );
			if ( this.shown[ r.key ] && !this.diffs[ r.key ] ) {
				api.diffHtml( r ).then( function ( d ) {
					self.diffs = Object.assign( {}, self.diffs, { [ r.key ]: d.html || '<tr><td colspan="4">No text changed.</td></tr>' } );
				}, function ( e ) {
					self.diffs = Object.assign( {}, self.diffs, { [ r.key ]: '<tr><td colspan="4">' + mw.html.escape( e.message ) + '</td></tr>' } );
				} );
			}
		},
		mark: function ( key, kind, words ) {
			this.states = Object.assign( {}, this.states, { [ key ]: { kind: kind, words: words } } );
		},
		revids: function () {
			return this.batch.revs.map( function ( r ) { return r.revid; } );
		},
		/**
		 * Check nobody has patrolled the batch meanwhile, then start. As on a
		 * run: a conflict stops the action until the reader carries on.
		 */
		act: function ( start, words ) {
			const self = this;
			const batch = this.batch;
			this.busy = true;
			this.error = '';
			api.batchState( batch ).then( function ( state ) {
				return core.runConflict( batch, state, api.me(), Date.now() );
			}, function () { return null; } ).then( function ( c ) {
				if ( c && core.conflictKey( c ) !== self.acked ) {
					self.busy = false;
					self.pending = { start: start, words: words };
					self.$emit( 'seen', batch.key, c );
					return;
				}
				self.finish( start, words );
			} );
		},
		carryOn: function () {
			const p = this.pending;
			this.acked = core.conflictKey( this.batch.seen );
			this.pending = null;
			if ( p ) { this.finish( p.start, p.words ); }
		},
		finish: function ( start, words ) {
			const self = this;
			this.busy = true;
			start().then( function ( ok ) {
				if ( ok !== false ) { self.$emit( 'done', self.batch.key, words ); }
			}, function ( e ) {
				self.error = e.message;
			} ).then( function () { self.busy = false; } );
		},
		doPatrol: function () {
			const revids = this.revids();
			const n = revids.length;
			this.act( function () { return api.patrolRevs( revids ); },
				'Patrolled ' + ( n === 1 ? 'an edit' : n + ' edits' ) + ' made with Rename by ' + this.batch.user );
		},
		/**
		 * Every step runs, and each one's outcome is marked on its row; one
		 * that fails doesn't stop the rest. The batch is patrolled and leaves
		 * the queue only if all of it went back.
		 */
		revert: function () {
			const self = this;
			const batch = this.batch;
			const why = this.why.trim();
			const summary = 'Reverted the rename by [[Special:Contributions/' + batch.user + '|' + batch.user + ']]' + ( why ? ': ' + why : '' );
			const plan = core.revertPlan( batch, this.moves );
			this.act( function () {
				self.failed = 0;
				const fail = function ( key, e ) {
					self.failed++;
					self.mark( key, 'failed', e.message );
				};
				return plan.undo.reduce( function ( p, r ) {
					return p.then( function () {
						self.mark( r.key, 'working', 'Undoing…' );
						return api.undoRun( r, summary ).then( function () { self.mark( r.key, 'done', 'Undone' ); },
							function ( e ) { fail( r.key, e ); } );
					} );
				}, Promise.resolve() ).then( function () {
					return plan.back.reduce( function ( p, m ) {
						const key = 'm' + self.moves.indexOf( m );
						return p.then( function () {
							self.mark( key, 'working', 'Moving back…' );
							return api.moveBack( m, summary ).then( function () { self.mark( key, 'done', 'Moved back' ); },
								function ( e ) { fail( key, e ); } );
						} );
					}, Promise.resolve() );
				} ).then( function () {
					// What the moved-back categories still hold, filed there by
					// infoboxes parsed after the rename.
					return Promise.all( plan.categories.map( function ( c ) {
						return api.categoryMembers( c ).catch( function () { return []; } );
					} ) );
				} ).then( function ( lists ) {
					const titles = plan.titles.slice();
					lists.forEach( function ( l ) { l.forEach( function ( t ) { if ( titles.indexOf( t ) === -1 ) { titles.push( t ); } } ); } );
					return api.refresh( titles );
				} ).then( function () {
					self.reverted = true;
					self.mode = '';
					if ( self.failed ) { return false; }
					return api.patrolRevs( self.revids() );
				} );
			}, 'Reverted the rename by ' + batch.user );
		}
	}
} );
</script>
