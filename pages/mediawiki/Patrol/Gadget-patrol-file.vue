<template>
	<section class="pt-file" :aria-busy="loading ? 'true' : 'false'">
		<div class="pt-file__main">
			<div class="pt-file__image">
				<a v-if="d" :href="d.url" target="_blank" rel="noopener">
					<img :src="d.thumb" :alt="item.title" loading="lazy">
				</a>
				<span v-else class="pt-hint">Loading…</span>
			</div>
			<div class="pt-file__caption">
				<h2 class="pt-file__title"><a :href="url( item.title )" target="_blank" rel="noopener">{{ item.title }}</a></h2>
				<p class="pt-hint pt-file__meta">
					<template v-if="subjects.length">Tagged <template v-for="( a, i ) in subjects" :key="a"><template v-if="i">, </template><a :href="url( a )" target="_blank" rel="noopener">{{ a }}</a></template></template>
					<template v-if="d && d.park"> at <a :href="url( d.park )" target="_blank" rel="noopener">{{ d.park }}</a></template>
					<template v-if="d && !subjects.length && !d.park">No subject recorded</template>
					· uploaded by <a :href="url( 'Special:Contributions/' + item.user )" target="_blank" rel="noopener">{{ item.user }}</a>
				</p>
				<p v-if="doc.caption" class="pt-file__description">{{ doc.caption }}</p>
			</div>
		</div>

		<div class="pt-file__evidence">
			<div class="pt-group">
				<h3 class="pt-group__h">Where it's from</h3>
				<dl class="pt-facts">
					<dt>Claimed as</dt><dd>{{ d ? CLAIMS[ claim ] : '…' }}</dd>
					<template v-if="d && ( claim !== 'own' || doc.sourceUrl )">
						<dt>Source</dt>
						<dd>
							<template v-if="sourceName">{{ sourceName }}</template>
							<template v-if="sourceName && doc.sourceUrl"> · </template>
							<a v-if="doc.sourceUrl" :href="doc.sourceUrl" :title="doc.sourceUrl" target="_blank" rel="noopener noreferrer">{{ host( doc.sourceUrl ) || doc.sourceUrl }} ↗</a>
							<template v-if="!sourceName && !doc.sourceUrl">None given</template>
						</dd>
					</template>
					<template v-if="d && ( claim !== 'own' || doc.author )">
						<dt>Author</dt><dd>{{ doc.author || 'None given' }}</dd>
					</template>
					<dt>Licence</dt><dd>{{ d ? ( doc.licence || 'None given' ) : '…' }}</dd>
					<template v-if="d && claim !== 'own'">
						<dt>Arrived</dt><dd>{{ item.lane === 'fetched' ? 'Fetched from the source by the wiki' : 'Uploaded from their device, not fetched' }}</dd>
					</template>
				</dl>
			</div>

			<div v-if="flags.length" class="pt-warn">
				<strong>{{ flags.length === 1 ? '1 thing to check' : flags.length + ' things to check' }}</strong>
				<ul class="pt-warn__list">
					<li v-for="f in flags" :key="f">{{ f }}</li>
				</ul>
				<span v-if="claim === 'own'" class="pt-warn__aside">These are signals, not proof. A phone photo or a crop can look like this too.</span>
				<span v-else-if="claim === 'found' && doc.sourceUrl" class="pt-warn__aside">Open the source and check it's the same photo, under the licence given here.</span>
			</div>

			<div class="pt-group">
				<h3 class="pt-group__h">This photo</h3>
				<dl class="pt-facts">
					<dt>Camera</dt><dd>{{ d ? ( d.camera || 'None recorded' ) : '…' }}</dd>
					<dt>Taken</dt><dd>{{ takenLine }}</dd>
					<dt>Size</dt><dd>{{ d ? d.width + ' × ' + d.height + ' · ' + kb( d.size ) : '…' }}</dd>
					<dt>Location</dt><dd>{{ d ? ( d.gps ? 'Recorded' : 'None recorded' ) : '…' }}</dd>
				</dl>
			</div>

			<div class="pt-group">
				<h3 class="pt-group__h">The uploader</h3>
				<dl class="pt-facts">
					<dt>Account</dt><dd>{{ accountLine }}</dd>
					<dt>Uploads</dt><dd>{{ files ? files.length + ( files.length >= 50 ? '+' : '' ) + ' in all · ' + recent.length + ' this week' : '…' }}</dd>
					<dt>Cameras</dt><dd>{{ camerasLine }}</dd>
				</dl>
				<patrol-greet :user="item.user" :revid="item.revid" :editor="editor"></patrol-greet>
			</div>

			<div class="pt-group">
				<h3 class="pt-group__h">Look for it elsewhere</h3>
				<div class="pt-row">
					<a class="cdx-button cdx-button--fake-button cdx-button--fake-button--enabled" :href="lens" target="_blank" rel="noopener noreferrer">Google Lens</a>
					<a class="cdx-button cdx-button--fake-button cdx-button--fake-button--enabled" :href="tineye" target="_blank" rel="noopener noreferrer">TinEye</a>
					<a class="cdx-button cdx-button--fake-button cdx-button--fake-button--enabled" :href="bing" target="_blank" rel="noopener noreferrer">Bing</a>
				</div>
				<p class="pt-hint">Each opens in a new tab with this image's address.</p>
			</div>
		</div>

		<div v-if="recent.length > 1" class="pt-batch">
			<div class="pt-row">
				<h3 class="pt-group__h">{{ item.user }}'s uploads this week</h3>
				<span v-if="usual" class="pt-hint">{{ matchingQueue.length }} waiting that match: {{ usual.camera }}, {{ usual.size.replace( '×', ' × ' ) }}</span>
				<span class="pt-actions__spacer"></span>
				<cdx-button v-if="matchingQueue.length > 1" action="progressive" :disabled="busy" @click="patrolMatching">
					Patrol the {{ matchingQueue.length }} that match <kbd>M</kbd>
				</cdx-button>
			</div>
			<ul class="pt-batch__grid">
				<li v-for="f in recent" :key="f.title" class="pt-tile" :class="{ 'pt-tile--focus': f.title === item.title }">
					<span class="pt-tile__img pt-tile__img--small"><img :src="f.thumb" alt="" loading="lazy"></span>
					<span class="pt-tile__body">
						<span class="pt-tile__m">{{ f.width }} × {{ f.height }}</span>
						<span :class="matches( f ) ? 'pt-match' : 'pt-differ'">{{ matches( f ) ? 'Matches' : 'Different' }}</span>
					</span>
				</li>
			</ul>
		</div>

		<div v-if="deleting" class="pt-panel">
			<fieldset class="pt-fieldset">
				<legend class="pt-legend">Why {{ canDelete ? 'delete' : 'propose deleting' }} it?</legend>
				<div class="pt-pills">
					<button
						v-for="r in REASONS"
						:key="r.key"
						type="button"
						class="pt-pill"
						:aria-pressed="reason === r.key ? 'true' : 'false'"
						@click="reason = r.key"
					>{{ r.label }}</button>
				</div>
			</fieldset>
			<cdx-field v-if="reason === 'other'" class="pt-field">
				<template #label>Reason</template>
				<template #help-text>Goes in the {{ canDelete ? 'deletion log' : 'deletion request' }} and the message, after “I've removed your upload {{ item.title }}:”.</template>
				<cdx-text-input v-model="why" placeholder="it shows the queue, not the ride"></cdx-text-input>
			</cdx-field>
			<patrol-composer
				v-if="editor"
				v-model:send="msgSend"
				v-model:text="msgText"
				:user="item.user"
				:page="item.title"
				kind="file"
				:reasons="reason ? [ reason ] : []"
				:why="reason === 'other' ? why : ''"
				:history="editor.history"
			></patrol-composer>
		</div>

		<cdx-message v-if="error" type="error">{{ error }}</cdx-message>

		<div class="pt-actions">
			<template v-if="!deleting">
				<cdx-button action="progressive" weight="primary" :disabled="busy" @click="patrolOne">Patrol this one <kbd>P</kbd></cdx-button>
				<cdx-button :disabled="busy" @click="deleting = true">{{ canDelete ? 'Delete…' : 'Propose deletion…' }} <kbd>D</kbd></cdx-button>
				<a class="cdx-button cdx-button--fake-button cdx-button--fake-button--enabled" :href="url( item.title )" target="_blank" rel="noopener">Correct the subject <kbd>E</kbd></a>
				<span class="pt-actions__spacer"></span>
				<cdx-button v-if="back" weight="quiet" @click="$emit( 'back' )">Back to the grid</cdx-button>
				<cdx-button weight="quiet" :disabled="busy" @click="$emit( 'skip' )">Skip <kbd>J</kbd></cdx-button>
			</template>
			<template v-else>
				<cdx-button action="destructive" weight="primary" :disabled="busy || !reason || ( reason === 'other' && !why.trim() )" @click="remove">{{ busy ? 'Working…' : ( canDelete ? 'Delete' : 'Propose deletion' ) }}</cdx-button>
				<cdx-button :disabled="busy" @click="deleting = false">Cancel <kbd>Esc</kbd></cdx-button>
			</template>
		</div>
	</section>
</template>

<script>
// One upload, with what a patroller looks at: where the file page says it's
// from, then the evidence for that claim. An own photo is judged on camera
// data, size and the uploader's other photos; a credited one on its link,
// author and licence. Every flag is a signal to look closer, never a verdict.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage, CdxField, CdxTextInput } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const PatrolComposer = require( './patrol-composer.vue' );
const PatrolGreet = require( './patrol-greet.vue' );

const WEEK = 7 * 86400000;

module.exports = exports = defineComponent( {
	name: 'PatrolFile',
	components: { CdxButton, CdxMessage, CdxField, CdxTextInput, PatrolComposer, PatrolGreet },
	props: {
		item: { type: Object, required: true },
		details: { type: Object, default: null },
		queue: { type: Array, default: function () { return []; } },
		rights: { type: Array, default: function () { return []; } },
		back: { type: Boolean, default: false }
	},
	emits: [ 'done', 'skip', 'back' ],
	data: function () {
		return {
			// "Other" goes last and asks for the patroller's own words.
			REASONS: core.VOCAB.deleteFile.concat( core.VOCAB.reasons.filter( function ( r ) { return r.key === 'other'; } ) ),
			CLAIMS: { own: 'The uploader\'s own photo', found: 'Found elsewhere', unknown: 'Not known' },
			own: null, files: null, editor: null, dates: null, loading: true,
			deleting: false, reason: '', why: '', msgSend: true, msgText: '',
			busy: false, error: ''
		};
	},
	computed: {
		d: function () { return this.details || this.own; },
		// What the file page says; empty until details arrive.
		doc: function () {
			return ( this.d && this.d.doc ) || core.fileDoc( '' );
		},
		claim: function () { return this.doc.claim; },
		// The file page's own words, else the wizard's tag; the link alone
		// when the page only says "Other / not listed".
		sourceName: function () {
			return this.doc.source || ( this.doc.sourceUrl ? '' : this.item.source );
		},
		subjects: function () {
			return this.d ? ( this.doc.attractions.length ? this.doc.attractions : ( this.d.attraction ? [ this.d.attraction ] : [] ) ) : [];
		},
		canDelete: function () { return this.rights.indexOf( 'delete' ) !== -1; },
		recent: function () {
			const now = Date.now();
			return ( this.files || [] ).filter( function ( f ) { return now - Date.parse( f.timestamp ) < WEEK; } );
		},
		usual: function () {
			return this.files ? core.usualCamera( this.files ) : null;
		},
		matchingQueue: function () {
			const self = this;
			const byTitle = {};
			( this.files || [] ).forEach( function ( f ) { byTitle[ f.title ] = f; } );
			return this.queue.filter( function ( q ) {
				return q.user === self.item.user && byTitle[ q.title ] && core.matchesCamera( byTitle[ q.title ], self.usual );
			} );
		},
		flags: function () {
			const d = this.d;
			const out = [];
			if ( !d ) {
				return out;
			}
			// Camera evidence tests an own-work claim. A scan or a download
			// has none, and that says nothing about a credited source.
			const own = this.claim === 'own';
			if ( this.claim === 'unknown' ) {
				out.push( 'The uploader didn\'t know where it\'s from or its licence' );
			} else if ( !own ) {
				if ( !this.doc.sourceUrl ) {
					out.push( 'No link to where it was found' );
				}
				if ( !this.doc.author ) {
					out.push( 'No author credited' );
				}
				if ( !this.doc.licence ) {
					out.push( 'No licence given' );
				}
			}
			if ( own && !d.camera ) {
				out.push( 'No camera data at all' );
			}
			if ( d.width && core.isLowRes( d.width, d.height ) ) {
				out.push( 'Low resolution: ' + d.width + ' × ' + d.height );
			}
			if ( own && this.usual && !core.matchesCamera( d, this.usual ) ) {
				out.push( 'Doesn\'t match their other photos (' + this.usual.camera + ', ' + this.usual.size.replace( '×', ' × ' ) + ')' );
			}
			if ( this.files && this.files.length === 1 ) {
				out.push( 'The account\'s first upload' );
			}
			const year = d.taken ? parseInt( d.taken.slice( 0, 4 ), 10 ) : null;
			const dates = this.dates;
			if ( year && dates && dates.opened && year < parseInt( dates.opened.slice( 0, 4 ), 10 ) ) {
				out.push( 'Taken in ' + year + ', before the ride opened in ' + dates.opened.slice( 0, 4 ) );
			}
			if ( year && dates && dates.closed && year > parseInt( dates.closed.slice( 0, 4 ), 10 ) ) {
				out.push( 'Taken in ' + year + ', after the ride closed in ' + dates.closed.slice( 0, 4 ) );
			}
			return out;
		},
		takenLine: function () {
			if ( !this.d ) {
				return '…';
			}
			const opened = this.dates && this.dates.opened ? ' (the ride opened in ' + this.dates.opened.slice( 0, 4 ) + ')' : '';
			if ( this.d.taken ) {
				return this.d.taken.slice( 0, 10 ) + opened;
			}
			return ( this.doc.date ? this.doc.date + ' (from the file page)' : 'Unknown' ) + opened;
		},
		accountLine: function () {
			const e = this.editor;
			if ( !e ) {
				return '…';
			}
			if ( !e.registration ) {
				return ( e.editcount || 0 ) + ' edits';
			}
			const days = Math.floor( ( Date.now() - Date.parse( e.registration ) ) / 86400000 );
			const age = days < 60 ? days + ' days old' : days < 730 ? Math.floor( days / 30 ) + ' months old' : Math.floor( days / 365 ) + ' years old';
			return age + ' · ' + ( e.editcount || 0 ).toLocaleString( 'en-GB' ) + ' edits';
		},
		camerasLine: function () {
			if ( !this.files ) {
				return '…';
			}
			return core.cameraCounts( this.files ).slice( 0, 3 ).map( function ( c ) {
				return ( c.camera || 'none recorded' ) + ' on ' + c.count;
			} ).join( ' · ' ) || 'None';
		},
		imageUrl: function () { return this.d && this.d.url ? this.d.url : ''; },
		lens: function () { return 'https://lens.google.com/uploadbyurl?url=' + encodeURIComponent( this.imageUrl ); },
		tineye: function () { return 'https://tineye.com/search?url=' + encodeURIComponent( this.imageUrl ); },
		bing: function () { return 'https://www.bing.com/images/search?view=detailv2&iss=sbi&q=imgurl:' + encodeURIComponent( this.imageUrl ); }
	},
	watch: {
		d: function ( v ) {
			const self = this;
			if ( v && v.attraction && !this.dates ) {
				api.rideDates( v.attraction ).then( function ( r ) { self.dates = r; } );
			}
		}
	},
	mounted: function () {
		const self = this;
		const item = this.item;
		this.onKey = this.key.bind( this );
		window.addEventListener( 'keydown', this.onKey );
		const jobs = [
			api.userFiles( item.user ).then( function ( f ) { self.files = f; } ),
			api.editorInfo( item.user ).then( function ( e ) { self.editor = e; } )
		];
		if ( !this.details ) {
			jobs.push( api.fileDetails( [ item.title ], 800 ).then( function ( m ) { self.own = m[ item.title ] || null; } ) );
		} else if ( this.details.attraction ) {
			api.rideDates( this.details.attraction ).then( function ( r ) { self.dates = r; } );
		}
		Promise.all( jobs ).catch( function ( e ) {
			self.error = e.message;
		} ).then( function () { self.loading = false; } );
	},
	beforeUnmount: function () {
		window.removeEventListener( 'keydown', this.onKey );
	},
	methods: {
		url: function ( t ) { return mw.util.getUrl( t ); },
		host: core.hostOf,
		kb: function ( n ) {
			return n > 1048576 ? ( n / 1048576 ).toFixed( 1 ) + ' MB' : Math.round( n / 1024 ) + ' KB';
		},
		matches: function ( f ) { return core.matchesCamera( f, this.usual ); },
		key: function ( e ) {
			const tag = ( e.target && e.target.tagName ) || '';
			if ( /^(INPUT|TEXTAREA|SELECT)$/.test( tag ) || e.metaKey || e.ctrlKey || e.altKey || this.busy ) {
				return;
			}
			const k = e.key.toLowerCase();
			if ( k === 'escape' && this.deleting ) {
				this.deleting = false;
			} else if ( this.deleting ) {
				return;
			} else if ( k === 'p' ) {
				this.patrolOne();
			} else if ( k === 'm' && this.matchingQueue.length > 1 ) {
				this.patrolMatching();
			} else if ( k === 'd' ) {
				this.deleting = true;
			} else if ( k === 'e' ) {
				window.open( this.url( this.item.title ), '_blank', 'noopener' );
			} else {
				return;
			}
			e.preventDefault();
		},
		run: function ( p, keys, words ) {
			const self = this;
			this.busy = true;
			this.error = '';
			p.then( function () {
				self.$emit( 'done', keys, words );
			}, function ( e ) {
				self.error = e.message;
			} ).then( function () { self.busy = false; } );
		},
		patrolOne: function () {
			this.run( api.patrolRcid( this.item.rcid ), [ this.item.key ], 'Patrolled ' + this.item.title );
		},
		patrolMatching: function () {
			const items = this.matchingQueue;
			this.run( items.reduce( function ( p, q ) {
				return p.then( function () { return api.patrolRcid( q.rcid ); } );
			}, Promise.resolve() ), items.map( function ( q ) { return q.key; } ),
			'Patrolled ' + items.length + ' uploads by ' + this.item.user );
		},
		remove: function () {
			const self = this;
			const item = this.item;
			const label = core.labelOf( this.REASONS, this.reason );
			const why = this.reason === 'other' ? this.why.trim() : label;
			const p = this.canDelete ?
				api.deletePage( item.title, why ) :
				api.proposeDeletion( item.title, why ).then( function () { return api.patrolRcid( item.rcid ); } );
			this.run( p.then( function () {
				if ( !self.msgSend || !self.msgText.trim() ) {
					return null;
				}
				return api.sendMessage( item.user, { text: self.msgText, labels: [ label ], page: item.title, heading: 'Your upload ' + item.title.replace( /^File:/, '' ) } );
			} ), [ item.key ], ( this.canDelete ? 'Deleted ' : 'Proposed deleting ' ) + item.title );
		}
	}
} );
</script>
