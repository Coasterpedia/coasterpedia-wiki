<template>
	<div class="pt-edits">
		<div class="pt-queue pt-work">
			<section v-for="g in groups" :key="g.key" class="pt-work__group" :aria-labelledby="'pt-del-' + g.key">
				<div>
					<h2 :id="'pt-del-' + g.key" class="pt-group__h pt-work__h">{{ g.label }} · {{ g.items.length }}</h2>
					<p class="pt-hint">{{ g.hint }}</p>
				</div>
				<ul v-if="g.items.length" class="pt-list" :aria-labelledby="'pt-del-' + g.key">
					<li
						v-for="it in g.items"
						:key="it.key"
						class="pt-queue__row"
						:class="{ 'pt-queue__row--on': it.key === selectedKey }"
						:aria-current="it.key === selectedKey ? 'true' : null"
					>
						<button type="button" class="pt-queue__btn" @click="$emit( 'select', it.key )">
							<span class="pt-queue__age">{{ age( it ) }}</span>
							<span class="pt-queue__main">
								<span class="pt-queue__title">{{ it.title }}</span>
								<span class="pt-queue__meta pt-work__why">{{ line( it ) }}</span>
							</span>
						</button>
					</li>
				</ul>
			</section>
		</div>
		<patrol-deletion-item
			v-if="selected"
			:key="selected.key + ' ' + selected.revid"
			:item="selected"
			:rights="rights"
			@done="onDone"
			@asked="onAsked"
			@skip="step( 1 )"
		></patrol-deletion-item>
		<p v-else class="pt-empty">{{ items.length ? 'Nothing to decide.' : 'No pages are nominated for deletion.' }}</p>
	</div>
</template>

<script>
// The pages nominated for deletion, longest-waiting first. One that's been put
// to other editors waits in the second list, and comes back to the first when
// somebody replies or nobody has for two weeks.
const { defineComponent } = require( 'vue' );
const core = require( './patrol-core.js' );
const PatrolDeletionItem = require( './patrol-deletion-item.vue' );

module.exports = exports = defineComponent( {
	name: 'PatrolDeletion',
	components: { PatrolDeletionItem },
	props: {
		// From api.fetchNominations().
		items: { type: Array, required: true },
		selectedKey: { type: String, default: null },
		now: { type: Number, required: true },
		rights: { type: Array, default: function () { return []; } }
	},
	emits: [ 'select', 'done', 'asked' ],
	computed: {
		groups: function () {
			const lists = core.nominationLists( this.items, this.now );
			return [
				{ key: 'decide', label: 'To decide', hint: 'The longest-waiting first', items: lists.decide },
				{ key: 'talk', label: 'Being discussed', hint: 'These come back when someone replies, or after two weeks', items: lists.talk }
			].filter( function ( g ) { return g.key === 'decide' || g.items.length; } );
		},
		order: function () {
			return this.groups.reduce( function ( all, g ) { return all.concat( g.items ); }, [] );
		},
		selected: function () {
			const k = this.selectedKey;
			return this.items.filter( function ( it ) { return it.key === k; } )[ 0 ] || null;
		}
	},
	watch: {
		// Someone else decided the open one, and a reload has dropped it.
		items: function () {
			if ( this.selectedKey && !this.selected && this.order.length ) {
				this.$emit( 'select', this.order[ 0 ].key );
			}
		}
	},
	mounted: function () {
		this.onKey = this.key.bind( this );
		window.addEventListener( 'keydown', this.onKey );
		if ( !this.selected && this.order.length ) {
			this.$emit( 'select', this.order[ 0 ].key );
		}
	},
	beforeUnmount: function () {
		window.removeEventListener( 'keydown', this.onKey );
	},
	methods: {
		age: function ( it ) { return core.longAge( it.nominated, this.now ); },
		line: function ( it ) { return core.nominationLine( it, this.now ); },
		after: function ( key ) {
			const list = this.order;
			const i = list.findIndex( function ( it ) { return it.key === key; } );
			const next = list[ i + 1 ] || list[ i - 1 ];
			return next ? next.key : null;
		},
		step: function ( d ) {
			const list = this.order;
			const next = list[ list.findIndex( function ( it ) { return it.key === this.selectedKey; }, this ) + d ];
			if ( next ) {
				this.$emit( 'select', next.key );
			}
		},
		key: function ( e ) {
			const el = e.target;
			// The choices are radio buttons, and J and K still move on from one.
			const typing = el && ( /^(TEXTAREA|SELECT)$/.test( el.tagName || '' ) || ( el.tagName === 'INPUT' && el.type !== 'radio' ) || el.isContentEditable );
			const k = e.key.toLowerCase();
			if ( typing || e.metaKey || e.ctrlKey || e.altKey || ( k !== 'j' && k !== 'k' ) ) {
				return;
			}
			this.step( k === 'j' ? 1 : -1 );
			e.preventDefault();
		},
		onDone: function ( key, words ) { this.$emit( 'done', key, words, this.after( key ) ); },
		onAsked: function ( key, comment, words ) { this.$emit( 'asked', key, comment, words, this.after( key ) ); }
	}
} );
</script>
