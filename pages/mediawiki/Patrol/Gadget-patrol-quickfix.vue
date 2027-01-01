<template>
	<div class="pt-panel pt-quickfix">
		<p v-if="!page" class="pt-hint">{{ error || 'Reading the page…' }}</p>
		<p v-else-if="!fields.length" class="pt-hint">
			No infobox to edit here.
			<a :href="editUrl" target="_blank" rel="noopener">Edit the page</a> instead.
		</p>
		<template v-else>
			<cdx-field class="pt-field">
				<template #label>Find a field</template>
				<cdx-text-input ref="filter" v-model="filter" placeholder="e.g. product" clearable></cdx-text-input>
			</cdx-field>

			<ul class="pt-fixfields">
				<li v-for="f in shownFields" :key="f.key" class="pt-fixfield" :class="{ 'pt-fixfield--changed': f.changed }">
					<label class="pt-fixfield__label" :for="'pt-fix-' + f.key">
						{{ words( f.key ) }}
						<span v-if="words( f.key ) !== f.key" class="pt-hint">{{ f.key }}</span>
						<span v-if="f.changed" class="pt-changed">Changed</span>
					</label>
					<div class="pt-fixfield__control">
						<input
							:id="'pt-fix-' + f.key"
							class="pt-input"
							:value="values[ f.key ]"
							:disabled="!f.editable"
							:placeholder="f.editable ? '' : 'Spans several lines. Edit the page for this one.'"
							autocomplete="off"
							@input="onInput( f.key, $event.target.value )"
							@keydown.esc.stop="suggestFor = ''"
						>
						<ul v-if="suggestFor === f.key && suggestions.length" class="pt-suggest" role="listbox">
							<li v-for="s in suggestions" :key="s">
								<button type="button" class="pt-suggest__opt" @click="pick( f.key, s )">{{ s }}</button>
							</li>
						</ul>
					</div>
				</li>
			</ul>
			<p v-if="!shownFields.length" class="pt-hint">No field matches “{{ filter }}”.</p>

			<div v-if="changes.length" class="pt-fixsummary">
				<p class="pt-legend">What changes</p>
				<ul class="pt-list">
					<li v-for="c in changes" :key="c.key" class="pt-fixsummary__row">
						<span class="pt-compare__key">{{ words( c.key ) }}</span>
						<span><del v-if="c.before">{{ c.before }}</del><span v-else class="pt-hint">blank</span> → <ins v-if="c.after">{{ c.after }}</ins><span v-else class="pt-hint">blank</span></span>
					</li>
				</ul>
				<cdx-field class="pt-field">
					<template #label>Edit summary</template>
					<cdx-text-input :model-value="summary" @update:model-value="setSummary"></cdx-text-input>
				</cdx-field>
			</div>

			<cdx-checkbox v-model="patrolToo">Patrol {{ run.revs.length === 1 ? 'the edit' : 'the ' + run.revs.length + ' edits' }} too</cdx-checkbox>
			<cdx-checkbox v-model="tell">Tell {{ run.user }} what changed</cdx-checkbox>
			<template v-if="tell">
				<div class="pt-pills">
					<button
						v-for="r in REASONS"
						:key="r.key"
						type="button"
						class="pt-pill"
						:aria-pressed="reasons.indexOf( r.key ) !== -1 ? 'true' : 'false'"
						@click="toggle( r.key )"
					>{{ r.label }}</button>
				</div>
				<cdx-field v-if="reasons.length === 1 && reasons[ 0 ] === 'other'" class="pt-field">
					<template #label>What you corrected</template>
					<template #help-text>Goes in the message, after “I've made a small correction:”.</template>
					<cdx-text-input v-model="why" placeholder="the park's name is spelt with one L"></cdx-text-input>
				</cdx-field>
				<patrol-composer
					v-model:text="msgText"
					:optional="false"
					:user="run.user"
					:page="run.title"
					kind="fix"
					:reasons="reasons"
					:why="why"
					:history="history"
				></patrol-composer>
			</template>
		</template>

		<cdx-message v-if="error && page" type="error">{{ error }}</cdx-message>

		<div class="pt-actions">
			<cdx-button action="progressive" weight="primary" :disabled="busy || !changes.length" @click="save">
				{{ busy ? 'Saving…' : ( patrolToo ? 'Save and patrol' : 'Save' ) }}
			</cdx-button>
			<cdx-button :disabled="busy" @click="$emit( 'cancel' )">Cancel <kbd>Esc</kbd></cdx-button>
			<span class="pt-actions__spacer"></span>
			<a :href="editUrl" target="_blank" rel="noopener">Edit the whole page</a>
		</div>
	</div>
</template>

<script>
// The small fix a patroller makes on the way past: a blank product, a state in
// the country field. Too small for a note, and nothing the editor needs to
// learn, so telling them is off unless asked for. Infobox fields only;
// anything bigger is "Edit the whole page".
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage, CdxField, CdxTextInput, CdxCheckbox } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );
const PatrolComposer = require( './patrol-composer.vue' );

module.exports = exports = defineComponent( {
	name: 'PatrolQuickfix',
	components: { CdxButton, CdxMessage, CdxField, CdxTextInput, CdxCheckbox, PatrolComposer },
	props: {
		run: { type: Object, required: true },
		history: { type: Array, default: function () { return []; } }
	},
	emits: [ 'done', 'cancel' ],
	data: function () {
		return {
			REASONS: core.VOCAB.reasons,
			page: null, box: null, values: {}, filter: '',
			suggestFor: '', suggestions: [], seq: 0,
			summary: '', summaryEdited: false,
			patrolToo: true, tell: false, reasons: [ 'parameter' ], why: '', msgText: '',
			busy: false, error: ''
		};
	},
	computed: {
		editUrl: function () { return mw.util.getUrl( this.run.title, { action: 'edit' } ); },
		fields: function () {
			const box = this.box;
			const values = this.values;
			if ( !box ) {
				return [];
			}
			return box.order.filter( function ( k ) { return !/^\d+$/.test( k ); } ).map( function ( k ) {
				const before = box.params[ k ];
				return {
					key: k,
					editable: before.indexOf( '\n' ) === -1,
					changed: values[ k ].trim() !== before
				};
			} );
		},
		shownFields: function () {
			const q = this.filter.trim().toLowerCase();
			if ( !q ) {
				return this.fields;
			}
			return this.fields.filter( function ( f ) {
				return f.key.indexOf( q ) !== -1 || core.fieldWords( f.key ).indexOf( q ) !== -1;
			} );
		},
		changes: function () {
			const box = this.box;
			const values = this.values;
			return this.fields.filter( function ( f ) { return f.changed && f.editable; } ).map( function ( f ) {
				return { key: f.key, before: box.params[ f.key ], after: values[ f.key ].trim() };
			} );
		}
	},
	watch: {
		changes: function ( c ) {
			if ( !this.summaryEdited ) {
				this.summary = c.length ? core.fixSummary( c ) : '';
			}
		}
	},
	mounted: function () {
		const self = this;
		api.pageText( this.run.title ).then( function ( p ) {
			const box = core.readInfobox( p.text );
			const values = {};
			if ( box ) {
				box.order.forEach( function ( k ) { values[ k ] = box.params[ k ]; } );
			}
			self.values = values;
			self.box = box;
			self.page = p;
			self.$nextTick( function () {
				if ( self.$refs.filter && self.$refs.filter.focus ) {
					self.$refs.filter.focus();
				}
			} );
		}, function ( e ) {
			self.error = 'Couldn\'t read the page: ' + e.message;
		} );
	},
	beforeUnmount: function () {
		clearTimeout( this.timer );
	},
	methods: {
		words: core.fieldWords,
		setSummary: function ( v ) {
			this.summary = v;
			this.summaryEdited = true;
		},
		toggle: function ( k ) {
			const i = this.reasons.indexOf( k );
			if ( i === -1 ) {
				this.reasons.push( k );
			} else {
				this.reasons.splice( i, 1 );
			}
		},
		onInput: function ( key, v ) {
			const self = this;
			this.values = Object.assign( {}, this.values, { [ key ]: v } );
			clearTimeout( this.timer );
			// Link fields suggest pages while the value is plain text; once it is a
			// link, it has been chosen.
			if ( !core.isLinkField( key ) || /\[\[/.test( v ) || !v.trim() ) {
				this.suggestFor = '';
				return;
			}
			const seq = ++this.seq;
			this.timer = setTimeout( function () {
				api.searchPages( v ).then( function ( titles ) {
					if ( seq !== self.seq ) {
						return;
					}
					self.suggestFor = key;
					self.suggestions = titles;
				} );
			}, 250 );
		},
		pick: function ( key, title ) {
			this.values = Object.assign( {}, this.values, { [ key ]: core.linkTo( title ) } );
			this.suggestFor = '';
			this.suggestions = [];
		},
		save: function () {
			const self = this;
			const run = this.run;
			const labels = this.reasons.map( core.reasonLabel );
			const changes = this.changes;
			this.busy = true;
			this.error = '';
			api.saveFields( run.title, this.page.text, this.page.timestamp, changes, this.summary || core.fixSummary( changes ) ).then( function () {
				return self.patrolToo ? api.patrolRevs( run.revs.map( function ( r ) { return r.revid; } ) ) : null;
			} ).then( function () {
				if ( !self.tell || !self.msgText.trim() ) {
					return null;
				}
				return api.sendMessage( run.user, { text: self.msgText, labels: labels, page: run.title, heading: 'Your edit to ' + run.title } );
			} ).then( function () {
				self.$emit( 'done', 'Fixed ' + core.fixSummary( changes ).toLowerCase() + ' on ' + run.title +
					( self.patrolToo ? ' and patrolled it' : '' ) );
			}, function ( e ) {
				self.error = e.message;
				self.busy = false;
			} );
		}
	}
} );
</script>
