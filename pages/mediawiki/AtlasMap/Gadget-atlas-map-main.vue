<template>
	<div class="cp-atlas" :class="{ 'cp-atlas--stale': stale }">
		<div class="cp-atlas-bar-row">
			<!-- Type is three independent on/off facets, so each carries its own
			     count. With the count on the chip, the colour key that used to sit
			     under the composition bar was a second copy of the same three
			     rows; the chip is now the key to the bar. -->
			<button
				v-for="kind in kinds"
				:key="kind.key"
				class="t-facet"
				:aria-pressed="active[ kind.key ] ? 'true' : 'false'"
				@click="toggle( kind.key )"
			>
				<i
					class="cp-atlas-swatch"
					:style="{ background: 'var(--cp-atlas-' + kind.key + ')' }"
				></i>
				{{ kind.plural }}
				<!-- Only while the type is showing. At the attraction tier the
				     query fetches just the active types, so there is no honest
				     number to put on a chip that is switched off -- nor on one
				     just switched on, until a count that included it arrives. -->
				<span
					v-if="hasCounts && active[ kind.key ] && counted[ kind.key ]"
					class="t-facet__count"
				>{{ fmt( composition[ kind.key ] ) }}</span>
			</button>

			<div class="cp-atlas-spacer"></div>

			<!-- Status is a different axis from type, so it reads as a segmented
			     control rather than a fourth chip, and sits at the far end of the
			     control row away from the type filters. Plain t-segmented, not
			     --on-image: it sits on the chrome bar, and the inversion is only
			     for a control over a photo or over map ground. -->
			<div class="t-segmented" role="group" aria-label="Status">
				<button
					v-for="opt in statusOptions"
					:key="opt.value"
					class="t-segmented__option"
					:aria-pressed="current === opt.value ? 'true' : 'false'"
					@click="setStatus( opt.value )"
				>{{ opt.label }}</button>
			</div>

		</div>

		<!-- Stats sit on their own line: the control row is for choosing, this row
		     is for reading. Total first, then the bar that sums to it. -->
		<!-- Once there are numbers, a reload keeps them (dimmed, see stale) rather
		     than swapping the row for a loading line and rebuilding it. -->
		<div class="cp-atlas-stats-row" :aria-busy="loading ? 'true' : 'false'">
			<div class="cp-atlas-readout">
				<template v-if="error">Could not load the map</template>
				<template v-else-if="!hasData">Loading&hellip;</template>
				<template v-else-if="grandTotal && grandTotal > total">
					<b>{{ fmt( total ) }}</b> of {{ fmt( grandTotal ) }} attractions mapped
				</template>
				<template v-else><b>{{ fmt( total ) }}</b> attractions mapped</template>
			</div>

			<div v-if="hasComposition" class="cp-atlas-composition">
				<div class="cp-atlas-bar lg">
					<i
						v-for="kind in visibleKinds"
						:key="kind.key"
						:style="{
							background: 'var(--cp-atlas-' + kind.key + ')',
							flex: composition[ kind.key ]
						}"
					></i>
				</div>
			</div>
		</div>

		<div v-if="error" class="cp-atlas-error">
			{{ error }}
		</div>

		<div ref="canvas" class="cp-atlas-canvas"></div>
	</div>
</template>

<script>
const AtlasMap = require( './atlas-map-layer.js' );
const tiers = require( './atlas-map-tiers.js' );
const chrome = require( './map-chrome.js' );

// @vue/component
module.exports = exports = {
	name: 'AtlasMap',
	props: {
		status: { type: String, default: 'operating' },
		// "s,w,n,e" to open on, or '' for the world.
		bounds: { type: String, default: '' },
	},
	data() {
		return {
			kinds: tiers.KINDS,
			current: this.status,
			statusOptions: [
				{ value: 'operating', label: 'Operating' },
				{ value: 'all', label: 'Everything' },
			],
			active: { coaster: true, ride: true, slide: true },
			composition: { coaster: 0, ride: 0, slide: 0 },
			// The types the current composition was counted with.
			counted: {},
			hasData: false,
			total: 0,
			grandTotal: null,
			tier: 'country',
			loading: true,
			error: null,
		};
	},
	computed: {
		visibleKinds() {
			const self = this;
			return this.kinds.filter( ( k ) => self.active[ k.key ] && self.composition[ k.key ] );
		},
		hasComposition() {
			return this.hasCounts && this.visibleKinds.length > 0;
		},
		hasCounts() {
			return this.hasData && !this.error;
		},
		stale() {
			return this.loading && this.hasCounts;
		},
	},
	methods: {
		fmt( n ) {
			return Number( n || 0 ).toLocaleString();
		},
		setStatus( value ) {
			if ( this.current === value ) {
				return;
			}
			this.current = value;
			this.loading = true;
			if ( this.atlas ) {
				this.atlas.setStatus( value );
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
			if ( this.atlas ) {
				this.atlas.setActive( Object.assign( {}, this.active ) );
			}
		},
		onState( state ) {
			this.loading = !!state.loading;
			this.error = state.error || null;
			if ( state.tier ) { this.tier = state.tier; }
			if ( state.composition ) {
				this.composition = state.composition;
				this.counted = Object.assign( {}, this.active );
			}
			// Only a drawn state carries totals; a loading one leaves the last.
			if ( typeof state.total === 'number' ) {
				this.hasData = true;
				this.total = state.total;
				this.grandTotal = typeof state.grandTotal === 'number' ? state.grandTotal : null;
			}
		},
	},
	// Chips animate to a new width when their counts change (map-chrome.js).
	beforeUpdate() {
		this.chipWidths = chrome.captureWidths(
			this.$el.querySelectorAll( '.cp-atlas-bar-row > .t-facet' )
		);
	},
	updated() {
		chrome.animateWidths( this.chipWidths );
	},
	mounted() {
		const self = this;
		this.atlas = new AtlasMap( this.$refs.canvas, {
			status: this.current,
			bounds: this.bounds,
			onState: ( state ) => self.onState( state ),
		} );
		this.atlas.init().catch( ( err ) => {
			self.loading = false;
			self.error = err.message;
		} );
	},
	unmounted() {
		if ( this.atlas ) {
			this.atlas.destroy();
		}
	},
};
</script>
