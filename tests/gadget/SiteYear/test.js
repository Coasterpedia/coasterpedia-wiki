// Offline checks for Gadget:SiteYear's pure parts.
//
//   node Gadgets/SiteYear-harness/test.js
//
// stats() is checked against the fixture Module:SiteYear's harness uses, so
// the Lua and the JS can't disagree about a year's ride stats.
'use strict';

const assert = require( 'assert' );
const path = require( 'path' );
const fs = require( 'fs' );

const track = require( '../SiteYear/site-year-track.js' );
const mine = require( '../SiteYear/site-year-mine.js' );

let passed = 0, failed = 0;
function check( name, fn ) {
	try {
		fn();
		passed++;
	} catch ( e ) {
		failed++;
		console.log( 'FAIL ' + name + ': ' + e.message );
	}
}

// ── stats() against the shared fixture ─────────────────────────────────────
const fixture = JSON.parse( fs.readFileSync(
	path.join( __dirname, '../../Modules/SiteYear-harness/stats-fixture.json' ), 'utf8' ) );
for ( const c of fixture.stats ) {
	check( c.name, () => {
		const s = track.stats( c.vals );
		assert.deepStrictEqual( [ s.height.value, s.height.index ], c.height );
		assert.deepStrictEqual( [ s.drop.value, s.drop.from ], c.drop );
		assert.deepStrictEqual( s.hills, c.hills );
		assert.strictEqual( s.total, c.total );
	} );
}

// ── Geometry and the ride ──────────────────────────────────────────────────
const site = fixture.stats[ 0 ].vals;
const g = track.geometry( site, 1100, 360 );

check( 'the track starts and ends on the station flat', () => {
	const first = g.dense[ 0 ], last = g.dense[ g.dense.length - 1 ];
	assert.strictEqual( first[ 1 ], last[ 1 ] );
	assert.ok( first[ 0 ] < 30 && last[ 0 ] > 1070 );
} );

check( 'the busiest month is the highest point', () => {
	const minY = Math.min( ...g.dense.map( p => p[ 1 ] ) );
	assert.ok( Math.abs( minY - g.ys[ 8 ] ) < 9, `peak ${ g.ys[ 8 ] }, highest ${ minY }` );
} );

// The rail must not run through the "Biggest drop" label's box.
function dropClear( vals ) {
	const gg = track.geometry( vals, 1100, 360 ), d = track.stats( vals ).drop;
	const text = 'Biggest drop: ' + track.fmt( d.value );
	const at = track.dropLabelAt( gg, d.from - 1, text ), half = text.length * 7.2 / 2;
	return gg.dense.every( p => Math.abs( p[ 0 ] - at.x ) > half || p[ 1 ] < at.y - 15 || p[ 1 ] > at.y + 5 );
}

check( 'the drop label clears a fall that runs on into the station', () => {
	assert.ok( dropClear( [ 2749, 2732, 2552, 5497, 4069, 6385, 8710, 8287, 11373, 9985, 9864, 7558 ] ) );
	assert.ok( dropClear( site ) );
} );

check( 'the drop label clears the rail in other years', () => {
	let seed = 7, bad = 0;
	const rnd = () => ( seed = seed * 16807 % 2147483647 ) / 2147483647;
	for ( let i = 0; i < 500; i++ ) {
		const vals = Array.from( { length: 12 }, () => Math.round( 500 + rnd() * 11000 ) );
		if ( track.stats( vals ).drop.from && !dropClear( vals ) ) {
			bad++;
		}
	}
	assert.strictEqual( bad, 0, bad + ' of 500 collide' );
} );

check( 'time runs 0 to 1 and never backwards', () => {
	assert.strictEqual( g.time[ 0 ], 0 );
	assert.ok( Math.abs( g.time[ g.time.length - 1 ] - 1 ) < 1e-9 );
	for ( let i = 1; i < g.time.length; i++ ) {
		assert.ok( g.time[ i ] >= g.time[ i - 1 ] );
	}
} );

check( 'the train only moves forward, and fits on the track at both ends', () => {
	let prev = -1;
	for ( let u = 0; u <= 1.0001; u += 0.01 ) {
		const d = track.leadAt( g, u );
		assert.ok( d >= prev, `went back at ${ u }` );
		prev = d;
	}
	assert.ok( track.leadAt( g, 0 ) - 46 >= 0, 'the last car is on the track at the start' );
	assert.ok( track.leadAt( g, 1 ) <= g.length, 'the lead car is on the track at the end' );
} );

check( 'it crawls over the peak and flies through the dips', () => {
	// Speed at the September crest against speed at the March low.
	const speedAt = ( x ) => {
		let i = g.dense.findIndex( p => p[ 0 ] >= x );
		return ( g.cum[ i + 1 ] - g.cum[ i ] ) / ( g.time[ i + 1 ] - g.time[ i ] );
	};
	const crest = speedAt( g.xs[ 8 ] );
	const dip = speedAt( g.xs[ 2 ] );
	assert.ok( dip > crest * 2, `dip ${ dip.toFixed( 0 ) } vs crest ${ crest.toFixed( 0 ) }` );
} );

check( 'pointAt clamps to the ends', () => {
	assert.deepStrictEqual( [ track.pointAt( g, -5 ).x, track.pointAt( g, -5 ).y ], g.dense[ 0 ] );
	const end = track.pointAt( g, g.length + 99 );
	const last = g.dense[ g.dense.length - 1 ];
	assert.ok( Math.abs( end.x - last[ 0 ] ) < 1e-6 && Math.abs( end.y - last[ 1 ] ) < 1e-6 );
} );

check( 'one month still draws', () => {
	const one = track.geometry( [ 7 ], 1100, 360 );
	assert.ok( one.length > 0 && one.dense.every( p => isFinite( p[ 0 ] ) && isFinite( p[ 1 ] ) ) );
} );

check( 'a year of zeros draws flat without dividing by zero', () => {
	const flat = track.geometry( [ 0, 0, 0 ], 1100, 360 );
	assert.ok( flat.dense.every( p => isFinite( p[ 1 ] ) ) );
} );

// ── summarise() ────────────────────────────────────────────────────────────
const contribs = [
	{ timestamp: '2026-01-01T09:00:00Z', title: 'Toon Town Funhouse', pageid: 1, ns: 0, new: false },
	{ timestamp: '2026-01-02T09:00:00Z', title: 'Nemesis', pageid: 2, ns: 0, new: true },
	{ timestamp: '2026-01-03T09:00:00Z', title: 'Nemesis', pageid: 2, ns: 0, new: false },
	{ timestamp: '2026-01-03T10:00:00Z', title: 'Splash', pageid: 3, ns: 0, new: true },
	{ timestamp: '2026-01-03T11:00:00Z', title: 'Old name', pageid: 4, ns: 0, new: true },
	{ timestamp: '2026-03-10T11:00:00Z', title: 'User:Someone', pageid: 5, ns: 2, new: true },
	{ timestamp: '2026-03-11T11:00:00Z', title: 'Splash', pageid: 3, ns: 0, new: false },
	{ timestamp: '2026-03-12T11:00:00Z', title: 'Splash', pageid: 3, ns: 0, new: false }
];
const kinds = { 1: 'ride', 2: 'coaster', 3: 'slide' };
const s = mine.summarise( contribs, kinds, { 4: true }, 3 );

check( 'months, days and the longest run of days in a row', () => {
	assert.deepStrictEqual( s.months, [ 5, 0, 3 ] );
	assert.strictEqual( s.days, 6 );
	assert.strictEqual( s.streak, 3 );
} );
check( 'top speed is the busiest day, the first on a tie', () => {
	assert.deepStrictEqual( s.busiest, { day: '2026-01-03', count: 3 } );
} );
check( 'the first edit opens the ride', () => {
	assert.strictEqual( s.first.title, 'Toon Town Funhouse' );
} );
check( 'articles started: main namespace, still articles', () => {
	assert.strictEqual( s.started, 2 ); // Nemesis and Splash, not the redirect or the user page
} );
check( 'the ride is the type with the most edits', () => {
	assert.strictEqual( s.type, 'slide' );
	assert.deepStrictEqual( s.byType, { coaster: 2, ride: 1, slide: 3 } );
} );
check( 'no attraction edits: no type', () => {
	const t = mine.summarise( [ contribs[ 5 ] ], {}, {}, 3 );
	assert.strictEqual( t.type, null );
} );
check( 'share of the people\'s edits', () => {
	assert.strictEqual( mine.shareOf( 10205, 72600 ), 'one in every 7 of the edits' );
	assert.strictEqual( mine.shareOf( 900, 1000 ), 'most of the edits' );
	assert.strictEqual( mine.shareOf( 0, 1000 ), null );
} );
check( 'thanks by person, most first', () => {
	const people = mine.byPerson( [ { user: 'AnimalDude77' }, { user: 'Tuomo' }, { user: 'Tuomo' } ] );
	assert.deepStrictEqual( people, [ { name: 'Tuomo', count: 2 }, { name: 'AnimalDude77', count: 1 } ] );
} );

console.log( `${ passed } passed, ${ failed } failed` );
process.exit( failed ? 1 : 0 );
