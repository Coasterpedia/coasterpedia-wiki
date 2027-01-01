/*
 * Offline checks for resort-box-wikitext.js.
 *
 * Run:  node Gadgets/ResortBox-harness/wikitext_tests.js
 *
 * The wrappers and park pages are as they stood on the wiki on 2026-11-23.
 */
'use strict';
const assert = require( 'assert' );
const Module = require( 'module' );
const path = require( 'path' );

// The gadget requires './relocate-wikitext.js' from its own package; here it
// lives in the Relocate folder.
const origResolve = Module._resolveFilename;
Module._resolveFilename = function ( req, parent, ...rest ) {
	if ( req === './relocate-wikitext.js' ) {
		return path.join( __dirname, '..', 'Relocate', 'relocate-wikitext.js' );
	}
	return origResolve.call( this, req, parent, ...rest );
};
const wt = require( '../ResortBox/resort-box-wikitext.js' );

let pass = 0;
let fail = 0;
function t( name, fn ) {
	try {
		fn();
		pass++;
		console.log( 'ok   ' + name );
	} catch ( e ) {
		fail++;
		console.log( 'FAIL ' + name + '\n     ' + e.message.split( '\n' ).join( '\n     ' ) );
	}
}

const ALTON = '{{Resort side box|resort_name=Alton Towers Resort\n|parks_list=*[[Alton Towers]]\n*[[Alton Towers Waterpark]]}}' +
	'<noinclude>[[Category:Resort side notice templates]]</noinclude>';
const WDW = '{{Resort side box|resort_name=[[Walt Disney World]]\n|parks_list=*[[Disney\'s Animal Kingdom|Animal Kingdom]]\n' +
	'* [[Disney\'s Blizzard Beach|Blizzard Beach]]\n* [[Epcot]]\n* [[Disney\'s Hollywood Studios|Hollywood Studios]]\n' +
	'* [[Magic Kingdom]]\n* [[Disney\'s Typhoon Lagoon|Typhoon Lagoon]]}}<noinclude>[[Category:Resort side notice templates]]</noinclude>';
const FUNTASIA = '{{Resort side box|resort_name=Funtasia Drogheda\n|parks_list=\n* [[Funtasia Theme Park]]\n* [[Pirate\'s Cove Waterpark]]\n}}';

const RULANTICA_TOP = '{{Infobox amusement park\n|logo         = Rulantica Logo.svg\n|name         = Rulantica\n' +
	'|website      = [https://www.europapark.de/en/rulantica www.europapark.de]\n}}\n';
const TIKIBAD = '{{Infobox amusement park\n|name1        = Tikibad\n|website      = https://www.duinrell.com/tiki-pool\n}}\n' +
	'{{Template:Camping & vakantiepark Duinrell}}\n\'\'\'Tikibad\'\'\' is a water park in Wassenaar.';
const YOMIURI = '{{Infobox amusement park\n|image           = Yomiuriland Logo.png\n|name            = Yomiuriland\n' +
	'|website         = https://www.yomiuriland.com/\n}}\n\n\'\'\'Yomiuriland\'\'\' (\'\'\'よみうりランド\'\'\') is one of the larger';

// ── reading ─────────────────────────────────────────────────────────────

t( 'reads a wrapper: name and each park, in order', () => {
	const w = wt.readWrapper( ALTON );
	assert.strictEqual( w.name, 'Alton Towers Resort' );
	assert.deepStrictEqual( w.parks.map( ( p ) => p.target ), [ 'Alton Towers', 'Alton Towers Waterpark' ] );
	assert.deepStrictEqual( w.parks.map( ( p ) => p.display ), [ '', '' ] );
} );

t( 'reads labels, and a linked resort name stays linked', () => {
	const w = wt.readWrapper( WDW );
	assert.strictEqual( w.name, '[[Walt Disney World]]' );
	assert.strictEqual( wt.plainName( w.name ), 'Walt Disney World' );
	assert.deepStrictEqual( w.parks[ 0 ], { target: 'Disney\'s Animal Kingdom', display: 'Animal Kingdom', raw: '[[Disney\'s Animal Kingdom|Animal Kingdom]]' } );
	assert.strictEqual( w.parks.length, 6 );
} );

t( 'a page with no side box is not a wrapper', () => {
	assert.strictEqual( wt.readWrapper( '{{documentation}}\nSyntax example' ), null );
} );

t( 'the list reads as Module:Infobox/resort reads it: bullets, blank lines and spacing', () => {
	const parks = wt.parseParksList( '\n*[[A]]\n\n#  [[b_c|Label]]  \n* Not linked\n' );
	assert.deepStrictEqual( parks.map( ( p ) => [ p.target, p.display ] ), [ [ 'A', '' ], [ 'B c', 'Label' ], [ '', 'Not linked' ] ] );
} );

// ── writing the wrapper ─────────────────────────────────────────────────

t( 'a new wrapper is the call plus its category', () => {
	const text = wt.writeWrapper( null, 'Brean Leisure Park', [ { target: 'Brean Theme Park' }, { target: 'Brean Splash Waterpark', display: 'Splash' } ] );
	assert.strictEqual( text, '{{Resort side box|resort_name=Brean Leisure Park\n|parks_list=\n* [[Brean Theme Park]]\n' +
		'* [[Brean Splash Waterpark|Splash]]\n}}<noinclude>[[Category:Resort side notice templates]]</noinclude>' );
	const back = wt.readWrapper( text );
	assert.deepStrictEqual( back.parks.map( ( p ) => [ p.target, p.display ] ), [ [ 'Brean Theme Park', '' ], [ 'Brean Splash Waterpark', 'Splash' ] ] );
} );

t( 'editing keeps untouched lines as they were written and the noinclude as it was', () => {
	const w = wt.readWrapper( WDW );
	const rows = w.parks.slice();
	rows.push( { target: 'Disney\'s Typhoon Lagoon 2', display: '', edited: true } );
	const text = wt.writeWrapper( WDW, w.name, rows );
	assert.ok( text.indexOf( '* [[Disney\'s Hollywood Studios|Hollywood Studios]]\n' ) !== -1 );
	assert.ok( /\* \[\[Disney's Typhoon Lagoon 2\]\]\n\}\}<noinclude>\[\[Category:Resort side notice templates\]\]<\/noinclude>$/.test( text ), text );
	assert.strictEqual( text.match( /Category:Resort side notice templates/g ).length, 1 );
	assert.ok( text.startsWith( '{{Resort side box|resort_name=[[Walt Disney World]]\n|parks_list=\n' ) );
} );

t( 'a label edit rewrites that line only', () => {
	const w = wt.readWrapper( ALTON );
	const rows = w.parks.map( ( p ) => Object.assign( {}, p ) );
	rows[ 1 ].display = 'Waterpark';
	rows[ 1 ].edited = true;
	const text = wt.writeWrapper( ALTON, w.name, rows );
	assert.ok( text.indexOf( '* Alton Towers\n' ) === -1 );
	assert.ok( text.indexOf( '* [[Alton Towers]]\n* [[Alton Towers Waterpark|Waterpark]]\n}}' ) !== -1, text );
} );

t( 'a wrapper missing its category gets it', () => {
	const w = wt.readWrapper( FUNTASIA );
	const text = wt.writeWrapper( FUNTASIA, w.name, w.parks );
	assert.ok( text.endsWith( '}}<noinclude>[[Category:Resort side notice templates]]</noinclude>' ), text );
} );

t( 'saving unchanged rows is a no-op on a wrapper already in this layout', () => {
	const w = wt.readWrapper( FUNTASIA );
	const once = wt.writeWrapper( FUNTASIA, w.name, w.parks );
	const w2 = wt.readWrapper( once );
	assert.strictEqual( wt.writeWrapper( once, w2.name, w2.parks ), once );
} );

t( 'a typed label cannot break the link or the template', () => {
	const text = wt.writeWrapper( null, 'A | B', [ { target: 'X', display: 'Y]] | {{Z' } ] );
	assert.ok( text.indexOf( 'resort_name=A {{!}} B' ) !== -1, text );
	assert.ok( text.indexOf( '* [[X|Y Z]]' ) !== -1, text );
} );

t( 'the template title follows the name, without its link', () => {
	assert.strictEqual( wt.suggestTemplateTitle( 'brean Leisure Park' ), 'Template:Brean Leisure Park' );
	assert.strictEqual( wt.suggestTemplateTitle( '[[Walt Disney World]]' ), 'Template:Walt Disney World' );
	assert.strictEqual( wt.suggestTemplateTitle( '' ), '' );
} );

// ── park pages ──────────────────────────────────────────────────────────

t( 'the box goes on the line after the infobox', () => {
	const r = wt.insertBox( RULANTICA_TOP + '\'\'\'Rulantica\'\'\' is a water park', 'Europa-Park Erlebnis-Resort' );
	assert.strictEqual( r.text, RULANTICA_TOP.replace( /\n$/, '' ) + '\n{{Europa-Park Erlebnis-Resort}}\n\'\'\'Rulantica\'\'\' is a water park' );
} );

t( 'Yomiuriland: a blank line after the infobox stays below the box', () => {
	const r = wt.insertBox( YOMIURI, 'Template:Yomiuriland' );
	assert.ok( r.text.indexOf( '}}\n{{Yomiuriland}}\n\n\'\'\'Yomiuriland' ) !== -1, r.text );
} );

t( 'a page already calling it, even as {{Template:…}}, is left alone', () => {
	assert.deepStrictEqual( wt.insertBox( TIKIBAD, 'Camping & vakantiepark Duinrell' ), { error: 'has' } );
	assert.ok( wt.hasBox( TIKIBAD, 'Template:Camping & vakantiepark Duinrell' ) );
	assert.ok( wt.hasBox( '{{camping_&_vakantiepark Duinrell }}', 'Camping & vakantiepark Duinrell' ) );
	assert.ok( !wt.hasBox( '{{Camping & vakantiepark Duinrell 2}}', 'Camping & vakantiepark Duinrell' ) );
} );

t( 'a page with no park infobox is refused', () => {
	assert.deepStrictEqual( wt.insertBox( '{{Infobox ride\n|name=X\n}}\nText', 'Alton Towers Resort' ), { error: 'noinfobox' } );
} );

t( 'taking the box off removes its line and nothing else', () => {
	assert.strictEqual( wt.removeBox( TIKIBAD, 'Camping & vakantiepark Duinrell' ),
		TIKIBAD.replace( '{{Template:Camping & vakantiepark Duinrell}}\n', '' ) );
	const after = wt.insertBox( YOMIURI, 'Yomiuriland' ).text;
	assert.strictEqual( wt.removeBox( after, 'Yomiuriland' ), YOMIURI );
	assert.strictEqual( wt.removeBox( '{{Alton Towers Resort}}\nText', 'Alton Towers Resort' ), 'Text' );
	assert.strictEqual( wt.removeBox( 'Text', 'Alton Towers Resort' ), null );
} );

console.log( '\n' + pass + ' passed, ' + fail + ' failed' );
process.exitCode = fail ? 1 : 0;
