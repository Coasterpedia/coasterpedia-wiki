/*
 * Offline checks for coord-picker-map.js's imagery-depth probe and its
 * Wayback history walk.
 *
 * Run:  node Gadgets/CoordPicker-harness/map_tests.js
 *       node Gadgets/CoordPicker-harness/map_tests.js --live   (asks Esri)
 *
 * The case: Six Flags Qiddiya, where World Imagery stops at zoom 17 and 18+
 * are grey "Map data not yet available" tiles.
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );

const realFetch = global.fetch;
const mapMod = require( path.join( __dirname, '../CoordPicker/coord-picker-map.js' ) );

const QIDDIYA = [ 24.587398, 46.333077 ];

let passed = 0;
async function test( name, fn ) {
	try {
		await fn();
		passed++;
		console.log( 'PASS  ' + name );
	} catch ( e ) {
		console.log( 'FAIL  ' + name + '\n      ' + e.message );
		process.exitCode = 1;
	}
}

// A fake tilemap: real imagery to `depth`, nothing below it.
let asked = [];
function fakeService( depth, fail ) {
	global.fetch = ( url ) => {
		asked.push( url );
		if ( fail ) { return Promise.reject( new Error( 'offline' ) ); }
		const z = Number( /tilemap\/(\d+)\//.exec( url )[ 1 ] );
		return Promise.resolve( { ok: true, json: () => Promise.resolve( { valid: true, data: [ z <= depth ? 1 : 0 ] } ) } );
	};
}

( async () => {
	await test( 'tileAt matches the slippy-map scheme', async () => {
		// Checked against Esri: this tile at z17 is real imagery, at z18 grey.
		assert.deepStrictEqual( mapMod.tileAt( QIDDIYA[ 0 ], QIDDIYA[ 1 ], 17 ), { x: 82405, y: 56295 } );
	} );

	await test( 'walks down from 19 to the first real tile', async () => {
		asked = [];
		fakeService( 17 );
		assert.strictEqual( await mapMod.imageryZoom( QIDDIYA[ 0 ], QIDDIYA[ 1 ] ), 17 );
		assert.deepStrictEqual( asked.map( ( u ) => /tilemap\/(\d+)/.exec( u )[ 1 ] ), [ '19', '18', '17' ] );
		assert.ok( asked[ 2 ].endsWith( '/tilemap/17/56295/82405/1/1' ), asked[ 2 ] );
	} );

	await test( 'asked once per area', async () => {
		asked = [];
		assert.strictEqual( await mapMod.imageryZoom( QIDDIYA[ 0 ] + 0.001, QIDDIYA[ 1 ] + 0.001 ), 17 );
		assert.strictEqual( asked.length, 0 );
	} );

	await test( 'full coverage costs one request', async () => {
		asked = [];
		fakeService( 19 );
		assert.strictEqual( await mapMod.imageryZoom( 51.405064, -0.51538 ), 19 );
		assert.strictEqual( asked.length, 1 );
	} );

	await test( 'an unreachable service leaves the layer as it was', async () => {
		fakeService( 0, true );
		assert.strictEqual( await mapMod.imageryZoom( -33.9, 18.4 ), 19 );
	} );

	// A fake Wayback: four releases, three distinct tiles here, of which two
	// are the same capture reprocessed. Release numbers aren't in date order.
	const BEGEMOT = [ 44.586733, 38.053429 ];
	function fakeWayback( opts ) {
		const titles = { 40: '2026-01-29', 7: '2020-04-29', 55: '2017-06-14', 10: '2014-02-20' };
		// The release each one's tile first appeared in.
		const select = { 40: 40, 7: 55, 55: 55, 10: 10 };
		// 40 and 55 are distinct tiles of one capture, 55 the deeper; 10 is older.
		const captured = { 40: 1468368000000, 55: 1468368000000, 10: 1373000000000 };
		const depth = { 40: 18, 55: 19, 10: 17 };
		global.fetch = ( url ) => {
			asked.push( url );
			const json = ( j ) => Promise.resolve( { ok: true, json: () => Promise.resolve( j ) } );
			if ( url.endsWith( 'waybackconfig.json' ) ) {
				const conf = {};
				Object.keys( titles ).forEach( ( k ) => {
					conf[ k ] = { itemTitle: 'World Imagery (Wayback ' + titles[ k ] + ')',
						metadataLayerUrl: 'https://meta.test/' + k };
				} );
				return json( conf );
			}
			let m = /tilemap\/(\d+)\/17\//.exec( url );
			if ( m ) {
				if ( opts && opts.failAt === Number( m[ 1 ] ) ) { return Promise.reject( new Error( 'offline' ) ); }
				if ( opts && opts.emptyAt && titles[ m[ 1 ] ] <= titles[ opts.emptyAt ] ) {
					return json( { data: [ 0 ], select: [ Number( m[ 1 ] ) ] } );
				}
				return json( { data: [ 1 ], select: [ select[ m[ 1 ] ] ] } );
			}
			m = /meta\.test\/(\d+)\/6\/query/.exec( url );
			if ( m ) {
				if ( opts && opts.slowDate === Number( m[ 1 ] ) ) { return new Promise( () => {} ); }
				return json( { features: [ { attributes: { SRC_DATE2: captured[ m[ 1 ] ],
					NICE_DESC: 'Vantor', MaxMapLevel: depth[ m[ 1 ] ] } } ] } );
			}
			return Promise.reject( new Error( 'unexpected ' + url ) );
		};
	}

	await test( 'history: settles every release from a few answers', async () => {
		asked = [];
		fakeWayback();
		const list = await mapMod.waybackHistory( BEGEMOT[ 0 ], BEGEMOT[ 1 ] );
		const walked = asked.filter( ( u ) => u.includes( '/tilemap/' ) ).map( ( u ) => /tilemap\/(\d+)/.exec( u )[ 1 ] );
		// One a year (40, 7, 55, 10); 7 answering 55 settles it.
		assert.deepStrictEqual( walked.sort(), [ '10', '40', '55', '7' ] );
		// 7 is 55's tile; 40 and 55 are one capture, and 55 goes deeper.
		assert.deepStrictEqual( list.map( ( e ) => e.release ), [ 55, 10 ] );
		assert.deepStrictEqual( list[ 0 ], { release: 55, published: '2017-06-14',
			captured: 1468368000000, provider: 'Vantor', maxZoom: 19 } );
		assert.strictEqual( list[ 1 ].published, '2014-02-20' );
		assert.ok( asked.some( ( u ) => u.startsWith( 'https://meta.test/10/6/query' ) && u.includes( 'geometry=38.053429,44.586733' ) ) );
	} );

	await test( 'history: asked once per area', async () => {
		asked = [];
		await mapMod.waybackHistory( BEGEMOT[ 0 ] + 0.001, BEGEMOT[ 1 ] + 0.001 );
		assert.strictEqual( asked.length, 0 );
	} );

	await test( 'history: an unanswered release leaves the rest of the list', async () => {
		asked = [];
		fakeWayback( { failAt: 10 } );
		const list = await mapMod.waybackHistory( -33.9, 18.4 );
		assert.deepStrictEqual( list.map( ( e ) => e.release ), [ 55 ] );
	} );

	await test( 'history: a date slower than the wait is left undated', async () => {
		fakeWayback( { slowDate: 10 } );
		const t0 = Date.now();
		const list = await mapMod.waybackHistory( 20, 20 );
		assert.ok( Date.now() - t0 < 4000 );
		assert.deepStrictEqual( list.map( ( e ) => [ e.release, e.captured ] ), [ [ 55, 1468368000000 ], [ 10, null ] ] );
	} );

	await test( 'history: stops where the archive has no imagery', async () => {
		asked = [];
		fakeWayback( { emptyAt: 55 } );
		const list = await mapMod.waybackHistory( 10, 10 );
		assert.deepStrictEqual( list.map( ( e ) => e.release ), [ 40 ] );
	} );

	if ( process.argv.includes( '--live' ) && realFetch ) {
		await test( 'live: Wayback has Begemot from before 2015', async () => {
			global.fetch = realFetch;
			// A fresh copy: the fake release list above is cached in the module.
			const file = path.join( __dirname, '../CoordPicker/coord-picker-map.js' );
			delete require.cache[ require.resolve( file ) ];
			const t0 = Date.now();
			const list = await require( file ).waybackHistory( 44.586733 + 0.01, 38.053429 + 0.01 );
			assert.ok( list.length >= 5, list.length + ' captures' );
			const oldest = list[ list.length - 1 ];
			console.log( '      ' + list.length + ' captures in ' + ( Date.now() - t0 ) + ' ms, ' +
				list.filter( ( e ) => e.captured === null ).length + ' undated; oldest ' +
				( oldest.captured ? new Date( oldest.captured ).toISOString().slice( 0, 10 ) : 'before ' + oldest.published ) );
			assert.ok( oldest.captured === null ? oldest.published < '2015' : oldest.captured < Date.UTC( 2015, 0, 1 ) );
		} );
	}

	if ( process.argv.includes( '--live' ) && realFetch ) {
		await test( 'live: Esri agrees Qiddiya stops at 17', async () => {
			global.fetch = realFetch;
			assert.strictEqual( await mapMod.imageryZoom( QIDDIYA[ 0 ] + 0.02, QIDDIYA[ 1 ] + 0.02 ), 17 );
		} );
	}

	console.log( '\n' + passed + ' passed' );
} )();
