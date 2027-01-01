/*
 * Offline checks for relocate-dialog.vue's setup(), driven with a fake mw.
 *
 * Run:  node Gadgets/Relocate-harness/dialog_tests.js
 *
 * Needs the Vue SFC parser, which lives in the ImageWizard harness's
 * node_modules (npm install there once — see its README).
 *
 * The case this file exists for: relocating to a park the wiki has never heard
 * of. The park search only sees Amusement_Parks rows, so without the "use what
 * I typed" item a new park cannot be chosen at all and the dialog refuses to
 * continue — which is exactly how it was first reported broken.
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );
const fs = require( 'fs' );

const REPO = path.resolve( __dirname, '..' );
const HARNESS = path.join( REPO, 'ImageWizard-harness', 'node_modules' );
const { parse } = require( path.join( HARNESS, '@vue/compiler-sfc' ) );
const vue = require( path.join( HARNESS, 'vue' ) );

const HELTER = fs.readFileSync( path.join( __dirname, 'wikitext_tests.js' ), 'utf8' )
	.split( 'const HELTER = `' )[ 1 ].split( '`;' )[ 0 ];
// The lookup's marker for its synthetic "use what I typed" item.
const NEW = String.fromCharCode( 0 ) + 'new:';

// The wiki, as far as these tests are concerned: one park with a Cargo row, a
// redirect to it, a page with no park infobox, and nothing at all for
// "Smith's Fun Fair".
const CARGO = {
	'Funland (London)': {
		Page: 'Funland (London)', Name: 'Funland', Location: 'London, England',
		Country: 'UK', State: '', Lat: '51.510583', Lon: '-0.132934', Status: 'operating'
	}
};
const PAGES = { 'Funland London': 'Funland (London)', 'Old Fairground Site': 'Old Fairground Site' };

let submitted = null;
global.mw = {
	config: { get: ( k ) => ( { wgPageName: 'Helter_Skelter_(Adventure_Island)' } )[ k ] },
	util: { getUrl: ( t, q ) => '/wiki/' + t + ( q ? '?action=' + q.action : '' ) },
	user: { tokens: { get: () => 'abc+\\' } },
	Api: function () {
		this.get = ( p ) => {
			if ( p.action === 'query' && p.prop === 'info' ) {
				const hit = PAGES[ p.titles ];
				return Promise.resolve( { query: { pages: [ hit ? { title: hit } : { missing: true, title: p.titles } ] } } );
			}
			if ( p.action === 'query' ) {
				return Promise.resolve( {
					curtimestamp: '2026-09-21T10:00:00Z',
					query: { pages: [ { title: 'Helter Skelter (Adventure Island)', revisions: [ {
						timestamp: '2026-06-27T16:58:20Z', slots: { main: { content: HELTER } }
					} ] } ] }
				} );
			}
			if ( p.action === 'cargoquery' ) {
				const exact = / = '([^']*)'/.exec( p.where );
				const rows = Object.keys( CARGO ).map( ( k ) => CARGO[ k ] ).filter( ( r ) => exact ?
					r.Page === exact[ 1 ] :
					r.Page.toLowerCase().indexOf( /LIKE '([^%']*)/.exec( p.where )[ 1 ].toLowerCase() ) !== -1 );
				return Promise.resolve( { cargoquery: rows.map( ( r ) => ( { title: r } ) ) } );
			}
			return Promise.resolve( {} );
		};
		this.post = () => Promise.resolve( {} );
		this.postWithEditToken = () => Promise.resolve( {} );
	}
};
global.window = { location: {}, confirm: () => true };
global.document = {
	body: { appendChild() {} },
	createElement: ( t ) => ( {
		tag: t, children: [], style: {},
		appendChild( c ) { this.children.push( c ); },
		submit() { submitted = this; }
	} )
};

const script = parse( fs.readFileSync( path.join( REPO, 'Relocate', 'relocate-dialog.vue' ), 'utf8' ) ).descriptor.script.content;
const mod = { exports: {} };
new Function( 'require', 'module', 'exports', script )(
	( n ) => n === 'vue' ? vue : n === '@wikimedia/codex' ? {} :
		require( path.join( REPO, 'Relocate', n.replace( './', '' ) ) ),
	mod, mod.exports );

// Long enough for the search debounce (200ms) and the follow-up lookups.
const tick = ( ms = 340 ) => new Promise( ( r ) => setTimeout( r, ms ) );

async function openOn( kind, typed ) {
	const s = mod.exports.setup();
	s.open( {} );
	await tick( 20 );
	s.setKind( kind );
	s.onParkInput( typed );
	await tick();
	const labels = s.parkItems.value.map( ( i ) => i.label );
	const synthetic = s.parkItems.value.find( ( i ) => i.value.indexOf( NEW ) === 0 );
	return { s, labels, synthetic };
}
async function submit( s ) {
	s.leaving.value = false;
	s.onPrimary();
	await tick( 20 );
	const fields = {};
	submitted.children.forEach( ( c ) => { fields[ c.name ] = c.value; } );
	return fields;
}
const paramOf = ( text, key ) => ( new RegExp( '\\|' + key + ' *= *(.*)' ).exec( text ) || [ , null ] )[ 1 ];

let passed = 0;
async function test( name, fn ) {
	try { await fn(); passed++; } catch ( e ) {
		console.error( 'FAIL ' + name + '\n' + e.message );
		process.exitCode = 1;
	}
}

( async () => {
	await test( 'a park with no page can be chosen and continued', async () => {
		const { s, labels, synthetic } = await openOn( 'park', "Smith's Fun Fair" );
		assert.deepStrictEqual( labels, [ 'Use “Smith\'s Fun Fair”' ] );
		assert.ok( synthetic, 'the typed name is offered' );
		s.onParkSelect( synthetic.value );
		await tick( 20 );
		assert.strictEqual( s.park.value.page, "Smith's Fun Fair" );
		assert.strictEqual( s.park.value.isNew, true );
		assert.strictEqual( s.primaryAction.value.disabled, false, 'the button is enabled' );

		s.location.value = 'Sheffield, South Yorkshire, England';
		s.country.value = 'UK';
		const fields = await submit( s );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'park' ), "[[Smith's Fun Fair]]" );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'location' ), 'Sheffield, South Yorkshire, England' );
		assert.strictEqual( fields.wpSummary, "Relocated: Adventure Island → Smith's Fun Fair" );
	} );

	await test( 'unticking the link writes the park as plain text', async () => {
		const { s, synthetic } = await openOn( 'park', 'Some Showground' );
		s.onParkSelect( synthetic.value );
		await tick( 20 );
		s.parkLinked.value = false;
		const fields = await submit( s );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'park' ), 'Some Showground' );
	} );

	await test( 'a typed name that is a redirect resolves to its target', async () => {
		const { s, synthetic } = await openOn( 'park', 'Funland London' );
		s.onParkSelect( synthetic.value );
		await tick( 60 );
		assert.strictEqual( s.park.value.page, 'Funland (London)' );
		assert.ok( !s.park.value.isNew, 'not flagged as a new park' );
		// …and its Cargo row fills the location fields, as picking it would.
		assert.strictEqual( s.location.value, 'London, England' );
		assert.strictEqual( s.lat.value, '51.510583' );
	} );

	await test( 'a page with no park row is linked, and its details left blank', async () => {
		const { s, synthetic } = await openOn( 'park', 'Old Fairground Site' );
		s.onParkSelect( synthetic.value );
		await tick( 60 );
		assert.strictEqual( s.park.value.page, 'Old Fairground Site' );
		assert.ok( !s.park.value.isNew );
		assert.strictEqual( s.location.value, '' );
		const fields = await submit( s );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'park' ), '[[Old Fairground Site]]' );
	} );

	await test( 'a park with a row is still picked from the menu', async () => {
		const { s, labels } = await openOn( 'park', 'Funland' );
		assert.strictEqual( labels[ 0 ], 'Funland (London)' );
		s.onParkSelect( 'Funland (London)' );
		await tick( 20 );
		assert.strictEqual( s.park.value.name, 'Funland' );
		assert.strictEqual( s.lon.value, '-0.132934' );
		const fields = await submit( s );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'park' ), '[[Funland (London)|Funland]]' );
	} );

	await test( 'storage at a park with no page', async () => {
		const { s, synthetic } = await openOn( 'storage', 'A New Yard' );
		s.onParkSelect( synthetic.value );
		await tick( 20 );
		const fields = await submit( s );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'park' ), '[[A New Yard]]' );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'location' ), 'In storage' );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'status' ), 'in storage' );
	} );

	await test( 'link-breaking characters never reach the park link', async () => {
		const { s, synthetic } = await openOn( 'park', 'Bad [[Name]] | here' );
		s.onParkSelect( synthetic.value );
		await tick( 20 );
		const fields = await submit( s );
		assert.strictEqual( paramOf( fields.wpTextbox1, 'park' ), '[[Bad Name here]]' );
	} );

	console.log( passed + ' passed' + ( process.exitCode ? ', some FAILED' : '' ) );
} )();
