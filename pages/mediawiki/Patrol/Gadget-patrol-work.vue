<template>
	<div class="pt-edits">
		<div class="pt-queue pt-work">
			<section v-for="g in groups" :key="g.key" class="pt-work__group" :aria-labelledby="'pt-work-' + g.key">
				<div>
					<h2 :id="'pt-work-' + g.key" class="pt-group__h pt-work__h">{{ g.label }} · {{ g.items.length }}</h2>
					<p class="pt-hint">{{ g.hint }}</p>
				</div>
				<cdx-button v-if="g.key === 'wait' && g.items.length" class="pt-work__toggle" :aria-expanded="showWaiting ? 'true' : 'false'" @click="showWaiting = !showWaiting">
					{{ showWaiting ? 'Hide them' : g.items.length === 1 ? 'Show it' : 'Show all ' + g.items.length }}
				</cdx-button>
				<ul v-if="g.items.length && ( g.key !== 'wait' || showWaiting )" class="pt-list" :aria-labelledby="'pt-work-' + g.key">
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
								<span class="pt-queue__meta">{{ line( it ) }}</span>
							</span>
						</button>
					</li>
				</ul>
			</section>
		</div>
		<patrol-work-item
			v-if="selected"
			:key="itemKey"
			:item="selected"
			@done="onDone"
			@replied="onReplied"
			@skip="step( 1 )"
		></patrol-work-item>
		<p v-else class="pt-empty">{{ items.length ? 'Nothing for a patroller to check.' : 'No open notes.' }}</p>
	</div>
</template>

<script>
// The open Needs work notes, sorted by whose turn it is. The first two lists
// are the patroller's: someone says it's fixed, or has replied or edited since
// a patroller last dealt with the note. The third is waiting for an editor, so
// it starts closed.
const { defineComponent } = require( 'vue' );
const { CdxButton } = require( '@wikimedia/codex' );
const core = require( './patrol-core.js' );
const PatrolWorkItem = require( './patrol-work-item.vue' );

module.exports = exports = defineComponent( {
	name: 'PatrolWork',
	components: { CdxButton, PatrolWorkItem },
	props: {
		// From api.fetchWork().
		items: { type: Array, required: true },
		selectedKey: { type: String, default: null },
		now: { type: Number, required: true }
	},
	emits: [ 'select', 'done', 'replied' ],
	data: function () {
		return { showWaiting: false };
	},
	computed: {
		groups: function () {
			const lists = core.workLists( this.items );
			return [
				{ key: 'check', label: 'Ready to check', hint: 'An editor says these are fixed', items: lists.check },
				{ key: 'since', label: 'Reply or edit since', hint: 'Someone wrote back or changed the article, so it may be fixed', items: lists.since },
				{ key: 'wait', label: 'Waiting for an editor', hint: 'Nothing for a patroller to do yet', items: lists.wait }
			];
		},
		// What J and K step through: the lists as they're shown.
		order: function () {
			const open = this.showWaiting;
			return this.groups.reduce( function ( all, g ) {
				return g.key === 'wait' && !open ? all : all.concat( g.items );
			}, [] );
		},
		selected: function () {
			const k = this.selectedKey;
			return this.items.filter( function ( it ) { return it.key === k; } )[ 0 ] || null;
		},
		// A reload that brings news about the open note opens it afresh.
		itemKey: function () {
			const it = this.selected;
			return [ it.key, it.base, it.edit ? it.edit.revid : 0, it.note.fixed ].join( ' ' );
		}
	},
	watch: {
		// Someone else closed the open note, and a reload has dropped it.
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
		age: function ( it ) { return core.ageLabel( core.workTime( it ), this.now ); },
		line: core.workLine,
		// The note after the open one, or the one before when it's the last.
		after: function ( key ) {
			const list = this.order;
			const i = list.findIndex( function ( it ) { return it.key === key; } );
			const next = list[ i + 1 ] || list[ i - 1 ];
			return next ? next.key : null;
		},
		step: function ( d ) {
			const list = this.order;
			const i = list.findIndex( function ( it ) { return it.key === this.selectedKey; }, this );
			// Closing the waiting list can leave the open note off it: start again from the top.
			const next = i === -1 ? list[ 0 ] : list[ i + d ];
			if ( next ) {
				this.$emit( 'select', next.key );
			}
		},
		key: function ( e ) {
			const el = e.target;
			if ( ( el && ( /^(INPUT|TEXTAREA|SELECT)$/.test( el.tagName || '' ) || el.isContentEditable ) ) || e.metaKey || e.ctrlKey || e.altKey ) {
				return;
			}
			const k = e.key.toLowerCase();
			if ( k !== 'j' && k !== 'k' ) {
				return;
			}
			this.step( k === 'j' ? 1 : -1 );
			e.preventDefault();
		},
		onDone: function ( key, words ) { this.$emit( 'done', key, words, this.after( key ) ); },
		onReplied: function ( key, comment, words ) { this.$emit( 'replied', key, comment, words, this.after( key ) ); }
	}
} );
</script>
