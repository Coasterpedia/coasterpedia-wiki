/*
 * Offline checks for attraction-browser-range-filter.vue.
 *
 * Run:  node Gadgets/AttractionsBrowser-harness/range_filter_tests.js
 *
 * The histogram is the one place in this component where a number from Cargo
 * becomes a pixel, and the mapping is all off-by-one bait: bucket 0's left edge
 * is a multiple of the width rather than the column minimum, a bucket the
 * selection cuts through still holds results, and a year bucket's right edge
 * belongs to the next bar. None of that is visible in a screenshot.
 *
 * Only the <script> block is evaluated -- the template is not compiled, so a
 * broken template still passes here.
 */
'use strict';
const assert = require( 'assert' );
const fs     = require( 'fs' );
const path   = require( 'path' );

// ── Minimal Vue shim ────────────────────────────────────────────────────────
// computed() re-evaluates on every read rather than caching; the component's
// computeds are pure, so the only difference is speed.
const vue = {
	defineComponent: ( o ) => o,
	ref:      ( v ) => ( { value: v } ),
	computed: ( fn ) => ( { get value() { return fn(); } } ),
	watch:    () => {},
};

const src = fs.readFileSync(
	path.join( __dirname, '../AttractionsBrowser/attraction-browser-range-filter.vue' ), 'utf8' );
const script = src.match( /<script>([\s\S]*)<\/script>/ )[ 1 ];
const mod    = { exports: {} };
new Function( 'module', 'exports', 'require', script )( mod, mod.exports, ( name ) => {
	if ( name === 'vue' ) return vue;
	if ( name === '@wikimedia/codex' ) return { CdxTextInput: {} };
	if ( name === './attraction-browser-collapse.js' ) return require( '../AttractionsBrowser/attraction-browser-collapse.js' );
	throw new Error( 'unexpected require: ' + name );
} );
const component = mod.exports;

function mount( overrides ) {
	const props = Object.assign( {
		label:      'Height',
		metricUnit: { metric: 'm', imperial: 'ft' },
		unitPref:   'default',
		min:        1.6,
		max:        225.55,
		modelValue: { min: null, max: null },
		histogram:  null,
	}, overrides );
	const emitted = [];
	const api = component.setup( props, { emit: ( n, payload ) => emitted.push( payload ) } );
	// setup() hands back refs; the template unwraps them on read, so the tests
	// do too. `api` stays available for writing to a ref.
	const view = new Proxy( api, {
		get( target, key ) {
			const v = target[ key ];
			return ( v && typeof v === 'object' && 'value' in v ) ? v.value : v;
		}
	} );
	return { props, api, view, emitted };
}

// Live-shaped: 23 buckets of 10 m, first edge 0, peak in the second.
const HEIGHT_HIST = {
	start: 0, width: 10,
	counts: [ 457, 637, 424, 365, 143, 64, 54, 20, 1, 7, 0, 3, 2, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1 ],
};

let passed = 0, failed = 0;
function test( name, fn ) {
	try { fn(); passed++; } catch ( e ) {
		failed++;
		console.log( '  FAIL: ' + name + '\n    ' + e.message );
	}
}

// ── Shape ───────────────────────────────────────────────────────────────────

test( 'no histogram prop, no bars', () => {
	assert.deepStrictEqual( mount( {} ).view.bars, [] );
} );

test( 'a histogram of all zeros draws nothing', () => {
	const { view } = mount( { histogram: { start: 0, width: 10, counts: [ 0, 0, 0 ] } } );
	assert.deepStrictEqual( view.bars, [] );
} );

test( 'one bar per bucket, including the empty ones', () => {
	const { view } = mount( { histogram: HEIGHT_HIST } );
	assert.strictEqual( view.bars.length, 23 );
	assert.strictEqual( view.bars.filter( ( b ) => b.count === 0 ).length, 8 );
} );

test( 'the tallest bar is the peak, and a lone result still shows', () => {
	const bars = mount( { histogram: HEIGHT_HIST } ).view.bars;
	assert.strictEqual( bars[ 1 ].height, '100%' );      // 637, the peak
	assert.strictEqual( bars[ 0 ].height, '72%' );       // 457/637
	// A floor, so one result in a column of hundreds is still a bar and not a
	// rounding artefact one pixel tall.
	assert.strictEqual( bars[ 22 ].height, '8%' );
} );

// ── The selected range ──────────────────────────────────────────────────────

test( 'with nothing selected every bar is in range', () => {
	const bars = mount( { histogram: HEIGHT_HIST } ).view.bars;
	assert.ok( bars.every( ( b ) => b.inRange ) );
} );

test( 'a selection dims the buckets it cannot reach, and keeps the ones it cuts', () => {
	const { api, view } = mount( { histogram: HEIGHT_HIST } );
	api.localMin.value = '50';
	api.localMax.value = '100';
	const bars = view.bars;
	assert.strictEqual( bars[ 4 ].inRange, false, '40-50 m: its last value is 49, below the floor' );
	assert.strictEqual( bars[ 5 ].inRange, true,  '50-60 m: the floor lands on its first value' );
	assert.strictEqual( bars[ 9 ].inRange, true,  '90-100 m' );
	assert.strictEqual( bars[ 10 ].inRange, true, '100-110 m: a coaster of exactly 100 is kept' );
	assert.strictEqual( bars[ 11 ].inRange, false, '110-120 m is past the ceiling' );
	assert.strictEqual( bars[ 0 ].inRange, false );
} );

// ── Tooltips ────────────────────────────────────────────────────────────────

test( 'a bucket names its edges and its count', () => {
	const bars = mount( { histogram: HEIGHT_HIST } ).view.bars;
	assert.strictEqual( bars[ 5 ].title, '50–60 m · 64 results' );
	assert.strictEqual( bars[ 8 ].title, '80–90 m · 1 result' );
	assert.strictEqual( bars[ 10 ].title, '100–110 m · 0 results' );
} );

test( 'a year bucket closes on its own last year, not the next bar\'s first', () => {
	const { view } = mount( {
		metricUnit: null,
		min: 1842, max: 2027,
		histogram: { start: 1840, width: 10, counts: [ 1, 0, 3, 10 ], integral: true },
	} );
	assert.strictEqual( view.bars[ 0 ].title, '1840–1849 · 1 result' );
	assert.strictEqual( view.bars[ 3 ].title, '1870–1879 · 10 results' );
} );

test( 'a whole-numbered bucket one unit wide names the single value it holds', () => {
	// The bar that catches every inversionless coaster is "0", not "0–1": at
	// width 1 the bucket's only member is its left edge, and naming the right
	// edge claims the bar next door.
	const { view } = mount( {
		metricUnit: null,
		min: 0, max: 14,
		histogram: { start: 0, width: 1, counts: [ 2100, 640, 300 ], integral: true },
	} );
	assert.strictEqual( view.bars[ 0 ].title, '0 · 2100 results' );
	assert.strictEqual( view.bars[ 1 ].title, '1 · 640 results' );
} );

test( 'a fractional column keeps both edges, because a value can sit between them', () => {
	const { view } = mount( {
		metricUnit: '°',
		min: 20, max: 121.5,
		histogram: { start: 20, width: 5, counts: [ 3, 9, 4 ] },
	} );
	assert.strictEqual( view.bars[ 0 ].title, '20–25 ° · 3 results' );
} );

test( 'imperial converts the edges and leaves the counts alone', () => {
	const bars = mount( { histogram: HEIGHT_HIST, unitPref: 'imperial' } ).view.bars;
	assert.strictEqual( bars[ 5 ].title, '164–197 ft · 64 results' );
	assert.strictEqual( bars[ 5 ].count, 64 );
} );

test( 'an imperial selection is compared in metric, widened as the query widens it', () => {
	const { api, view } = mount( { histogram: HEIGHT_HIST, unitPref: 'imperial' } );
	api.localMin.value = '164';  // 49.99 m, which the query floors to 49
	api.localMax.value = '328';  // 99.97 m, which the query ceilings to 100
	assert.strictEqual( view.bars[ 4 ].inRange, true,
		'40-50 m: a 49 m coaster comes back, so the bar is not dimmed' );
	assert.strictEqual( view.bars[ 5 ].inRange, true );
	assert.strictEqual( view.bars[ 10 ].inRange, true );
	assert.strictEqual( view.bars[ 11 ].inRange, false );
} );

// ── Accessibility ───────────────────────────────────────────────────────────

test( 'the chart is one labelled image, not a run of unreadable divs', () => {
	const { view } = mount( { histogram: HEIGHT_HIST } );
	assert.strictEqual( view.histLabel,
		'Height distribution: 2180 with a value, 0–230 m' );
} );

// ── The collapsed summary ───────────────────────────────────────────────────

test( 'nothing set says nothing', () => {
	assert.strictEqual( mount( {} ).view.selectedSummary, '' );
} );

test( 'both bounds read as a range', () => {
	const { view } = mount( { modelValue: { min: 50, max: 100 } } );
	assert.strictEqual( view.selectedSummary, '50–100' );
} );

test( 'one bound is worded, because 120- is not a range', () => {
	assert.strictEqual( mount( { modelValue: { min: 120, max: null } } ).view.selectedSummary,
		'from 120' );
	assert.strictEqual( mount( { modelValue: { min: null, max: 200 } } ).view.selectedSummary,
		'up to 200' );
} );

test( 'the summary converts with the label beside it', () => {
	// Metric in the model, imperial on screen: the head must not say 50-100 next
	// to a label that says (ft).
	const { view } = mount( { modelValue: { min: 50, max: 100 }, unitPref: 'imperial' } );
	assert.strictEqual( view.selectedSummary, '164–328' );
} );

// ── The track is a control ───────────────────────────────────────────────
//
// Height's bounds round to 2-226, so a 200px track puts one display unit at
// 224/200 of a pixel and the midpoint at 114.

// A thumb the pointer never reaches, and a track that knows how wide it is.
function slider( overrides ) {
	const m = mount( overrides );
	m.api.trackEl.value = { getBoundingClientRect: () => ( { left: 0, width: 200 } ) };
	return m;
}

const BARE  = { closest: () => null };
const THUMB = ( which ) => ( {
	closest: () => ( { classList: { contains: ( c ) => c === 'ab-range-filter__thumb--' + which } } )
} );

function press( x, target ) {
	return {
		button: 0, pointerId: 1, clientX: x, target: target || BARE,
		currentTarget: { setPointerCapture() {} },
		preventDefault() {},
	};
}

test( 'the track maps position to value linearly', () => {
	const { api, view } = slider( {} );
	api.onDown( press( 100 ) );
	assert.strictEqual( view.localMin, '114' );
} );

test( 'a press on bare track moves whichever thumb is nearer', () => {
	const { api, view } = slider( {} );
	api.localMin.value = '2';
	api.localMax.value = '226';
	api.onDown( press( 180 ) );   // 204, nearer the top
	assert.strictEqual( view.localMin, '2', 'the far thumb stayed put' );
	assert.strictEqual( view.localMax, '204' );
} );

test( 'a press on a thumb moves nothing, so the grab keeps its offset', () => {
	// Jumping the thumb to the pointer on mousedown shifts it up to seven
	// pixels before the drag has started.
	const { api, view } = slider( {} );
	api.localMin.value = '50';
	api.onDown( press( 200, THUMB( 'min' ) ) );
	assert.strictEqual( view.localMin, '50' );
	assert.strictEqual( view.dragging, 'min', 'but it did take the drag' );
} );

test( 'a drag moves the thumb and asks nothing of the API', () => {
	const { api, view, emitted } = slider( {} );
	api.onDown( press( 0, THUMB( 'min' ) ) );
	api.onMove( press( 50 ) );
	api.onMove( press( 100 ) );
	assert.strictEqual( view.localMin, '114' );
	assert.deepStrictEqual( emitted, [], 'nothing queried mid-drag' );
} );

test( 'the release is what queries, once', () => {
	const { api, emitted } = slider( {} );
	api.onDown( press( 0, THUMB( 'min' ) ) );
	api.onMove( press( 100 ) );
	api.onUp();
	assert.deepStrictEqual( emitted, [ { min: 114, max: null } ] );
} );

test( 'a release with no drag behind it queries nothing', () => {
	const { api, emitted } = slider( {} );
	api.onUp();
	assert.deepStrictEqual( emitted, [] );
} );

test( 'bounds meet but never cross', () => {
	// Swapping the two mid-drag would leave the pointer holding the other one.
	const { api, view } = slider( {} );
	api.localMax.value = '100';
	api.onDown( press( 0, THUMB( 'min' ) ) );
	api.onMove( press( 200 ) );
	assert.strictEqual( view.localMin, '100' );
	assert.strictEqual( view.localMax, '100' );
} );

test( 'dragging both thumbs back to the bounds clears the filter', () => {
	const { api, emitted } = slider( { modelValue: { min: 50, max: 90 } } );
	api.onDown( press( 100, THUMB( 'min' ) ) );
	api.onMove( press( 0 ) );
	api.onUp();
	api.onDown( press( 100, THUMB( 'max' ) ) );
	api.onMove( press( 200 ) );
	api.onUp();
	assert.deepStrictEqual( emitted[ emitted.length - 1 ], { min: null, max: null } );
} );

test( 'the thumb sits on the end of the fill it owns', () => {
	const { api, view } = slider( {} );
	api.localMin.value = '114';
	assert.strictEqual( view.thumbStyle( 'min' ).left, view.fillStyle.left );
	assert.strictEqual( view.thumbStyle( 'min' ).left, '50%' );
} );

test( 'arrows step one display unit, Home and End run to the bounds', () => {
	const { api, view } = slider( {} );
	api.localMin.value = '50';
	api.onThumbKey( { key: 'ArrowRight', preventDefault() {} }, 'min' );
	assert.strictEqual( view.localMin, '51' );
	api.onThumbKey( { key: 'PageDown', preventDefault() {} }, 'min' );
	assert.strictEqual( view.localMin, '41' );
	api.onThumbKey( { key: 'Home', preventDefault() {} }, 'min' );
	assert.strictEqual( view.localMin, '2' );
	api.onThumbKey( { key: 'End', preventDefault() {} }, 'max' );
	assert.strictEqual( view.localMax, '226' );
} );

test( 'a key the slider does not own is left alone', () => {
	const { api, view } = slider( {} );
	api.localMin.value = '50';
	api.onThumbKey( { key: 'Tab', preventDefault() { assert.fail( 'ate Tab' ); } }, 'min' );
	assert.strictEqual( view.localMin, '50' );
} );

// Timers the test runs by hand, so the settle wait needs no real clock.
function withTimers( fn ) {
	const pending = [];
	const realSet = global.setTimeout, realClear = global.clearTimeout;
	global.setTimeout = ( cb ) => pending.push( cb );
	global.clearTimeout = ( id ) => { if ( id ) pending[ id - 1 ] = null; };
	try {
		fn( () => pending.splice( 0 ).forEach( ( cb ) => cb && cb() ) );
	} finally {
		global.setTimeout = realSet;
		global.clearTimeout = realClear;
	}
}

test( 'the keyboard queries once, whether the arrow is held or tapped', () => withTimers( ( flush ) => {
	const left = { key: 'ArrowLeft', preventDefault() {} };
	const held = slider( {} );
	held.api.onThumbKey( left, 'max' );
	held.api.onThumbKey( left, 'max' );
	assert.deepStrictEqual( held.emitted, [], 'nothing while the key repeats' );
	held.api.onThumbKeyUp( left );
	flush();
	assert.deepStrictEqual( held.emitted, [ { min: null, max: 224 } ] );

	const tapped = slider( {} );
	tapped.api.onThumbKey( left, 'max' );
	tapped.api.onThumbKeyUp( left );
	tapped.api.onThumbKey( left, 'max' );
	tapped.api.onThumbKeyUp( left );
	assert.deepStrictEqual( tapped.emitted, [], 'nothing while the taps continue' );
	flush();
	assert.deepStrictEqual( tapped.emitted, [ { min: null, max: 224 } ], 'two taps, one query' );
} ) );

test( 'a move with no button down ends the drag instead of following it', () => {
	// A release we never saw: capture missing, or taken away mid-drag.
	const { api, view, emitted } = slider( {} );
	api.onDown( press( 0, THUMB( 'min' ) ) );
	api.onMove( press( 100 ) );
	api.onMove( Object.assign( press( 200 ), { buttons: 0 } ) );
	assert.strictEqual( view.dragging, null );
	assert.strictEqual( view.localMin, '114', 'and did not follow the stray move' );
	assert.deepStrictEqual( emitted, [ { min: 114, max: null } ] );
} );

test( 'a thumb left at its end sends no bound, so the extreme row survives rounding', () => {
	// Live: Rides length tops out at 23657.356 m, shown as 23657. Sending that as
	// the max put the Walt Disney World Monorail outside its own range.
	const { api, emitted } = mount( { min: 0.5, max: 23657.356 } );
	api.localMin.value = '11289';
	api.emitChange();
	assert.deepStrictEqual( emitted, [ { min: 11289, max: null } ] );
} );

test( 'a track that has not been laid out yet swallows the press', () => {
	// The group can be opened and pressed before the browser has measured it.
	const { view, api } = mount( {} );
	api.trackEl.value = { getBoundingClientRect: () => ( { left: 0, width: 0 } ) };
	api.onDown( press( 100 ) );
	assert.strictEqual( view.dragging, null );
} );

// ── Log scale ───────────────────────────────────────────────────────────────
//
// Live-shaped: Rides track length, 0.5 m to the 23657 m Monorail, cut at 1-2-5.

const LOG_HIST = {
	edges:  [ 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 23657.356 ],
	counts: [ 1, 0, 2, 3, 20, 60, 110, 90, 45, 30, 12, 6, 4, 0, 1 ],
};

function logSlider( overrides ) {
	return slider( Object.assign( { label: 'Length', min: 0.5, max: 23657.356, histogram: LOG_HIST }, overrides ) );
}

test( 'a log histogram draws a bar per bucket between its edges', () => {
	const bars = logSlider().view.bars;
	assert.strictEqual( bars.length, 15 );
	assert.strictEqual( bars[ 9 ].title, '500–1000 m · 30 results' );
	assert.strictEqual( bars[ 14 ].title, '20000–23657 m · 1 result', 'the last bucket closes on the maximum' );
} );

test( 'a log histogram labels its whole span', () => {
	assert.strictEqual( logSlider().view.histLabel, 'Length distribution: 384 with a value, 1–23657 m' );
} );

test( 'on a log axis a thumb on an edge sits on that bar boundary', () => {
	const { api, view } = logSlider();
	api.localMin.value = '100';   // edges[7] of 15 buckets
	assert.ok( Math.abs( parseFloat( view.thumbStyle( 'min' ).left ) - 700 / 15 ) < 1e-9 );
	assert.strictEqual( view.thumbStyle( 'min' ).left, view.fillStyle.left );
} );

test( 'on a log axis a press maps back through the buckets', () => {
	const { api, view } = logSlider();
	api.onDown( press( 200 * 10 / 15 ) );   // the start of bucket 10, nearer the min thumb
	assert.strictEqual( view.localMin, '1000' );
} );

test( 'on a log axis a selection dims by edges, keeping the ones it cuts', () => {
	const { api, view } = logSlider();
	api.localMin.value = '100';
	api.localMax.value = '1000';
	const bars = view.bars;
	assert.strictEqual( bars[ 6 ].inRange, false, '50-100: nothing in it reaches 100' );
	assert.strictEqual( bars[ 7 ].inRange, true );
	assert.strictEqual( bars[ 10 ].inRange, true, '1000-2000: a ride of exactly 1000 is kept' );
	assert.strictEqual( bars[ 11 ].inRange, false );
} );

// ── Where a group starts ────────────────────────────────────────────────────

test( 'a range the config marks collapsed starts shut', () => {
	assert.strictEqual( mount( {} ).view.collapsed, false );
	assert.strictEqual( mount( { startCollapsed: true } ).view.collapsed, true );
} );

test( 'one bound from the URL is enough to start it open', () => {
	// ?opened_min=2025 from a year page: one-sided, and still a range in use.
	const { view } = mount( { startCollapsed: true, modelValue: { min: 2025, max: null } } );
	assert.strictEqual( view.collapsed, false );
} );

console.log( '\n' + passed + ' passed, ' + failed + ' failed' );
process.exit( failed === 0 ? 0 : 1 );
