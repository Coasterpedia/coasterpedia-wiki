<template>
	<div class="ab-range-filter" :class="{ 'ab-range-filter--collapsed': collapsed }">
		<!-- Clear sits beside the toggle, as in the list groups. -->
		<div class="ab-filter-group__headrow">
			<button
				type="button"
				ref="headEl"
				class="ab-filter-group__head"
				:aria-expanded="collapsed ? 'false' : 'true'"
				@click="collapsed = !collapsed">
				<span class="ab-filter-group__label">{{ label }}<span v-if="displayUnit" class="ab-range-filter__unit"> ({{ displayUnit }})</span></span>
				<!-- Same rule as the list groups: collapsed, the head carries the
				     range; open, the two boxes and the histogram say it in full.
				     No unit here -- the label beside it already carries one, and
				     converts with it. -->
				<span v-if="collapsed && selectedSummary" class="ab-filter-group__summary">· {{ selectedSummary }}</span>
			</button>
			<button
				v-if="modelValue.min !== null || modelValue.max !== null"
				type="button"
				class="ab-filter-group__clear"
				:aria-label="'Clear ' + label + ' filter'"
				@click="clear"
			>Clear</button>
			<span class="ab-filter-group__chevron" aria-hidden="true" @click="collapsed = !collapsed">›</span>
		</div>

		<!-- Grows open and shrinks shut, as the list groups do. -->
		<transition :css="false" @enter="collapseEnter" @leave="collapseLeave">
		<div v-if="!collapsed" class="ab-range-filter__body">
			<div class="ab-range-filter__inputs">
				<cdx-text-input
					v-model="localMin"
					input-type="number"
					:min="String( displayMin )"
					:max="String( displayMax )"
					@change="emitChange"
					:aria-label="label + ' minimum'"></cdx-text-input>
				<span class="ab-range-filter__sep">–</span>
				<cdx-text-input
					v-model="localMax"
					input-type="number"
					:min="String( displayMin )"
					:max="String( displayMax )"
					@change="emitChange"
					:aria-label="label + ' maximum'"></cdx-text-input>
			</div>
			<div
				v-if="bars.length"
				class="ab-range-filter__hist"
				role="img"
				:aria-label="histLabel"
			>
				<div
					v-for="bar in bars"
					:key="bar.key"
					class="ab-range-filter__bar"
					:class="{
						'ab-range-filter__bar--muted': !bar.inRange,
						'ab-range-filter__bar--empty': bar.count === 0
					}"
					:style="bar.count > 0 ? { height: bar.height } : null"
					:title="bar.title"
				></div>
			</div>
			<!-- The track always looked like a slider — a 4px rounded rail
			     with a filled span is one in every interface the reader has
			     used — so the fix for the affordance was to make it true
			     rather than to disguise it. Pointer events live on the track,
			     not the thumbs: a grab captures the pointer here, so the drag
			     survives leaving the 14px handle, and a press on bare track
			     moves whichever thumb is nearer. -->
			<div
				ref="trackEl"
				class="ab-range-filter__track"
				:class="{ 'ab-range-filter__track--dragging': dragging }"
				@pointerdown="onDown"
				@pointermove="onMove"
				@pointerup="onUp"
				@pointercancel="onUp"
			>
				<div class="ab-range-filter__fill" :style="fillStyle"></div>
				<div
					v-for="bound in [ 'min', 'max' ]"
					:key="bound"
					class="ab-range-filter__thumb"
					:class="'ab-range-filter__thumb--' + bound"
					role="slider"
					tabindex="0"
					:aria-label="label + ( bound === 'min' ? ' minimum' : ' maximum' )"
					:aria-valuemin="displayMin"
					:aria-valuemax="displayMax"
					:aria-valuenow="boundValue( bound )"
					:aria-valuetext="boundValueText( bound )"
					:style="thumbStyle( bound )"
					@keydown="onThumbKey( $event, bound )"
					@keyup="onThumbKeyUp"
				></div>
			</div>
		</div>
		</transition>
	</div>
</template>

<script>
const { defineComponent, ref, computed, watch } = require( 'vue' );
const { CdxTextInput } = require( '@wikimedia/codex' );
const collapse = require( './attraction-browser-collapse.js' );

// On a phone the filter panel is a popover that opens at whatever height its
// contents want, and fourteen expanded groups is not a panel, it is a page. So
// every group starts collapsed there and the reader opens the one they came for.
// On a desktop only the groups the config marks `collapsed` do, unless they
// arrive set: a year page's ?opened=2025 link is a reader who came to adjust it.
// Guarded because the offline harness evaluates this script block in Node,
// where there is no window.
function startsCollapsed( configured, set ) {
	const phone = typeof window !== 'undefined' &&
		typeof window.matchMedia === 'function' &&
		window.matchMedia( '(max-width: 720px)' ).matches;
	return phone || ( !!configured && !set );
}


// Conversion factors metric → imperial, matching Module:UnitConverter and Gadget-unitselect
const CONVERSIONS = {
	m:      { imperial: 'ft',  factor: 3.28084  },
	km:     { imperial: 'mi',  factor: 0.621371 },
	'km/h': { imperial: 'mph', factor: 0.621371 },
	cm:     { imperial: 'in',  factor: 0.393701 },
	kg:     { imperial: 'lb',  factor: 2.20462  },
};

function toImperial( value, metricUnit ) {
	const conv = CONVERSIONS[ metricUnit ];
	return conv ? value * conv.factor : value;
}

function toMetric( value, metricUnit ) {
	const conv = CONVERSIONS[ metricUnit ];
	return conv ? value / conv.factor : value;
}

function imperialUnit( metricUnit ) {
	return ( CONVERSIONS[ metricUnit ] || {} ).imperial || metricUnit;
}

module.exports = exports = defineComponent( {
	name: 'AbRangeFilter',
	components: { CdxTextInput },

	props: {
		label:      { type: String,  required: true },
		// metricUnit: the metric unit string, e.g. 'm', 'km/h'.
		// Accepts either a plain string or legacy {metric, imperial} object.
		// If null/absent, no unit conversion is applied (e.g. Opened, Inversions).
		metricUnit: { type: [ String, Object ], default: null },
		unitPref:   { type: String,  default: 'default' },
		// min/max are always in metric
		min:        { type: Number,  required: true },
		max:        { type: Number,  required: true },
		modelValue: { type: Object,  default: () => ( { min: null, max: null } ) },
		// { start, width, counts[], integral? } in metric, from the module's
		// options call. start is the LEFT EDGE of counts[0], not the column
		// minimum: buckets are cut at multiples of width so their edges read as
		// round numbers, which puts the first edge at or below the minimum.
		histogram:  { type: Object,  default: null },
		// The config's `collapsed`: a rarely used group starts shut on desktop.
		startCollapsed: { type: Boolean, default: false },
	},

	emits: [ 'update:modelValue' ],

	setup( props, { emit } ) {
		// Clear removes itself, which would drop focus to <body>; hand it to
		// the group's toggle instead.
		const headEl = ref( null );
		const clear = () => {
			emit( 'update:modelValue', { min: null, max: null } );
			if ( headEl.value ) headEl.value.focus();
		};
		const collapsed = ref( startsCollapsed( props.startCollapsed,
			props.modelValue.min !== null || props.modelValue.max !== null ) );
		const trackEl   = ref( null );
		// Which bound a pointer or key is moving, or null.
		const dragging  = ref( null );

		// Normalise metricUnit — accept plain string or legacy { metric, imperial } object
		const resolvedMetricUnit = computed( () => {
			const mu = props.metricUnit;
			if ( !mu ) return null;
			if ( typeof mu === 'string' ) return mu;
			return mu.metric || null; // legacy object format
		} );

		// Whether we should apply unit conversion for display
		const isConvertable = computed( () =>
			!!resolvedMetricUnit.value && !!CONVERSIONS[ resolvedMetricUnit.value ] && props.unitPref !== 'default'
		);

		// Convert a metric value to display value (imperial when pref=imperial, else metric)
		// Convert a metric value to display value — always rounded
		function toDisplay( metricVal ) {
			if ( !isConvertable.value || props.unitPref !== 'imperial' ) return Math.round( metricVal );
			return Math.round( toImperial( metricVal, resolvedMetricUnit.value ) );
		}

		// Convert a display value back to metric for storage/query
		function fromDisplay( displayVal ) {
			if ( !isConvertable.value || props.unitPref !== 'imperial' ) return displayVal;
			return toMetric( displayVal, resolvedMetricUnit.value );
		}

		const displayMin  = computed( () => toDisplay( props.min ) );
		const displayMax  = computed( () => toDisplay( props.max ) );
		const displayUnit = computed( () => {
			if ( !resolvedMetricUnit.value ) return null;
			if ( props.unitPref === 'imperial' && isConvertable.value ) {
				// Use short labels matching the legacy object format imperial values
				const mu = props.metricUnit;
				if ( mu && typeof mu === 'object' && mu.imperial ) return mu.imperial;
				return imperialUnit( resolvedMetricUnit.value );
			}
			return resolvedMetricUnit.value;
		} );

		// localMin/localMax hold display values (may be imperial)
		const localMin = ref( String(
			props.modelValue.min !== null ? toDisplay( props.modelValue.min ) : displayMin.value
		) );
		const localMax = ref( String(
			props.modelValue.max !== null ? toDisplay( props.modelValue.max ) : displayMax.value
		) );

		// ── Histogram ────────────────────────────────────────────────────
		//
		// Answers the question the two number boxes never could: how many of the
		// things you are filtering actually live in the range you are about to
		// ask for. Bars are metric throughout and converted only to be named in
		// a tooltip -- a bar's height is a count, and a count does not convert.

		// A bucket's edges, named in display units. `integral` (a year) closes
		// the span -- 1990-1999, not 1990-2000 -- because the right edge is the
		// next bucket's first value, and no row in this bar carries it.
		// `closed` is a log histogram's last bucket, whose right edge is the
		// column maximum itself rather than the next bucket's first value.
		function bucketLabel( left, right, closed ) {
			const unit = displayUnit.value ? ' ' + displayUnit.value : '';
			const lo   = toDisplay( left );
			const hi   = toDisplay( props.histogram.integral && !closed ? right - 1 : right );
			return ( lo === hi ? String( lo ) : lo + '–' + hi ) + unit;
		}

		// A log-scale histogram arrives as explicit edges, 1-2-5 per decade,
		// instead of start and width. Metric, like everything the module sends.
		function edgesOf() {
			const h = props.histogram;
			return h && Array.isArray( h.edges ) && Array.isArray( h.counts ) &&
				h.edges.length === h.counts.length + 1 ? h.edges : null;
		}

		const bars = computed( () => {
			const h = props.histogram;
			if ( !h || !Array.isArray( h.counts ) || h.counts.length < 2 ) return [];
			const edges = edgesOf();
			const peak = Math.max( ...h.counts );
			if ( peak <= 0 ) return [];
			// Floored and ceilinged exactly as emitChange does before it sends
			// them, so the highlight shows the range that will actually be asked
			// for. It matters only in imperial, where 164 ft is 49.99 m: the
			// query widens to 49 and so takes results from the 40-50 bar.
			const selMin = Math.floor( fromDisplay( Number( localMin.value ) ) );
			const selMax = Math.ceil(  fromDisplay( Number( localMax.value ) ) );
			return h.counts.map( ( count, i ) => {
				const left  = edges ? edges[ i ] : h.start + i * h.width;
				const right = edges ? edges[ i + 1 ] : left + h.width;
				const last  = !!edges && i === h.counts.length - 1;
				return {
					// By bucket, not position: when the bounds move, only a bar
					// measuring the same range may animate its height.
					key:     left + '-' + right,
					count,
					// Overlap, not containment: the selection cuts through the
					// buckets at its ends, and dimming a bucket the range is
					// still drawing results from would say the wrong thing.
					inRange: right > selMin && left <= selMax,
					height:  Math.max( 8, Math.round( ( count / peak ) * 100 ) ) + '%',
					title:   bucketLabel( left, right, last ) + ' · ' + count +
						( count === 1 ? ' result' : ' results' ),
				};
			} );
		} );

		// The bars carry no information the reader can act on separately, so they
		// are one image rather than 30 tab stops; the label is the summary.
		const histLabel = computed( () => {
			const h = props.histogram;
			if ( !h ) return '';
			const total = h.counts.reduce( ( a, b ) => a + b, 0 );
			const edges = edgesOf();
			return props.label + ' distribution: ' + total + ' with a value, ' + ( edges
				? bucketLabel( edges[ 0 ], edges[ edges.length - 1 ], true )
				: bucketLabel( h.start, h.start + h.counts.length * h.width ) );
		} );

		// ── Track ────────────────────────────────────────────────────────
		//
		// One mapping for the fill and both thumbs, so a thumb always sits on
		// the end of the fill it owns. Linear, on the same domain the number
		// boxes clamp to: the bars above are linear too, and a curved track
		// over straight bars would put the thumb somewhere other than the bar
		// it is cutting between.
		function pct( value ) {
			const edges = edgesOf();
			if ( edges ) {
				// On a log histogram every bucket gets the same share of the
				// track, as its bar does, so a thumb still sits on the bar it
				// is cutting through. Piecewise linear inside each bucket.
				const n = edges.length - 1;
				const v = fromDisplay( value );
				if ( v <= edges[ 0 ] ) return 0;
				if ( v >= edges[ n ] ) return 100;
				let i = 0;
				while ( i < n - 1 && v >= edges[ i + 1 ] ) i++;
				return ( ( i + ( v - edges[ i ] ) / ( edges[ i + 1 ] - edges[ i ] ) ) / n ) * 100;
			}
			const range = displayMax.value - displayMin.value;
			if ( range === 0 ) return 0;
			const t = ( value - displayMin.value ) / range;
			return Math.max( 0, Math.min( 100, t * 100 ) );
		}

		const fillStyle = computed( () => {
			if ( displayMax.value - displayMin.value === 0 ) return { left: '0%', right: '0%' };
			return {
				left:  pct( Number( localMin.value ) ) + '%',
				right: ( 100 - pct( Number( localMax.value ) ) ) + '%',
			};
		} );

		function boundValue( bound ) {
			return Number( ( bound === 'min' ? localMin : localMax ).value );
		}

		function boundValueText( bound ) {
			const v = boundValue( bound );
			return displayUnit.value ? v + ' ' + displayUnit.value : String( v );
		}

		function thumbStyle( bound ) {
			return { left: pct( boundValue( bound ) ) + '%' };
		}

		// Bounds may meet but never cross: dragging min past max parks it on
		// max rather than swapping the two, because a thumb that changes
		// identity mid-drag leaves the pointer holding the other one.
		function setBound( bound, value ) {
			const v = Math.max( displayMin.value, Math.min( displayMax.value, value ) );
			if ( bound === 'min' ) {
				localMin.value = String( Math.min( v, Number( localMax.value ) ) );
			} else {
				localMax.value = String( Math.max( v, Number( localMin.value ) ) );
			}
		}

		function valueAt( clientX ) {
			const el = trackEl.value;
			if ( !el || typeof el.getBoundingClientRect !== 'function' ) return null;
			const box = el.getBoundingClientRect();
			if ( !box.width ) return null;
			const t = Math.max( 0, Math.min( 1, ( clientX - box.left ) / box.width ) );
			const edges = edgesOf();
			if ( edges ) {
				// pct() inverted: which bucket, then how far across it.
				const n = edges.length - 1;
				const i = Math.min( n - 1, Math.floor( t * n ) );
				return toDisplay( edges[ i ] + ( t * n - i ) * ( edges[ i + 1 ] - edges[ i ] ) );
			}
			// Whole display units, the step the number boxes take and the only
			// grain toDisplay() ever produces -- it rounds.
			return Math.round( displayMin.value + t * ( displayMax.value - displayMin.value ) );
		}

		function thumbUnder( target ) {
			if ( !target || typeof target.closest !== 'function' ) return null;
			const el = target.closest( '.ab-range-filter__thumb' );
			if ( !el ) return null;
			return el.classList.contains( 'ab-range-filter__thumb--min' ) ? 'min' : 'max';
		}

		function onDown( ev ) {
			if ( ev.button ) return;
			const grabbed = thumbUnder( ev.target );
			const at      = valueAt( ev.clientX );
			if ( at === null ) return;
			// A press on bare track moves whichever thumb is nearer to meet it.
			// A press ON a thumb moves nothing yet: jumping it to the pointer
			// would throw away the grab offset and shift it up to seven pixels
			// before the drag has begun.
			const bound = grabbed || (
				Math.abs( at - Number( localMin.value ) ) <= Math.abs( at - Number( localMax.value ) )
					? 'min' : 'max'
			);
			if ( !grabbed ) setBound( bound, at );
			dragging.value = bound;
			// Captured on the track rather than the thumb, so the drag keeps
			// going once the pointer leaves the 14px handle -- which it does
			// immediately, because you drag sideways along a rail.
			if ( ev.currentTarget && ev.currentTarget.setPointerCapture ) {
				ev.currentTarget.setPointerCapture( ev.pointerId );
			}
			if ( ev.preventDefault ) ev.preventDefault();
		}

		// The fill and the bar muting read localMin/localMax, so the histogram
		// dims under the finger. The query does not: it waits for the release,
		// one action=parse round-trip for the drag rather than one per pixel.
		function onMove( ev ) {
			if ( !dragging.value ) return;
			// No button down means the release happened somewhere we never saw
			// it -- pointer capture missing, or taken away. Commit rather than
			// leave the thumb stuck to a pointer that is no longer holding it.
			if ( ev.buttons === 0 ) return onUp();
			const at = valueAt( ev.clientX );
			if ( at !== null ) setBound( dragging.value, at );
		}

		function onUp() {
			if ( !dragging.value ) return;
			dragging.value = null;
			emitChange();
		}

		const STEP_KEYS = {
			ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1,
			PageDown: -10, PageUp: 10, Home: 0, End: 0,
		};

		function onThumbKey( ev, bound ) {
			if ( !( ev.key in STEP_KEYS ) ) return;
			if ( ev.preventDefault ) ev.preventDefault();
			if ( ev.key === 'Home' )      return setBound( bound, displayMin.value );
			if ( ev.key === 'End' )       return setBound( bound, displayMax.value );
			setBound( bound, boundValue( bound ) + STEP_KEYS[ ev.key ] );
		}

		// A held arrow repeats keydown, so it emits on the release. Separate taps
		// are one adjustment too, so the query waits for them to stop, as the
		// search box waits for typing to. A drag's release is already a single
		// decision and does not wait.
		const KEY_SETTLE_MS = 350;
		let keyTimer = null;
		function onThumbKeyUp( ev ) {
			if ( !( ev.key in STEP_KEYS ) ) return;
			clearTimeout( keyTimer );
			keyTimer = setTimeout( emitChange, KEY_SETTLE_MS );
		}

		// One bound only is not reachable from the two boxes -- emitChange always
		// sends both or neither -- but ?height_min=120 with no max is, so both
		// halves are worded rather than printed as '120-'.
		const selectedSummary = computed( () => {
			const v  = props.modelValue || {};
			const lo = v.min != null ? toDisplay( v.min ) : null;
			const hi = v.max != null ? toDisplay( v.max ) : null;
			if ( lo != null && hi != null ) return lo + '–' + hi;
			if ( lo != null ) return 'from ' + lo;
			if ( hi != null ) return 'up to ' + hi;
			return '';
		} );

		function emitChange() {
			const mn = Math.max( displayMin.value, Math.min( displayMax.value, Number( localMin.value ) ) );
			const mx = Math.max( displayMin.value, Math.min( displayMax.value, Number( localMax.value ) ) );
			localMin.value = String( mn );
			localMax.value = String( mx );
			// A thumb left at its end asks for no bound on that side. The ends are
			// rounded for display, so sending them cut the extreme row out: Rides'
			// longest is 23657.36 m, shown as 23657, and "<= 23657" lost it.
			// Floor min, ceil max otherwise, to avoid rounding out valid results.
			emit( 'update:modelValue', {
				min: mn === displayMin.value ? null : Math.floor( fromDisplay( mn ) ),
				max: mx === displayMax.value ? null : Math.ceil( fromDisplay( mx ) ),
			} );
		}

		// modelValue changes (e.g. chip removal, clear button) — values are always metric
		watch( () => props.modelValue, ( v ) => {
			localMin.value = String( v.min !== null ? toDisplay( v.min ) : displayMin.value );
			localMax.value = String( v.max !== null ? toDisplay( v.max ) : displayMax.value );
		} );

		// Bounds change (list filter applied) — update display only if user hasn't pinned a value
		watch( displayMin, ( v ) => {
			if ( props.modelValue.min === null ) localMin.value = String( v );
		} );
		watch( displayMax, ( v ) => {
			if ( props.modelValue.max === null ) localMax.value = String( v );
		} );

		// Unit pref change — reconvert display values without changing the stored metric values
		watch( () => props.unitPref, () => {
			localMin.value = String(
				props.modelValue.min !== null ? toDisplay( props.modelValue.min ) : displayMin.value
			);
			localMax.value = String(
				props.modelValue.max !== null ? toDisplay( props.modelValue.max ) : displayMax.value
			);
		} );

		return {
			headEl, clear,
			collapsed, localMin, localMax, fillStyle, bars, histLabel,
			collapseEnter: collapse.enter, collapseLeave: collapse.leave,
			displayMin, displayMax, displayUnit, emitChange, selectedSummary,
			trackEl, dragging, thumbStyle, boundValue, boundValueText,
			onDown, onMove, onUp, onThumbKey, onThumbKeyUp
		};
	}
} );
</script>
