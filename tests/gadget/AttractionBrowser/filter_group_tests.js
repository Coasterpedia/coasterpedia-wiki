/*
 * Offline checks for attraction-browser-filter-group.vue's collapsed summary.
 *
 * Run:  node Gadgets/AttractionsBrowser-harness/filter_group_tests.js
 *
 * Collapsed, the head is the only thing saying what the group is filtering by,
 * and the two states that matter are the ones you cannot see in a screenshot of
 * a working panel: more selections than the head can name, and a selection that
 * arrives from a URL before the options it would be named by have loaded.
 *
 * Only the <script> block is evaluated -- the template is not compiled, so a
 * broken template still passes here. The last test is the cheap stand-in: it
 * checks that everything the template binds actually comes back from setup().
 */
'use strict';
const assert = require( 'assert' );
const fs     = require( 'fs' );
const path   = require( 'path' );

const vue = {
	defineComponent: ( o ) => o,
	ref:      ( v ) => ( { value: v } ),
	computed: ( fn ) => ( { get value() { return fn(); } } ),
	watch:    () => {},
};

const SRC = path.join( __dirname, '../AttractionsBrowser/attraction-browser-filter-group.vue' );
const src    = fs.readFileSync( SRC, 'utf8' );
const script = src.match( /<script>([\s\S]*)<\/script>/ )[ 1 ];
const mod    = { exports: {} };
new Function( 'module', 'exports', 'require', script )( mod, mod.exports, ( name ) => {
	if ( name === 'vue' ) return vue;
	if ( name === '@wikimedia/codex' ) {
		return { CdxSearchInput: {}, CdxCheckbox: {}, CdxSelect: {} };
	}
	if ( name === './attraction-browser-collapse.js' ) return require( '../AttractionsBrowser/attraction-browser-collapse.js' );
	throw new Error( 'unexpected require: ' + name );
} );
const component = mod.exports;

// Ordered by count, the way the module sends them and the way the open group
// lists them.
const COUNTRIES = [
	{ value: 'usa',     label: 'USA',            count: 1448 },
	{ value: 'uk',      label: 'UK',             count: 492 },
	{ value: 'germany', label: 'Germany',        count: 284 },
	{ value: 'nl',      label: 'The Netherlands', count: 96 },
];

function mount( overrides ) {
	const props = Object.assign( {
		label:        'Country',
		options:      COUNTRIES,
		modelValue:   [],
		searchable:   true,
		initialLimit: 10,
		hasHistory:   false,
		historyMode:  'both',
		historyCounts: null,
	}, overrides );
	const api  = component.setup( props, { emit: () => {} } );
	const view = new Proxy( api, {
		get( target, key ) {
			const v = target[ key ];
			return ( v && typeof v === 'object' && 'value' in v ) ? v.value : v;
		}
	} );
	return { props, api, view };
}

let passed = 0, failed = 0;
function test( name, fn ) {
	try { fn(); passed++; } catch ( e ) {
		failed++;
		console.log( '  FAIL: ' + name + '\n    ' + e.message );
	}
}

test( 'an untouched group summarises nothing', () => {
	assert.strictEqual( mount( {} ).view.selectedSummary, '' );
} );

test( 'one selection is named in full', () => {
	assert.strictEqual( mount( { modelValue: [ 'uk' ] } ).view.selectedSummary, 'UK' );
} );

test( 'three selections name one and count the rest', () => {
	const { view } = mount( { modelValue: [ 'uk', 'germany', 'nl' ] } );
	assert.strictEqual( view.selectedSummary, 'UK +2' );
} );

test( 'the one named is the first in the list, not the first ticked', () => {
	// Both orders are defensible; the list's own is the one the reader sees when
	// they open the group, so the head and the body agree.
	const { view } = mount( { modelValue: [ 'nl', 'usa' ] } );
	assert.strictEqual( view.selectedSummary, 'USA +1' );
} );

test( 'a selection that arrives before its options counts instead of guessing', () => {
	// ?country=uk&country=usa renders this group before fetchOptions resolves.
	// The URL parser lowercases, so naming the raw value would print 'uk'.
	const { view } = mount( { options: [], modelValue: [ 'uk', 'usa' ] } );
	assert.strictEqual( view.selectedSummary, '2 selected' );
} );

test( 'a value with no matching option still counts towards the rest', () => {
	// A stale URL naming a country the current query has no rows for: the one
	// that can be named leads, and the count stays honest about the other.
	const { view } = mount( { modelValue: [ 'uk', 'atlantis' ] } );
	assert.strictEqual( view.selectedSummary, 'UK +1' );
} );

// The search box is gated on there being options the list is not already
// showing. Four countries under a limit of ten means the box searches a list
// you can read in full, which is a control asking to be operated for nothing.
test( 'a group showing every option offers no search box', () => {
	assert.strictEqual( mount( {} ).view.showSearch, false );
} );

test( 'a group with hidden options offers one', () => {
	assert.strictEqual( mount( { initialLimit: 2 } ).view.showSearch, true );
} );

test( 'a group that is not searchable never offers one', () => {
	const { view } = mount( { searchable: false, initialLimit: 2 } );
	assert.strictEqual( view.showSearch, false );
} );

test( 'the box stays once typing narrows the list under the limit', () => {
	// hasMore is false while a query is running, so gating on it alone would
	// pull the box out from under the cursor at the first keystroke.
	const { api, view } = mount( { initialLimit: 2 } );
	api.searchQuery.value = 'ger';
	assert.strictEqual( view.hasMore, false, 'a query suppresses hasMore' );
	assert.strictEqual( view.showSearch, true );
} );

test( 'the box stays while the full list is expanded', () => {
	// 566 products listed in full is exactly when searching is the point.
	const { api, view } = mount( { initialLimit: 2 } );
	api.showAll.value = true;
	assert.strictEqual( view.showSearch, true );
} );

// ── Order ───────────────────────────────────────────────────────────────────
//
// No localStorage in Node, so the stored order reads as empty unless a store is
// lent for the call, which is also what private mode looks like in a browser.
function withStorage( initial, fn ) {
	const store = Object.assign( {}, initial );
	global.localStorage = {
		getItem:    ( k ) => ( k in store ? store[ k ] : null ),
		setItem:    ( k, v ) => { store[ k ] = String( v ); },
		removeItem: ( k ) => { delete store[ k ]; },
	};
	try { return fn( store ); } finally { delete global.localStorage; }
}

const labels = ( opts ) => opts.map( ( o ) => o.label );

test( 'a group starts most common first, in the order the module sent', () => {
	const { view } = mount( { initialLimit: 2 } );
	assert.strictEqual( view.order, 'count' );
	assert.deepStrictEqual( labels( view.visibleOptions ), [ 'USA', 'UK' ] );
} );

test( 'A–Z lists every option alphabetically, past the top ten', () => {
	const { api, view } = mount( { initialLimit: 2 } );
	api.setOrder( 'az' );
	assert.deepStrictEqual( labels( view.visibleOptions ),
		[ 'Germany', 'The Netherlands', 'UK', 'USA' ] );
	assert.strictEqual( view.hasMore, false, 'nothing is held back, so no "+ more"' );
	assert.strictEqual( view.hiddenCount, 0 );
} );

test( 'A–Z puts numbers in counting order and Unknown last', () => {
	const options = [
		{ value: 'Unknown',      label: 'Unknown',      count: 900 },
		{ value: 'boomerang 10', label: 'Boomerang 10', count: 5 },
		{ value: 'arrow',        label: 'arrow',        count: 3 },
		{ value: 'boomerang 2',  label: 'Boomerang 2',  count: 50 },
	];
	const { api, view } = mount( { options, initialLimit: 2 } );
	api.setOrder( 'az' );
	assert.deepStrictEqual( labels( view.visibleOptions ),
		[ 'arrow', 'Boomerang 2', 'Boomerang 10', 'Unknown' ] );
} );

test( 'two products with one name sit in their makers\' order', () => {
	const options = [
		{ value: 'b', label: 'Junior Coaster', hint: 'Zierer',  count: 40 },
		{ value: 'a', label: 'Junior Coaster', hint: 'Vekoma',  count: 30 },
		{ value: 'c', label: 'Wild Mouse',     hint: 'Mack',    count: 20 },
	];
	const { api, view } = mount( { options, initialLimit: 2 } );
	api.setOrder( 'az' );
	assert.deepStrictEqual( view.visibleOptions.map( ( o ) => o.value ), [ 'a', 'b', 'c' ] );
} );

test( 'A–Z does not reorder the options it was given', () => {
	const { api } = mount( { initialLimit: 2 } );
	api.setOrder( 'az' );
	assert.deepStrictEqual( labels( COUNTRIES ), [ 'USA', 'UK', 'Germany', 'The Netherlands' ] );
} );

test( 'back to most common restores the top ten and its "+ more"', () => {
	const { api, view } = mount( { initialLimit: 2 } );
	api.setOrder( 'az' );
	api.setOrder( 'count' );
	assert.deepStrictEqual( labels( view.visibleOptions ), [ 'USA', 'UK' ] );
	assert.strictEqual( view.hasMore, true );
} );

test( 'the collapsed summary names the first in the order the group shows', () => {
	const { api, view } = mount( { modelValue: [ 'usa', 'germany' ], initialLimit: 2 } );
	assert.strictEqual( view.selectedSummary, 'USA +1' );
	api.setOrder( 'az' );
	assert.strictEqual( view.selectedSummary, 'Germany +1' );
} );

test( 'the order control shows only on lists longer than the top ten', () => {
	assert.strictEqual( mount( {} ).view.showOrder, false );
	const { api, view } = mount( { initialLimit: 2 } );
	assert.strictEqual( view.showOrder, true );
	api.setOrder( 'az' );
	assert.strictEqual( view.showOrder, true, 'still there to switch back' );
	api.searchQuery.value = 'zzz';
	assert.strictEqual( view.showOrder, true, 'a query with no matches keeps it too' );
} );

test( 'it shows on a long list that is not searchable', () => {
	assert.strictEqual( mount( { searchable: false, initialLimit: 2 } ).view.showOrder, true );
} );

test( 'the search box stays in A–Z, where every option is in view', () => {
	const { api, view } = mount( { initialLimit: 2 } );
	api.setOrder( 'az' );
	assert.strictEqual( view.showSearch, true );
} );

test( 'A–Z is remembered per group, and most common is the absence of it', () => {
	withStorage( {}, ( store ) => {
		const { api } = mount( { initialLimit: 2 } );
		api.setOrder( 'az' );
		assert.deepStrictEqual( JSON.parse( store[ 'ab-filter-order' ] ), { Country: 'az' } );
		assert.strictEqual( mount( {} ).view.order, 'az', 'the next mount of Country' );
		assert.strictEqual( mount( { label: 'Manufacturer' } ).view.order, 'count' );
		api.setOrder( 'count' );
		assert.ok( !( 'ab-filter-order' in store ), 'nothing left to remember' );
	} );
} );

test( 'unreadable storage leaves the group most common first', () => {
	withStorage( { 'ab-filter-order': 'not json' }, () => {
		assert.strictEqual( mount( {} ).view.order, 'count' );
	} );
} );

// ── Where a group starts ────────────────────────────────────────────────────
//
// No window in Node, so these run as a desktop unless one is lent for the call.
function onPhone( fn ) {
	global.window = { matchMedia: () => ( { matches: true } ) };
	try { return fn(); } finally { delete global.window; }
}

test( 'a group starts open on a desktop', () => {
	assert.strictEqual( mount( {} ).view.collapsed, false );
} );

test( 'a group the config marks collapsed starts shut', () => {
	assert.strictEqual( mount( { startCollapsed: true } ).view.collapsed, true );
} );

test( 'unless it arrives set, because the reader came to adjust it', () => {
	const { view } = mount( { startCollapsed: true, modelValue: [ 'uk' ] } );
	assert.strictEqual( view.collapsed, false );
} );

test( 'a phone shuts every group, set or not', () => {
	// The head's summary carries a selection there instead.
	onPhone( () => {
		assert.strictEqual( mount( {} ).view.collapsed, true );
		assert.strictEqual( mount( { startCollapsed: true, modelValue: [ 'uk' ] } ).view.collapsed, true );
	} );
} );

test( 'setup() returns everything the template binds to', () => {
	const template = src.match( /<template>([\s\S]*?)<\/template>/ )[ 1 ];
	const returned = component.setup( mount( {} ).props, { emit: () => {} } );
	// Interpolations only -- {{ foo }} and {{ foo.bar }} -- which is enough to
	// catch a computed added to the template and forgotten in the return. A
	// v-for alias is scoped to its loop and comes from nowhere else, so it is
	// not something setup() owes the template.
	const locals = new Set(
		[ ...template.matchAll( /v-for="\(?\s*([A-Za-z_$][A-Za-z0-9_$]*)/g ) ].map( ( m ) => m[ 1 ] )
	);
	const bound = new Set(
		[ ...template.matchAll( /\{\{\s*([A-Za-z_$][A-Za-z0-9_$]*)/g ) ]
			.map( ( m ) => m[ 1 ] )
			.filter( ( k ) => !locals.has( k ) )
	);
	assert.ok( bound.has( 'selectedSummary' ), 'expected the summary to be in the template' );
	for ( const key of bound ) {
		if ( key in returned || key in component.props ) continue;
		assert.fail( 'template binds {{ ' + key + ' }}, which setup() does not return' );
	}
} );

test( 'Clear empties the group and hands focus to its toggle', () => {
	// Clear removes itself from the page; without this focus falls to <body>.
	const emitted = [];
	let focused = false;
	const api = component.setup( mount( { modelValue: [ 'operating' ] } ).props,
		{ emit: ( name, payload ) => emitted.push( [ name, payload ] ) } );
	api.headEl.value = { focus: () => { focused = true; } };
	api.clear();
	assert.deepStrictEqual( emitted, [ [ 'update:modelValue', [] ] ] );
	assert.ok( focused, 'the toggle took focus' );
} );

console.log( '\n' + passed + ' passed, ' + failed + ' failed' );
process.exit( failed === 0 ? 0 : 1 );
