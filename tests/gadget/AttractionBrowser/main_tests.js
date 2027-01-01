/*
 * Smoke test for attraction-browser-main.vue's setup().
 *
 * Run:  node Gadgets/AttractionsBrowser-harness/main_tests.js
 *
 * This exists because setup() had never been executed by anything. `node
 * --check` validates syntax and passes happily on a watcher placed above the
 * const it reads, or on a spread of a property that does not exist yet — both
 * of which shipped and broke the browser at runtime:
 *
 *     ReferenceError: Cannot access 'statusOptions' before initialization
 *     TypeError: Spread syntax requires ...iterable not be null or undefined
 *
 * Both are temporal-dead-zone and first-run-state faults, invisible until
 * something calls setup(). So: call setup().
 *
 * Deliberately shallow. It does not fetch, mount or render — the template is
 * never compiled, so a broken template still passes here. What it does assert
 * is that setup() survives being called against empty pre-config state, and
 * that everything the template reads is actually in the returned object.
 */
'use strict';
const assert = require( 'assert' );
const fs     = require( 'fs' );
const path   = require( 'path' );

// ── Shims ───────────────────────────────────────────────────────────────────
// Watchers run their getter immediately so a fault in one surfaces here rather
// than on the first real change. Vue itself defers until flush, but running the
// getter now is exactly the check we want: it is where both shipped bugs lived.
const watcherGetters = [];

const vue = {
	defineComponent: ( o ) => o,
	ref:      ( v ) => ( { value: v } ),
	reactive: ( o ) => o,
	computed: ( fn ) => ( { get value() { return fn(); } } ),
	nextTick: ( fn ) => { if ( fn ) fn(); },
	onMounted:   () => {},
	onUnmounted: () => {},
	watch: ( src ) => {
		if ( typeof src === 'function' ) {
			watcherGetters.push( src );
			src();
		}
	},
};

const codex = new Proxy( {}, { get: () => ( {} ) } );

const api = {
	fetchConfig:   () => new Promise( () => {} ),
	fetchOptions:  () => new Promise( () => {} ),
	fetchResults:  () => new Promise( () => {} ),
	listFiltersOf: ( cfg ) => ( cfg && cfg.filters || [] ).filter( f => f.type === 'list' ),
	listKey:       ( f ) => f.argKey || ( f.columns ? f.columns[ 0 ].toLowerCase() : f.column ),
};

global.mw = {
	config: { get: () => '/w' },
	cookie: { get: () => '' },
	// Signed in, with the upload right: what the Add a photo button asks.
	user:   { getRights: () => Promise.resolve( [ 'edit', 'upload' ] ) },
	util:   { getUrl: ( t ) => '/wiki/' + t },
	// setup() both fires and subscribes to coasterpedia.units.changed.
	hook:   () => ( { fire: () => {}, add: () => {} } ),
};
global.window = {
	location: { search: '' },
	matchMedia: () => ( { matches: false } ),
};
global.document = {
	addEventListener:    () => {},
	removeEventListener: () => {},
	querySelectorAll:    () => [],
	visibilityState:     'visible',
};
global.URLSearchParams = URLSearchParams;

function load( file, extraRequire ) {
	const src    = fs.readFileSync( path.join( __dirname, '../AttractionsBrowser/', file ), 'utf8' );
	const script = src.match( /<script>([\s\S]*)<\/script>/ )[ 1 ];
	const mod    = { exports: {} };
	new Function( 'module', 'exports', 'require', script )( mod, mod.exports, ( name ) => {
		if ( name === 'vue' ) return vue;
		if ( name === '@wikimedia/codex' ) return codex;
		if ( name === './attraction-browser-api.js' ) return api;
		if ( extraRequire && extraRequire[ name ] ) return extraRequire[ name ];
		if ( /\.vue$/.test( name ) ) return {};
		throw new Error( 'unexpected require: ' + name );
	} );
	return mod.exports;
}

const component = load( 'attraction-browser-main.vue' );

let passed = 0, failed = 0;
function test( name, fn ) {
	try { fn(); passed++; console.log( '  ok  ' + name ); }
	catch ( e ) { failed++; console.log( ' FAIL ' + name + '\n       ' + e.message ); }
}

// ── The regression this file was written for ────────────────────────────────

test( 'setup() runs against empty pre-config state', () => {
	// The real first moment of the component's life: config has not resolved, so
	// `filters` is still reactive({}) and every options ref is empty. Anything
	// that assumes a populated filter object blows up right here.
	assert.doesNotThrow( () => component.setup( { configName: 'coasters' } ) );
} );

test( 'no watcher getter reads a binding before it is initialised', () => {
	// A watch() placed above the const it closes over throws ReferenceError the
	// moment its getter runs. Re-running every getter after setup() returns
	// catches the ordering fault wherever in setup() it happens to sit.
	watcherGetters.length = 0;
	component.setup( { configName: 'coasters' } );
	assert.ok( watcherGetters.length > 0, 'expected at least one getter-style watcher' );
	for ( const g of watcherGetters ) {
		assert.doesNotThrow( g, 'a watcher getter threw on re-run' );
	}
} );

// ── Template contract ───────────────────────────────────────────────────────

test( 'setup() returns everything the template binds to', () => {
	const src = fs.readFileSync(
		path.join( __dirname, '../AttractionsBrowser/attraction-browser-main.vue' ), 'utf8' );
	const template = src.match( /<template>([\s\S]*?)<\/template>\s*\n\s*<script>/ )[ 1 ];
	const returned = component.setup( { configName: 'coasters' } );

	// Every ref="..." in the template must come back from setup(), or the ref is
	// silently null forever and whatever it drives quietly does nothing.
	const refs = [ ...template.matchAll( /\bref="([A-Za-z0-9_]+)"/g ) ].map( m => m[ 1 ] );
	assert.ok( refs.length > 0, 'expected template refs to check' );
	for ( const r of refs ) {
		assert.ok( r in returned, 'template ref="' + r + '" is not returned from setup()' );
	}

	// Spot-check the bindings that have actually broken: the ones the error
	// console named when setup() threw and the return object came back partial.
	for ( const key of [ 'resultTotal', 'statusOptions', 'filters', 'activeChips',
		'filtersOpen', 'setStatusSelection', 'activeFilterCount', 'removeChip', 'clearAll' ] ) {
		assert.ok( key in returned, 'setup() does not return ' + key );
	}
} );

test( 'the per-instance panel id is derived from the config name', () => {
	// Two browsers on one page must not both claim the same aria-controls target.
	const a = component.setup( { configName: 'coasters' } );
	const b = component.setup( { configName: 'parks' } );
	assert.notStrictEqual( a.panelId, b.panelId );
} );

console.log( '\n' + passed + ' passed, ' + failed + ' failed' );
process.exit( failed === 0 ? 0 : 1 );
