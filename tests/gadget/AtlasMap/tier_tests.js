/*
 * Offline checks for atlas-map-tiers.js and the api layer's payload reader.
 *
 * Run:  node Gadgets/AtlasMap-harness/tier_tests.js
 *
 * These are the decisions that go wrong silently on the wiki: a tier boundary
 * off by one shows the wrong data at a zoom nobody tests, a label placer that
 * only tries one side quietly drops most park names in dense regions, and a
 * payload reader that stops decoding entities turns Module:MapData's nowiki
 * wrapper into a parse error.
 */
'use strict';
const assert = require( 'assert' );

const tiers = require( '../AtlasMap/atlas-map-tiers.js' );

let passed = 0;
function ok( label, fn ) {
	try {
		fn();
		passed++;
		console.log( '  ok   ' + label );
	} catch ( e ) {
		console.log( '  FAIL ' + label + ' -- ' + e.message );
		process.exitCode = 1;
	}
}

console.log( 'tier boundaries:' );
ok( 'z2 and z3 are the country tier', () => {
	assert.strictEqual( tiers.tierForZoom( 2 ), 'country' );
	assert.strictEqual( tiers.tierForZoom( 3 ), 'country' );
} );
ok( 'z4 through z9 are the park tier', () => {
	for ( let z = 4; z <= 9; z++ ) {
		assert.strictEqual( tiers.tierForZoom( z ), 'park', 'z' + z );
	}
} );
ok( 'z10 and beyond fetch attractions', () => {
	assert.strictEqual( tiers.tierForZoom( 10 ), 'attraction' );
	assert.strictEqual( tiers.tierForZoom( 18 ), 'attraction' );
} );

console.log( '\nactive totals:' );
const row = { coaster: 18, ride: 36, slide: 0 };
ok( 'sums only the active types', () => {
	assert.strictEqual( tiers.activeTotal( row, { coaster: true, ride: true, slide: true } ), 54 );
	assert.strictEqual( tiers.activeTotal( row, { coaster: true, ride: false, slide: true } ), 18 );
	assert.strictEqual( tiers.activeTotal( row, { coaster: false, ride: false, slide: true } ), 0 );
} );

console.log( '\nradius scale:' );
ok( 'area, not radius, carries the count', () => {
	const rad = tiers.radiusScale( 100, 30, 4 );
	// four times the count should be twice the radius
	const small = rad( 25 ), big = rad( 100 );
	assert.ok( Math.abs( big / small - 2 ) < 0.01, big + ' / ' + small );
} );
ok( 'peak is the tier peak, so zoom inflates rather than re-normalising', () => {
	const atZ4 = tiers.radiusScale( 100, 30, 4 )( 100 );
	const atZ9 = tiers.radiusScale( 100, 30, 9 )( 100 );
	assert.ok( atZ9 > atZ4, 'z9 ' + atZ9 + ' should exceed z4 ' + atZ4 );
} );
ok( 'a lone mark never collapses below the floor', () => {
	assert.ok( tiers.radiusScale( 5000, 30, 2 )( 1 ) >= 4 );
} );

console.log( '\nlabel placement:' );
const size = { x: 800, y: 600 };
ok( 'places below when nothing is in the way', () => {
	const box = tiers.placeLabel( { x: 400, y: 300 }, 10, size, 80, 30, [], 'me' );
	assert.ok( box && box.t > 300, JSON.stringify( box ) );
} );
ok( 'falls back to another side when below is taken', () => {
	const blocker = { l: 300, r: 500, t: 305, b: 355 };
	const box = tiers.placeLabel( { x: 400, y: 300 }, 10, size, 80, 30, [ blocker ], 'me' );
	assert.ok( box, 'no box found' );
	assert.ok( box.b <= blocker.t || box.l >= blocker.r || box.r <= blocker.l,
		'overlaps the blocker: ' + JSON.stringify( box ) );
} );
ok( "a mark's own box never blocks its label", () => {
	const own = { l: 390, r: 410, t: 290, b: 310, owner: 'me' };
	assert.ok( tiers.placeLabel( { x: 400, y: 300 }, 10, size, 80, 30, [ own ], 'me' ) );
} );
ok( 'returns null rather than drawing off-canvas', () => {
	const walled = [ { l: 0, r: 800, t: 0, b: 600 } ];
	assert.strictEqual( tiers.placeLabel( { x: 400, y: 300 }, 10, size, 80, 30, walled, 'me' ), null );
} );

console.log( '\ncomposition:' );
ok( 'totals per kind across rows, honouring the filter', () => {
	const rows = [ { coaster: 2, ride: 3, slide: 0 }, { coaster: 1, ride: 0, slide: 4 } ];
	const all = tiers.composition( rows, { coaster: true, ride: true, slide: true } );
	assert.deepStrictEqual( all, { coaster: 3, ride: 3, slide: 4 } );
	const noRides = tiers.composition( rows, { coaster: true, ride: false, slide: true } );
	assert.deepStrictEqual( noRides, { coaster: 3, ride: 0, slide: 4 } );
} );

console.log( '\nbbox snapping:' );
ok( 'rounds outwards so a small pan reuses the last fetch', () => {
	const a = tiers.snapBounds( { s: 28.21, n: 28.69, w: -81.79, e: -81.21 }, 0.25 );
	const b = tiers.snapBounds( { s: 28.23, n: 28.66, w: -81.77, e: -81.23 }, 0.25 );
	assert.deepStrictEqual( a, b );
} );
ok( 'never asks for latitude off the globe', () => {
	const s = tiers.snapBounds( { s: -95, n: 95, w: -10, e: 10 }, 0.25 );
	assert.strictEqual( s.s, -90 );
	assert.strictEqual( s.n, 90 );
} );
ok( 'leaves a date-line box inverted for the module to split', () => {
	const s = tiers.snapBounds( { s: -50, n: 70, w: 160, e: -160 }, 0.25 );
	assert.ok( s.w > s.e, 'w ' + s.w + ' should still exceed e ' + s.e );
} );

console.log( '\npayload reader:' );
global.window = {};
global.mw = { Api: function () { this.get = () => Promise.resolve( {} ); } };
global.DOMParser = class {
	parseFromString( html ) {
		// Just enough: decode the numeric entities Module:MapData's nowiki emits,
		// the way a real browser does when you read textContent.
		const m = /<div class="cp-map-data"[^>]*>([\s\S]*)<\/div>/.exec( html );
		const text = m ? m[ 1 ].replace( /&#(\d+);/g, ( _, d ) => String.fromCharCode( +d ) ) : null;
		return { querySelector: () => ( m ? { textContent: text } : null ) };
	}
};
const apiLayer = require( '../AtlasMap/atlas-map-api.js' );

ok( 'decodes the nowiki-escaped payload', () => {
	const json = '{"tier":"park","rows":[{"d":"Cedar Point","coaster":18}]}';
	const escaped = json.replace( /["{}[\]:,]/g, ( c ) => '&#' + c.charCodeAt( 0 ) + ';' );
	const out = apiLayer.extractPayload( '<div class="cp-map-data">' + escaped + '</div>' );
	assert.strictEqual( out.rows[ 0 ].d, 'Cedar Point' );
} );
ok( "surfaces the module's own error instead of a blank map", () => {
	assert.throws(
		() => apiLayer.extractPayload( '<div class="cp-map-data">{"error":"n, s, e and w are all required"}</div>' ),
		/n, s, e and w are all required/
	);
} );
console.log( '\nstatus -> cached page:' );
ok( 'the default status maps to the plain pages', () => {
	assert.strictEqual( apiLayer.tierPageFor( 'country', 'operating' ),
		'Coasterpedia:Map/data/countries' );
	assert.strictEqual( apiLayer.tierPageFor( 'park', 'operating' ),
		'Coasterpedia:Map/data/parks' );
} );
ok( 'everything maps to its own pages', () => {
	assert.strictEqual( apiLayer.tierPageFor( 'country', 'all' ),
		'Coasterpedia:Map/data/countries-all' );
	assert.strictEqual( apiLayer.tierPageFor( 'park', 'all' ),
		'Coasterpedia:Map/data/parks-all' );
} );
ok( 'an absent status falls back to the uncached path, not a wrong page', () => {
	assert.strictEqual( apiLayer.tierPageFor( 'park', 'defunct' ), null );
	assert.strictEqual( apiLayer.tierPageFor( 'country', 'defunct' ), null );
} );
ok( 'no status means the default, not a missing page', () => {
	assert.strictEqual( apiLayer.tierPageFor( 'park' ), 'Coasterpedia:Map/data/parks' );
} );
ok( 'every declared status covers BOTH tiers', () => {
	// A half-populated entry would send one tier to a cached page and the other
	// to an uncached parse, which looks like an intermittent slowdown.
	Object.keys( apiLayer.TIER_PAGES ).forEach( ( status ) => {
		assert.ok( apiLayer.tierPageFor( 'country', status ), status + ' country' );
		assert.ok( apiLayer.tierPageFor( 'park', status ), status + ' park' );
	} );
} );

ok( 'complains loudly when the div is missing', () => {
	assert.throws( () => apiLayer.extractPayload( '<p>nothing here</p>' ), /no \.cp-map-data/ );
} );

console.log( '\n' + passed + ' checks passed' + ( process.exitCode ? ' (with failures)' : '' ) );
