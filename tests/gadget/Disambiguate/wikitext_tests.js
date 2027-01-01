/*
 * Offline checks for disambiguate-wikitext.js.
 *
 * Run:  node Gadgets/Disambiguate-harness/wikitext_tests.js
 *
 * The fixtures are Multifom as it stood on 2026-10-04, before it was
 * disambiguated by hand: the case the gadget was built for.
 */
'use strict';
const assert = require( 'assert' );
const fs = require( 'fs' );
const path = require( 'path' );
const wt = require( '../Disambiguate/disambiguate-wikitext.js' );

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

const OLD = 'Multifom';
const NEW = 'Multifom (Zolotaya Bukhta)';

const ARTICLE = `{{Infobox water slide
|name         = Multifom
|park         = [[Zolotaya Bukhta]]
|location     = Gelendzhik, Krasnodar Krai
|country      = Russia
|status       = defunct
|opened       = 2004
|closed       = 2018
|replacement  = [[Windigo (Zolotaya Bukhta)|Windigo]]
|class        = Body
}}
'''Multifom''' was a 5-lane [[body]] [[racer]] water slide at [[Zolotaya Bukhta]].

{{Navplate park}}`;

const PARK_ROW = `|-
|[[Mammoth Tusks (Zolotaya Bukhta; opened 2011)|Mammoth Tusks]]
|-
|[[Multifom]]
|{{unknown}}
|[[Body]]`;

const FILE_PAGE = `{{Image documentation
|description=[[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]], [[Freefall (Zolotaya Bukhta; opened 2009)|Freefall]], [[Multifom]], [[Kosichka]] at [[Zolotaya Bukhta]]
|attraction=Kamikaze (Zolotaya Bukhta; opened 2009)#Freefall (Zolotaya Bukhta; opened 2009)#Multifom#Kosichka
|park=Zolotaya Bukhta
|type=Water slide
}}
[[Category:Zolotaya Bukhta]]`;

// ── retarget: links ──────────────────────────────────────────────────────────

t( 'a bare link keeps its words and points at the new title (park table row)', function () {
	const r = wt.retarget( PARK_ROW, OLD, NEW );
	assert.ok( r.text.indexOf( '|[[Multifom (Zolotaya Bukhta)|Multifom]]\n' ) !== -1, r.text );
	assert.strictEqual( r.changes.length, 1 );
	assert.deepStrictEqual( r.changes[ 0 ], { before: '[[Multifom]]', after: '[[Multifom (Zolotaya Bukhta)|Multifom]]' } );
	// Nothing else moved.
	assert.strictEqual( r.text.replace( '[[Multifom (Zolotaya Bukhta)|Multifom]]', '[[Multifom]]' ), PARK_ROW );
} );

t( 'the file page: description link and the attraction list, as done by hand', function () {
	const r = wt.retarget( FILE_PAGE, OLD, NEW );
	assert.ok( r.text.indexOf( '[[Freefall (Zolotaya Bukhta; opened 2009)|Freefall]], [[Multifom (Zolotaya Bukhta)|Multifom]], [[Kosichka]]' ) !== -1 );
	assert.ok( r.text.indexOf( '|attraction=Kamikaze (Zolotaya Bukhta; opened 2009)#Freefall (Zolotaya Bukhta; opened 2009)#Multifom (Zolotaya Bukhta)#Kosichka\n' ) !== -1, r.text );
	assert.strictEqual( r.changes.length, 2 );
	// Shown as the item that changed, not the whole list.
	assert.deepStrictEqual( r.changes[ 1 ], { before: 'attraction=Multifom', after: 'attraction=Multifom (Zolotaya Bukhta)' } );
} );

t( 'a single-title attraction= and park= value', function () {
	const r = wt.retarget( '{{Image documentation\n|attraction=Multifom\n|park = Multifom \n}}', OLD, NEW );
	assert.strictEqual( r.text, '{{Image documentation\n|attraction=Multifom (Zolotaya Bukhta)\n|park = Multifom (Zolotaya Bukhta) \n}}' );
} );

t( 'a piped link keeps its label, a section link its section', function () {
	const r = wt.retarget( 'See [[Multifom|the old racer]] and [[Multifom#History]] and [[Multifom#History|its history]].', OLD, NEW );
	assert.strictEqual( r.text, 'See [[Multifom (Zolotaya Bukhta)|the old racer]] and ' +
		'[[Multifom (Zolotaya Bukhta)#History|Multifom#History]] and [[Multifom (Zolotaya Bukhta)#History|its history]].' );
} );

t( 'first letter, underscores and spacing are the same title; the words shown stay as written', function () {
	const r = wt.retarget( '[[multifom]] [[ Multifom ]] [[:Multifom]]', OLD, NEW );
	assert.strictEqual( r.text, '[[Multifom (Zolotaya Bukhta)|multifom]] [[Multifom (Zolotaya Bukhta)|Multifom]] [[:Multifom (Zolotaya Bukhta)|Multifom]]' );
	const u = wt.retarget( '[[Black_Hole]]', 'Black Hole', 'Black Hole (X)' );
	assert.strictEqual( u.text, '[[Black Hole (X)|Black Hole]]' );
} );

t( 'a link trail still reads the same', function () {
	assert.strictEqual( wt.retarget( 'two [[Multifom]]s', OLD, NEW ).text, 'two [[Multifom (Zolotaya Bukhta)|Multifom]]s' );
} );

t( 'case past the first letter is a different page', function () {
	const r = wt.retarget( '[[MultiFom]] [[Multifom 2]] [[Multifom (Zolotaya Bukhta)|Multifom]]', OLD, NEW );
	assert.strictEqual( r.changes.length, 0 );
} );

t( 'files, categories and other namespaces are not the article', function () {
	const r = wt.retarget( '[[File:Multifom.jpg|thumb|[[Multifom]] in 2008]] [[Category:Multifom]]', OLD, NEW );
	assert.strictEqual( r.text, '[[File:Multifom.jpg|thumb|[[Multifom (Zolotaya Bukhta)|Multifom]] in 2008]] [[Category:Multifom]]' );
} );

t( 'comments and nowiki are left alone', function () {
	const src = '<!-- [[Multifom]] --> <nowiki>[[Multifom]]</nowiki> [[Multifom]]';
	assert.strictEqual( wt.retarget( src, OLD, NEW ).changes.length, 1 );
} );

t( 'a redirect is written bare', function () {
	const r = wt.retarget( '#REDIRECT [[Multifom]]\n[[Category:Redirects]]', OLD, NEW, { redirect: true } );
	assert.strictEqual( r.text, '#REDIRECT [[Multifom (Zolotaya Bukhta)]]\n[[Category:Redirects]]' );
	const s = wt.retarget( '#REDIRECT [[Multifom#History]]', OLD, NEW, { redirect: true } );
	assert.strictEqual( s.text, '#REDIRECT [[Multifom (Zolotaya Bukhta)#History]]' );
} );

// ── retarget: hatnotes and other templates ───────────────────────────────────

t( 'hatnotes: Main and See also take titles from 1, For from 2', function () {
	const r = wt.retarget( '{{Main|Multifom}}\n{{see also|Kosichka|Multifom#History}}\n{{For|Multifom|Multifom}}', OLD, NEW );
	assert.strictEqual( r.text, '{{Main|Multifom (Zolotaya Bukhta)}}\n{{see also|Kosichka|Multifom (Zolotaya Bukhta)#History}}\n' +
		'{{For|Multifom|Multifom (Zolotaya Bukhta)}}' );
} );

t( 'a name= is a name, not a title: the infobox is never touched', function () {
	const r = wt.retarget( ARTICLE, OLD, NEW );
	assert.strictEqual( r.changes.length, 0 );
	assert.strictEqual( r.text, ARTICLE );
} );

t( 'nested templates inside a value do not confuse the split', function () {
	const src = '{{Image documentation|description={{Coord|1|2}} [[Multifom]]|attraction=Multifom#{{X|a=b}}}}';
	const r = wt.retarget( src, OLD, NEW );
	assert.strictEqual( r.text, '{{Image documentation|description={{Coord|1|2}} [[Multifom (Zolotaya Bukhta)|Multifom]]|attraction=Multifom (Zolotaya Bukhta)#{{X|a=b}}}}' );
} );

t( 'templates off (a Template: page) still fixes its links', function () {
	const r = wt.retarget( '{{Main|Multifom}} [[Multifom]]', OLD, NEW, { templates: false } );
	assert.strictEqual( r.text, '{{Main|Multifom}} [[Multifom (Zolotaya Bukhta)|Multifom]]' );
} );

t( 'triple-brace parameters do not close a template early', function () {
	const r = wt.retarget( '{{Main|{{{1|Multifom}}}}} {{Main|Multifom}}', OLD, NEW );
	assert.strictEqual( r.text, '{{Main|{{{1|Multifom}}}}} {{Main|Multifom (Zolotaya Bukhta)}}' );
} );

t( 'a title with regex characters', function () {
	const r = wt.retarget( '[[Freefall (Zolotaya Bukhta; opened 2009)]]', 'Freefall (Zolotaya Bukhta; opened 2009)', 'Freefall (X)' );
	assert.strictEqual( r.text, '[[Freefall (X)|Freefall (Zolotaya Bukhta; opened 2009)]]' );
} );

// ── suggestTitles ────────────────────────────────────────────────────────────

t( 'attraction: Name (Park), then with the opening year', function () {
	assert.deepStrictEqual( wt.suggestTitles( 'Multifom', ARTICLE, 'attraction' ),
		[ 'Multifom (Zolotaya Bukhta)', 'Multifom (Zolotaya Bukhta; opened 2004)' ] );
} );

t( 'attraction: the park link\'s label, not its title', function () {
	const text = '{{Infobox ride\n|park = [[Adventure Island (UK)|Adventure Island]]\n|opened = May 1986<ref>x</ref>\n}}';
	assert.deepStrictEqual( wt.suggestTitles( 'Helter Skelter', text, 'attraction' ),
		[ 'Helter Skelter (Adventure Island)', 'Helter Skelter (Adventure Island; opened 1986)' ] );
} );

t( 'attraction with no linked park: the linked owner; nothing linked, nothing offered', function () {
	assert.deepStrictEqual( wt.suggestTitles( 'Wild Mouse', '{{Infobox coaster\n|park = Travelling\n|owner = [[Hardings]]\n}}', 'attraction' ),
		[ 'Wild Mouse (Hardings)' ] );
	assert.deepStrictEqual( wt.suggestTitles( 'Wild Mouse', '{{Infobox coaster\n|park = Travelling\n}}', 'attraction' ), [] );
} );

t( 'park: Name (Country)', function () {
	assert.deepStrictEqual( wt.suggestTitles( 'Dreamland', '{{Infobox park\n|country = [[India]]\n|opened = 1999\n}}', 'park' ),
		[ 'Dreamland (India)', 'Dreamland (India; opened 1999)' ] );
} );

t( 'product: Name (Maker product), no year', function () {
	assert.deepStrictEqual( wt.suggestTitles( 'Butterfly', '{{Infobox ride product\n|manufacturer = [[Sunkid Heege]]\n|opened=2001\n}}', 'product' ),
		[ 'Butterfly (Sunkid Heege product)' ] );
} );

t( 'editByDefault: articles, files, templates yes; talk and user pages no', function () {
	assert.deepStrictEqual( [ 0, 6, 10, 4, 14, 1, 2, 3, 7 ].map( wt.editByDefault ),
		[ true, true, true, true, true, false, false, false, false ] );
} );

t( 'no gadget page holds a run of tildes (saving it would sign it)', function () {
	const full = path.join( __dirname, '..', 'Disambiguate' );
	fs.readdirSync( full ).filter( function ( f ) { return /\.(js|vue|json|css)$/.test( f ); } ).forEach( function ( f ) {
		const hit = /~{3,}/.exec( fs.readFileSync( path.join( full, f ), 'utf8' ) );
		assert.ok( !hit, f + ' contains ' + ( hit && hit[ 0 ] ) );
	} );
} );

console.log( `\n${ pass } passed, ${ fail } failed` );
process.exit( fail ? 1 : 0 );
