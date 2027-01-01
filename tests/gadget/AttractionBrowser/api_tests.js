/*
 * Offline checks for attraction-browser-api.js.
 *
 * Run:  node Gadgets/AttractionsBrowser-harness/api_tests.js
 *
 * buildFilterParams is what turns sidebar state into module arguments, so a
 * config walk that cannot see inside a product block fails here in exactly the
 * way it fails on the wiki: the box stays ticked, the chip stays drawn, and the
 * result count never moves.
 */
'use strict';
const assert = require( 'assert' );

// api.js builds an mw.Api at load time.
global.mw = { Api: function () { this.get = () => Promise.resolve( {} ); } };

const { buildFilterParams, listFiltersOf, listKey } =
	require( '../AttractionsBrowser/attraction-browser-api.js' );

const config = {
	filters: [
		{ type: 'list', columns: [ 'Class' ], label: 'Class' },
		{
			type: 'product',
			subFilters: [
				{ type: 'list', columns: [ 'Manufacturer' ], argKey: 'manufacturer', label: 'Manufacturer' },
				{ type: 'list', columns: [ 'Product' ], argKey: 'product', label: 'Product' },
				{ type: 'list', columns: [ 'Product_Variant' ], argKey: 'product_variant', label: 'Variant' },
			],
		},
		{ type: 'range', column: 'Height', label: 'Height' },
	],
};

const state = {
	status: new Set(),
	countries: [],
	states: [],
	nameSearch: '',
	listFilters: {
		class: [ 'roller' ],
		manufacturer: [ 'vekoma' ],
		product: [ 'boomerang (vekoma product)' ],
		product_variant: [ 'custom' ],
	},
	rangeFilters: {},
	historyModes: {},
};

let passed = 0;
function eq( a, b, msg ) { assert.strictEqual( a, b, msg ); passed++; }

const params = buildFilterParams( state, config );

eq( params.class, 'roller', 'an ordinary list filter reaches the module' );
eq( params.manufacturer, 'vekoma', 'so does a product block\'s manufacturer level' );
eq( params.product, 'boomerang (vekoma product)', 'and its product level' );
eq( params.product_variant, 'custom', 'and its variant level' );

const keys = listFiltersOf( config ).map( listKey ).join( ',' );
eq( keys, 'class,manufacturer,product,product_variant',
	'the walk yields the block\'s three levels alongside ordinary filters' );

// A config with no product block must be untouched by the flattening.
eq( listFiltersOf( { filters: [ { type: 'list', columns: [ 'Class' ] } ] } ).length, 1,
	'a config without a product block walks exactly as before' );

// ── Search scope ────────────────────────────────────────────────────────────
// The scope qualifies a query, so it must not travel without one: sent alone it
// would be a filter nothing in the UI can see, silently subtracting rows.

const searching = Object.assign( {}, state, { nameSearch: 'flamingo land' } );

eq( buildFilterParams( searching, config ).q_scope, undefined,
	'the default scope is not sent' );
eq( buildFilterParams(
	Object.assign( {}, searching, { searchScope: 'both' } ), config ).q_scope, undefined,
	'an explicit "both" is still the default and is not sent' );
eq( buildFilterParams(
	Object.assign( {}, searching, { searchScope: 'current' } ), config ).q_scope, 'current',
	'a narrowed scope reaches the module' );
eq( buildFilterParams(
	Object.assign( {}, state, { searchScope: 'current' } ), config ).q_scope, undefined,
	'a scope with an empty search box is not sent' );

console.log( passed + ' passed, 0 failed' );
