/*
 * Offline checks for relocate-wikitext.js.
 *
 * Run:  node Gadgets/Relocate-harness/wikitext_tests.js
 *
 * HELTER is Helter Skelter (Adventure Island) as it stood at revision 393762,
 * the case the gadget was built for.
 */
'use strict';
const assert = require( 'assert' );
const wt = require( '../Relocate/relocate-wikitext.js' );

const HELTER = `{{Infobox ride
|units        = metric
|image        =
|name         = Helter Skelter
|park         = [[Adventure Island (UK)|Adventure Island]]
|location     = Southend-on-Sea, Essex, England
|coord_lat    = 51.533003
|coord_long   = 0.713704
|country      = UK
|status       = operating
|opened       = May 1986
|closed       =
|cost         =
|min_height_unaccompanied = 120
|manufacturer = [[Supercar]]
|builder      =
|designer     =
|product      = [[Lighthouse Slip (Supercar product)|Lighthouse Slip]]
|dimension1   =
|dimension2   =
|capacity     =
|riders/hour  =
|height       =
|category1    = Helter Skelter
}}
{{infobox past
 |park        = [[Funland Hayling Island]]
 |location    = Hayling Island, Hampshire, England, UK
 |country     = UK
 |opened      = 1976
 |closed      = 1985
 |cost        =
 |replaced    =
 |replacement =
}}
{{infobox past
 |park        = [[Harbour Park|Butlin's Park]]
 |location    = Littlehampton, West Sussex, England, UK
 |country     = UK
 |opened      = ''1962 or earlier''
 |closed      = 1975
 |cost        =
 |replaced    =
 |replacement =
}}

'''Helter Skelter''' is a [[Helter Skelter]] built by UK manufacturer [[Supercar]] currently located at [[Adventure Island (UK)|Adventure Island]] in Southend-on-Sea, Essex, England, UK.
{{Navplate park}}
[[Category:Helter Skelter]]
[[Category:Lighthouse Slip (Supercar product)]]`;

let passed = 0;
function test( name, fn ) {
	try { fn(); passed++; } catch ( e ) {
		console.error( 'FAIL ' + name + '\n' + e.message );
		process.exitCode = 1;
	}
}

// ── read ──────────────────────────────────────────────────────────────────
test( 'reads the main infobox and both past blocks', function () {
	const s = wt.read( HELTER );
	assert.strictEqual( s.error, undefined );
	assert.strictEqual( s.infobox, 'Infobox ride' );
	assert.strictEqual( s.pasts.length, 2 );
	assert.strictEqual( s.name, 'Helter Skelter' );
	assert.strictEqual( s.status, 'operating' );
	assert.strictEqual( s.stint.park, '[[Adventure Island (UK)|Adventure Island]]' );
	assert.strictEqual( s.stint.coord_lat, '51.533003' );
	assert.strictEqual( s.stint.opened, 'May 1986' );
	assert.strictEqual( s.stint.closed, '' );
} );

test( 'a pipe inside a link does not split the param', function () {
	const s = wt.read( HELTER );
	const product = s.main.params.find( ( p ) => p.key === 'product' );
	assert.strictEqual( product.value, '[[Lighthouse Slip (Supercar product)|Lighthouse Slip]]' );
} );

test( 'multitrack is refused', function () {
	assert.strictEqual( wt.read( '{{Infobox coaster multitrack\n|name=X\n}}' ).error, 'multitrack' );
} );

test( 'no infobox is reported', function () {
	assert.strictEqual( wt.read( 'Just prose.' ).error, 'noinfobox' );
} );

test( 'a template nested in a value is not the infobox', function () {
	const s = wt.read( '{{Infobox ride\n|name = A {{nowrap|B}}\n|park = [[P]]\n}}' );
	assert.strictEqual( s.name, 'A {{nowrap|B}}' );
	assert.strictEqual( s.stint.park, '[[P]]' );
} );

test( 'untouched round trip is byte-identical', function () {
	const s = wt.read( HELTER );
	const tpl = wt.parseTemplate( HELTER, s.main.start );
	let out = '{{' + tpl.head;
	tpl.params.forEach( ( p ) => { out += '|' + ( p.key === null ? p.raw : p.lead + p.value + p.trail ); } );
	out += '}}';
	assert.strictEqual( out, HELTER.slice( s.main.start, s.main.end ) );
} );

// ── apply: the Helter Skelter case, to a travelling showman ───────────────
function travelling() {
	const s = wt.read( HELTER );
	return wt.apply( HELTER, {
		closed: '2025',
		stint: s.stint,
		name: 'Helter Skelter',
		status: 'operating',
		next: {
			park: '', owner: 'John Smith', location: 'Travelling', country: 'UK',
			coord_lat: '', coord_long: '', opened: '2026'
		}
	} );
}

test( 'the old stint becomes the topmost past block', function () {
	const r = travelling();
	const s = wt.read( r.text );
	assert.strictEqual( s.pasts.length, 3 );
	const top = r.text.slice( s.pasts[ 0 ].start, s.pasts[ 0 ].end );
	assert.strictEqual( top, [
		'{{infobox past',
		' |name        = Helter Skelter',
		' |park        = [[Adventure Island (UK)|Adventure Island]]',
		' |location    = Southend-on-Sea, Essex, England',
		' |country     = UK',
		' |coord_lat   = 51.533003',
		' |coord_long  = 0.713704',
		' |opened      = May 1986',
		' |closed      = 2025',
		' |cost        = ',
		' |replaced    = ',
		' |replacement = ',
		'}}'
	].join( '\n' ) );
	// The older two follow, untouched.
	assert.ok( r.text.indexOf( '[[Funland Hayling Island]]' ) > s.pasts[ 0 ].end );
	assert.ok( r.text.indexOf( "[[Harbour Park|Butlin's Park]]" ) > r.text.indexOf( '[[Funland Hayling Island]]' ) );
} );

test( 'the main infobox describes the new location', function () {
	const r = travelling();
	const s = wt.read( r.text );
	assert.strictEqual( s.stint.park, '' );
	assert.strictEqual( s.stint.owner, 'John Smith' );
	assert.strictEqual( s.stint.location, 'Travelling' );
	assert.strictEqual( s.stint.coord_lat, '' );
	assert.strictEqual( s.stint.opened, '2026' );
	assert.strictEqual( s.stint.country, 'UK' );
	assert.strictEqual( s.name, 'Helter Skelter' );
} );

test( 'owner is added under park, in the infobox layout', function () {
	const r = travelling();
	assert.ok( r.text.indexOf( '|park         = \n|owner        = John Smith\n|location     = Travelling\n' ) !== -1,
		r.text.slice( 0, 400 ) );
} );

test( 'nothing below the infoboxes moves without a lead', function () {
	const r = travelling();
	const tail = HELTER.slice( HELTER.indexOf( "\n\n'''Helter" ) );
	assert.ok( r.text.endsWith( tail ) );
} );

test( 'params outside the stint are unchanged', function () {
	const r = travelling();
	[ '|min_height_unaccompanied = 120\n', '|manufacturer = [[Supercar]]\n', '|category1    = Helter Skelter\n}}' ]
		.forEach( ( line ) => assert.ok( r.text.indexOf( line ) !== -1, line ) );
} );

// ── apply: to a park, with a rename ───────────────────────────────────────
test( 'moving to a park with a new name', function () {
	const s = wt.read( HELTER );
	const r = wt.apply( HELTER, {
		closed: 'October 2025', stint: s.stint, name: 'Lighthouse', status: 'operating',
		next: {
			park: wt.parkLink( { page: 'Funland (London)', name: 'Funland' } ),
			location: 'London, England', country: 'UK',
			coord_lat: '51.510583', coord_long: '-0.132934', opened: 'April 2026'
		}
	} );
	const after = wt.read( r.text );
	assert.strictEqual( after.stint.park, '[[Funland (London)|Funland]]' );
	assert.strictEqual( after.name, 'Lighthouse' );
	assert.strictEqual( after.stint.owner, '' );
	assert.ok( r.text.indexOf( '|owner' ) === -1, 'no blank owner added' );
	assert.ok( r.past.indexOf( '|name        = Helter Skelter' ) !== -1 );
} );

// ── name history and the operator alias ───────────────────────────────────
const RENAMED = `{{Infobox roller coaster
| name1 = Old Name
| name1From = 1990
| name1To = 2000
| name2 = New Name
| name2From = 2000
| park = [[Some Park]]
| operator = [[Showman Co]]
| location = Town
| status = operating
| opened = 1990
}}
Text.`;

test( 'the name family moves to the past block and the main gets |name=', function () {
	const s = wt.read( RENAMED );
	assert.strictEqual( s.name, 'New Name' );
	const r = wt.apply( RENAMED, {
		closed: '2024', stint: s.stint, name: 'New Name', status: 'in storage',
		next: { park: '', location: 'In storage', owner: '' }
	} );
	const after = wt.read( r.text );
	assert.deepStrictEqual( after.names.map( ( p ) => p.key ), [ 'name' ] );
	assert.strictEqual( after.name, 'New Name' );
	[ 'name1', 'name1From', 'name1To', 'name2', 'name2From' ].forEach( ( k ) => {
		assert.ok( new RegExp( '\\|' + k + ' +=' ).test( r.past ), k );
	} );
	// The alias was read as owner, carried to the past block as owner...
	assert.ok( /\|owner +\= \[\[Showman Co\]\]/.test( r.past ), r.past );
	// ...and cleared under its own key in the main infobox.
	assert.ok( /\| operator = \n/.test( r.text ), r.text );
	assert.strictEqual( after.status, 'in storage' );
	// No past blocks before: this one goes right under the main infobox.
	assert.ok( /\}\}\n\{\{infobox past\n/.test( r.text ) );
} );

// ── escaping and the lead ─────────────────────────────────────────────────
test( 'a typed pipe cannot end the param', function () {
	assert.strictEqual( wt.escapeValue( 'A | B' ), 'A {{!}} B' );
	assert.strictEqual( wt.escapeValue( '[[A|B]]' ), '[[A|B]]' );
	assert.strictEqual( wt.escapeValue( 'x }} y' ), 'x &#125;&#125; y' );
} );

test( 'finds the lead paragraph', function () {
	const lead = wt.findLead( HELTER );
	assert.ok( lead.text.startsWith( "'''Helter Skelter'''" ) );
	assert.ok( lead.text.endsWith( 'England, UK.' ) );
} );

test( 'suggests a lead for the common shape', function () {
	const lead = wt.findLead( HELTER ).text;
	const s = wt.suggestLead( lead, '[[Adventure Island (UK)|Adventure Island]]', 'currently owned by travelling showman John Smith' );
	assert.ok( s.endsWith( 'currently owned by travelling showman John Smith.' ), s );
	assert.strictEqual( wt.suggestLead( 'Nothing here.', '[[X]]', 'y' ), null );
} );

test( 'a replacement lead is spliced in place', function () {
	const s = wt.read( HELTER );
	const r = wt.apply( HELTER, {
		closed: '2025', stint: s.stint, name: 'Helter Skelter', status: 'operating',
		next: { location: 'Travelling', owner: 'X' }, lead: "'''Helter Skelter''' travels."
	} );
	assert.ok( r.text.indexOf( "'''Helter Skelter''' travels.\n{{Navplate park}}" ) !== -1 );
} );

console.log( passed + ' passed' + ( process.exitCode ? ', some FAILED' : '' ) );
