/*
 * Offline checks for add-attractions-wikitext.js, against real park pages
 * (fixtures/, saved from the API on 2026-10-02) and the Manual of Style's
 * two-level template.
 *
 * Run:  node Gadgets/AddAttractions-harness/wikitext_tests.js
 *
 * On the wiki relocate-wikitext.js is listed on this gadget's line, so
 * require( './relocate-wikitext.js' ) resolves; here it is redirected to
 * Relocate's copy.
 */
'use strict';
const assert = require( 'assert' );
const fs = require( 'fs' );
const path = require( 'path' );
const Module = require( 'module' );

const resolve = Module._resolveFilename;
Module._resolveFilename = function ( request, parent, ...rest ) {
	if ( request === './relocate-wikitext.js' ) {
		return path.join( __dirname, '../Relocate/relocate-wikitext.js' );
	}
	return resolve.call( this, request, parent, ...rest );
};
const aw = require( '../AddAttractions/add-attractions-wikitext.js' );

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

function fixture( name ) {
	return fs.readFileSync( path.join( __dirname, 'fixtures', name + '.wikitext' ), 'utf8' );
}

const ATLANTIS = fixture( 'Atlantis_Marmaris_Water_Park' );
const SUNRISE = fixture( 'World_Of_Sunrise' );
const HAPPY = fixture( 'Happy_Land_(Basra)' );

const TWO_LEVEL = `{{Infobox amusement park
|name1    = Splashland
|location = Orlando
|state    = Florida
|country  = USA
}}
'''Splashland''' is a water park.

==Operating==
===Coasters===
{| class= "wikitable sortable"
! Name
! Manufacturer
! Type
! Opened
|-
| [[Big One]]
| [[Arrow]]
| Looping
| 1990
|}

==Defunct==
===Coasters===
{| class= "wikitable sortable"
|-
! Name
! Manufacturer
! Type
! Opened
! Closed
! Fate
|}

==References==
<references />
{{Park footer}}`;

const BARE = `{{Infobox amusement park
|name1   = Nowhere Park
|country = Turkey
}}
'''Nowhere Park''' is a park.

{{Park footer}}`;

const ATL_PARK = aw.readPark( ATLANTIS, 'Atlantis Marmaris Water Park' );

const RAINBOW = {
	name: 'Rainbow Slide', title: 'Rainbow Slide (Atlantis Marmaris Water Park)',
	class: 'Body', types: [ 'Racer' ], lanes: '2', environment: 'Outdoors',
	containment: 'Open', exit: 'Pool', lat: 36.843652670831744, lon: 28.254503721426683
};

// ── reading ──────────────────────────────────────────────────────────────────

check( 'readPark takes the park infobox', () => {
	assert.deepStrictEqual( ATL_PARK, {
		page: 'Atlantis Marmaris Water Park', name: 'Atlantis Marmaris Water Park',
		location: 'Marmaris, Mugla', state: '', country: 'Turkey',
		lat: 36.843689450359854, lon: 28.25442117572655, status: 'operating', closed: ''
	} );
} );

check( 'readPark: no park infobox is null', () => {
	assert.strictEqual( aw.readPark( "'''X''' is a ride.", 'X' ), null );
} );

check( 'tableEntries reads every linked row, by column name', () => {
	const rows = aw.tableEntries( ATLANTIS );
	assert.strictEqual( rows.length, 8 );
	assert.deepStrictEqual( rows[ 0 ], {
		title: 'Black Hole (Atlantis Marmaris Waterpark)', name: 'Black Hole',
		manufacturer: '', class: 'Tube', types: [], opened: '',
		kind: 'present', status: 'operating', relocated: false, closed: '', fate: '', replacement: null,
		converted: false
	} );
	assert.deepStrictEqual( rows[ 3 ].types, [ 'Racer' ] );
} );

check( 'tableEntries: every link in the type cell is a type, whatever separates them', () => {
	const rainbow = aw.tableEntries( SUNRISE ).filter( ( r ) => r.name === 'Rainbow Slide' )[ 0 ];
	assert.deepStrictEqual( rainbow.types, [ 'Wide', 'Kiddie Slide' ] );
	const kiddie = aw.tableEntries( SUNRISE ).filter( ( r ) => r.name === 'Kiddie Tube Slide' )[ 0 ];
	assert.deepStrictEqual( kiddie.types, [ 'Kiddie Slide' ] );
	const commas = SUNRISE.replace( '|[[Wide]] / [[Kiddie Slide|Kiddie]]', '|[[Wide]], [[Kiddie Slide|Kiddie]],[[Bowl]]' );
	assert.deepStrictEqual( aw.tableEntries( commas ).filter( ( r ) => r.name === 'Rainbow Slide' )[ 0 ].types,
		[ 'Wide', 'Kiddie Slide', 'Bowl' ] );
	const green = aw.tableEntries( SUNRISE ).filter( ( r ) => r.name === 'Green Slide' )[ 0 ];
	assert.deepStrictEqual( green.types, [], '{{N/A}} is no type' );
} );

const ZOLOTAYA = fixture( 'Zolotaya_Bukhta' );

check( 'tableEntries: a former table\'s rows come with status, closed and what replaced them', () => {
	const former = aw.tableEntries( ZOLOTAYA ).filter( ( e ) => e.kind === 'former' );
	assert.deepStrictEqual( former.map( ( e ) => e.title ), [
		'Freefall (Zolotaya Bukhta; opened 2004 or earlier)', 'Kamikaze (Zolotaya Bukhta; opened 2004 or earlier)',
		'Mammoth Tusks (Zolotaya Bukhta; opened 2004 or earlier)', 'Multifom' ] );
	const kamikaze = former[ 1 ];
	assert.strictEqual( kamikaze.status, 'defunct', '"Replaced by" means it left the park' );
	assert.strictEqual( kamikaze.closed, '2009' );
	assert.deepStrictEqual( kamikaze.replacement, { page: 'Kamikaze (Zolotaya Bukhta; opened 2009)', name: 'Kamikaze' } );
	assert.deepStrictEqual( former[ 3 ].replacement, { page: 'Windigo (Zolotaya Bukhta)', name: 'Windigo' } );
	assert.strictEqual( aw.tableEntries( ZOLOTAYA ).filter( ( e ) => e.kind === 'present' ).length, 42 );
} );

check( 'fateStatus: only what the Fate says; a move is not a status', () => {
	const f = ( x ) => aw.fateStatus( x );
	assert.deepStrictEqual( f( 'Scrapped' ), { status: 'defunct', relocated: false } );
	assert.deepStrictEqual( f( 'Destroyed by fire' ), { status: 'defunct', relocated: false } );
	assert.deepStrictEqual( f( 'Stored' ), { status: 'in storage', relocated: false } );
	assert.deepStrictEqual( f( 'Standing but not operating' ), { status: 'standing but not operating', relocated: false } );
	assert.deepStrictEqual( f( 'Relocated to [[Aquapark Riviera]]' ), { status: '', relocated: true } );
	assert.deepStrictEqual( f( '{{Unknown}}' ), { status: '', relocated: false } );
	assert.deepStrictEqual( f( '' ), { status: '', relocated: false } );
} );

check( 'tableEntries: standing and stored tables say their status; upcoming ones are not read', () => {
	const page = BARE.replace( '{{Park footer}}', [
		'==Standing but not operating water slides==', '{| class="wikitable"', '!Name', '!Class', '|-', '|[[Rusty]]', '|[[Body]]', '|}',
		'==Under construction water slides==', '{| class="wikitable"', '!Name', '!Class', '|-', '|[[Newbie]]', '|[[Body]]', '|}',
		'{{Park footer}}' ].join( '\n' ) );
	const e = aw.tableEntries( page );
	assert.deepStrictEqual( e.map( ( x ) => [ x.title, x.status ] ), [ [ 'Rusty', 'standing but not operating' ] ] );
	// And a new slide still goes into an operating table, never this one.
	const out = aw.addToPark( page, [ { name: 'Wave', title: 'Wave (Nowhere Park)' } ] );
	assert.ok( out.indexOf( '==Operating water slides==' ) !== -1, out );
} );

check( 'buildArticle: a former slide is past tense, closed and replaced', () => {
	const text = aw.buildArticle( { name: 'Kamikaze', class: 'Body', status: 'defunct', opened: "''2004 or earlier''",
		closed: '2009', replacement: { page: 'Kamikaze (Zolotaya Bukhta; opened 2009)', name: 'Kamikaze' } },
	aw.readPark( ZOLOTAYA, 'Zolotaya Bukhta' ) );
	assert.ok( text.indexOf( `|status       = defunct
|opened       = ''2004 or earlier''
|closed       = 2009
|replacement  = [[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]]
` ) !== -1, text );
	assert.ok( text.indexOf( "'''Kamikaze''' was a [[body]] water slide at [[Zolotaya Bukhta]] in Gelendzhik, Krasnodar Krai, Russia. It closed in 2009 and was replaced by [[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]].\n" ) !== -1, text );
} );

check( 'lead: the other statuses, and the successor', () => {
	const L = ( x ) => aw.lead( Object.assign( { name: 'X' }, x ), ATL_PARK ).replace( / at \[\[Atlantis[^.]*\./, ' at P.' );
	assert.strictEqual( L( { status: 'in storage', closed: '2015' } ), "'''X''' was a water slide at P. It closed in 2015. It is in storage." );
	assert.strictEqual( L( { status: 'standing but not operating' } ), "'''X''' is a water slide at P. It is standing but not operating." );
	assert.strictEqual( L( { status: 'unknown', closed: "''2010s''" } ), "'''X''' was a water slide at P.", 'an italic guess is not told as a date' );
	assert.strictEqual( L( { replaced: { page: 'Old X (P)', name: 'Old X' } } ), "'''X''' is a water slide at P. It replaced [[Old X (P)|Old X]]." );
} );

check( 'slideTables ignores coaster and ride tables', () => {
	assert.strictEqual( aw.slideTables( HAPPY ).length, 0 );
	assert.strictEqual( aw.slideTables( TWO_LEVEL ).length, 0 );
} );

// ── the article ──────────────────────────────────────────────────────────────

check( 'buildArticle writes only what is known, in the preload\'s layout', () => {
	assert.strictEqual( aw.buildArticle( RAINBOW, ATL_PARK ), `{{Infobox water slide
|name         = Rainbow Slide
|park         = [[Atlantis Marmaris Water Park]]
|location     = Marmaris, Mugla
|country      = Turkey
|coord_lat    = 36.843653
|coord_long   = 28.254504
|status       = operating
|class        = Body
|category1    = Racer
|number_of_slides = 2
|environment  = Outdoors
|containment  = Open
|exit         = Pool
}}
'''Rainbow Slide''' is a 2-lane [[body]] [[racer]] water slide at [[Atlantis Marmaris Water Park]] in Marmaris, Mugla, Turkey.

==References==
<references />

{{Navplate park}}
` );
} );

check( 'lead: a type that is a noun replaces "water slide", with a case-safe link', () => {
	const s = { name: 'Kamikaze', class: 'Body', type: 'Speed Slide' };
	assert.strictEqual( aw.lead( s, ATL_PARK ),
		"'''Kamikaze''' is a [[body]] [[Speed Slide|speed slide]] at [[Atlantis Marmaris Water Park]] in Marmaris, Mugla, Turkey." );
} );

check( 'lead: several types — kinds before the noun, joined with "and"', () => {
	const lead = ( types ) => aw.lead( { name: 'X', class: 'Body', types: types }, ATL_PARK ).split( ' at ' )[ 0 ];
	assert.strictEqual( lead( [ 'Racer', 'Wide' ] ), "'''X''' is a [[body]] [[racer]] and [[wide]] water slide" );
	assert.strictEqual( lead( [ 'Wide', 'Kiddie Slide' ] ), "'''X''' is a [[body]] [[wide]] [[Kiddie Slide|kiddie slide]]" );
	assert.strictEqual( lead( [ 'Bowl', 'Racer', 'Wide' ] ), "'''X''' is a [[body]] [[bowl]], [[racer]] and [[wide]] water slide" );
	assert.strictEqual( lead( [ 'Speed Slide', 'Water Coaster' ] ),
		"'''X''' is a [[body]] [[Speed Slide|speed slide]] and [[Water Coaster|water coaster]]" );
	assert.strictEqual( lead( [ '', 'Racer' ] ), "'''X''' is a [[body]] [[racer]] water slide", 'an empty slot is skipped' );
} );

check( 'buildArticle: one category slot per type, six at most; the table cell joins them with " / "', () => {
	const text = aw.buildArticle( { name: 'X', types: [ 'Racer', 'Wide' ] }, ATL_PARK );
	assert.ok( text.indexOf( '|category1    = Racer\n|category2    = Wide\n' ) !== -1, text );
	const seven = aw.buildArticle( { name: 'X', types: [ 'A', 'B', 'C', 'D', 'E', 'F', 'G' ] }, ATL_PARK );
	assert.ok( seven.indexOf( 'category6' ) !== -1 && seven.indexOf( 'category7' ) === -1 );
	const out = aw.addToPark( ATLANTIS, [ { name: 'Zed', title: 'Zed', types: [ 'Racer', 'Wide' ] } ] );
	assert.ok( out.indexOf( '|[[Zed]]\n|{{Unknown}}\n|{{Unknown}}\n|[[Racer]] / [[Wide]]\n' ) !== -1, out );
} );

check( 'lead: no class, no type', () => {
	assert.strictEqual( aw.lead( { name: 'X' }, ATL_PARK ),
		"'''X''' is a water slide at [[Atlantis Marmaris Water Park]] in Marmaris, Mugla, Turkey." );
} );

check( 'lead: "an" before a vowel and before 8 and 11', () => {
	assert.ok( /is an \[\[interactive\]\] water slide/.test( aw.lead( { name: 'X', type: 'Interactive' }, ATL_PARK ) ) );
	const racer = ( n ) => aw.lead( { name: 'X', lanes: n, types: [ 'Racer' ] }, ATL_PARK );
	assert.ok( /is an 8-lane/.test( racer( 8 ) ) );
	assert.ok( /is an 11-lane/.test( racer( 11 ) ) );
	assert.ok( /is a 6-lane/.test( racer( 6 ) ) );
} );

check( 'lead: a park whose title is not its name links with a label', () => {
	const park = { page: 'Happy Land (Basra)', name: 'Happy Land', location: 'Basra, Basra', country: 'Iraq' };
	assert.ok( aw.lead( { name: 'X' }, park ).indexOf( 'at [[Happy Land (Basra)|Happy Land]] in Basra, Basra, Iraq.' ) !== -1 );
} );

check( 'buildArticle: a US park gets imperial units and its state', () => {
	const park = aw.readPark( TWO_LEVEL, 'Splashland' );
	const text = aw.buildArticle( { name: 'Drop', class: 'Body' }, park );
	assert.ok( /\|state {8}= Florida/.test( text ) );
	assert.ok( /\|units {8}= imperial/.test( text ) );
	assert.ok( text.indexOf( 'in Orlando, Florida, USA.' ) !== -1 );
} );

check( 'buildArticle: a typed manufacturer becomes a link; a typed pipe cannot break the infobox', () => {
	const text = aw.buildArticle( { name: 'A|B', manufacturer: 'Polin' }, ATL_PARK );
	assert.ok( /\|manufacturer = \[\[Polin\]\]/.test( text ) );
	assert.ok( /\|name {9}= A\{\{!\}\}B/.test( text ) );
} );

check( 'buildArticle: a placeholder name puts {{Placeholder title}} first, and only then', () => {
	const text = aw.buildArticle( { name: 'Orange Slide', placeholder: true, class: 'Body' }, ATL_PARK );
	assert.ok( text.indexOf( '{{Placeholder title}}{{Infobox water slide\n|name         = Orange Slide' ) === 0, text );
	assert.ok( aw.buildArticle( { name: 'Orange Slide' }, ATL_PARK ).indexOf( 'Placeholder' ) === -1 );
} );

check( 'buildArticle: section, then products in paired slots after the manufacturer', () => {
	const text = aw.buildArticle( { name: 'Colossal Curl', section: 'Splash Zone', manufacturer: 'ProSlide',
		products: [ { page: 'TORNADO (ProSlide product)', name: 'TORNADO', variant: '24' },
			{ page: 'TornadoWAVE (ProSlide product)', name: 'TornadoWAVE', variant: '' } ] }, ATL_PARK );
	assert.ok( text.indexOf( `|status       = operating
|section      = Splash Zone
|manufacturer = [[ProSlide]]
|product      = [[TORNADO (ProSlide product)|TORNADO]]
|product_variant = 24
|product2     = [[TornadoWAVE (ProSlide product)|TornadoWAVE]]
}}` ) !== -1, text );
} );

check( 'buildArticle: a source is a Cite web ref on the lead sentence, in the house layout', () => {
	const text = aw.buildArticle( { name: 'X', source: { url: 'https://www.marmariswaterpark.com/slides',
		title: 'Slides | Atlantis', website: 'Atlantis Marmaris', accessDate: '2026-10-03' } }, ATL_PARK );
	assert.ok( text.indexOf( "in Marmaris, Mugla, Turkey.<ref>{{Cite web |title=Slides {{!}} Atlantis |url=https://www.marmariswaterpark.com/slides |access-date=2026-10-03 |website=Atlantis Marmaris}}</ref>\n" ) !== -1, text );
	assert.ok( aw.buildArticle( { name: 'X', source: { url: '', title: '' } }, ATL_PARK ).indexOf( '<ref>' ) === -1 );
} );

check( 'sourceProblem', () => {
	assert.strictEqual( aw.sourceProblem( { url: '', title: '' } ), '' );
	assert.strictEqual( aw.sourceProblem( null ), '' );
	assert.strictEqual( aw.sourceProblem( { url: '', title: 'A' } ), 'Add the source’s address.' );
	assert.strictEqual( aw.sourceProblem( { url: 'marmaris.com', title: 'A' } ), 'The address should start with https://.' );
	assert.strictEqual( aw.sourceProblem( { url: 'https://marmaris.com', title: '' } ), 'Add the source’s title, as the page itself gives it.' );
	assert.strictEqual( aw.sourceProblem( { url: 'https://marmaris.com', title: 'A' } ), '' );
} );

check( 'defaultTitle', () => {
	assert.strictEqual( aw.defaultTitle( ' Wild River ', ATL_PARK ), 'Wild River (Atlantis Marmaris Water Park)' );
} );

// ── the park's table ─────────────────────────────────────────────────────────

check( 'addToPark: rows go in A–Z among the existing ones, nothing else moves', () => {
	const out = aw.addToPark( ATLANTIS, [
		{ name: 'Aqua Tower', title: 'Aqua Tower (Atlantis Marmaris Water Park)', class: 'Tube' },
		{ name: 'Lazy River', title: 'Lazy River (Atlantis Marmaris Water Park)', type: 'Wide', opened: '2010' }
	] );
	const names = aw.tableEntries( out ).map( ( r ) => r.name );
	assert.deepStrictEqual( names, [ 'Aqua Tower', 'Black Hole', 'Free Fall', 'Kamikaze Slide', 'Lazy River',
		'Rainbow Slide', 'Space Bowl', 'Splash Boat Run', 'Super Slide', 'Wild River' ] );
	assert.ok( out.indexOf( `|-
|[[Aqua Tower (Atlantis Marmaris Water Park)|Aqua Tower]]
|{{Unknown}}
|[[Tube]]
|{{N/A}}
|{{Unknown}}
|-
|[[Black Hole (Atlantis Marmaris Waterpark)|Black Hole]]` ) !== -1 );
	assert.ok( out.indexOf( '|[[Lazy River (Atlantis Marmaris Water Park)|Lazy River]]\n|{{Unknown}}\n|{{Unknown}}\n|[[Wide]]\n|2010' ) !== -1 );
	// Everything outside the table is untouched.
	const end = ATLANTIS.indexOf( '|}' );
	assert.strictEqual( out.slice( out.indexOf( '|}' ) ), ATLANTIS.slice( end ) );
	assert.strictEqual( out.slice( 0, out.indexOf( '{|' ) ), ATLANTIS.slice( 0, ATLANTIS.indexOf( '{|' ) ) );
} );

check( 'addToPark: a title equal to the name is a plain link', () => {
	const out = aw.addToPark( ATLANTIS, [ { name: 'Zed', title: 'Zed', class: 'Body' } ] );
	assert.ok( out.indexOf( '|[[Zed]]\n' ) !== -1 );
} );

check( 'addToPark: the MoS two-level form gets ===Water slides=== at the end of ==Operating==', () => {
	const out = aw.addToPark( TWO_LEVEL, [ { name: 'Drop', title: 'Drop (Splashland)', class: 'Body' } ] );
	const at = out.indexOf( '===Water slides===' );
	assert.ok( at > out.indexOf( '| [[Big One]]' ) && at < out.indexOf( '==Defunct==' ), out );
	assert.ok( out.indexOf( `===Water slides===
{| class="wikitable sortable"
!Name
!Manufacturer
!Class
!Type
!Opened
|-
|[[Drop (Splashland)|Drop]]
|{{Unknown}}
|[[Body]]
|{{N/A}}
|{{Unknown}}
|}

==Defunct==` ) !== -1, out );
} );

check( 'addToPark: the next add goes into the table the first one made', () => {
	const once = aw.addToPark( TWO_LEVEL, [ { name: 'Drop', title: 'Drop (Splashland)' } ] );
	const twice = aw.addToPark( once, [ { name: 'Bowl', title: 'Bowl (Splashland)' } ] );
	assert.strictEqual( ( twice.match( /===Water slides===/g ) || [] ).length, 1 );
	assert.deepStrictEqual( aw.tableEntries( twice ).map( ( r ) => r.name ), [ 'Bowl', 'Drop' ] );
} );

check( 'addToPark: a page with one-level headings gets "Operating water slides" before Defunct', () => {
	const out = aw.addToPark( HAPPY, [ { name: 'Wave', title: 'Wave (Happy Land)' } ] );
	const at = out.indexOf( '==Operating water slides==' );
	assert.ok( at > out.indexOf( '==Operating rides==' ) && at < out.indexOf( '==Defunct coasters==' ), out );
} );

check( 'addToPark: a page with no sections gets one before the footer', () => {
	const out = aw.addToPark( BARE, [ { name: 'Wave', title: 'Wave (Nowhere Park)' } ] );
	assert.ok( /is a park\.\n\n==Operating water slides==\n\{\|[\s\S]*\|\}\n\n\{\{Park footer\}\}$/.test( out ), out );
} );

check( 'addToPark: the MoS empty table loses its lone |- once it has rows', () => {
	const page = BARE.replace( '{{Park footer}}', '==Operating water slides==\n{| class="wikitable sortable"\n!Name\n!Manufacturer\n!Class\n!Type\n!Opened\n|-\n|}\n\n{{Park footer}}' );
	const out = aw.addToPark( page, [ { name: 'Wave', title: 'Wave (Nowhere Park)' } ] );
	assert.ok( out.indexOf( '!Opened\n|-\n|[[Wave (Nowhere Park)|Wave]]' ) !== -1, out );
	assert.ok( out.indexOf( '|{{Unknown}}\n|}' ) !== -1, out );
} );

check( 'addToPark: "| value" cells are matched', () => {
	const page = BARE.replace( '{{Park footer}}', '==Operating water slides==\n{| class="wikitable sortable"\n! Name\n! Manufacturer\n! Class\n! Type\n! Opened\n|-\n| [[Zoom]]\n| [[Polin]]\n| [[Body]]\n| [[Racer]]\n| 2001\n|}\n\n{{Park footer}}' );
	const out = aw.addToPark( page, [ { name: 'Wave', title: 'Wave (Nowhere Park)', class: 'Mat' } ] );
	assert.ok( out.indexOf( '|-\n| [[Wave (Nowhere Park)|Wave]]\n| {{Unknown}}\n| [[Mat]]' ) !== -1, out );
} );

// ── 2026-10-04: what was redone by hand at Zolotaya Bukhta and Begemot ───────

const BEGEMOT = fixture( 'Begemot_Aquapark' );
const BEGEMOT_BY_HAND = fixture( 'Begemot_Aquapark_by_hand' );
const BG_PARK = aw.readPark( BEGEMOT, 'Begemot Aquapark' );
const ZB_PARK = aw.readPark( ZOLOTAYA, 'Zolotaya Bukhta' );

check( 'a closed park: its operating table\'s rows come in defunct, closed when the park did', () => {
	assert.strictEqual( BG_PARK.status, 'defunct' );
	assert.strictEqual( BG_PARK.closed, '2021' );
	const e = aw.tableEntries( BEGEMOT, BG_PARK );
	assert.strictEqual( e.length, 14 );
	assert.ok( e.every( ( x ) => x.kind === 'former' && x.status === 'defunct' && x.closed === '2021' && x.converted ) );
	assert.strictEqual( aw.closedParkTable( BEGEMOT, BG_PARK ), 'convert' );
	assert.strictEqual( aw.tableEntries( BEGEMOT )[ 0 ].kind, 'present', 'without the park, as before' );
	const shutTwoLevel = TWO_LEVEL.replace( '|country  = USA', '|country  = USA\n|status = defunct' )
		.replace( '===Coasters===\n{| class= "wikitable sortable"\n! Name', '===Water slides===\n{| class= "wikitable sortable"\n! Name' );
	assert.strictEqual( aw.closedParkTable( shutTwoLevel, aw.readPark( shutTwoLevel, 'Splashland' ) ), 'manual' );
	assert.strictEqual( aw.closedParkTable( ATLANTIS, ATL_PARK ), '' );
} );

check( 'Begemot: one Create turns the table into the one written by hand', () => {
	const fate = { fate: 'Demolished', changed: [ 'closed', 'fate' ] };
	const slides = aw.tableEntries( BEGEMOT, BG_PARK ).map( ( e ) => Object.assign( {}, e, fate,
		{ tableTitle: e.title, fromTable: true } ) );
	const set = ( title, types ) => {
		const s = slides.filter( ( x ) => x.title === title )[ 0 ];
		s.types = types;
		s.changed = s.changed.concat( [ 'types' ] );
	};
	set( 'Children\'s Toboggan (red)', [ 'Kiddie Slide' ] );
	set( 'Children\'s Toboggan (yellow)', [ 'Kiddie Slide' ] );
	set( 'Wide Slide (Begemot Aquapark)', [ 'Wide', 'Kiddie Slide' ] );
	slides.push( { name: 'Aqua Tower', title: 'Aqua Tower (Begemot Aquapark)', class: 'Body',
		types: [ 'Water Play Structure' ], status: 'defunct', closed: '2021', fate: 'Demolished' } );
	const out = aw.updatePark( BEGEMOT, slides, BG_PARK );
	const section = out.slice( out.indexOf( '==Defunct water slides==' ), out.indexOf( '==References==' ) );
	assert.strictEqual( section, BEGEMOT_BY_HAND + '\n' );
	assert.strictEqual( out.slice( 0, out.indexOf( '==Defunct' ) ), BEGEMOT.slice( 0, BEGEMOT.indexOf( '==Operating' ) ) );
	assert.strictEqual( out.slice( out.indexOf( '==References==' ) ), BEGEMOT.slice( BEGEMOT.indexOf( '==References==' ) ) );
} );

check( 'a converted table with nothing changed says Closed when the park did and {{Unknown}} Fate', () => {
	const out = aw.convertTable( BEGEMOT, BG_PARK );
	assert.ok( out.indexOf( '|[[Pigtails]]\n|{{Unknown}}\n|[[Body]]\n|{{N/A}}\n|{{Unknown}}\n|2021\n|{{Unknown}}\n|-' ) !== -1, out );
	assert.strictEqual( aw.convertTable( ZOLOTAYA, ZB_PARK ), ZOLOTAYA, 'an open park is left alone' );
	const inline = BARE.replace( '|country = Turkey', '|country = Turkey\n|status = defunct\n|closed = 1999' ).replace( '{{Park footer}}',
		'==Current water slides==\n{| class="wikitable"\n! Name !! Class\n|-\n| [[Zoom]] || [[Body]]\n|}\n{{Park footer}}' );
	const conv = aw.convertTable( inline, aw.readPark( inline, 'Nowhere Park' ) );
	assert.ok( conv.indexOf( '==Defunct water slides==\n{| class="wikitable"\n! Name !! Class !! Closed !! Fate\n|-\n| [[Zoom]] || [[Body]] || 1999 || {{Unknown}}\n|}' ) !== -1, conv );
} );

check( 'Zolotaya: a type fixed in the dialog reaches the row, in the table\'s own labels; nothing else moves', () => {
	const twin = { title: 'Twin Slide (Zolotaya Bukhta)', name: 'Twin Slide', fromTable: true,
		types: [ 'Racer', 'Kiddie Slide' ], changed: [ 'types' ] };
	const rainbow = { title: 'Rainbow Kids Body Slide', name: 'Rainbow Kids Body Slide', fromTable: true,
		types: [], changed: [ 'types' ] };
	const untouched = { title: 'Tornado (Zolotaya Bukhta)', name: 'Tornado', fromTable: true, types: [ 'Bowl' ], changed: [] };
	const out = aw.updatePark( ZOLOTAYA, [ twin, rainbow, untouched ], ZB_PARK );
	assert.ok( out.indexOf( '|[[Twin Slide (Zolotaya Bukhta)|Twin Slide]]\n|{{unknown}}\n|[[Body]]\n|[[Racer]] / [[Kiddie Slide|Kiddie]]\n' ) !== -1 );
	assert.ok( out.indexOf( '|[[Rainbow Kids Body Slide]]\n|{{unknown}}\n|[[Body]]\n|{{N/A}}\n|2011' ) !== -1 );
	const diff = out.split( '\n' ).filter( ( l, i ) => l !== ZOLOTAYA.split( '\n' )[ i ] );
	assert.deepStrictEqual( diff, [ '|{{N/A}}', '|[[Racer]] / [[Kiddie Slide|Kiddie]]' ] );
} );

check( 'a row made under another title: the park\'s links follow it, labels kept', () => {
	const slides = [
		{ title: 'Multifom (Zolotaya Bukhta)', tableTitle: 'Multifom', name: 'Multifom', fromTable: true, changed: [] },
		{ title: 'Freefall (Zolotaya Bukhta; opened 2004)', tableTitle: 'Freefall (Zolotaya Bukhta; opened 2004 or earlier)',
			name: 'Freefall', fromTable: true, changed: [] } ];
	const out = aw.updatePark( ZOLOTAYA, slides, ZB_PARK );
	assert.ok( out.indexOf( '|[[Multifom (Zolotaya Bukhta)|Multifom]]\n' ) !== -1 );
	assert.ok( out.indexOf( '|[[Freefall (Zolotaya Bukhta; opened 2004)|Freefall]]\n' ) !== -1 );
	assert.ok( out.indexOf( 'opened 2004 or earlier' ) !== -1, 'the other rows\' titles are not touched' );
	assert.strictEqual( aw.retarget( 'See [[multifom#History|it]] and [[Multifom]].', 'Multifom', 'Multifom (Z)' ),
		'See [[Multifom (Z)#History|it]] and [[Multifom (Z)|Multifom]].' );
} );

check( 'a new defunct slide goes into the defunct table, or a new section after the past ones', () => {
	const old = { name: 'Old', title: 'Old (Zolotaya Bukhta)', class: 'Body', opened: '2004', status: 'defunct', closed: '2010', fate: 'Scrapped' };
	const z = aw.addToPark( ZOLOTAYA, [ old ] );
	assert.deepStrictEqual( aw.tableEntries( z ).filter( ( e ) => e.kind === 'former' ).map( ( e ) => e.name ),
		[ 'Freefall', 'Kamikaze', 'Mammoth Tusks', 'Multifom', 'Old' ] );
	assert.ok( z.indexOf( '|[[Old (Zolotaya Bukhta)|Old]]\n|{{Unknown}}\n|[[Body]]\n|{{N/A}}\n|2004\n|2010\n|Scrapped\n|}' ) !== -1, z );
	const happy = aw.addToPark( HAPPY, [ old ] );
	const at = happy.indexOf( '==Defunct water slides==' );
	assert.ok( at > happy.indexOf( '==Defunct coasters==' ), happy );
	assert.ok( happy.indexOf( '!Closed\n!Fate\n|-\n|[[Old (Zolotaya Bukhta)|Old]]' ) !== -1, happy );
	const two = aw.addToPark( TWO_LEVEL, [ old ] );
	assert.ok( two.indexOf( '===Water slides===' ) > two.indexOf( '==Defunct==' ) &&
		two.indexOf( '===Water slides===' ) < two.indexOf( '==References==' ), two );
	const bare = aw.addToPark( BARE, [ Object.assign( {}, old, { status: 'standing but not operating', fate: '' } ) ] );
	assert.ok( bare.indexOf( '|Standing but not operating\n|}' ) !== -1, bare );
} );

check( 'lead: several slides under one name are a pair or a set, and "they" after', () => {
	const pig = aw.lead( { name: 'Pigtails', class: 'Body', lanes: '2', status: 'defunct', opened: '2018', closed: '2021' }, BG_PARK );
	assert.strictEqual( pig, "'''Pigtails''' was a pair of [[body]] water slides at [[Begemot Aquapark]] in Gelendzhik, Krasnodar Krai, Russia. They opened in 2018 and closed in 2021." );
	const tusks = aw.lead( { name: 'Mammoth Tusks', class: 'Body', lanes: '3', status: 'defunct', opened: "''2004 or earlier''",
		closed: '2011', replacement: { page: 'Mammoth Tusks (Zolotaya Bukhta; opened 2011)', name: 'Mammoth Tusks' } }, ZB_PARK );
	assert.strictEqual( tusks, "'''Mammoth Tusks''' was a set of three [[body]] water slides at [[Zolotaya Bukhta]] in Gelendzhik, Krasnodar Krai, Russia. They closed in 2011 and were replaced by [[Mammoth Tusks (Zolotaya Bukhta; opened 2011)|Mammoth Tusks]]." );
	assert.ok( /is a pair of \[\[body\]\] \[\[Kiddie Slide\|kiddie slides\]\] at/.test(
		aw.lead( { name: 'X', class: 'Body', lanes: '2', types: [ 'Kiddie Slide' ] }, ATL_PARK ) ) );
	const multi = aw.lead( { name: 'Children\'s Multislide', class: 'Body', lanes: '5', types: [ 'Kiddie Slide', 'Racer' ] }, BG_PARK );
	assert.ok( multi.indexOf( 'is a 5-lane [[body]] [[racer]] [[Kiddie Slide|kiddie slide]] at' ) !== -1, 'a racer\'s lanes are one slide' );
} );

check( 'lead: a former slide says when it opened as well as when it closed', () => {
	const hydro = aw.lead( { name: 'Hydrotube', class: 'Body', status: 'defunct', opened: '2018', closed: '2021' }, BG_PARK );
	assert.ok( / It opened in 2018 and closed in 2021\.$/.test( hydro ), hydro );
	const kam = aw.lead( { name: 'K', status: 'defunct', opened: '2004', closed: '2009', replacement: { page: 'K2', name: 'K2' } }, ZB_PARK );
	assert.ok( / It opened in 2004, closed in 2009 and was replaced by \[\[K2\]\]\.$/.test( kam ), kam );
	assert.ok( / It opened in 2004\.$/.test( aw.lead( { name: 'K', status: 'defunct', opened: '2004' }, ZB_PARK ) ) );
} );

check( 'citation: a pasted Wayback address is cited the way we cite it — dead, archived, no access date', () => {
	const ref = aw.citation( { url: 'https://web.archive.org/web/20201028052720/http://www.begemotaqua.su/kids-complex/',
		title: 'Детский комплекс', transTitle: 'Children\'s Complex', website: 'Begemot Aquapark', language: 'ru', accessDate: '2026-10-04' } );
	assert.strictEqual( ref, '<ref>{{Cite web |title=Детский комплекс |trans-title=Children\'s Complex |url=http://www.begemotaqua.su/kids-complex/ |url-status=dead |archive-url=https://web.archive.org/web/20201028052720/http://www.begemotaqua.su/kids-complex/ |archive-date=2020-10-28 |website=Begemot Aquapark |language=ru}}</ref>' );
	assert.deepStrictEqual( aw.archiveParts( 'http://archive.org/web/20180531133835id_/buhtagold.com:80/category/novosti/' ),
		{ url: 'http://buhtagold.com:80/category/novosti/', archiveUrl: 'http://archive.org/web/20180531133835id_/buhtagold.com:80/category/novosti/', archiveDate: '2018-05-31' } );
	assert.strictEqual( aw.archiveParts( 'https://buhtagold.com/gorki/' ), null );
	assert.strictEqual( aw.sourceProblem( { url: 'https://web.archive.org/web/20201028052720/http://www.begemotaqua.su/', title: 'A' } ), '' );
} );

check( 'the park\'s own refs are offered, and the closing\'s goes on the sentence that tells it', () => {
	const refs = aw.parkRefs( BEGEMOT );
	assert.deepStrictEqual( refs, [ { url: 'https://dzen.ru/a/ZA9kBUeYnzeYhjjM', title: 'В Геленджике начался снос аквапарка Бегемот',
		transTitle: 'The demolition of the Behemoth water park has begun in Gelendzhik', website: 'Zen', language: 'ru',
		date: '2023-03-12', archiveUrl: '', archiveDate: '', urlStatus: '', accessDate: '2026-10-04' } ] );
	const zb = aw.parkRefs( ZOLOTAYA.replace( '|access-date=2026-10-03 |language=en}}</ref>', '|access-date=2026-10-03 |language=en}}</ref><ref name="x" />' ) );
	assert.ok( zb.length >= 3 && zb.every( ( r ) => r.url ) );
	const source = { url: 'https://web.archive.org/web/20201028052720/http://www.begemotaqua.su/kids-complex/',
		title: 'Детский комплекс', transTitle: 'Children\'s Complex', website: 'Begemot Aquapark', language: 'ru' };
	const text = aw.lead( { name: 'Aqua Tower', class: 'Body', types: [ 'Water Play Structure' ], status: 'defunct', closed: '2021',
		source: source, closedSource: refs[ 0 ] }, BG_PARK );
	assert.strictEqual( text, "'''Aqua Tower''' was a [[body]] [[Water Play Structure|water play structure]] at [[Begemot Aquapark]] in Gelendzhik, Krasnodar Krai, Russia." +
		'<ref>{{Cite web |title=Детский комплекс |trans-title=Children\'s Complex |url=http://www.begemotaqua.su/kids-complex/ |url-status=dead |archive-url=https://web.archive.org/web/20201028052720/http://www.begemotaqua.su/kids-complex/ |archive-date=2020-10-28 |website=Begemot Aquapark |language=ru}}</ref>' +
		' It closed in 2021.<ref>{{Cite web |date=2023-03-12 |title=В Геленджике начался снос аквапарка Бегемот |trans-title=The demolition of the Behemoth water park has begun in Gelendzhik |url=https://dzen.ru/a/ZA9kBUeYnzeYhjjM |access-date=2026-10-04 |website=Zen |language=ru}}</ref>' );
	// No closing sentence: it goes on the lead. The same source as the lead's: once.
	assert.ok( /Russia\.<ref>\{\{Cite web \|date=2023-03-12[^<]*<\/ref>$/.test( aw.lead( { name: 'A', status: 'defunct', closedSource: refs[ 0 ] }, BG_PARK ) ) );
	assert.strictEqual( ( aw.lead( { name: 'A', status: 'defunct', closed: '2021', source: refs[ 0 ], closedSource: refs[ 0 ] }, BG_PARK ).match( /<ref>/g ) || [] ).length, 1 );
} );

check( 'buildArticle: measurements and limits, then the year categories after the navplate', () => {
	const text = aw.buildArticle( { name: 'Black Hole', class: 'Body', status: 'defunct', opened: '2018', closed: '2021',
		environment: 'Outdoors', containment: 'Enclosed', exit: 'Pool', length: '60.9', minHeight: '140', minAge: '', maxAge: '14' }, BG_PARK );
	assert.ok( text.indexOf( '|class        = Body\n|length       = 60.9\n|environment  = Outdoors\n|containment  = Enclosed\n|exit         = Pool\n|min_height   = 140\n|max_age      = 14\n}}' ) !== -1, text );
	assert.ok( /\{\{Navplate park\}\}\n\n\[\[Category:Water slides opened in 2018\]\]\n\[\[Category:Water slides closed in 2021\]\]\n$/.test( text ), text );
	const zb = aw.buildArticle( { name: 'Black Hole', opened: "''2004 or earlier''" }, ZB_PARK );
	assert.ok( /\{\{Navplate park\}\}\n$/.test( zb ), 'no year, no category' );
	assert.ok( aw.buildArticle( { name: 'X', opened: '2009', closed: '2012' }, ZB_PARK ).indexOf( 'closed in' ) === -1, 'an operating slide files no closing' );
	assert.deepStrictEqual( [ '2018', '8 June 2018', '2018-06-08', "''2004 or earlier''", '1990s', 'c. 2005', '2004–2010', '' ].map( aw.yearOf ),
		[ '2018', '2018', '2018', '', '', '', '', '' ] );
	assert.strictEqual( aw.factProblem( { height: '9', length: '31.9' } ), '' );
	assert.strictEqual( aw.factProblem( { length: '60m' } ), 'Length should be a number.' );
} );

check( 'linkBack: the other half of a pair made in two runs; an editor\'s value wins', () => {
	const windigo = "{{Infobox water slide\n|name         = Windigo\n|status       = operating\n|opened       = 2018\n|class        = Body\n}}\n'''Windigo''' is a slide.";
	const out = aw.linkBack( windigo, 'replaced', '[[Multifom (Zolotaya Bukhta)|Multifom]]' );
	assert.ok( out.indexOf( '|opened       = 2018\n|replaced     = [[Multifom (Zolotaya Bukhta)|Multifom]]\n|class' ) !== -1, out );
	assert.strictEqual( aw.linkBack( out, 'replaced', '[[Other]]' ), null );
	assert.strictEqual( aw.linkBack( "'''X''' has no infobox.", 'replaced', '[[Y]]' ), null );
} );

check( 'typeLabels: the park\'s own short labels', () => {
	assert.strictEqual( aw.typeLabels( ZOLOTAYA )[ 'Kiddie Slide' ], 'Kiddie' );
	assert.deepStrictEqual( aw.typeLabels( BARE ), {} );
} );

// ── vocabulary ───────────────────────────────────────────────────────────────

check( 'vocabulary: TemplateData lists, Multi retired, scan order kept', () => {
	const v = aw.vocabulary( {
		class1: { suggestedvalues: [ 'Body', 'Mat', 'Tube', 'Sled', 'Multi' ] },
		containment: { suggestedvalues: [ 'Enclosed', 'Open', 'Partially enclosed' ] },
		category1: { suggestedvalues: [ 'Bowl', 'New Thing' ] },
		exit: { suggestedvalues: [] }
	} );
	assert.deepStrictEqual( v.class, [ 'Body', 'Tube', 'Mat', 'Sled' ] );
	assert.deepStrictEqual( v.containment, [ 'Open', 'Partially enclosed', 'Enclosed' ] );
	assert.deepStrictEqual( v.type, [ 'Bowl', 'New Thing' ] );
	assert.deepStrictEqual( v.exit, [ 'Pool', 'Runout' ] );
} );

console.log( '\n' + passed + ' passed' + ( process.exitCode ? ', some FAILED' : '' ) );
