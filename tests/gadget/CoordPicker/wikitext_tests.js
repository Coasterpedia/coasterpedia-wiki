/*
 * Offline checks for coord-picker-wikitext.js.
 *
 * Run:  node Gadgets/CoordPicker-harness/wikitext_tests.js
 *
 * On the wiki both files are listed on the CoordPickerDialog line, so
 * require( './relocate-wikitext.js' ) resolves; here it is redirected to
 * Relocate's copy.
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );
const Module = require( 'module' );

const resolve = Module._resolveFilename;
Module._resolveFilename = function ( request, parent, ...rest ) {
	if ( request === './relocate-wikitext.js' ) {
		return path.join( __dirname, '../Relocate/relocate-wikitext.js' );
	}
	return resolve.call( this, request, parent, ...rest );
};
const cp = require( '../CoordPicker/coord-picker-wikitext.js' );

let passed = 0;
function check( name, fn ) {
	try {
		fn();
		passed++;
		console.log( 'PASS  ' + name );
	} catch ( e ) {
		console.log( 'FAIL  ' + name + '\n      ' + e.message );
		process.exitCode = 1;
	}
}

const RIDE = `{{Infobox ride
|name         = Vertigo
|park         = [[Adventure Island (UK)|Adventure Island]]
|location     = Southend-on-Sea, Essex, England
|country      = UK
|status       = operating
}}
'''Vertigo''' is a ride.`;

const EMPTY_SLOTS = `{{Infobox roller coaster
|name       = Rage
|park       = [[Adventure Island (UK)|Adventure Island]]
|coord_lat  =
|coord_long =
|status     = operating
}}`;

const HAS = `{{Infobox water slide
|name       = Splash
|coord_lat  = 51.5
|coord_long = 0.7
}}`;

const TWO = `{{Infobox ride
|name = Twin A
|park = [[Adventure Island (UK)|Adventure Island]]
}}
{{Infobox ride
|name = Twin B
|park = [[Other Park]]
}}`;

const PARK = `{{Infobox amusement park
|name            = Adventure Island
|location        = Southend On Sea, Essex, England
|country         = UK
|status          = operating
}}
[[File:X.jpg|thumb]]`;

check( 'formatCoord: six places, no trailing zeros', function () {
	assert.strictEqual( cp.formatCoord( 51.53412049 ), '51.53412' );
	assert.strictEqual( cp.formatCoord( -0.1234567 ), '-0.123457' );
	assert.strictEqual( cp.formatCoord( 0.0000001 ), '0' );
} );

check( 'a missing slot goes in after location, in the layout around it', function () {
	const t = cp.locate( RIDE, { kind: 'ride', park: 'Adventure Island (UK)' } );
	assert.ok( !t.error );
	const out = cp.apply( RIDE, t, 51.5341, 0.71 );
	assert.ok( out.includes(
		'|location     = Southend-on-Sea, Essex, England\n' +
		'|coord_lat    = 51.5341\n' +
		'|coord_long   = 0.71\n' +
		'|country      = UK' ), out );
	assert.ok( out.endsWith( "}}\n'''Vertigo''' is a ride." ) );
} );

check( 'empty slots are filled where they stand', function () {
	const t = cp.locate( EMPTY_SLOTS, { kind: 'coaster', park: 'Adventure Island (UK)' } );
	const out = cp.apply( EMPTY_SLOTS, t, 51.53, 0.715 );
	assert.strictEqual( out, EMPTY_SLOTS
		.replace( '|coord_lat  =\n', '|coord_lat  = 51.53\n' )
		.replace( '|coord_long =\n', '|coord_long = 0.715\n' ) );
} );

check( 'existing values are reported, and replaced on apply', function () {
	const t = cp.locate( HAS, { kind: 'slide', park: 'X' } );
	assert.strictEqual( t.lat, '51.5' );
	assert.strictEqual( t.lon, '0.7' );
	const out = cp.apply( HAS, t, 1, 2 );
	assert.ok( out.includes( '|coord_lat  = 1\n|coord_long = 2\n' ), out );
} );

check( 'two infoboxes: the one whose park links here', function () {
	const t = cp.locate( TWO, { kind: 'ride', park: 'Adventure_Island_(UK)' } );
	assert.ok( !t.error, t.error );
	const out = cp.apply( TWO, t, 1, 2 );
	assert.ok( /Twin A\n\|park = \[\[Adventure Island \(UK\)\|Adventure Island\]\]\n\|coord_lat = 1\n\|coord_long = 2\n\}\}/.test( out ), out );
	assert.ok( out.endsWith( '|park = [[Other Park]]\n}}' ) );
} );

check( 'two infoboxes, neither here: refused', function () {
	assert.strictEqual( cp.locate( TWO, { kind: 'ride', park: 'Elsewhere' } ).error, 'several' );
} );

check( 'no infobox: refused', function () {
	assert.strictEqual( cp.locate( "'''Text''' only.", { kind: 'ride', park: 'X' } ).error, 'noinfobox' );
} );

check( 'the park row writes the park infobox, never an attraction one', function () {
	const t = cp.locate( PARK, { kind: 'park', park: 'Adventure Island' } );
	const out = cp.apply( PARK, t, 51.5329, 0.7158 );
	assert.ok( out.includes( '|location        = Southend On Sea, Essex, England\n' +
		'|coord_lat       = 51.5329\n|coord_long      = 0.7158\n' ), out );
	assert.strictEqual( cp.locate( RIDE, { kind: 'park', park: 'X' } ).error, 'noinfobox' );
} );

check( 'the Infobox coaster redirect counts', function () {
	const text = '{{Infobox coaster\n|name = A\n}}';
	assert.ok( !cp.locate( text, { kind: 'coaster', park: 'X' } ).error );
} );

check( 'linkTarget reads the target, not the label', function () {
	assert.strictEqual( cp.linkTarget( '[[adventure_Island (UK)|Adventure Island]]' ), 'Adventure Island (UK)' );
	assert.strictEqual( cp.linkTarget( 'Plain text' ), '' );
} );

const PAST = `{{Infobox ride
|name       = Waltzer
|coord_lat  = 51.53
|coord_long = 0.71
}}
{{Infobox past
|park       = [[Old Park]]
|coord_lat  = 52.1234567
|coord_long = -1.5
}}`;

check( 'locateByCoord: the block whose coordinate was clicked, past ones included', function () {
	const t = cp.locateByCoord( PAST, 52.123457, -1.5 );
	assert.ok( !t.error, t.error );
	assert.strictEqual( t.lat, '52.1234567' );
	const out = cp.apply( PAST, t, 52.2, -1.6 );
	assert.ok( out.includes( '|park       = [[Old Park]]\n|coord_lat  = 52.2\n|coord_long = -1.6\n' ), out );
	assert.ok( out.startsWith( '{{Infobox ride\n|name       = Waltzer\n|coord_lat  = 51.53\n' ) );
} );

check( 'locateByCoord: a coordinate nothing has any more is "changed"', function () {
	assert.strictEqual( cp.locateByCoord( PAST, 51.54, 0.71 ).error, 'changed' );
} );

check( 'locateByCoord: two blocks with the same coordinate are refused', function () {
	const twice = PAST.replace( '52.1234567', '51.53' ).replace( '-1.5', '0.71' );
	assert.strictEqual( cp.locateByCoord( twice, 51.53, 0.71 ).error, 'several' );
} );

console.log( '\n' + passed + ' passed' );
