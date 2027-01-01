/*
 * Offline checks for add-attractions-dialog.vue: the template compiles, and
 * setup() is driven through a whole run with a fake wiki and a stub map (no
 * Leaflet) against the real Atlantis Marmaris Water Park source.
 *
 * Run:  node Gadgets/AddAttractions-harness/dialog_tests.js
 *
 * Needs the Vue SFC compiler from the ImageWizard harness's node_modules
 * (npm install there once — see its README).
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );
const fs = require( 'fs' );
const Module = require( 'module' );

const REPO = path.resolve( __dirname, '..' );
const HARNESS = path.join( REPO, 'ImageWizard-harness', 'node_modules' );
const { parse, compileTemplate } = require( path.join( HARNESS, '@vue/compiler-sfc' ) );
const vue = require( path.join( HARNESS, 'vue' ) );

const resolve = Module._resolveFilename;
Module._resolveFilename = function ( request, parent, ...rest ) {
	if ( request === './relocate-wikitext.js' ) {
		return path.join( REPO, 'Relocate', 'relocate-wikitext.js' );
	}
	return resolve.call( this, request, parent, ...rest );
};
const aw = require( path.join( REPO, 'AddAttractions', 'add-attractions-wikitext.js' ) );

// ── the wiki ──────────────────────────────────────────────────────────────
const PARK = 'Atlantis Marmaris Water Park';
const ATLANTIS = fs.readFileSync( path.join( __dirname, 'fixtures', 'Atlantis_Marmaris_Water_Park.wikitext' ), 'utf8' );
// A real park (2026-10-03): the table written first, 42 operating
// slides, none with a page yet.
const ZB = 'Zolotaya Bukhta';
const ZOLOTAYA = fs.readFileSync( path.join( __dirname, 'fixtures', 'Zolotaya_Bukhta.wikitext' ), 'utf8' );
let PAGES;
let created;
let edits;
let purged;
let createFail;
const rateLimitOnce = {};
const storage = {};
const ROSTER = [
	{ page: 'Black Hole (Atlantis Marmaris Waterpark)', name: 'Black Hole', lat: '36.8436', lon: '28.2543', section: 'Kids Zone' },
	{ page: 'Wild River (Atlantis Marmaris Water Park)', name: 'Wild River', lat: '', lon: '', section: '' }
];
const PRODUCTS = [
	{ page: 'AquaLoop (WhiteWater West product)', name: 'AquaLoop', maker: '[[WhiteWater West]]' },
	{ page: 'Abyss (Klarer Freizeitanlagen product)', name: 'Abyss', maker: '[[Klarer Freizeitanlagen]]' },
	{ page: 'AquaPlay (WhiteWater West product)', name: 'AquaPlay', maker: '[[WhiteWater West]]' }
];
const VARIANTS = [
	{ parent: 'AquaPlay (WhiteWater West product)', variant: 'AP 100' },
	{ parent: 'AquaPlay (WhiteWater West product)', variant: 'AP 50' }
];
const queries = [];

function reset( parkText ) {
	Object.keys( storage ).forEach( ( k ) => { delete storage[ k ]; } );
	PAGES = { [ PARK ]: parkText || ATLANTIS };
	aw.tableEntries( ATLANTIS ).forEach( ( e ) => { PAGES[ e.title ] = '{{Infobox water slide}}'; } );
	created = [];
	edits = [];
	purged = [];
	createFail = {};
}

global.window = { localStorage: {
	getItem: ( k ) => ( k in storage ? storage[ k ] : null ),
	setItem: ( k, v ) => { storage[ k ] = String( v ); },
	removeItem: ( k ) => { delete storage[ k ]; }
}, location: { reload: () => { global.window.reloaded = true; } } };
global.document = { documentElement: {} };
global.getComputedStyle = () => ( { getPropertyValue: () => '#3b6db4' } );

// jQuery-shaped promises: then( ok, fail ) with fail( code, data ).
function jq( value, code ) {
	return { then: ( ok, fail ) => Promise.resolve().then( () => ( code ? fail( code, { error: { info: code } } ) : ok( value ) ) ) };
}

global.mw = {
	config: { get: ( k ) => ( k === 'wgUserLanguage' ? 'en' : null ) },
	util: { getUrl: ( t ) => '/wiki/' + t },
	Api: function () {
		this.get = ( p ) => {
			if ( p.action === 'templatedata' ) {
				return jq( { pages: { 1: { params: {
					class1: { suggestedvalues: [ 'Body', 'Mat', 'Tube', 'Sled', 'Multi' ] },
					category1: { suggestedvalues: aw.vocabulary( null ).type }
				} } } } );
			}
			if ( p.action === 'cargoquery' ) {
				queries.push( p );
				const rows = { Water_Slides: ROSTER, Water_Slide_Products: PRODUCTS, Water_Slide_Product_Variants: VARIANTS }[ p.tables ] || [];
				return jq( { cargoquery: rows.map( ( r ) => ( { title: r } ) ) } );
			}
			const titles = p.titles.split( '|' );
			if ( p.prop === 'revisions' ) {
				return jq( { query: { pages: [ { title: titles[ 0 ], revisions: [ { slots: { main: { content: PAGES[ titles[ 0 ] ] } } } ] } ] } } );
			}
			return jq( { query: { pages: titles.map( ( t ) => ( PAGES[ t ] === undefined ? { title: t, missing: true } : { title: t } ) ) } } );
		};
		this.create = ( title, params, text ) => {
			if ( rateLimitOnce[ title ] ) { delete rateLimitOnce[ title ]; return jq( null, 'ratelimited' ); }
			if ( createFail[ title ] ) { return jq( null, createFail[ title ] ); }
			created.push( { title: title, summary: params.summary, text: text } );
			PAGES[ title ] = text;
			return jq( {} );
		};
		this.edit = ( title, transform ) => {
			const params = transform( { content: PAGES[ title ] } );
			edits.push( Object.assign( { title: title }, params ) );
			PAGES[ title ] = params.text;
			return jq( { result: 'Success' } );
		};
		this.post = ( p ) => {
			if ( p.action === 'purge' ) { purged.push.apply( purged, p.titles.split( '|' ) ); }
			return jq( {} );
		};
	}
};

// ── the stub map ──────────────────────────────────────────────────────────
let map = null;
const L = {
	layerGroup: () => {
		const g = { items: [], addTo: () => g, clearLayers: () => { g.items = []; } };
		return g;
	},
	circleMarker: ( at, opts ) => {
		const m = { at: at, opts: opts, bindTooltip: ( name ) => { m.name = name; return m; },
			on: ( ev, fn ) => { m.click = fn; return m; }, addTo: ( g ) => { g.items.push( m ); return m; } };
		return m;
	}
};
const mapStub = {
	MIN_ZOOM: 17,
	motionOff: () => true,
	ensureLeaflet: () => Promise.resolve( L ),
	geocode: () => Promise.resolve( null ),
	PickerMap: function ( el, opts ) {
		map = this;
		this.pins = [];
		this.handlers = {};
		this.zoom = 0;
		this.map = { on: ( ev, fn ) => { this.handlers[ ev ] = fn; }, getZoom: () => this.zoom,
			fitBounds: ( b, o ) => { this.fitted = [ b, o ]; } };
		this.init = ( Lf, view ) => { this.L = Lf; this.view = view; this.zoom = view.zoom || 2; opts.onChange(); };
		this.addPin = ( n, lat, lon ) => this.pins.push( [ n, lat, lon ] );
		this.setBasemap = ( b ) => { this.basemap = b; };
		this.destroy = () => { this.map = null; };
		this.click = ( lat, lon ) => this.handlers.click( { latlng: { wrap: () => ( { lat: lat, lng: lon } ) } } );
		this.setZoom = ( z ) => { this.zoom = z; opts.onChange(); };
	}
};

// ── load the component ────────────────────────────────────────────────────
const src = fs.readFileSync( path.join( REPO, 'AddAttractions', 'add-attractions-dialog.vue' ), 'utf8' );
const sfc = parse( src ).descriptor;
const compiled = compileTemplate( { source: sfc.template.content, id: 'aa' } );
// The gadget's own require: its sibling files, with the map stubbed.
function gadgetRequire( n ) {
	if ( n === 'vue' ) { return vue; }
	if ( n === '@wikimedia/codex' ) { return {}; }
	if ( n === './coord-picker-map.js' ) { return mapStub; }
	if ( n === './add-attractions-wikitext.js' ) { return aw; }
	if ( n === './coord-picker-history.js' ) {
		return load( fs.readFileSync( path.join( REPO, 'CoordPicker', 'coord-picker-history.js' ), 'utf8' ) );
	}
	return require( n );
}
function load( source ) {
	const m = { exports: {} };
	new Function( 'require', 'module', 'exports', source )( gadgetRequire, m, m.exports );
	return m.exports;
}
const mod = { exports: load( sfc.script.content ) };

const tick = ( ms = 30 ) => new Promise( ( r ) => setTimeout( r, ms ) );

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

async function openOn( s ) {
	s.mapEl.value = {};
	s.open( { page: PARK } );
	await tick();
	await tick( 400 ); // the debounced title check
}

function fill( s, values ) {
	const row = s.rows.value.filter( ( r ) => r.id === s.selectedId.value )[ 0 ];
	Object.assign( row, values );
	return row;
}

( async () => {
	await test( 'the template compiles', async () => {
		assert.deepStrictEqual( compiled.errors, [] );
	} );

	reset();
	const s = mod.exports.setup();

	await test( 'opens on the park at zoom 17, its placed slides as pins, one empty row', async () => {
		await openOn( s );
		assert.strictEqual( s.park.value.name, PARK );
		assert.deepStrictEqual( map.view, { center: [ 36.843689450359854, 28.25442117572655 ], zoom: 17 } );
		assert.deepStrictEqual( map.pins, [ [ 'Black Hole', 36.8436, 28.2543 ] ] );
		assert.strictEqual( s.rows.value.length, 1 );
		assert.deepStrictEqual( s.vocab.value.class, [ 'Body', 'Tube', 'Mat', 'Sled' ] );
		assert.strictEqual( s.primaryAction.value.label, 'Create 0 pages' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
	} );

	await test( 'a name gives the default title; a map click places the selected slide', async () => {
		fill( s, { name: 'Aqua Tower', class: 'Tube', exit: 'Pool', environment: 'Outdoors' } );
		assert.strictEqual( s.titleOf( s.rows.value[ 0 ] ), 'Aqua Tower (Atlantis Marmaris Water Park)' );
		assert.strictEqual( s.mapHint.value, 'Click where Aqua Tower starts, where riders set off.' );
		map.click( 36.8437, 28.2545 );
		assert.strictEqual( s.rows.value[ 0 ].lat, 36.8437 );
		await tick( 400 );
		assert.strictEqual( s.primaryAction.value.label, 'Create 1 page' );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'zoomed out, a click places nothing', async () => {
		map.setZoom( 15 );
		map.click( 1, 1 );
		assert.strictEqual( s.rows.value[ 0 ].lat, 36.8437 );
		assert.strictEqual( s.mapHint.value, 'Zoom in closer to place Aqua Tower.' );
		map.setZoom( 18 );
	} );

	await test( 'Add carries class, environment, containment and exit, never the name, type or pin', async () => {
		fill( s, { types: [ 'Drop' ], lanes: '2' } );
		s.addRow();
		const row = s.rows.value[ 1 ];
		assert.strictEqual( s.selectedId.value, row.id );
		assert.deepStrictEqual( [ row.name, row.class, row.exit, row.environment, row.types, row.lanes, row.lat ],
			[ '', 'Tube', 'Pool', 'Outdoors', [ '' ], '', null ] );
		fill( s, { name: 'Lazy River', types: [ 'Wide' ] } );
		map.click( 36.8432, 28.2549 );
		await tick( 400 );
	} );

	await test( 'a title that exists blocks Create and says why', async () => {
		s.addRow();
		fill( s, { name: 'Black Hole', editTitle: true, title: 'Black Hole (Atlantis Marmaris Waterpark)' } );
		await tick( 400 );
		const row = s.rows.value[ 2 ];
		assert.strictEqual( s.titleProblem( row ), 'A page with this title already exists. Change it.' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		s.removeRow( row );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'a blank row left at the end is not counted', async () => {
		s.addRow();
		assert.strictEqual( s.primaryAction.value.label, 'Create 2 pages' );
		assert.strictEqual( s.primaryAction.value.disabled, false );
	} );

	await test( 'unsaved rows are kept for this park', async () => {
		const draft = JSON.parse( storage[ 'aa-draft:' + PARK ] );
		assert.deepStrictEqual( draft.map( ( r ) => r.name ), [ 'Aqua Tower', 'Lazy River' ] );
	} );

	await test( 'Create: each article, then the table, then a purge of the park and everything at it', async () => {
		s.onPrimary();
		await tick( 100 );
		assert.deepStrictEqual( created.map( ( c ) => c.title ), [
			'Aqua Tower (Atlantis Marmaris Water Park)', 'Lazy River (Atlantis Marmaris Water Park)' ] );
		assert.strictEqual( created[ 0 ].summary,
			'New water slide at [[Atlantis Marmaris Water Park]], made with Add attractions' );
		assert.ok( created[ 0 ].text.indexOf( "'''Aqua Tower''' is a pair of [[tube]] [[drop]] water slides at [[Atlantis Marmaris Water Park]]" ) !== -1,
			created[ 0 ].text );
		assert.ok( created[ 0 ].text.indexOf( '|coord_lat    = 36.8437\n|coord_long   = 28.2545' ) !== -1 );
		assert.strictEqual( edits.length, 1 );
		assert.strictEqual( edits[ 0 ].summary, 'Added 2 water slides to the table, with Add attractions' );
		assert.deepStrictEqual( aw.tableEntries( edits[ 0 ].text ).map( ( r ) => r.name ).slice( 0, 6 ),
			[ 'Aqua Tower', 'Black Hole', 'Free Fall', 'Kamikaze Slide', 'Lazy River', 'Rainbow Slide' ] );
		assert.deepStrictEqual( purged, [ PARK,
			'Black Hole (Atlantis Marmaris Waterpark)', 'Wild River (Atlantis Marmaris Water Park)',
			'Aqua Tower (Atlantis Marmaris Water Park)', 'Lazy River (Atlantis Marmaris Water Park)' ] );
		assert.strictEqual( s.finished.value, true );
		assert.strictEqual( s.finishedText.value, 'Created 2 pages and refreshed Atlantis Marmaris Water Park’s pages.' );
		assert.strictEqual( s.primaryAction.value.label, 'Done' );
		assert.ok( !( ( 'aa-draft:' + PARK ) in storage ), 'the draft is cleared' );
	} );

	// A park whose table already has a red link.
	const RED = ATLANTIS.replace( '|-\n|[[Wild River', '|-\n|[[Zip Line (Atlantis Marmaris Water Park)|Zip Line]]\n|{{Unknown}}\n|[[Mat]]\n|[[Wide]] / [[Bowl]]\n|2019\n|-\n|[[Wild River' );

	await test( 'a red link in the table comes in as a row with its title fixed, and no new table row', async () => {
		reset( RED );
		const t = mod.exports.setup();
		await openOn( t );
		assert.strictEqual( t.rows.value.length, 1 );
		const row = t.rows.value[ 0 ];
		assert.deepStrictEqual( [ row.name, row.title, row.fromTable, row.class, row.types, row.opened ],
			[ 'Zip Line', 'Zip Line (Atlantis Marmaris Water Park)', true, 'Mat', [ 'Wide', 'Bowl' ], '2019' ] );
		assert.strictEqual( t.primaryAction.value.label, 'Create 1 page' );
		t.onPrimary();
		await tick( 100 );
		assert.deepStrictEqual( created.map( ( c ) => c.title ), [ 'Zip Line (Atlantis Marmaris Water Park)' ] );
		assert.strictEqual( edits.length, 0, 'the table already has it' );
		assert.ok( purged.indexOf( 'Zip Line (Atlantis Marmaris Water Park)' ) !== -1 );
	} );

	await test( 'a placeholder name carries to the next slide and reaches the page', async () => {
		reset();
		const t = mod.exports.setup();
		await openOn( t );
		fill( t, { name: 'Orange Slide', placeholder: true } );
		assert.strictEqual( t.facts( t.rows.value[ 0 ] ), 'placeholder name' );
		t.addRow();
		assert.strictEqual( t.rows.value[ 1 ].placeholder, true );
		fill( t, { name: 'Real Name', placeholder: false } );
		await tick( 400 );
		t.onPrimary();
		await tick( 100 );
		assert.ok( created[ 0 ].text.indexOf( '{{Placeholder title}}{{Infobox water slide' ) === 0 );
		assert.ok( created[ 1 ].text.indexOf( '{{Infobox water slide' ) === 0 );
	} );

	await test( 'sections come from the park, makers and products from the wiki', async () => {
		reset();
		const t = mod.exports.setup();
		await openOn( t );
		assert.deepStrictEqual( t.sections.value, [ 'Kids Zone' ] );
		assert.deepStrictEqual( t.makers.value, [ 'Klarer Freizeitanlagen', 'WhiteWater West' ] );
		const roster = queries.filter( ( q ) => q.tables === 'Water_Slides' ).pop();
		assert.ok( /Section=section/.test( roster.fields ) );
		// A product narrows by maker once one is set, and offers named variants.
		const row = fill( t, { name: 'Loop', manufacturer: 'WhiteWater West' } );
		t.addProduct( row );
		const line = row.products[ 0 ];
		assert.deepStrictEqual( t.productItems( row, line ).map( ( i ) => i.label ), [ 'AquaLoop', 'AquaPlay' ] );
		line.page = 'AquaPlay (WhiteWater West product)';
		t.pickProduct( row, line );
		assert.deepStrictEqual( t.variantItems( line ).map( ( i ) => i.value ), [ '', 'AP 100', 'AP 50' ] );
		assert.strictEqual( t.variantItems( { page: 'AquaLoop (WhiteWater West product)' } ).length, 0 );
	} );

	await test( 'a product fills an empty manufacturer; a typed-only product or half a source blocks Create', async () => {
		reset();
		const t = mod.exports.setup();
		await openOn( t );
		const row = fill( t, { name: 'Abyss One' } );
		t.addProduct( row );
		row.products[ 0 ].input = 'Aby';
		await tick( 400 );
		assert.strictEqual( t.detailProblem( row ), 'Pick the product from the list, or remove it.' );
		assert.strictEqual( t.primaryAction.value.disabled, true );
		row.products[ 0 ].page = 'Abyss (Klarer Freizeitanlagen product)';
		t.pickProduct( row, row.products[ 0 ] );
		assert.strictEqual( row.manufacturer, 'Klarer Freizeitanlagen' );
		assert.strictEqual( row.products[ 0 ].input, 'Abyss' );
		row.source.url = 'https://www.example-park.com/slides';
		assert.strictEqual( t.detailProblem( row ), 'Add the source’s title, as the page itself gives it.' );
		assert.strictEqual( t.rowState( row ).text, 'Check the details' );
		row.source.title = 'Our slides';
		assert.strictEqual( t.detailProblem( row ), '' );
		assert.strictEqual( t.moreFacts( row ), 'Klarer Freizeitanlagen · Abyss · source: example-park.com' );
	} );

	await test( 'the next slide takes the section and source but not the product; all reach the page', async () => {
		const t = mod.exports.setup();
		reset();
		await openOn( t );
		const first = fill( t, { name: 'Abyss One', section: 'Kids Zone', source: { url: 'https://www.example-park.com/slides', title: 'Our slides', website: '' } } );
		t.addProduct( first );
		first.products[ 0 ].page = 'AquaPlay (WhiteWater West product)';
		t.pickProduct( first, first.products[ 0 ] );
		first.products[ 0 ].variant = 'AP 50';
		t.addRow();
		const second = t.rows.value[ 1 ];
		assert.deepStrictEqual( [ second.section, second.source.url, second.products.length, second.manufacturer ],
			[ 'Kids Zone', 'https://www.example-park.com/slides', 0, 'WhiteWater West' ] );
		second.source.title = 'Changed';
		assert.strictEqual( first.source.title, 'Our slides', 'a copy, not the same object' );
		fill( t, { name: 'Two' } );
		await tick( 400 );
		t.onPrimary();
		await tick( 100 );
		const text = created[ 0 ].text;
		assert.ok( text.indexOf( '|section      = Kids Zone\n' ) !== -1, text );
		assert.ok( text.indexOf( '|product      = [[AquaPlay (WhiteWater West product)|AquaPlay]]\n|product_variant = AP 50\n' ) !== -1, text );
		assert.ok( /Turkey\.<ref>\{\{Cite web \|title=Our slides \|url=https:\/\/www\.example-park\.com\/slides \|access-date=\d{4}-\d\d-\d\d\}\}<\/ref>/.test( text ), text );
		assert.ok( created[ 1 ].text.indexOf( '|title=Changed' ) !== -1 );
		assert.ok( created[ 1 ].text.indexOf( '|product' ) === -1 );
	} );

	await test( 'several types: each slot offers what the others haven\'t taken, and all reach the page', async () => {
		reset();
		const t = mod.exports.setup();
		await openOn( t );
		const row = fill( t, { name: 'Twin', class: 'Body' } );
		assert.deepStrictEqual( row.types, [ '' ] );
		row.types[ 0 ] = 'Racer';
		row.types.push( '' );
		assert.ok( t.typeItemsFor( row, 1 ).every( ( i ) => i.value !== 'Racer' ) );
		assert.ok( t.typeItemsFor( row, 0 ).some( ( i ) => i.value === 'Racer' ) );
		row.types[ 1 ] = 'Wide';
		assert.strictEqual( t.facts( row ), 'Body · Racer / Wide' );
		await tick( 400 );
		t.onPrimary();
		await tick( 100 );
		assert.ok( created[ 0 ].text.indexOf( '|category1    = Racer\n|category2    = Wide\n' ) !== -1, created[ 0 ].text );
		assert.ok( created[ 0 ].text.indexOf( "is a [[body]] [[racer]] and [[wide]] water slide" ) !== -1 );
		assert.ok( edits[ 0 ].text.indexOf( '|[[Body]]\n|[[Racer]] / [[Wide]]\n' ) !== -1, edits[ 0 ].text );
	} );

	await test( 'a draft saved before types were a list comes back as one', async () => {
		reset();
		storage[ 'aa-draft:' + PARK ] = JSON.stringify( [ { name: 'Old', type: 'Bowl', source: { url: '', title: '', website: '' }, products: [] } ] );
		const t = mod.exports.setup();
		await openOn( t );
		assert.deepStrictEqual( t.rows.value[ 0 ].types, [ 'Bowl' ] );
		assert.ok( !( 'type' in t.rows.value[ 0 ] ) );
	} );

	await test( 'Zolotaya Bukhta: all 42 operating and 4 former red links come in filled from the table', async () => {
		reset();
		PAGES = { [ ZB ]: ZOLOTAYA };
		const t = mod.exports.setup();
		t.mapEl.value = {};
		t.open( { page: ZB } );
		await tick();
		await tick( 400 );
		const rows = t.rows.value;
		assert.strictEqual( rows.length, 46 );
		assert.ok( rows.every( ( r ) => r.fromTable ) );
		const former = rows.filter( ( r ) => r.kind === 'former' );
		assert.deepStrictEqual( former.map( ( r ) => [ r.name, r.status, r.closed ] ), [
			[ 'Freefall', 'defunct', '2009' ], [ 'Kamikaze', 'defunct', '2009' ],
			[ 'Mammoth Tusks', 'defunct', '2011' ], [ 'Multifom', 'defunct', '2018' ] ] );
		assert.strictEqual( t.facts( former[ 3 ] ), 'Defunct · Body · Racer' );
		const by = ( name ) => rows.filter( ( r ) => r.name === name )[ 0 ];
		assert.deepStrictEqual( by( 'Fortress Wide Slide' ).types, [ 'Kiddie Slide', 'Wide' ] );
		assert.deepStrictEqual( by( 'Tornado' ).types, [ 'Wall', 'Funnel' ] );
		assert.strictEqual( by( 'Tornado' ).manufacturer, 'ProSlide' );
		assert.strictEqual( by( 'Freefall' ).title, 'Freefall (Zolotaya Bukhta; opened 2009)' );
		assert.strictEqual( by( 'Black Hole' ).opened, "''2004 or earlier''" );
		assert.deepStrictEqual( by( 'Hydropipe' ).types, [ '' ], '{{N/A}} is no type' );
		assert.strictEqual( t.primaryAction.value.label, 'Create 46 pages' );
		assert.strictEqual( t.primaryAction.value.disabled, false );
	} );

	await test( 'Zolotaya Bukhta: placing a pin keeps that slide selected, to fill in after', async () => {
		const t = mod.exports.setup();
		reset();
		PAGES = { [ ZB ]: ZOLOTAYA };
		t.mapEl.value = {};
		t.open( { page: ZB } );
		await tick();
		await tick( 400 );
		map.setZoom( 18 );
		const rows = t.rows.value;
		assert.strictEqual( t.selectedId.value, rows[ 0 ].id );
		map.click( 44.589, 38.036 );
		assert.strictEqual( t.selectedId.value, rows[ 0 ].id );
		assert.strictEqual( rows[ 0 ].lat, 44.589 );
		map.click( 44.5895, 38.0365 );
		assert.strictEqual( t.selectedId.value, rows[ 0 ].id );
		assert.strictEqual( rows[ 0 ].lat, 44.5895, 'a second click moves it' );
		assert.strictEqual( rows[ 1 ].lat, null );
	} );

	await test( 'Zolotaya Bukhta: one source handed to all 42, then Create makes 42 pages and leaves the table be', async () => {
		const t = mod.exports.setup();
		reset();
		PAGES = { [ ZB ]: ZOLOTAYA };
		t.mapEl.value = {};
		t.open( { page: ZB } );
		await tick();
		await tick( 400 );
		const first = t.rows.value[ 0 ];
		first.source.url = 'https://web.archive.org/web/20110611001807/http://buhtagold.ru/';
		first.source.title = 'Аквапарк Золотая Бухта';
		assert.deepStrictEqual( t.copyFieldsFor( first ).map( ( c ) => c.key ), [ 'class', 'opened', 'source' ] );
		t.copyFields.value = [ 'source' ];
		t.copyIds.value = t.copyCandidates( first ).map( ( r ) => r.id );
		t.copyTo( first );
		assert.strictEqual( t.copied.value, 'Copied to 45 slides.' );
		assert.ok( t.rows.value.every( ( r ) => r.source.url === first.source.url ) );
		t.rows.value[ 5 ].source.title = 'Changed';
		assert.strictEqual( first.source.title, 'Аквапарк Золотая Бухта', 'copies, not one shared object' );
		t.onPrimary();
		await tick( 300 );
		assert.strictEqual( created.length, 46 );
		assert.strictEqual( edits.length, 0, 'every row was already in the table' );
		const page = ( title ) => created.filter( ( c ) => c.title === title )[ 0 ].text;
		// The pair the table links: the old Kamikaze and the one that replaced it.
		const old = page( 'Kamikaze (Zolotaya Bukhta; opened 2004 or earlier)' );
		assert.ok( old.indexOf( '|status       = defunct\n' ) !== -1 && old.indexOf( '|closed       = 2009\n' ) !== -1, old );
		assert.ok( old.indexOf( '|replacement  = [[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]]' ) !== -1, old );
		assert.ok( old.indexOf( "'''Kamikaze''' was a [[body]] water slide at [[Zolotaya Bukhta]]" ) !== -1, old );
		assert.ok( old.indexOf( 'It closed in 2009 and was replaced by [[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]].' ) !== -1, old );
		const now = page( 'Kamikaze (Zolotaya Bukhta; opened 2009)' );
		assert.ok( now.indexOf( '|replaced     = [[Kamikaze (Zolotaya Bukhta; opened 2004 or earlier)|Kamikaze]]' ) !== -1, now );
		assert.ok( now.indexOf( 'It replaced [[Kamikaze (Zolotaya Bukhta; opened 2004 or earlier)|Kamikaze]].' ) !== -1, now );
		assert.ok( page( 'Windigo (Zolotaya Bukhta)' ).indexOf( '|replaced     = [[Multifom]]' ) !== -1 );
		const ft = created.filter( ( c ) => c.title === 'Fortress Wide Slide' )[ 0 ].text;
		assert.ok( ft.indexOf( '|category1    = Kiddie Slide\n|category2    = Wide\n' ) !== -1, ft );
		assert.ok( ft.indexOf( "|opened       = ''2004 or earlier''\n" ) !== -1, ft );
		assert.ok( ft.indexOf( "'''Fortress Wide Slide''' is a [[body]] [[wide]] [[Kiddie Slide|kiddie slide]] at [[Zolotaya Bukhta]] in Gelendzhik, Krasnodar Krai, Russia.<ref>{{Cite web |title=Аквапарк Золотая Бухта |url=http://buhtagold.ru/ |url-status=dead |archive-url=https://web.archive.org/web/20110611001807/http://buhtagold.ru/ |archive-date=2011-06-11}}</ref>\n" ) !== -1, ft );
		const tor = created.filter( ( c ) => c.title === 'Tornado (Zolotaya Bukhta)' )[ 0 ].text;
		assert.ok( tor.indexOf( "is a [[tube]] [[wall]] and [[funnel]] water slide" ) !== -1, tor );
		assert.ok( tor.indexOf( '|manufacturer = [[ProSlide]]' ) !== -1 );
		assert.strictEqual( t.finished.value, true );
	} );

	await test( 'a Fate the table doesn\'t explain blocks Create until a status is picked; a move is left out', async () => {
		reset();
		const page = ZOLOTAYA
			.replace( '|2009\n|Replaced by [[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]]', '|2009\n|{{Unknown}}' )
			.replace( '|2018\n|Replaced by [[Windigo (Zolotaya Bukhta)|Windigo]]', '|2018\n|Relocated to [[Aquapark Riviera]]' );
		PAGES = { [ ZB ]: page };
		const t = mod.exports.setup();
		t.mapEl.value = {};
		t.open( { page: ZB } );
		await tick();
		await tick( 400 );
		assert.deepStrictEqual( t.moved.value, [ 'Multifom' ] );
		assert.strictEqual( t.rows.value.length, 45 );
		const k = t.rows.value.filter( ( r ) => r.title === 'Kamikaze (Zolotaya Bukhta; opened 2004 or earlier)' )[ 0 ];
		assert.strictEqual( k.status, '' );
		assert.strictEqual( t.statusProblem( k ), 'The table doesn’t say what became of it. Pick one.' );
		assert.strictEqual( t.rowState( k ).text, 'Pick a status' );
		assert.strictEqual( k.fate, '{{Unknown}}' );
		assert.strictEqual( t.primaryAction.value.disabled, true );
		k.status = 'unknown';
		assert.strictEqual( t.primaryAction.value.disabled, false );
	} );

	// ── 2026-10-04: what was redone by hand at Zolotaya Bukhta and Begemot ──

	const BG = 'Begemot Aquapark';
	const BEGEMOT = fs.readFileSync( path.join( __dirname, 'fixtures', 'Begemot_Aquapark.wikitext' ), 'utf8' );
	const BEGEMOT_BY_HAND = fs.readFileSync( path.join( __dirname, 'fixtures', 'Begemot_Aquapark_by_hand.wikitext' ), 'utf8' );
	const ZEN = 'https://dzen.ru/a/ZA9kBUeYnzeYhjjM';

	async function openPark( t, page ) {
		t.mapEl.value = {};
		t.open( { page: page } );
		await tick();
		await tick( 400 );
	}
	const named = ( t, name ) => t.rows.value.filter( ( r ) => r.name === name )[ 0 ];

	await test( 'Begemot: a closed park\'s slides come in defunct, and one Create does what took a hand edit', async () => {
		reset();
		PAGES = { [ BG ]: BEGEMOT };
		const t = mod.exports.setup();
		await openPark( t, BG );
		const rows = t.rows.value;
		assert.strictEqual( rows.length, 14 );
		assert.ok( rows.every( ( r ) => r.status === 'defunct' && r.closed === '2021' && r.converted ) );
		assert.ok( /^The park closed in 2021, so its slides come in as defunct\. Create turns/.test( t.parkTableText.value ) );
		assert.deepStrictEqual( t.statusesFor( rows[ 0 ] ).map( ( s ) => s.value ), [ 'defunct', 'in storage', 'standing but not operating', 'unknown' ] );
		// The park's own demolition ref is offered for the closing.
		const black = named( t, 'Black Hole' );
		t.selectedId.value = black.id;
		assert.deepStrictEqual( t.knownSources( black, 'closedSource' ).map( ( i ) => [ i.value, i.description ] ),
			[ [ ZEN, 'dzen.ru · 2023-03-12 · cited on the park page' ] ] );
		t.fillSource( black, 'closedSource', ZEN );
		assert.strictEqual( black.closedSource.transTitle, 'The demolition of the Behemoth water park has begun in Gelendzhik' );
		black.fate = 'Demolished';
		black.length = '60.9';
		black.minHeight = '140';
		assert.strictEqual( t.unitOf( aw.FACTS[ 2 ] ), 'cm' );
		// Fate and closing source to every other slide, in one go.
		assert.deepStrictEqual( t.copyFieldsFor( black ).map( ( c ) => c.key ), [ 'status', 'class', 'closedSource' ] );
		t.copyFields.value = [ 'status', 'closedSource' ];
		t.copyIds.value = t.copyCandidates( black ).map( ( r ) => r.id );
		t.copyTo( black );
		assert.ok( rows.every( ( r ) => r.fate === 'Demolished' && r.closedSource.url === ZEN ) );
		assert.strictEqual( named( t, 'Octopus' ).length, '', 'measurements are never copied' );
		// The types fixed in the dialog.
		named( t, 'Children\'s Toboggan (red)' ).types = [ 'Kiddie Slide' ];
		named( t, 'Children\'s Toboggan (yellow)' ).types = [ 'Kiddie Slide' ];
		named( t, 'Wide Slide' ).types = [ 'Wide', 'Kiddie Slide' ];
		named( t, 'Pigtails' ).lanes = '2';
		named( t, 'Pigtails' ).opened = '2018';
		// The slide the table left out: a new row at a closed park is defunct too.
		t.addRow();
		const aqua = t.rows.value[ 14 ];
		assert.deepStrictEqual( [ aqua.status, aqua.closed, aqua.fate ], [ 'defunct', '2021', '' ] );
		Object.assign( aqua, { name: 'Aqua Tower', class: 'Body', types: [ 'Water Play Structure' ], fate: 'Demolished',
			editTitle: true, title: 'Aqua Tower (Begemot Aquapark)' } );
		await tick( 400 );
		assert.strictEqual( t.primaryAction.value.label, 'Create 15 pages' );
		t.onPrimary();
		await tick( 300 );
		assert.strictEqual( created.length, 15 );
		assert.strictEqual( edits.length, 1 );
		assert.strictEqual( edits[ 0 ].summary, 'Made the water slides table a defunct one (the park has closed), ' +
			'added Aqua Tower to the table and updated 14 rows, with Add attractions' );
		const out = edits[ 0 ].text;
		// The park's table, plus the opening given to Pigtails here.
		const expected = BEGEMOT_BY_HAND.replace( '|[[Pigtails]]\n|{{Unknown}}\n|[[Body]]\n|{{N/A}}\n|{{Unknown}}', '|[[Pigtails]]\n|{{Unknown}}\n|[[Body]]\n|{{N/A}}\n|2018' );
		assert.notStrictEqual( expected, BEGEMOT_BY_HAND );
		assert.strictEqual( out.slice( out.indexOf( '==Defunct water slides==' ), out.indexOf( '==References==' ) ), expected + '\n' );
		const page = ( title ) => created.filter( ( c ) => c.title === title )[ 0 ].text;
		const bh = page( 'Black Hole (Begemot Aquapark)' );
		assert.ok( bh.indexOf( '|length       = 60.9\n' ) !== -1 && bh.indexOf( '|min_height   = 140\n' ) !== -1, bh );
		assert.ok( bh.indexOf( 'Russia. It closed in 2021.<ref>{{Cite web |date=2023-03-12 |title=В Геленджике' ) !== -1, bh );
		assert.ok( /\n\[\[Category:Water slides closed in 2021\]\]\n$/.test( bh ), bh );
		assert.ok( page( 'Pigtails' ).indexOf( "'''Pigtails''' was a pair of [[body]] water slides at [[Begemot Aquapark]] in Gelendzhik, Krasnodar Krai, Russia. They opened in 2018 and closed in 2021.<ref>" ) !== -1 );
		assert.ok( page( 'Pigtails' ).indexOf( '[[Category:Water slides opened in 2018]]\n[[Category:Water slides closed in 2021]]' ) !== -1 );
	} );

	await test( 'a table row can be made under another title: the park\'s link and its pair follow', async () => {
		reset();
		PAGES = { [ ZB ]: ZOLOTAYA };
		const t = mod.exports.setup();
		await openPark( t, ZB );
		const old = t.rows.value.filter( ( r ) => r.title === 'Freefall (Zolotaya Bukhta; opened 2004 or earlier)' )[ 0 ];
		t.editTitle( old );
		old.title = 'Freefall (Zolotaya Bukhta; opened 2004)';
		assert.ok( t.retitled( old ) );
		await tick( 400 );
		assert.strictEqual( t.titleProblem( old ), '' );
		// Table rows have no Remove; leave just the pair.
		t.rows.value = t.rows.value.filter( ( r ) => /^Freefall/.test( r.title ) );
		await tick( 400 );
		t.onPrimary();
		await tick( 200 );
		assert.deepStrictEqual( created.map( ( c ) => c.title ).sort(), [ 'Freefall (Zolotaya Bukhta; opened 2004)', 'Freefall (Zolotaya Bukhta; opened 2009)' ] );
		assert.ok( created.filter( ( c ) => /2009/.test( c.title ) )[ 0 ].text.indexOf( '|replaced     = [[Freefall (Zolotaya Bukhta; opened 2004)|Freefall]]' ) !== -1 );
		assert.strictEqual( edits.length, 1 );
		assert.strictEqual( edits[ 0 ].summary, 'Updated Freefall’s row, with Add attractions' );
		assert.ok( edits[ 0 ].text.indexOf( '|[[Freefall (Zolotaya Bukhta; opened 2004)|Freefall]]\n|{{unknown}}' ) !== -1 );
	} );

	await test( 'a pair made in two runs: the page made first gets its link back', async () => {
		reset();
		const windigo = "{{Infobox water slide\n|name         = Windigo\n|status       = operating\n|opened       = 2018\n}}\n'''Windigo''' is a slide.";
		PAGES = { [ ZB ]: ZOLOTAYA, 'Windigo (Zolotaya Bukhta)': windigo };
		const t = mod.exports.setup();
		await openPark( t, ZB );
		t.rows.value = t.rows.value.filter( ( r ) => r.name === 'Multifom' );
		await tick( 400 );
		t.onPrimary();
		await tick( 200 );
		assert.deepStrictEqual( created.map( ( c ) => c.title ), [ 'Multifom' ] );
		const link = edits.filter( ( e ) => e.title === 'Windigo (Zolotaya Bukhta)' )[ 0 ];
		assert.strictEqual( link.summary, 'Linked [[Multifom]], the slide it replaced, with Add attractions' );
		assert.ok( link.text.indexOf( '|opened       = 2018\n|replaced     = [[Multifom]]\n}}' ) !== -1, link.text );
		assert.ok( purged.indexOf( 'Windigo (Zolotaya Bukhta)' ) !== -1 );
	} );

	await test( 'a table row worked on is kept in the draft and lands back on its row', async () => {
		reset();
		PAGES = { [ ZB ]: ZOLOTAYA };
		const t = mod.exports.setup();
		await openPark( t, ZB );
		map.setZoom( 18 );
		map.click( 44.5874, 38.0363 );
		t.rows.value[ 0 ].containment = 'Enclosed';
		await tick();
		const draft = JSON.parse( storage[ 'aa-draft:' + ZB ] );
		assert.deepStrictEqual( draft.map( ( r ) => r.tableTitle ), [ 'Black Hole (Zolotaya Bukhta)' ], 'only the row worked on' );
		const u = mod.exports.setup();
		await openPark( u, ZB );
		assert.strictEqual( u.rows.value.length, 46 );
		const back = u.rows.value[ 0 ];
		assert.deepStrictEqual( [ back.lat, back.containment, back.fromTable, back.kind ], [ 44.5874, 'Enclosed', true, 'present' ] );
		assert.strictEqual( u.restored.value, true );
	} );

	await test( 'a new slide at an open park can be defunct, and goes into the former table', async () => {
		reset();
		PAGES = { [ ZB ]: ZOLOTAYA };
		const t = mod.exports.setup();
		await openPark( t, ZB );
		t.rows.value = [];
		t.addRow();
		const row = t.rows.value[ 0 ];
		assert.strictEqual( row.status, 'operating' );
		assert.strictEqual( t.statusesFor( row )[ 0 ].value, 'operating' );
		Object.assign( row, { name: 'Old Bowl', class: 'Body', status: 'defunct', closed: '2010', fate: 'Scrapped' } );
		row.length = '60m';
		assert.strictEqual( t.detailProblem( row ), 'Length should be a number.' );
		row.length = '60';
		await tick( 400 );
		t.onPrimary();
		await tick( 200 );
		assert.strictEqual( edits[ 0 ].summary, 'Added Old Bowl to the table, with Add attractions' );
		const former = aw.tableEntries( edits[ 0 ].text ).filter( ( e ) => e.kind === 'former' ).map( ( e ) => e.name );
		assert.deepStrictEqual( former, [ 'Freefall', 'Kamikaze', 'Mammoth Tusks', 'Multifom', 'Old Bowl' ] );
	} );

	await test( 'a table with more than 50 red links reads them all', async () => {
		reset();
		const rowsText = Array.from( { length: 60 }, ( _, i ) => '|-\n|[[Slide ' + ( i + 1 ) + ' (Big Park)|Slide ' + ( i + 1 ) + ']]\n|{{Unknown}}\n|[[Body]]\n|{{N/A}}\n|{{Unknown}}' ).join( '\n' );
		PAGES = { 'Big Park': '{{Infobox amusement park\n|name1 = Big Park\n|country = Turkey\n}}\n==Operating water slides==\n{| class="wikitable"\n!Name\n!Manufacturer\n!Class\n!Type\n!Opened\n' + rowsText + '\n|}' };
		const t = mod.exports.setup();
		t.mapEl.value = {};
		t.open( { page: 'Big Park' } );
		await tick();
		assert.strictEqual( t.rows.value.length, 60 );
	} );

	await test( 'a rate limit is waited out, not reported as a failure', async () => {
		reset();
		const t = mod.exports.setup();
		await openOn( t );
		fill( t, { name: 'Limited' } );
		await tick( 400 );
		rateLimitOnce[ 'Limited (Atlantis Marmaris Water Park)' ] = true;
		const realTimeout = global.setTimeout;
		global.setTimeout = ( fn, ms ) => realTimeout( fn, ms === 30000 ? 1 : ms );
		t.onPrimary();
		await tick( 150 );
		global.setTimeout = realTimeout;
		assert.deepStrictEqual( created.map( ( c ) => c.title ), [ 'Limited (Atlantis Marmaris Water Park)' ] );
		assert.strictEqual( t.rows.value[ 0 ].error, '' );
		assert.strictEqual( t.finished.value, true );
	} );

	await test( 'a failed create keeps the row, says why, and leaves the others done', async () => {
		reset();
		const t = mod.exports.setup();
		await openOn( t );
		fill( t, { name: 'One' } );
		t.addRow();
		fill( t, { name: 'Two' } );
		await tick( 400 );
		createFail[ 'One (Atlantis Marmaris Water Park)' ] = 'articleexists';
		t.onPrimary();
		await tick( 100 );
		assert.deepStrictEqual( created.map( ( c ) => c.title ), [ 'Two (Atlantis Marmaris Water Park)' ] );
		assert.strictEqual( t.rows.value[ 0 ].error, 'A page with this title was created in the meantime.' );
		assert.strictEqual( t.finished.value, false );
		assert.strictEqual( t.finishedText.value, 'Created 1 of 2. Fix the ones marked below and press Create again.' );
		assert.strictEqual( edits[ 0 ].summary, 'Added Two to the table, with Add attractions' );
		assert.strictEqual( t.primaryAction.value.disabled, true, 'until its title is changed' );
	} );

	console.log( '\n' + passed + ' passed' + ( process.exitCode ? ', some FAILED' : '' ) );
} )();
