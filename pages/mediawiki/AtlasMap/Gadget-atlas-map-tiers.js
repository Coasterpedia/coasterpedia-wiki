/*
 * atlas-map-tiers.js
 *
 * The map's pure decisions: which tier a zoom level wants, how big a mark is,
 * where a label fits, and what the visible composition adds up to. No Leaflet,
 * no Vue, no mw — so all of it is exercised by
 * Gadgets/AtlasMap-harness/tier_tests.js without a browser.
 *
 * The tier boundaries exist because the three questions are different:
 * at world zoom "where in the world" (107 countries, 3.4 KB), at regional zoom
 * "which parks" (1,629 parks, 61.8 KB), and close in "which attractions"
 * (fetched for the box in view). Handing every attraction to Leaflet at world
 * zoom is what the old cluster map did, at 398 KB and 3.5 s of parse.
 */
'use strict';

var KINDS = [
	{ key: 'coaster', label: 'Coaster',     plural: 'Coasters',     short: 'Coasters' },
	{ key: 'ride',    label: 'Ride',        plural: 'Rides',        short: 'Rides'    },
	{ key: 'slide',   label: 'Water slide', plural: 'Water slides', short: 'Slides'   },
];

var COUNTRY_MAX_ZOOM = 3;
var PARK_MAX_ZOOM    = 9;

/**
 * @param {number} zoom
 * @return {string} 'country' | 'park' | 'attraction'
 */
function tierForZoom( zoom ) {
	if ( zoom <= COUNTRY_MAX_ZOOM ) { return 'country'; }
	if ( zoom <= PARK_MAX_ZOOM ) { return 'park'; }
	return 'attraction';
}

/**
 * Total of a row's per-kind counts, honouring the active type filter.
 *
 * @param {Object} row
 * @param {Object} active  { coaster: bool, ride: bool, slide: bool }
 * @return {number}
 */
function activeTotal( row, active ) {
	var total = 0;
	for ( var i = 0; i < KINDS.length; i++ ) {
		var kind = KINDS[ i ].key;
		if ( active[ kind ] ) { total += row[ kind ] || 0; }
	}
	return total;
}

/**
 * Area-proportional radius, scaled off the peak across the WHOLE tier rather
 * than the viewport, so a bubble means the same thing wherever you have panned
 * to. Zoom inflates the entire scale instead of re-normalising it.
 *
 * @param {number} peak    largest total in the tier
 * @param {number} maxR    radius the peak should reach at zoom 4
 * @param {number} zoom
 * @return {function(number): number}
 */
function radiusScale( peak, maxR, zoom ) {
	var boost = Math.min( 2.2, 1 + Math.max( 0, zoom - 4 ) * 0.22 );
	var safePeak = peak > 0 ? peak : 1;
	return function ( n ) {
		return Math.max( 4, Math.sqrt( n / safePeak ) * maxR * boost );
	};
}

/**
 * Place a label beside its mark, or report that it does not fit.
 *
 * Tries below, above, right, then left. A single fixed side loses most labels
 * in a dense region -- the Rhineland at zoom 6 is 500-odd parks -- and testing
 * only against other labels lets a name land on top of a neighbouring mark, so
 * `occupied` is seeded with the marks themselves.
 *
 * @param {Object} pt        { x, y } mark centre, container pixels
 * @param {number} radius    the mark's radius
 * @param {Object} size      { x, y } container size
 * @param {number} w         label width
 * @param {number} h         label height
 * @param {Array} occupied   boxes already taken; each may carry `owner`
 * @param {*} owner          this mark, so its own box does not block its label
 * @return {?Object}         the chosen box, or null
 */
function placeLabel( pt, radius, size, w, h, occupied, owner ) {
	var candidates = [
		{ l: pt.x - w / 2,          t: pt.y + radius + 3 },
		{ l: pt.x - w / 2,          t: pt.y - radius - 3 - h },
		{ l: pt.x + radius + 6,     t: pt.y - h / 2 },
		{ l: pt.x - radius - 6 - w, t: pt.y - h / 2 },
	];

	for ( var i = 0; i < candidates.length; i++ ) {
		var box = {
			l: candidates[ i ].l, t: candidates[ i ].t,
			r: candidates[ i ].l + w, b: candidates[ i ].t + h,
		};
		if ( box.l < 0 || box.t < 0 || box.r > size.x || box.b > size.y ) { continue; }
		var clash = false;
		for ( var j = 0; j < occupied.length; j++ ) {
			var q = occupied[ j ];
			if ( q.owner === owner ) { continue; }
			if ( !( box.r < q.l || box.l > q.r || box.b < q.t || box.t > q.b ) ) {
				clash = true;
				break;
			}
		}
		if ( !clash ) { return box; }
	}
	return null;
}

/**
 * Per-kind totals across rows, for the running composition bar.
 *
 * @param {Array} rows
 * @param {Object} active
 * @return {Object}
 */
function composition( rows, active ) {
	var totals = {};
	for ( var i = 0; i < KINDS.length; i++ ) {
		var kind = KINDS[ i ].key;
		totals[ kind ] = 0;
		if ( !active[ kind ] ) { continue; }
		for ( var j = 0; j < rows.length; j++ ) {
			totals[ kind ] += rows[ j ][ kind ] || 0;
		}
	}
	return totals;
}

/**
 * Round a bounding box outwards onto a grid so that small pans reuse the last
 * fetch instead of hitting the API on every mouse-up. The padding also means
 * marks just outside the frame are already in hand when you nudge the map.
 *
 * @param {Object} bounds  { s, n, w, e }
 * @param {number} step    grid size in degrees
 * @return {Object}
 */
function snapBounds( bounds, step ) {
	var grid = step || 0.25;
	var snapped = {
		s: Math.floor( bounds.s / grid ) * grid,
		n: Math.ceil( bounds.n / grid ) * grid,
		w: Math.floor( bounds.w / grid ) * grid,
		e: Math.ceil( bounds.e / grid ) * grid,
	};
	// Clamp latitude; longitude is left alone so a box spanning the date line
	// keeps w > e, which Module:MapData.bbox splits into two ranges.
	snapped.s = Math.max( -90, snapped.s );
	snapped.n = Math.min( 90, snapped.n );
	return snapped;
}

module.exports = {
	KINDS: KINDS,
	COUNTRY_MAX_ZOOM: COUNTRY_MAX_ZOOM,
	PARK_MAX_ZOOM: PARK_MAX_ZOOM,
	tierForZoom: tierForZoom,
	activeTotal: activeTotal,
	radiusScale: radiusScale,
	placeLabel: placeLabel,
	composition: composition,
	snapBounds: snapBounds,
};
