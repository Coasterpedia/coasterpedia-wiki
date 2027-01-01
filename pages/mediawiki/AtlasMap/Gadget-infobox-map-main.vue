<template>
	<div class="cp-imap-inner">
		<!-- Always something, as long as the scope has a type in it. What that
		     something is varies: a scope with one type has nothing to filter,
		     so it gets the key in place of the facets; one whose rows are all
		     operating or all historic also loses the status control. The two
		     are independent, and a scope can lose either without the other. -->
		<div v-if="hasChrome" class="cp-imap-bar">
			<!-- The type group, and the group is what absorbs the free space
			     (flex: 1 1 auto). That is what puts the status control at the
			     far end when the two share a line, and at the START of its own
			     line when it wraps -- an `auto` margin on the status itself
			     pushes it right in both cases, which left it stranded against
			     the right edge under a left-aligned row of chips.

			     The key belongs INSIDE the group rather than beside it: it
			     stands in for the facets, so it wants the slack they would have
			     taken, and the narrow column's column/row-reverse rules are
			     written against this container. -->
			<div class="cp-imap-facets">
				<!-- One type: there is nothing to filter, so this is the key to
				     the marks rather than a control, and it says so by not
				     being pressable. Round means state and square means a
				     thing; a lone facet is round, promises a toggle, and then
				     refuses to switch off -- toggle() will not take the last
				     type away, because an empty map reads as broken. So the
				     count of types is the whole test.

				     The status control is a different axis and does not enter
				     into it. It used to: the key needed one type AND no status,
				     which left a single-type scope that happened to have
				     historic rows -- most product pages -- wearing a round pill
				     that did nothing. -->
				<span v-if="isKey" class="t-chip">
					<i
						:class="swatchClass( kinds[ 0 ].key )"
						:style="{ background: swatch( kinds[ 0 ].key ) }"
					></i>{{ counts[ kinds[ 0 ].key ] || 0 }} {{ kinds[ 0 ].plural.toLowerCase() }}
				</span>
				<template v-else>
					<!-- Type is independent on/off facets, each carrying its
					     own count. Unlike the atlas these counts stay on while
					     the facet is off: every row is already in the page, so
					     the number is honest either way, and it says what
					     switching the facet back on would bring. -->
					<button
						v-for="kind in kinds"
						:key="kind.key"
						class="t-facet"
						:aria-pressed="active[ kind.key ] ? 'true' : 'false'"
						@click="toggle( kind.key )"
					>
						<i
							:class="swatchClass( kind.key )"
							:style="{ background: swatch( kind.key ) }"
						></i>
						{{ kind.plural }}
						<span class="t-facet__count">{{ counts[ kind.key ] || 0 }}</span>
					</button>
				</template>
			</div>

			<!-- Status is a different axis from type, so it reads as a
			     segmented control rather than another chip. Only shown when
			     both sides of it have something in them: offered on a park
			     where every attraction is defunct, "Operating" is a button
			     whose only effect is to empty the map. -->
			<div
				v-if="showStatus"
				class="t-segmented cp-imap-status"
				role="group"
				aria-label="Status"
			>
				<button
					v-for="opt in statusOptions"
					:key="opt.value"
					class="t-segmented__option"
					:aria-pressed="status === opt.value ? 'true' : 'false'"
					@click="setStatus( opt.value )"
				>{{ opt.label }}</button>
			</div>
		</div>

		<div ref="canvas" class="cp-imap-canvas"></div>

		<!-- Only when the filter has emptied the map. Without it a blank
		     basemap reads as broken rather than as filtered. -->
		<div v-if="!visible" class="cp-imap-empty">
			{{ error || 'Nothing to show with these filters.' }}
		</div>
	</div>
</template>

<script>
const InfoboxMap = require( './infobox-map-layer.js' );
const chrome = require( './map-chrome.js' );

// @vue/component
module.exports = exports = {
	name: 'InfoboxMap',
	props: {
		// The rows Module:Maps put in the page. Read out of the placeholder by
		// infobox-map.js before Vue mounts over it.
		rows: { type: Array, required: true },
		// What this scope's lifecycle toggle asks -- Module:Maps spec.lifecycle.
		// null for the default, which is what a payload written before the flag
		// existed carries.
		lifecycle: { type: String, default: null },
	},
	data() {
		const present = {};
		let current = 0;
		let historic = 0;
		this.rows.forEach( ( row ) => {
			present[ row.t ] = true;
			if ( InfoboxMap.isHistoric( row, this.lifecycle ) ) {
				historic++;
			} else {
				current++;
			}
		} );

		const kinds = InfoboxMap.KINDS.filter( ( k ) => present[ k.key ] );
		const active = {};
		kinds.forEach( ( k ) => {
			active[ k.key ] = true;
		} );

		return {
			kinds: kinds,
			active: active,
			counts: {},
			visible: this.rows.length,
			error: null,
			// A defunct park would otherwise open on an empty map and stay
			// there until the reader found the toggle. Default to the narrow
			// end where there IS something in it, and to everything otherwise.
			status: current > 0 ? 'current' : 'all',
			showStatus: current > 0 && historic > 0,
			// 'current' is the narrow end of the axis whatever this scope calls
			// it; only the word on the button changes.
			statusOptions: [
				{ value: 'current', label: InfoboxMap.lifecycleOf( this.lifecycle ).label },
				{ value: 'all', label: 'Everything' },
			],
		};
	},
	computed: {
		// Something to show as long as the scope has a type in it at all. A
		// single type offers no filter, but it still has a colour on the map
		// that nothing else explains -- see isKey.
		hasChrome() {
			return this.kinds.length > 0;
		},
		// One type: nothing to filter, whatever the status axis is doing.
		// toggle() refuses to switch the last type off, so a lone facet is a
		// control that cannot control anything -- and a round one, which is the
		// shape reserved for state. It renders as the key instead.
		isKey() {
			return this.kinds.length === 1;
		},
	},
	methods: {
		swatch( key ) {
			return key === 'park' ?
				'var( --color-progressive )' :
				'var( --cp-atlas-' + key + ' )';
		},
		// The key draws the mark's shape: a park is a square on the map.
		swatchClass( key ) {
			return [ 'cp-imap-swatch', { 'cp-imap-swatch--park': key === 'park' } ];
		},
		setStatus( value ) {
			if ( this.status === value ) {
				return;
			}
			this.status = value;
			if ( this.imap ) {
				this.imap.setStatus( value );
			}
		},
		toggle( key ) {
			// Never let the last type be switched off -- an empty map reads as
			// broken rather than as filtered.
			const on = Object.keys( this.active ).filter( ( k ) => this.active[ k ] );
			if ( this.active[ key ] && on.length === 1 ) {
				return;
			}
			this.active[ key ] = !this.active[ key ];
			if ( this.imap ) {
				this.imap.setActive( Object.assign( {}, this.active ) );
			}
		},
		onState( state ) {
			if ( state.counts ) { this.counts = state.counts; }
			if ( typeof state.visible === 'number' ) { this.visible = state.visible; }
		},
	},
	// Chips, and the one-type key, animate to a new width when their counts
	// change (map-chrome.js). watchBar holds its re-fit until they settle.
	beforeUpdate() {
		this.chipWidths = chrome.captureWidths(
			this.$el.querySelectorAll( '.cp-imap-facets > .t-facet, .cp-imap-facets > .t-chip' )
		);
	},
	updated() {
		chrome.animateWidths( this.chipWidths );
	},
	mounted() {
		const self = this;
		this.imap = new InfoboxMap( this.$refs.canvas, {
			rows: this.rows,
			status: this.status,
			lifecycle: this.lifecycle,
			active: Object.assign( {}, this.active ),
			onState: ( state ) => self.onState( state ),
		} );
		this.imap.init().catch( ( err ) => {
			self.error = 'Could not load the map.';
			self.visible = 0;
			mw.log.error( 'InfoboxMap: ' + err.message );
		} );
	},
	unmounted() {
		if ( this.imap ) {
			this.imap.destroy();
		}
	},
};
</script>
