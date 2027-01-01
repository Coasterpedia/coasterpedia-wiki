<template>
	<div class="pt-app" :class="{ 'pt-app--dim': dim }" :aria-busy="reloading ? 'true' : 'false'">
		<div class="pt-bar">
			<div class="t-segmented" role="tablist" aria-label="Queue">
				<button
					type="button"
					role="tab"
					class="t-segmented__option"
					:aria-selected="tab === 'edits' ? 'true' : 'false'"
					@click="tab = 'edits'"
				>Edits {{ runs ? runs.length.toLocaleString( 'en-GB' ) : '' }}</button>
				<button
					type="button"
					role="tab"
					class="t-segmented__option"
					:aria-selected="tab === 'uploads' ? 'true' : 'false'"
					@click="tab = 'uploads'"
				>Uploads {{ uploads ? uploads.length.toLocaleString( 'en-GB' ) : '' }}</button>
				<button
					type="button"
					role="tab"
					class="t-segmented__option"
					:aria-selected="tab === 'work' ? 'true' : 'false'"
					@click="openWork"
				>Needs work {{ work ? workWaiting : '' }}</button>
				<button
					type="button"
					role="tab"
					class="t-segmented__option"
					:aria-selected="tab === 'deletion' ? 'true' : 'false'"
					@click="openDeletion"
				>Deletion {{ noms ? nomsWaiting : '' }}</button>
			</div>
			<div v-if="tab === 'edits'" class="t-segmented" role="group" aria-label="Order">
				<button type="button" class="t-segmented__option" :aria-pressed="order === 'newest' ? 'true' : 'false'" @click="setOrder( 'newest' )">Newest first</button>
				<button type="button" class="t-segmented__option" :aria-pressed="order === 'oldest' ? 'true' : 'false'" @click="setOrder( 'oldest' )">Oldest first</button>
			</div>
			<span class="pt-actions__spacer"></span>
			<span v-if="tab === 'edits' && expiring" class="pt-soon">{{ expiring }} expire within a week</span>
			<cdx-button weight="quiet" :disabled="reloading" @click="load">Reload</cdx-button>
		</div>

		<p class="pt-status" role="status" aria-live="polite">{{ status }}</p>

		<cdx-message v-if="error" type="error">{{ error }}</cdx-message>
		<p v-if="( tab === 'edits' || tab === 'uploads' ) && !runs && !error" class="pt-empty">Loading the queue…</p>

		<!-- ── Edits ─────────────────────────────────────────────────────── -->
		<div v-if="tab === 'edits' && runs" class="pt-edits">
			<div class="pt-queue">
				<p v-if="newEdits" class="pt-inline pt-new" role="status">
					<span>{{ newEdits === 1 ? '1 new edit' : newEdits.toLocaleString( 'en-GB' ) + ' new edits' }} since the queue loaded</span>
					<cdx-button weight="quiet" :disabled="reloading" @click="load">Show</cdx-button>
				</p>
				<p v-if="!sorted.length" class="pt-empty">Nothing waiting. Everything has been patrolled.</p>
				<ul v-else class="pt-list" aria-label="Unpatrolled edits">
					<li
						v-for="r in shown"
						:key="r.key"
						class="pt-queue__row"
						:class="{ 'pt-queue__row--on': r.key === selectedKey, 'pt-queue__row--settled': settled( r ) }"
						:aria-current="r.key === selectedKey ? 'true' : null"
					>
						<button type="button" class="pt-queue__btn" @click="select( r.key )">
							<span class="pt-queue__age">{{ age( r ) }}</span>
							<span class="pt-queue__main">
								<span class="pt-queue__title">{{ r.isBatch && r.names.length ? r.names.join( ', ' ) : r.title }}</span>
								<span v-if="r.isBatch" class="pt-queue__meta">{{ r.user }} · Rename · {{ r.runs.length === 1 ? '1 page' : r.runs.length + ' pages' }}</span>
								<span v-else class="pt-queue__meta">{{ r.user }} · {{ r.isNew ? 'new page · ' + r.size.toLocaleString( 'en-GB' ) : count( r ) + ' · ' + bytes( r.bytes ) }}</span>
								<span v-if="tag( r )" class="t-chip">{{ tag( r ) }}</span>
								<span v-else-if="soon( r )" class="pt-soon">Expires in {{ left( r ) }}</span>
							</span>
						</button>
					</li>
				</ul>
				<cdx-button v-if="sorted.length > limit" weight="quiet" class="pt-more" @click="limit += 200">
					Show {{ Math.min( 200, sorted.length - limit ) }} more
				</cdx-button>
			</div>
			<patrol-batch
				v-if="selected && selected.isBatch"
				:key="'batch ' + selected.key"
				:batch="selected"
				:rights="rights"
				@done="onRunDone"
				@skip="next"
				@seen="onSeen"
			></patrol-batch>
			<patrol-run
				v-else-if="selected"
				:key="selected.key"
				:run="selected"
				:rights="rights"
				@done="onRunDone"
				@skip="next"
				@seen="onSeen"
				@reload="load"
			></patrol-run>
		</div>

		<!-- ── Uploads ───────────────────────────────────────────────────── -->
		<patrol-uploads
			v-if="tab === 'uploads' && uploads"
			:uploads="uploads"
			:rights="rights"
			:deleted="deletedUploads"
			@done="onUploadsDone"
			@cleared="onCleared"
		></patrol-uploads>

		<!-- ── Needs work ────────────────────────────────────────────────── -->
		<template v-if="tab === 'work'">
			<cdx-message v-if="workError" type="error">{{ workError }}</cdx-message>
			<p v-if="!work && !workError" class="pt-empty">Loading the notes…</p>
			<patrol-work
				v-if="work"
				:items="work"
				:selected-key="workKey"
				:now="now"
				@select="workKey = $event"
				@done="onWorkDone"
				@replied="onWorkReplied"
			></patrol-work>
		</template>

		<!-- ── Deletion ──────────────────────────────────────────────────── -->
		<template v-if="tab === 'deletion'">
			<cdx-message v-if="nomsError" type="error">{{ nomsError }}</cdx-message>
			<p v-if="!noms && !nomsError" class="pt-empty">Loading the nominations…</p>
			<patrol-deletion
				v-if="noms"
				:items="noms"
				:selected-key="nomKey"
				:now="now"
				:rights="rights"
				@select="nomKey = $event"
				@done="onNomDone"
				@asked="onNomAsked"
			></patrol-deletion>
		</template>
	</div>
</template>

<script>
// The patrol screen: one queue of unpatrolled edits grouped into runs, one of
// uploads, one of open Needs work notes, one of pages nominated for deletion,
// and whatever's being looked at. Edits made with Gadget:Rename
// are gathered into one batch per sitting (core.groupBatches), which sits in
// the queue like a run. Reloading keeps the last list
// on screen (dimmed once it takes longer than 200ms) rather than blanking it.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const PatrolRun = require( './patrol-run.vue' );
const PatrolBatch = require( './patrol-batch.vue' );
const PatrolUploads = require( './patrol-uploads.vue' );
const PatrolWork = require( './patrol-work.vue' );
const PatrolDeletion = require( './patrol-deletion.vue' );

const ORDER_KEY = 'cp-patrol-order';
// How often the queue checks what other patrollers have done, while the tab is visible.
const POLL_MS = 60000;
// Opening Needs work or Deletion reads it again if it's older than this.
const WORK_STALE_MS = 30000;

function readOrder() {
	try {
		return localStorage.getItem( ORDER_KEY ) === 'newest' ? 'newest' : 'oldest';
	} catch ( e ) {
		return 'oldest';
	}
}

module.exports = exports = defineComponent( {
	name: 'PatrolApp',
	components: { CdxButton, CdxMessage, PatrolRun, PatrolBatch, PatrolUploads, PatrolWork, PatrolDeletion },
	data: function () {
		return {
			tab: 'edits', order: readOrder(), runs: null, uploads: null, rights: [],
			selectedKey: null, limit: 200, deletedUploads: [], reloading: false, dim: false,
			error: '', status: '', now: Date.now(),
			newEdits: 0, polledAt: 0, pollSince: '', patrols: {}, polling: false,
			work: null, workKey: null, workError: '', workAt: 0, workSeq: 0,
			noms: null, nomKey: null, nomsError: '', nomsAt: 0, nomsSeq: 0
		};
	},
	computed: {
		sorted: function () {
			return this.runs ? core.sortRuns( this.runs, this.order ) : [];
		},
		shown: function () {
			return this.sorted.slice( 0, this.limit );
		},
		selected: function () {
			const k = this.selectedKey;
			return this.sorted.filter( function ( r ) { return r.key === k; } )[ 0 ] || null;
		},
		// The tab counts what's waiting for a patroller, not every open note.
		workWaiting: function () {
			const lists = core.workLists( this.work || [] );
			return lists.check.length + lists.since.length;
		},
		nomsWaiting: function () {
			return core.nominationLists( this.noms || [], this.now ).decide.length;
		},
		expiring: function () {
			const now = this.now;
			return this.runs ? this.runs.filter( function ( r ) { return core.expiresSoon( r.firstTime, now ); } ).length : 0;
		}
	},
	mounted: function () {
		const self = this;
		this.onKey = this.key.bind( this );
		window.addEventListener( 'keydown', this.onKey );
		this.onVisible = this.poll.bind( this );
		document.addEventListener( 'visibilitychange', this.onVisible );
		this.pollTimer = setInterval( this.onVisible, POLL_MS );
		api.rights().then( function ( r ) { self.rights = r; } );
		this.load();
	},
	beforeUnmount: function () {
		window.removeEventListener( 'keydown', this.onKey );
		document.removeEventListener( 'visibilitychange', this.onVisible );
		clearInterval( this.pollTimer );
	},
	methods: {
		load: function () {
			const self = this;
			this.reloading = true;
			this.error = '';
			const timer = setTimeout( function () { self.dim = true; }, 200 );
			const since = new Date().toISOString();
			this.loadWork();
			this.loadNoms();
			Promise.all( [ api.fetchEdits(), api.fetchUploads() ] ).then( function ( res ) {
				self.now = Date.now();
				self.newEdits = 0;
				self.patrols = {};
				self.pollSince = since;
				self.polledAt = Date.now();
				const grouped = core.groupBatches( res[ 0 ] );
				self.runs = grouped.runs.concat( grouped.batches );
				self.uploads = res[ 1 ].items;
				self.deletedUploads = res[ 1 ].deleted;
				if ( !self.selected ) {
					self.selectedKey = self.sorted.length ? self.sorted[ 0 ].key : null;
				}
			}, function ( e ) {
				self.error = 'Couldn\'t load the queue: ' + e.message;
			} ).then( function () {
				clearTimeout( timer );
				self.reloading = false;
				self.dim = false;
			} );
		},
		// The notes load on their own, so neither queue waits for the other. An
		// answer overtaken by a newer request, or by something done here, is dropped.
		loadWork: function () {
			const self = this;
			const seq = ++this.workSeq;
			this.workError = '';
			return api.fetchWork().then( function ( items ) {
				if ( seq !== self.workSeq ) {
					return;
				}
				self.work = items;
				self.workAt = self.now = Date.now();
			}, function ( e ) {
				if ( seq === self.workSeq ) {
					self.workError = 'Couldn\'t load the notes: ' + e.message;
				}
			} );
		},
		openWork: function () {
			this.tab = 'work';
			if ( Date.now() - this.workAt > WORK_STALE_MS ) {
				this.loadWork();
			}
		},
		loadNoms: function () {
			const self = this;
			const seq = ++this.nomsSeq;
			this.nomsError = '';
			return api.fetchNominations().then( function ( items ) {
				if ( seq !== self.nomsSeq ) {
					return;
				}
				self.noms = items;
				self.nomsAt = self.now = Date.now();
			}, function ( e ) {
				if ( seq === self.nomsSeq ) {
					self.nomsError = 'Couldn\'t load the nominations: ' + e.message;
				}
			} );
		},
		openDeletion: function () {
			this.tab = 'deletion';
			if ( Date.now() - this.nomsAt > WORK_STALE_MS ) {
				this.loadNoms();
			}
		},
		onNomDone: function ( key, words, next ) {
			this.nomsSeq++;
			this.noms = this.noms.filter( function ( it ) { return it.key !== key; } );
			this.nomKey = next;
			this.status = words;
		},
		onNomAsked: function ( key, comment, words, next ) {
			this.nomsSeq++;
			this.now = Date.now();
			this.noms = this.noms.map( function ( it ) {
				return it.key !== key ? it : Object.assign( {}, it, { discussion: {
					comments: ( it.discussion ? it.discussion.comments : [] ).concat( comment ), last: comment, replied: false
				} } );
			} );
			this.nomKey = next;
			this.status = words;
		},
		onWorkDone: function ( key, words, next ) {
			this.workSeq++;
			this.work = this.work.filter( function ( it ) { return it.key !== key; } );
			this.workKey = next;
			this.status = words;
		},
		// A patroller has had their say, so it's the editor's turn again.
		onWorkReplied: function ( key, comment, words, next ) {
			this.workSeq++;
			this.work = this.work.map( function ( it ) {
				return it.key !== key ? it : Object.assign( {}, it, {
					note: Object.assign( {}, it.note, { reviewing: false, fixed: '', fixedby: '' } ),
					thread: it.thread.concat( comment ), elsewhere: [], base: comment.time, reply: null, edit: null
				} );
			} );
			this.workKey = next;
			this.status = words;
		},
		/**
		 * What other patrollers have done since the last look: runs they've
		 * patrolled stay in place, marked, and new edits wait behind a "Show"
		 * so the list never moves under the reader.
		 */
		poll: function () {
			const self = this;
			if ( document.hidden || this.reloading || this.polling || !this.runs || Date.now() - this.polledAt < POLL_MS - 1000 ) {
				return;
			}
			this.polling = true;
			const started = new Date().toISOString();
			const open = this.selected;
			// A batch spans pages: only its patrols are polled, not later edits.
			api.pollQueue( this.pollSince, open && !open.isBatch ? open : null ).then( function ( res ) {
				// A reload overtook it.
				if ( self.reloading ) {
					return;
				}
				self.pollSince = started;
				self.now = Date.now();
				self.patrols = Object.assign( {}, self.patrols, res.patrols );
				const unpatrolled = {};
				res.ids.forEach( function ( id ) { unpatrolled[ id ] = true; } );
				const known = {};
				const me = api.me();
				self.runs.forEach( function ( run ) {
					run.revs.forEach( function ( r ) { known[ r.revid ] = true; } );
					const isOpen = open && run.key === open.key;
					const c = core.runConflict( run, {
						unpatrolled: unpatrolled,
						patrols: self.patrols,
						missing: isOpen && res.open ? res.open.missing : false,
						later: isOpen && res.open ? res.open.later : []
					}, me, self.now );
					// The open run's own patrol, mid-flight, isn't news.
					if ( !( c && c.mine && run.key === self.selectedKey ) ) {
						run.seen = c;
					}
				} );
				self.newEdits = res.ids.filter( function ( id ) { return !known[ id ]; } ).length;
			} ).catch( function () {} ).then( function () {
				self.polling = false;
				self.polledAt = Date.now();
			} );
		},
		onSeen: function ( key, c ) {
			this.runs.forEach( function ( r ) {
				if ( r.key === key ) {
					r.seen = c;
				}
			} );
		},
		settled: function ( r ) { return core.isSettled( r.seen ); },
		tag: function ( r ) { return core.conflictTag( r.seen, r ); },
		setOrder: function ( o ) {
			this.order = o;
			try {
				localStorage.setItem( ORDER_KEY, o );
			} catch ( e ) {}
			this.selectedKey = this.sorted.length ? this.sorted[ 0 ].key : null;
		},
		select: function ( k ) {
			this.selectedKey = k;
		},
		// The next run still waiting, passing over any someone else has settled.
		step: function ( d ) {
			const list = this.sorted;
			let i = list.findIndex( function ( r ) { return r.key === this.selectedKey; }, this );
			do {
				i += d;
			} while ( list[ i ] && core.isSettled( list[ i ].seen ) );
			if ( list[ i ] ) {
				this.selectedKey = list[ i ].key;
			}
		},
		next: function () { this.step( 1 ); },
		key: function ( e ) {
			const tag = ( e.target && e.target.tagName ) || '';
			if ( this.tab !== 'edits' || /^(INPUT|TEXTAREA|SELECT)$/.test( tag ) || e.metaKey || e.ctrlKey || e.altKey ) {
				return;
			}
			if ( e.key === 'j' || e.key === 'J' ) {
				this.step( 1 );
			} else if ( e.key === 'k' || e.key === 'K' ) {
				this.step( -1 );
			} else {
				return;
			}
			e.preventDefault();
		},
		onRunDone: function ( key, words ) {
			const list = this.sorted;
			const i = list.findIndex( function ( r ) { return r.key === key; } );
			const waiting = list.slice( i + 1 ).concat( list.slice( 0, Math.max( i, 0 ) ).reverse() ).filter( function ( r ) {
				return !core.isSettled( r.seen );
			} );
			const after = waiting[ 0 ] || list[ i + 1 ] || list[ i - 1 ] || null;
			this.runs = this.runs.filter( function ( r ) { return r.key !== key; } );
			this.selectedKey = after ? after.key : null;
			this.status = words;
		},
		onCleared: function ( rcids, words ) {
			this.deletedUploads = this.deletedUploads.filter( function ( id ) { return rcids.indexOf( id ) === -1; } );
			this.status = words;
		},
		onUploadsDone: function ( keys, words ) {
			this.uploads = this.uploads.filter( function ( u ) { return keys.indexOf( u.key ) === -1; } );
			this.status = words;
		},
		age: function ( r ) { return core.ageLabel( r.firstTime, this.now ); },
		soon: function ( r ) { return core.expiresSoon( r.firstTime, this.now ); },
		left: function ( r ) {
			const n = core.daysLeft( r.firstTime, this.now );
			return n === 0 ? 'under a day' : n === 1 ? '1 day' : n + ' days';
		},
		count: function ( r ) { return r.revs.length === 1 ? '1 edit' : r.revs.length + ' edits'; },
		bytes: function ( b ) { return ( b >= 0 ? '+' : '−' ) + Math.abs( b ).toLocaleString( 'en-GB' ); }
	}
} );
</script>
