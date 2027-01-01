<template>
	<div class="pt-uploads">
		<div class="pt-row">
			<div class="t-segmented" role="tablist" aria-label="Lane">
				<button
					type="button"
					role="tab"
					class="t-segmented__option"
					:aria-selected="lane === 'fetched' ? 'true' : 'false'"
					@click="setLane( 'fetched' )"
				>Fetched {{ counts.fetched }}</button>
				<button
					type="button"
					role="tab"
					class="t-segmented__option"
					:aria-selected="lane === 'own' ? 'true' : 'false'"
					@click="setLane( 'own' )"
				>Uploaded {{ counts.own }}</button>
			</div>
			<span class="pt-actions__spacer"></span>
			<template v-if="deleted.length">
				<span class="pt-hint">{{ deleted.length }} deleted {{ deleted.length === 1 ? 'file' : 'files' }} hidden</span>
				<cdx-button weight="quiet" :disabled="clearing" @click="clearDeleted">
					{{ clearing ? 'Marking ' + cleared + ' of ' + deleted.length + '…' : 'Mark them patrolled' }}
				</cdx-button>
			</template>
			<span v-if="lane === 'own' && items.length" class="pt-hint">{{ index + 1 }} of {{ items.length }}</span>
		</div>

		<cdx-message v-if="error && ( lane !== 'fetched' || single )" type="error">{{ error }}</cdx-message>
		<p v-if="!items.length" class="pt-empty">Nothing waiting in this lane.</p>

		<!-- Fetched: a screenful at a time. -->
		<template v-else-if="lane === 'fetched' && !single">
			<p class="pt-intro">
				Fetched from Commons or Flickr, so a licence came with it, though copyrighted photos do slip onto
				Commons. Check it's the right ride, sharp, large enough and free of watermarks. Hold anything that
				needs a closer look.
			</p>
			<ul class="pt-grid" aria-label="Fetched uploads">
				<li
					v-for="( it, i ) in visible"
					:key="it.key"
					class="pt-tile"
					:class="{ 'pt-tile--focus': i === focus }"
				>
					<button type="button" class="pt-tile__img" :aria-label="'Open ' + it.title" @click="open( it )">
						<img v-if="det( it )" :src="det( it ).thumb" alt="" loading="lazy">
					</button>
					<span class="pt-tile__body">
						<span class="pt-tile__t">
							<a v-if="det( it ) && det( it ).attraction" :href="url( det( it ).attraction )" target="_blank" rel="noopener">{{ det( it ).attraction }}</a>
							<span v-else class="pt-hint">{{ det( it ) ? 'No subject recorded' : '…' }}</span>
						</span>
						<span class="pt-tile__m">{{ det( it ) && det( it ).park ? plain( det( it ).park ) : '' }}</span>
						<span class="pt-tile__m"><span class="t-chip">{{ it.source }}</span> {{ it.user }}</span>
						<span v-if="det( it )" class="pt-tile__m">
							{{ det( it ).width }} × {{ det( it ).height }}
							<strong v-if="low( it )" class="pt-low">Low resolution</strong>
						</span>
						<span class="pt-row pt-row--tight">
							<span v-if="held[ it.key ]" class="pt-held">Held</span>
							<button type="button" class="pt-linkbtn" @click="toggleHold( it )">{{ held[ it.key ] ? 'Release' : 'Hold' }}</button>
						</span>
					</span>
				</li>
			</ul>
			<cdx-message v-if="error" type="error">{{ error }}</cdx-message>
			<div class="pt-actions">
				<cdx-button action="progressive" weight="primary" :disabled="busy || !toPatrol.length" @click="patrolScreen">
					{{ busy ? 'Working…' : 'Patrol the ' + toPatrol.length + ' not held' }} <kbd>P</kbd>
				</cdx-button>
				<span class="pt-hint pt-keys"><kbd>←</kbd> <kbd>→</kbd> move · <kbd>H</kbd> hold · <kbd>Enter</kbd> open</span>
				<span class="pt-actions__spacer"></span>
				<span v-if="pages > 1" class="pt-hint">Screen {{ page + 1 }} of {{ pages }}</span>
			</div>
			<p class="pt-hint">Held photos stay in the queue. Open one to correct its subject, search for it elsewhere, or delete it.</p>
		</template>

		<!-- One at a time: every uploaded file, and any fetched one opened from the grid. -->
		<patrol-file
			v-else-if="current"
			:key="current.key"
			:item="current"
			:queue="uploads"
			:rights="rights"
			:back="lane === 'fetched'"
			@done="onDone"
			@skip="skip"
			@back="single = null"
		></patrol-file>
	</div>
</template>

<script>
// The two upload lanes. What decides the lane is how the file arrived: a file
// the server fetched came with its licence, so it only needs a look for
// relevance and quality, a screenful at a time. Everything uploaded from a
// device is seen one at a time, whatever it claims: own work or found
// elsewhere. The lane names the transport, never the claim.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const PatrolFile = require( './patrol-file.vue' );

const SCREEN = 24;

module.exports = exports = defineComponent( {
	name: 'PatrolUploads',
	components: { CdxButton, CdxMessage, PatrolFile },
	props: {
		uploads: { type: Array, required: true },
		// rcids of upload log entries hidden because the file has since been deleted.
		deleted: { type: Array, default: function () { return []; } },
		rights: { type: Array, default: function () { return []; } }
	},
	emits: [ 'done', 'cleared' ],
	data: function () {
		return { lane: 'fetched', details: {}, focus: 0, page: 0, held: {}, single: null, index: 0, busy: false, error: '', clearing: false, cleared: 0 };
	},
	computed: {
		counts: function () {
			const c = { fetched: 0, own: 0 };
			this.uploads.forEach( function ( u ) { c[ u.lane ]++; } );
			return c;
		},
		items: function () {
			const lane = this.lane;
			return this.uploads.filter( function ( u ) { return u.lane === lane; } );
		},
		pages: function () { return Math.ceil( this.items.length / SCREEN ); },
		visible: function () { return this.items.slice( this.page * SCREEN, ( this.page + 1 ) * SCREEN ); },
		toPatrol: function () {
			const held = this.held;
			return this.visible.filter( function ( it ) { return !held[ it.key ]; } );
		},
		current: function () {
			if ( this.single ) {
				return this.single;
			}
			return this.lane === 'own' ? this.items[ Math.min( this.index, this.items.length - 1 ) ] : null;
		}
	},
	watch: {
		visible: {
			handler: function () { this.loadDetails(); },
			immediate: true
		},
		pages: function ( n ) {
			if ( this.page >= n ) {
				this.page = Math.max( 0, n - 1 );
			}
		}
	},
	mounted: function () {
		this.onKey = this.key.bind( this );
		window.addEventListener( 'keydown', this.onKey );
	},
	beforeUnmount: function () {
		window.removeEventListener( 'keydown', this.onKey );
	},
	methods: {
		url: function ( t ) { return mw.util.getUrl( t ); },
		plain: api.linkTarget,
		det: function ( it ) { return this.details[ it.title ] || null; },
		low: function ( it ) {
			const d = this.det( it );
			return d && core.isLowRes( d.width, d.height );
		},
		setLane: function ( l ) {
			this.lane = l;
			this.single = null;
			this.focus = 0;
			this.index = 0;
		},
		loadDetails: function () {
			const self = this;
			const want = this.visible.map( function ( it ) { return it.title; } ).filter( function ( t ) { return !self.details[ t ]; } );
			if ( !want.length ) {
				return;
			}
			api.fileDetails( want, 320 ).then( function ( m ) {
				self.details = Object.assign( {}, self.details, m );
			} );
		},
		open: function ( it ) {
			this.single = it;
		},
		toggleHold: function ( it ) {
			const h = Object.assign( {}, this.held );
			if ( h[ it.key ] ) {
				delete h[ it.key ];
			} else {
				h[ it.key ] = true;
			}
			this.held = h;
		},
		key: function ( e ) {
			const tag = ( e.target && e.target.tagName ) || '';
			if ( this.lane !== 'fetched' || this.single || /^(INPUT|TEXTAREA|SELECT)$/.test( tag ) ||
				e.metaKey || e.ctrlKey || e.altKey || this.busy || !this.visible.length ) {
				return;
			}
			const n = this.visible.length;
			switch ( e.key ) {
				case 'ArrowRight': this.focus = ( this.focus + 1 ) % n; break;
				case 'ArrowLeft': this.focus = ( this.focus - 1 + n ) % n; break;
				case 'h': case 'H': this.toggleHold( this.visible[ this.focus ] ); break;
				case 'Enter': this.open( this.visible[ this.focus ] ); break;
				case 'p': case 'P': this.patrolScreen(); break;
				default: return;
			}
			e.preventDefault();
		},
		patrolScreen: function () {
			const self = this;
			const items = this.toPatrol;
			if ( !items.length ) {
				return;
			}
			this.busy = true;
			this.error = '';
			const done = [];
			items.reduce( function ( p, it ) {
				return p.then( function () {
					return api.patrolRcid( it.rcid ).then( function () { done.push( it.key ); } );
				} );
			}, Promise.resolve() ).catch( function ( e ) {
				self.error = 'Stopped after ' + done.length + ': ' + e.message;
			} ).then( function () {
				self.busy = false;
				self.focus = 0;
				if ( done.length ) {
					self.$emit( 'done', done, 'Patrolled ' + done.length + ( done.length === 1 ? ' upload' : ' uploads' ) );
				}
			} );
		},
		// A deleted file's upload stays unpatrolled in Recent changes; patrol it
		// by rcid so it stops counting. Stops at the first refusal and says why.
		clearDeleted: function () {
			const self = this;
			const ids = this.deleted.slice();
			const done = [];
			this.clearing = true;
			this.cleared = 0;
			this.error = '';
			ids.reduce( function ( p, id ) {
				return p.then( function () {
					return api.patrolRcid( id ).then( function () {
						done.push( id );
						self.cleared = done.length;
					} );
				} );
			}, Promise.resolve() ).catch( function ( e ) {
				self.error = 'Stopped after ' + done.length + ' of ' + ids.length + ': ' + e.message;
			} ).then( function () {
				self.clearing = false;
				if ( done.length ) {
					self.$emit( 'cleared', done, 'Marked ' + done.length + ' deleted ' + ( done.length === 1 ? 'file' : 'files' ) + ' as patrolled' );
				}
			} );
		},
		onDone: function ( keys, words ) {
			this.single = null;
			this.$emit( 'done', keys, words );
		},
		skip: function () {
			if ( this.single ) {
				this.single = null;
				return;
			}
			this.index = ( this.index + 1 ) % Math.max( 1, this.items.length );
		}
	}
} );
</script>
