<template>
	<div class="pt-composer">
		<cdx-checkbox v-if="!silent && optional" :model-value="send" @update:model-value="$emit( 'update:send', $event )">
			Leave {{ user }} a message
		</cdx-checkbox>
		<p v-if="silent" class="pt-hint">No message is sent for this reason.</p>

		<template v-if="send && !silent">
			<!-- Earlier messages first: what to do about a repeat is the patroller's
			     call, so the history is shown and nothing is decided for them. -->
			<p v-if="!history.length" class="pt-hint">Earlier messages to {{ user }}: none in the last 12 months.</p>
			<div v-else class="pt-history">
				<p class="pt-history__head">
					Earlier messages to {{ user }}
					<a :href="talkUrl" target="_blank" rel="noopener">Talk page</a>
				</p>
				<ul class="pt-history__list">
					<li v-for="( h, i ) in shownHistory" :key="i">
						<span class="pt-history__when">{{ ago( h.timestamp ) }}</span>
						<span class="pt-history__what">
							<span v-if="h.same" class="pt-same">Same reason</span>
							<span v-for="r in h.reasons" :key="r" class="t-chip">{{ r }}</span>
							<span v-if="!h.tool" class="t-chip">Written by hand</span>
							<span v-if="h.page">{{ h.page }}</span>
							<span v-if="h.summary" class="pt-history__summary">{{ h.summary }}</span>
							<span class="pt-history__by">{{ h.user }}</span>
						</span>
					</li>
				</ul>
			</div>

			<p v-if="joins" class="pt-hint">Adds to the message you sent {{ user }} earlier in this session, “{{ joins }}”, so it skips the greeting{{ also === 'same' ? ' and says it\'s for the same reason' : '' }}.</p>

			<cdx-text-area
				:model-value="text"
				:rows="5"
				:aria-label="'Message to ' + user"
				@update:model-value="onType"
			></cdx-text-area>
			<div class="pt-composer__foot">
				<span class="pt-hint">{{ drafting ? 'Writing a draft…' : 'A starting draft from Template:Patrol message. Change anything before it sends.' }}</span>
				<cdx-button v-if="edited" weight="quiet" @click="redraft">Back to the standard wording</cdx-button>
			</div>
		</template>
	</div>
</template>

<script>
// The message half of every outcome that tells an editor something. It never
// decides whether a repeat deserves a different message: it shows what was
// said before, highlights the ones sharing a reason, and leaves the words to
// the patroller.
const { defineComponent } = require( 'vue' );
const { CdxCheckbox, CdxTextArea, CdxButton } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );

module.exports = exports = defineComponent( {
	name: 'PatrolComposer',
	components: { CdxCheckbox, CdxTextArea, CdxButton },
	props: {
		user: { type: String, required: true },
		page: { type: String, default: '' },
		kind: { type: String, default: 'needs-work' },
		reasons: { type: Array, default: function () { return []; } },
		// The patroller's own reason, for "Other": it stands in for the reason's phrase.
		why: { type: String, default: '' },
		note: { type: String, default: '' },
		target: { type: String, default: '' },
		revision: { type: Number, default: 0 },
		history: { type: Array, default: function () { return []; } },
		silent: { type: Boolean, default: false },
		// False where the outcome around it already means "send a message"
		// ("Tell X what changed"): a second checkbox there has nothing to decide.
		optional: { type: Boolean, default: true },
		send: { type: Boolean, default: true },
		text: { type: String, default: '' }
	},
	emits: [ 'update:send', 'update:text' ],
	data: function () {
		return { edited: false, drafting: false, seq: 0 };
	},
	computed: {
		labels: function () {
			return this.reasons.map( core.reasonLabel );
		},
		shownHistory: function () {
			const labels = this.labels;
			return this.history.slice( 0, 5 ).map( function ( h ) {
				return Object.assign( {}, h, { same: core.sameReason( h, labels ) } );
			} );
		},
		talkUrl: function () {
			return mw.util.getUrl( 'User talk:' + this.user );
		},
		joins: function () {
			return api.joinsEarlier( this.user );
		},
		// A follow-up in the same section skips the greeting said above it.
		also: function () {
			return api.followUp( this.user, this.labels );
		},
		draftKey: function () {
			return [ this.kind, this.reasons.join( ',' ), this.why, this.note, this.target, this.revision, this.page, this.also ].join( '\u0001' );
		}
	},
	watch: {
		draftKey: {
			// Debounced: the note is typed into, and each draft is a request.
			handler: function () {
				const self = this;
				clearTimeout( this.timer );
				if ( this.edited ) {
					return;
				}
				this.timer = setTimeout( function () { self.redraft(); }, this.text ? 400 : 0 );
			},
			immediate: true
		}
	},
	beforeUnmount: function () {
		clearTimeout( this.timer );
	},
	methods: {
		onType: function ( v ) {
			this.edited = true;
			this.$emit( 'update:text', v );
		},
		redraft: function () {
			const seq = ++this.seq;
			const self = this;
			this.drafting = true;
			// The template words one reason. A named one says more than "Other",
			// so it leads when both are picked; "Other" alone uses the patroller's words.
			const reason = this.reasons.filter( function ( r ) { return r !== 'other'; } )[ 0 ] || 'other';
			api.draftMessage( {
				kind: this.kind,
				reason: reason,
				why: reason === 'other' ? this.why : '',
				reasonLabel: core.reasonLabel( reason ),
				user: this.user,
				page: this.page,
				note: this.note,
				target: this.target,
				revision: this.revision,
				also: this.also
			} ).then( function ( draft ) {
				// A newer draft request has overtaken this one: drop it.
				if ( seq !== self.seq ) {
					return;
				}
				self.edited = false;
				self.drafting = false;
				self.$emit( 'update:text', draft );
			} );
		},
		ago: function ( ts ) {
			return core.ageLabel( ts, Date.now() ).replace( /^(\d+) days?$/, '$& ago' ).replace( /^1 day ago$/, 'Yesterday' );
		}
	}
} );
</script>
