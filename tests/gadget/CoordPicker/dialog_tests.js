/*
 * Offline checks for coord-picker-dialog.vue: the template compiles, and
 * setup() is driven with a fake mw and a stub map (no Leaflet).
 *
 * Run:  node Gadgets/CoordPicker-harness/dialog_tests.js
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
const cpw = require( path.join( REPO, 'CoordPicker', 'coord-picker-wikitext.js' ) );

// ── the wiki ──────────────────────────────────────────────────────────────
const PAGES = {
	Vertigo: '{{Infobox ride\n|name     = Vertigo\n|park     = [[Adventure Island (UK)|Adventure Island]]\n|location = Southend\n|status   = operating\n}}',
	Rage: '{{Infobox roller coaster\n|name       = Rage\n|coord_lat  = 51.5\n|coord_long = 0.7\n}}',
	Twins: '{{Infobox ride\n|park = [[Elsewhere]]\n}}\n{{Infobox ride\n|park = [[Other]]\n}}',
	Stealth: '{{Infobox roller coaster\n|name       = Stealth\n|coord_lat  = 51.405064\n|coord_long = -0.51538\n}}'
};
let tagQueries = 0;
let edits = [];
let posts = [];
let editResult = null; // override: a rejection code
global.$ = { Deferred: () => ( { reject: ( code ) => ( { promise: () => Promise.reject( code ) } ) } ) };
global.window = { open: ( url ) => { global.window.opened = url; } };
global.mw = {
	util: { getUrl: ( t, q ) => '/wiki/' + t + ( q ? '?action=' + q.action : '' ) },
	Api: function () {
		this.get = ( p ) => {
			const text = PAGES[ p.titles ];
			const query = { pages: [ text === undefined ?
				{ title: p.titles, missing: true } :
				{ title: p.titles, revisions: [ { slots: { main: { content: text } } } ] } ] };
			if ( p.list === 'tags' ) {
				tagQueries++;
				query.tags = [ { name: 'coordpicker', defined: true, active: true }, { name: 'mw-undo' } ];
			}
			return Promise.resolve( { query: query } );
		};
		this.post = ( p ) => { posts.push( p ); return Promise.resolve( {} ); };
		this.edit = ( title, transform ) => {
			if ( editResult ) { return Promise.reject( editResult ); }
			return Promise.resolve( transform( { content: PAGES[ title ], timestamp: 'x' } ) ).then( ( params ) => {
				edits.push( Object.assign( { title: title }, params ) );
				PAGES[ title ] = params.text;
				return { result: 'Success' };
			} );
		};
	}
};

// ── the stub map ──────────────────────────────────────────────────────────
let map = null;
// Wayback, by hand: the list each area answers, and when.
let wayback = [];
let waybackAsked = 0;
let waybackHold = null;
const mapStub = {
	MIN_ZOOM: 17,
	areaKey: ( lat, lon ) => Math.floor( lat * 10 ) + '/' + Math.floor( lon * 10 ),
	waybackHistory: () => {
		waybackAsked++;
		const list = wayback;
		return waybackHold ? waybackHold.then( () => list ) : Promise.resolve( list );
	},
	ensureLeaflet: () => Promise.resolve( {} ),
	geocode: () => Promise.resolve( null ),
	PickerMap: function ( el, opts ) {
		map = this;
		this.onChange = opts.onChange;
		this.at = null;
		this.pins = [];
		this.map = { getCenter: () => ( { lat: this.at.lat, lng: this.at.lon } ), getZoom: () => this.at.zoom };
		this.init = ( L, view ) => {
			// A reopen hands back Leaflet's own LatLng rather than an array.
			const c = view.center && ( Array.isArray( view.center ) ? view.center :
				[ view.center.lat, view.center.lng ] );
			this.view = view;
			this.at = c ? { lat: c[ 0 ], lon: c[ 1 ], zoom: view.zoom } : { lat: 20, lon: 0, zoom: 2 };
		};
		this.state = () => Object.assign( {}, this.at );
		this.addPin = ( n, lat, lon ) => this.pins.push( [ n, lat, lon ] );
		this.setSubject = ( lat, lon, n, color ) => { this.subject = [ lat, lon, n, color ]; };
		this.setPicking = ( on ) => { this.picking = on; };
		this.setBasemap = ( b, e ) => {
			this.basemap = b;
			this.baseName = b === 'historic' && !e ? 'satellite' : b;
			this.release = e ? e.release : null;
		};
		this.destroy = () => { this.map = null; };
		this.moveTo = ( lat, lon, zoom ) => { this.at = { lat: lat, lon: lon, zoom: zoom }; this.onChange(); };
	}
};

// ── load the component ────────────────────────────────────────────────────
const src = fs.readFileSync( path.join( REPO, 'CoordPicker', 'coord-picker-dialog.vue' ), 'utf8' );
const sfc = parse( src ).descriptor;
const compiled = compileTemplate( { source: sfc.template.content, id: 'cpk' } );
// The gadget's own require: its sibling files, with the map stubbed.
function gadgetRequire( n ) {
	if ( n === 'vue' ) { return vue; }
	if ( n === '@wikimedia/codex' ) { return {}; }
	if ( n === './coord-picker-map.js' ) { return mapStub; }
	if ( n === './coord-picker-wikitext.js' ) { return cpw; }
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

const tick = ( ms = 20 ) => new Promise( ( r ) => setTimeout( r, ms ) );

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

function payload( rows, extra ) {
	return Object.assign( {
		park: { page: 'Adventure Island (UK)', name: 'Adventure Island' },
		center: [ 51.53, 0.71 ],
		query: 'Adventure Island, Southend',
		placed: [ [ 'Big Wheel', 51.532, 0.714 ] ],
		savedPins: [],
		rows: rows,
		index: 0,
		saved: [],
		onSaved: function ( page ) { this.saved.push( page ); }
	}, extra );
}
const ROWS = [
	{ page: 'Vertigo', kind: 'ride', name: 'Vertigo', word: 'Ride', done: false },
	{ page: 'Rage', kind: 'coaster', name: 'Rage', word: 'Coaster', done: false }
];

// A fake element for the map ref, as the dialog's teleported body would give.
function openOn( s, p ) {
	s.mapEl.value = {};
	s.open( p );
	return tick();
}

( async () => {
	await test( 'the template compiles', async () => {
		assert.deepStrictEqual( compiled.errors, [] );
	} );

	const s = mod.exports.setup();
	const p = payload( ROWS.map( ( r ) => Object.assign( {}, r ) ) );

	await test( 'opens on the centre at zoom 17, with the placed pins', async () => {
		await openOn( s, p );
		assert.deepStrictEqual( map.view, { center: [ 51.53, 0.71 ], zoom: 17 } );
		assert.deepStrictEqual( map.pins, [ [ 'Big Wheel', 51.532, 0.714 ] ] );
		assert.strictEqual( s.title.value, 'Place Vertigo' );
		assert.strictEqual( s.subtitle.value, 'Ride at Adventure Island' );
	} );

	await test( 'Save waits until the cross has moved', async () => {
		assert.strictEqual( s.primaryAction.value.label, 'Save' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		assert.strictEqual( s.readoutHint.value, 'Move the map to put the cross on it.' );
	} );

	await test( 'and until it is zoomed in far enough', async () => {
		map.moveTo( 51.5301, 0.7101, 16 );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		assert.strictEqual( s.readoutHint.value, 'Zoom in closer to place it.' );
		map.moveTo( 51.5301234, 0.7101234, 18 );
		assert.strictEqual( s.primaryAction.value.disabled, false );
		assert.strictEqual( s.coords.value, '51.530123, 0.710123' );
	} );

	await test( 'saving writes the infobox and names the park in the summary', async () => {
		s.onPrimary();
		await tick();
		assert.strictEqual( edits.length, 1 );
		assert.ok( edits[ 0 ].text.includes(
			'|location = Southend\n|coord_lat = 51.530123\n|coord_long = 0.710123\n|status   = operating' ),
			edits[ 0 ].text );
		assert.strictEqual( edits[ 0 ].summary,
			'Added coordinates, placed on a satellite map from [[Adventure Island (UK)]]' );
		assert.strictEqual( edits[ 0 ].assert, 'user' );
		assert.strictEqual( edits[ 0 ].tags, 'coordpicker', 'tagged once Special:Tags defines it' );
		assert.strictEqual( tagQueries, 1, 'and asked about only once' );
		assert.deepStrictEqual( p.saved, [ 'Vertigo' ] );
		assert.deepStrictEqual( map.pins[ 1 ], [ 'Vertigo', 51.5301234, 0.7101234 ] );
	} );

	await test( 'then offers the next row', async () => {
		assert.strictEqual( s.savedName.value, 'Vertigo' );
		assert.strictEqual( s.primaryAction.value.label, 'Place Rage' );
		assert.strictEqual( s.defaultAction.value.label, 'Done' );
	} );

	await test( 'the aim follows the type: a ride is its centre, or its station', async () => {
		assert.strictEqual( s.aim.value, 'the centre of Vertigo, or its station if it runs on a track' );
	} );

	await test( 'the next row: coordinates it already has are shown, and Replace', async () => {
		s.onPrimary();
		await tick();
		assert.strictEqual( s.title.value, 'Place Rage' );
		assert.deepStrictEqual( s.existing.value, { lat: '51.5', lon: '0.7' } );
		assert.strictEqual( s.primaryAction.value.label, 'Replace coordinates' );
		assert.strictEqual( s.primaryAction.value.disabled, true, 'the cross has not moved for this one' );
		assert.strictEqual( s.aim.value, 'the station of Rage' );
		map.moveTo( 51.531, 0.712, 19 );
		s.onPrimary();
		await tick();
		assert.strictEqual( edits[ 1 ].summary.indexOf( 'Replaced coordinates' ), 0 );
	} );

	await test( 'the last one saved: Done only, and closing purges the park', async () => {
		assert.strictEqual( s.primaryAction.value.label, 'Done' );
		assert.strictEqual( s.defaultAction.value, null );
		s.onPrimary();
		await tick();
		assert.strictEqual( s.isOpen.value, false );
		assert.deepStrictEqual( posts, [ { action: 'purge', titles: 'Adventure Island (UK)' } ] );
	} );

	await test( 'reopening keeps the view and the pins placed this visit', async () => {
		map.moveTo( 51.6, 0.8, 18 );
		const q = payload( [ { page: 'Twins', kind: 'ride', name: 'Twins', word: 'Ride', done: false } ],
			{ savedPins: p.savedPins } );
		await openOn( s, q );
		assert.strictEqual( map.pins.length, 3, JSON.stringify( map.pins ) );
		assert.deepStrictEqual( [ map.at.lat, map.at.lon, map.at.zoom ], [ 51.531, 0.712, 19 ] );
	} );

	await test( 'a page it cannot write: says why, and offers the editor', async () => {
		assert.strictEqual( s.pageState.value, 'blocked' );
		assert.ok( /more than one infobox/.test( s.blockedText.value ) );
		assert.strictEqual( s.primaryAction.value.label, 'Open the editor' );
		s.onPrimary();
		assert.strictEqual( global.window.opened, '/wiki/Twins?action=edit' );
		s.onDefault();
	} );

	await test( 'an edit conflict is reported and nothing is marked', async () => {
		const q = payload( [ { page: 'Vertigo', kind: 'ride', name: 'Vertigo', word: 'Ride', done: false } ] );
		await openOn( s, q );
		map.moveTo( 51.7, 0.9, 18 );
		editResult = 'editconflict';
		s.onPrimary();
		await tick();
		editResult = null;
		assert.strictEqual( s.error.value, 'Someone else saved Vertigo just now. Try again.' );
		assert.deepStrictEqual( q.saved, [] );
		assert.strictEqual( s.savedName.value, '' );
	} );

	await test( 'no page at all: blocked, not an error', async () => {
		s.onDefault();
		await openOn( s, payload( [ { page: 'Nowhere', kind: 'ride', name: 'Nowhere', word: 'Ride', done: false } ] ) );
		assert.strictEqual( s.pageState.value, 'blocked' );
		assert.ok( /doesn’t have a page yet/.test( s.blockedText.value ) );
	} );

	// ── from a coordinate on the page ──────────────────────────────────────
	const chipSaved = [];
	const chipPayload = ( canEdit ) => ( {
		chip: { page: 'Stealth', name: 'Stealth', subtitle: 'Thorpe Park, Chertsey', kind: 'coaster',
			lat: 51.405064, lon: -0.51538, canEdit: canEdit },
		purge: 'Thorpe Park',
		onSaved: ( lat, lon ) => chipSaved.push( [ lat, lon ] )
	} );

	await test( 'a coordinate opens a map of it: the pin, no cross, links out', async () => {
		s.onDefault();
		posts = [];
		global.getComputedStyle = () => ( { getPropertyValue: ( n ) => n === '--t-type-coaster' ? '#e73235' : '' } );
		global.document = { documentElement: {} };
		await openOn( s, chipPayload( false ) );
		assert.strictEqual( s.mode.value, 'view' );
		assert.strictEqual( s.title.value, 'Stealth' );
		assert.strictEqual( s.subtitle.value, 'Thorpe Park, Chertsey' );
		assert.deepStrictEqual( map.view, { center: [ 51.405064, -0.51538 ], zoom: 17 } );
		assert.deepStrictEqual( map.subject, [ 51.405064, -0.51538, 'Stealth', '#e73235' ] );
		assert.strictEqual( s.coords.value, '51.405064, -0.51538' );
		assert.deepStrictEqual( s.links.value.map( ( l ) => l.label ),
			[ 'Google Maps', 'Apple Maps', 'OpenStreetMap', 'More map services' ] );
		assert.ok( s.links.value[ 3 ].href.endsWith( 'pagename=Stealth&params=51.405064_N_0.51538_W_' ),
			s.links.value[ 3 ].href );
		assert.strictEqual( s.primaryAction.value, null );
		assert.strictEqual( s.defaultAction.value, null, 'a reader who cannot edit gets no Move' );
	} );

	await test( 'an editor can move the pin: placing starts where it is', async () => {
		s.onDefault();
		assert.strictEqual( s.mode.value, 'view', 'no Move without the right to edit' );
		s.onToggle( false );
		await openOn( s, chipPayload( true ) );
		assert.strictEqual( s.defaultAction.value.label, 'Move the pin' );
		s.onDefault();
		await tick();
		assert.strictEqual( s.mode.value, 'place' );
		assert.strictEqual( s.title.value, 'Move Stealth' );
		assert.strictEqual( s.pageState.value, 'ok' );
		assert.strictEqual( s.existing.value, null, 'no "already has coordinates" warning here' );
		assert.strictEqual( s.primaryAction.value.disabled, true );
		assert.strictEqual( s.defaultAction.value.label, 'Cancel' );
	} );

	await test( 'Cancel goes back to the map, not out of the dialog', async () => {
		s.onDefault();
		assert.strictEqual( s.mode.value, 'view' );
		assert.strictEqual( s.isOpen.value, true );
	} );

	await test( 'saving a move rewrites that infobox and returns to the map', async () => {
		s.onDefault();
		await tick();
		map.moveTo( 51.4052, -0.5149, 18 );
		s.onPrimary();
		await tick();
		const e = edits[ edits.length - 1 ];
		assert.strictEqual( e.title, 'Stealth' );
		assert.ok( e.text.includes( '|coord_lat  = 51.4052\n|coord_long = -0.5149\n' ), e.text );
		assert.strictEqual( e.summary, 'Moved coordinates on a satellite map' );
		assert.strictEqual( s.mode.value, 'view' );
		assert.strictEqual( s.savedName.value, 'Stealth' );
		assert.strictEqual( s.coords.value, '51.4052, -0.5149' );
		assert.deepStrictEqual( map.subject.slice( 0, 2 ), [ 51.4052, -0.5149 ] );
		assert.deepStrictEqual( chipSaved, [ [ 51.4052, -0.5149 ] ] );
		s.onToggle( false );
		assert.deepStrictEqual( posts, [ { action: 'purge', titles: 'Thorpe Park' } ] );
	} );

	await test( 'a coordinate changed since the page loaded is not overwritten', async () => {
		await openOn( s, chipPayload( true ) ); // still shows the old 51.405064
		s.onDefault();
		await tick();
		assert.strictEqual( s.pageState.value, 'blocked' );
		assert.ok( /changed Stealth’s coordinates after this page loaded/.test( s.blockedText.value ), s.blockedText.value );
		assert.strictEqual( s.primaryAction.value.label, 'Open the editor' );
	} );

	// ── Historic ───────────────────────────────────────────────────────────
	const h = mod.exports.setup();
	const JUL2016 = Date.UTC( 2016, 6, 13 );
	const at = ( release, published, captured ) =>
		( { release: release, published: published, captured: captured, provider: 'Vantor', maxZoom: 19 } );
	const hp = payload( ROWS.map( ( r ) => Object.assign( {}, r ) ), { center: [ 44.5867, 38.0534 ] } );

	await test( 'Historic says Loading until the list is whole, then shows the oldest', async () => {
		let release;
		waybackHold = new Promise( ( r ) => { release = r; } );
		wayback = [ at( 40, '2026-01-29', null ), at( 55, '2017-06-14', JUL2016 ),
			at( 23, '2014-12-03', Date.UTC( 2010, 5, 12 ) ) ];
		await openOn( h, hp );
		h.setBasemap( 'historic' );
		await tick();
		assert.strictEqual( h.historyState.value, 'loading' );
		assert.strictEqual( map.release, undefined, 'nothing put on the map yet' );
		release();
		waybackHold = null;
		await tick();
		assert.strictEqual( h.historyState.value, 'ready' );
		assert.deepStrictEqual( h.historyItems.value.map( ( i ) => i.label ),
			[ 'Before January 2026', '13 July 2016', '12 June 2010' ] );
		assert.strictEqual( map.release, 23 );
		assert.strictEqual( h.canStep( 1 ), false, 'nothing older' );
		assert.strictEqual( h.canStep( -1 ), true );
	} );

	await test( 'Newer steps through the list', async () => {
		h.step( -1 );
		assert.strictEqual( map.release, 55 );
		assert.strictEqual( h.releaseValue.value, 55 );
	} );

	await test( 'another area: the old list stays, inert, and the capture showing is kept', async () => {
		const before = waybackAsked;
		map.moveTo( 44.5868, 38.0535, 17 );
		assert.strictEqual( waybackAsked, before, 'a small move asks nothing' );
		let release;
		waybackHold = new Promise( ( r ) => { release = r; } );
		wayback = [ at( 40, '2026-01-29', null ), at( 56, '2017-06-14', JUL2016 ) ];
		map.moveTo( 44.7, 38.2, 17 );
		await tick( 250 );
		assert.strictEqual( h.historyBusy.value, true );
		assert.strictEqual( h.historyDim.value, true, 'dim past 200ms' );
		assert.strictEqual( h.historyItems.value.length, 3, 'old list kept' );
		assert.strictEqual( h.canStep( 1 ), false, 'and inert' );
		release();
		waybackHold = null;
		await tick();
		assert.strictEqual( h.historyBusy.value, false );
		assert.strictEqual( map.release, 56, 'the capture here that 55 shows' );
	} );

	await test( 'a save names the imagery it was placed on', async () => {
		map.moveTo( 44.70001, 38.20001, 18 );
		h.onPrimary();
		await tick();
		// Replaced: Vertigo was placed earlier in this file.
		assert.strictEqual( edits[ edits.length - 1 ].summary,
			'Replaced coordinates, placed on 13 July 2016 satellite imagery from [[Adventure Island (UK)]]' );
	} );

	await test( 'back to Satellite drops the archive layer', async () => {
		h.setBasemap( 'satellite' );
		assert.strictEqual( map.basemap, 'satellite' );
		assert.strictEqual( map.release, null );
	} );

	// ── from an attraction's own Add coordinates: a list of one ───────────
	s.onDefault();
	PAGES.Babele = '{{Infobox ride\n|name     = Babele\n|park     = [[Etnaland]]\n|status   = operating\n}}';
	PAGES[ 'Twin towers' ] = '{{Infobox ride\n|park = [[Etna Land]]\n}}\n{{Infobox ride\n|park = [[Elsewhere]]\n}}';
	const single = ( page, park, ready ) => {
		const q = {
			park: { page: park, name: 'Etnaland' },
			center: null,
			query: 'Etnaland, Belpasso, Italy',
			placed: [],
			rows: [ { page: page, kind: 'ride', name: page, word: 'Ride', done: false } ],
			index: 0,
			got: [],
			onSaved: function ( pg, lat, lon ) { this.got.push( [ pg, lat, lon ] ); }
		};
		q.ready = ready ? ready( q ) : undefined;
		return q;
	};
	posts = [];
	let release;
	const one = single( 'Babele', 'Etnaland', ( q ) => new Promise( ( r ) => { release = r; } ).then( () => {
		q.center = [ 37.535, 14.935 ];
		q.placed = [ [ 'Storm', 37.53516, 14.93596 ] ];
		q.purge = 'Etnaland';
	} ) );

	await test( 'one attraction: the dialog opens at once, the map waits for the park', async () => {
		map = null;
		await openOn( s, one );
		assert.strictEqual( s.isOpen.value, true );
		assert.strictEqual( s.title.value, 'Place Babele' );
		assert.strictEqual( s.subtitle.value, 'Ride at Etnaland' );
		assert.strictEqual( map, null, 'no map before the park answers' );
		release();
		await tick();
		assert.deepStrictEqual( map.view, { center: [ 37.535, 14.935 ], zoom: 17 } );
		assert.deepStrictEqual( map.pins, [ [ 'Storm', 37.53516, 14.93596 ] ] );
	} );

	await test( 'saving it hands back the point, then Done, and closing purges the park', async () => {
		map.moveTo( 37.5351, 14.9351, 18 );
		s.onPrimary();
		await tick();
		assert.strictEqual( edits[ edits.length - 1 ].title, 'Babele' );
		assert.strictEqual( edits[ edits.length - 1 ].summary,
			'Added coordinates, placed on a satellite map from [[Etnaland]]' );
		assert.deepStrictEqual( one.got, [ [ 'Babele', 37.5351, 14.9351 ] ] );
		assert.strictEqual( s.primaryAction.value.label, 'Done' );
		assert.strictEqual( s.defaultAction.value, null );
		s.onPrimary();
		await tick();
		assert.strictEqual( s.isOpen.value, false );
		assert.deepStrictEqual( posts, [ { action: 'purge', titles: 'Etnaland' } ] );
	} );

	await test( 'a park with nothing to give: the map searches instead', async () => {
		let asked = null;
		const geocode = mapStub.geocode;
		mapStub.geocode = ( query ) => { asked = query; return Promise.resolve( null ); };
		await openOn( s, single( 'Babele', 'Nowhere park', () => Promise.resolve() ) );
		await tick();
		mapStub.geocode = geocode;
		assert.strictEqual( asked, 'Etnaland, Belpasso, Italy' );
		assert.deepStrictEqual( map.view, { center: [ 20, 0 ], zoom: 2 } );
		s.onDefault();
	} );

	await test( 'two infoboxes: the one whose Park is linked as the button said', async () => {
		posts = [];
		const q = single( 'Twin towers', 'Etna Land', ( r ) => Promise.resolve().then( () => {
			r.center = [ 37.5, 14.9 ];
			r.purge = 'Etnaland';
		} ) );
		await openOn( s, q );
		await tick();
		assert.strictEqual( s.pageState.value, 'ok' );
		map.moveTo( 37.501, 14.901, 18 );
		s.onPrimary();
		await tick();
		assert.ok( PAGES[ 'Twin towers' ].startsWith(
			'{{Infobox ride\n|park = [[Etna Land]]\n|coord_lat = 37.501\n|coord_long = 14.901\n}}' ),
			PAGES[ 'Twin towers' ] );
		s.onPrimary();
		await tick();
		assert.deepStrictEqual( posts, [ { action: 'purge', titles: 'Etnaland' } ],
			'the redirect\'s target, not the redirect' );
	} );

	console.log( '\n' + passed + ' passed' );
} )();
