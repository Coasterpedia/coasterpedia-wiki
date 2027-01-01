/*
 * Offline checks for the infobox map's lifecycle axis.
 *
 * Run:  node Gadgets/AtlasMap-harness/lifecycle_tests.js
 *
 * The axis is the one thing on this map that means different things on
 * different pages, and getting it wrong is silent: the toggle still works, it
 * just divides the pins somewhere other than where the infobox above it
 * divides the counts. A park company's "Current" is every park it runs that is
 * not defunct -- under construction and standing but not operating included --
 * which is not what "Operating" means anywhere else on the wiki.
 *
 * Module:Maps names which question a scope asks (spec.lifecycle); this checks
 * the gadget answers it.
 */
'use strict';
const assert = require( 'assert' );

// The layer module pulls in the api and chrome layers, which touch mw at load
// time. Nothing under test here needs either, so a shim is enough.
global.mw = {
	Api: function () { return { get: () => Promise.resolve( {} ) }; },
	log: Object.assign( function () {}, { error: function () {} } ),
	util: { getUrl: ( t ) => '/wiki/' + t },
	config: { get: () => null },
	loader: { using: () => Promise.resolve(), load: () => {}, getState: () => 'ready' },
	html: { escape: ( s ) => s },
};
global.document = { createElement: () => ( { style: {}, classList: { add: () => {} } } ) };
global.window = { getComputedStyle: () => ( { getPropertyValue: () => '' } ) };

// codexIcons= on the Gadgets-definition line hands the package a virtual
// icons.json at run time. There is no such file on disk, so stub it.
const Module = require( 'module' );
const realLoad = Module._load;
Module._load = function ( request, parent, isMain ) {
	if ( request === './icons.json' ) { return {}; }
	return realLoad( request, parent, isMain );
};

const InfoboxMap = require( '../AtlasMap/infobox-map-layer.js' );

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

const past = ( row, mode ) => InfoboxMap.isHistoric( row, mode );

// h = 1 is the module saying the point is historic FOR THIS SCOPE, whatever
// the page's own status says: a park the company used to run, a coaster's past
// location.
const runs = ( s ) => ( { t: 'park', s: s } );
const usedToRun = ( s ) => ( { t: 'park', s: s, h: 1 } );

console.log( 'default scope -- Operating / Everything:' );
ok( 'an operating park is current', () => assert.strictEqual( past( runs( 'operating' ) ), false ) );
ok( 'anything else is not', () => {
	[ 'under construction', 'standing but not operating', 'defunct', 'planned' ]
		.forEach( ( s ) => assert.strictEqual( past( runs( s ) ), true, s ) );
} );
ok( 'and the flag overrides an operating status', () =>
	assert.strictEqual( past( usedToRun( 'operating' ) ), true ) );
ok( 'the button says Operating', () =>
	assert.strictEqual( InfoboxMap.lifecycleOf( null ).label, 'Operating' ) );

console.log( '\npark company scope -- Current / Everything:' );
// The counts in Module:Infobox/park company: Current is Owner/Operator matched
// AND Status != defunct. Former is a park it no longer runs, PLUS one it still
// runs that has gone defunct.
ok( 'a park it runs is current unless the park is defunct', () => {
	[ 'operating', 'under construction', 'standing but not operating',
		'planned', 'under refurbishment', 'in storage', 'cancelled' ]
		.forEach( ( s ) => assert.strictEqual( past( runs( s ), 'current' ), false, s ) );
} );
ok( 'a defunct park it still runs counts as former, as the counts have it', () =>
	assert.strictEqual( past( runs( 'defunct' ), 'current' ), true ) );
ok( 'a park it used to run is former whatever the park is doing now', () => {
	[ 'operating', 'defunct' ].forEach( ( s ) =>
		assert.strictEqual( past( usedToRun( s ), 'current' ), true, s ) );
} );
ok( 'a travelling attraction it operates is current on the same rule', () => {
	assert.strictEqual( past( { t: 'coaster', s: 'in storage' }, 'current' ), false );
	assert.strictEqual( past( { t: 'coaster', s: 'defunct' }, 'current' ), true );
} );
ok( 'the button says Current', () =>
	assert.strictEqual( InfoboxMap.lifecycleOf( 'current' ).label, 'Current' ) );

console.log( '\nunknown names:' );
// The gadget and Module:Maps deploy separately, so a payload can name a
// lifecycle this copy of the gadget has never heard of.
ok( 'fall back to the default rather than throwing', () => {
	assert.strictEqual( InfoboxMap.lifecycleOf( 'nonsense' ).label, 'Operating' );
	assert.strictEqual( past( runs( 'operating' ), 'nonsense' ), false );
	assert.strictEqual( past( runs( 'defunct' ), 'nonsense' ), true );
} );

console.log( '\n' + passed + ' checks' + ( process.exitCode ? ', SOME FAILED' : ', ALL PASS' ) );
