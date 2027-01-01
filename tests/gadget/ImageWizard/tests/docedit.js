// Exercises the file-page editor's two provable halves: the wikitext codec
// (image-wizard-wikitext.js, pure string work) and the subject <-> template
// param mapping in the real image-wizard-api.js.
//
// Both are loaded verbatim from ../ImageWizard/, so this tests the shipping
// code. The codec needs no shims at all; the api needs the same minimal `mw`
// the sibling suite builds, because it takes an mw.Api handle at load.
const fs = require( 'fs' );
const path = require( 'path' );
const Module = require( 'module' );

const DIR = __dirname + '/../../ImageWizard/';
const wt = require( DIR + 'image-wizard-wikitext.js' );

global.window = global;
global.mw = {
	Api: function () { return {}; },
	config: { get: () => null },
	util: { getUrl: ( t ) => '/wiki/' + t },
	log: { warn: () => {} },
	msg: () => ''
};

const SRC = DIR + 'image-wizard-api.js';
const m = new Module( SRC, null );
m.filename = SRC;
m.paths = Module._nodeModulePaths( DIR );
m._compile( fs.readFileSync( SRC, 'utf8' ), SRC );
const api = m.exports;

let pass = 0, fail = 0;
function eq( got, want, msg ) {
	if ( JSON.stringify( got ) === JSON.stringify( want ) ) { pass++; return; }
	fail++;
	console.log( `  FAIL: ${ msg }\n    expected: ${ JSON.stringify( want ) }\n    got:      ${ JSON.stringify( got ) }` );
}
function battery( name ) { console.log( '== ' + name ); }

// A file page of the shape the editor is aimed at: hand-written description
// with piped links in it, no attraction/park/type yet, categories at the foot.
const PAGE = [
	'{{Image documentation',
	'|description=[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
	'|date=2013-06-01',
	'|source=own',
	'|author=Alex',
	'|license=CC-BY-SA',
	'}}',
	'[[Category:Alton Towers]]',
	'[[Category:Nemesis (Alton Towers)| ]]'
].join( '\n' );

/* --------------------------------------------------------- reading params */
battery( 'the codec reads a real file page' );
eq( wt.readParams( PAGE ), {
	description: '[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
	date: '2013-06-01', source: 'own', author: 'Alex', license: 'CC-BY-SA'
}, 'every named param, values trimmed' );
eq( wt.readParams( '{{Image documentation\n|description={{en|1=[[A|a]] at [[C]]}}\n|source=web\n}}' ),
	{ description: '{{en|1=[[A|a]] at [[C]]}}', source: 'web' },
	'pipes inside a nested template and inside piped links do not split params' );
eq( wt.readParams( '{{Image documentation\n<!-- |park=Ghost -->\n|source=web\n}}' ), { source: 'web' },
	'a commented-out param is not a param' );
eq( wt.readParams( '{{Information|park=Alton Towers}}' ), { park: 'Alton Towers' },
	'{{Information}}, the redirect alias thousands of pages still carry' );
eq( wt.readParams( '{{copyright logo}}\n[[Category:Logos]]' ), null,
	'a page with no documentation template reports so rather than guessing' );

/* --------------------------------------------------------- writing params */
battery( 'the codec writes only what it was asked to' );
const filled = wt.writeParams( PAGE, { attraction: 'Nemesis (Alton Towers)', park: 'Alton Towers', type: 'Roller coaster' } );
eq( filled.split( '\n' ).slice( 0, 6 ), [
	'{{Image documentation',
	'|description=[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
	'|attraction=Nemesis (Alton Towers)',
	'|park=Alton Towers',
	'|type=Roller coaster',
	'|date=2013-06-01'
], 'new params land in the order buildFilePageText would have written them' );
eq( filled.slice( filled.indexOf( '|date' ) ), PAGE.slice( PAGE.indexOf( '|date' ) ),
	'and not one byte after them is touched' );

const spaced = '{{Image documentation\n| Park = Alton Towers \n|type=Ride\n}}';
eq( wt.writeParams( spaced, { park: 'Thorpe Park' } ), '{{Image documentation\n| Park = Thorpe Park \n|type=Ride\n}}',
	'an existing param keeps the case and the padding the page wrote it with' );
eq( wt.writeParams( spaced, { park: '' } ), '{{Image documentation\n|type=Ride\n}}',
	'clearing a param removes it rather than leaving an empty one' );
eq( wt.writeParams( spaced, { operator: null } ), spaced,
	'clearing a param that was never there changes nothing' );
eq( wt.writeParams( '{{Information|source=x}}', { park: 'Alton Towers' } ), '{{Information|park=Alton Towers|source=x}}',
	'a one-line call stays a one-line call' );
eq( wt.writeParams( '{{Image documentation\n|park=X', { park: 'Y' } ), null,
	'an unclosed template is refused, not guessed at — every write here is a splice by index' );

/* ------------------------------------------------------------- categories */
battery( 'the codec reads and writes category membership' );
eq( wt.readCategories( PAGE ).map( ( c ) => c.name ), [ 'Alton Towers', 'Nemesis (Alton Towers)' ], 'both' );
eq( wt.readCategories( 'see [[:Category:Foo]] please' ), [],
	'[[:Category:X]] is a link TO a category, not membership' );
eq( wt.readCategories( '{{X|[[Category:Inner]]}}\n[[Category:Outer]]' ).map( ( c ) => c.name ), [ 'Outer' ],
	'a category produced from inside a template call is that template\'s business' );
eq( wt.writeCategories( PAGE, [ 'Alton Towers', 'Nemesis (Alton Towers)' ] ), PAGE,
	'an unchanged set leaves the page byte-identical — opening and saving causes no category churn' );
eq( wt.writeCategories( PAGE, [ 'Nemesis (Alton Towers)', 'Alton Towers' ] ).split( '\n' ).slice( -2 ),
	[ '[[Category:Nemesis (Alton Towers)| ]]', '[[Category:Alton Towers]]' ],
	'a kept category keeps its sort key' );
eq( wt.writeCategories( PAGE, [ 'Alton Towers', 'Roller coasters' ] ).split( '\n' ).slice( -2 ),
	[ '[[Category:Alton Towers]]', '[[Category:Roller coasters]]' ], 'add one, drop one' );
eq( wt.writeCategories( '[[Category:Old]]\n{{Image documentation\n|source=web\n}}', [ 'New' ] ),
	'{{Image documentation\n|source=web\n}}\n[[Category:New]]',
	'removing a category takes its whole line, leaving no blank line behind' );

/* ------------------------------------------------------------ coordinates */
battery( 'the codec finds a page\'s coordinates' );
// File:Sky Coaster, Wet'n'Wild (2026).jpg, verbatim — the file that showed the
// doc template's own latitude/longitude params are NOT where a page usually
// keeps its position.
const IMPORTED = [
	'=={{int:filedesc}}==',
	'{{Information',
	'|description={{en|1=Sky Coaster at Wet\'n\'Wild Gold Coast in 2026}}',
	'|date=2026-02-03 15:18:06',
	'|source={{own}}',
	'|author=[[User:ExampleReviewer|ExampleReviewer]]',
	'|permission=',
	'|other versions=',
	'}}',
	'{{Location|-27.91367|153.31831}}',
	'',
	'=={{int:license-header}}==',
	'{{self|cc-by-4.0}}',
	'',
	'[[Category:Wet\'n\'Wild Gold Coast]]'
].join( '\n' );

eq( wt.readCoordinates( IMPORTED ), { lat: -27.91367, lon: 153.31831 },
	'a {{Location}} alongside the doc template — the shape that had the park suggestions coming up empty' );
eq( wt.readParams( IMPORTED ).description, '{{en|1=Sky Coaster at Wet\'n\'Wild Gold Coast in 2026}}',
	'and the {{en|1=}} wrapper in the description survives being read past it' );
eq( wt.readCategories( IMPORTED ).map( ( c ) => c.name ), [ 'Wet\'n\'Wild Gold Coast' ],
	'the category is found below the licence section' );

eq( wt.readCoordinates( '{{Coord|51|30|29|N|0|7|29|W}}' ),
	{ lat: 51 + 30 / 60 + 29 / 3600, lon: -( 7 / 60 + 29 / 3600 ) }, 'degrees/minutes/seconds with hemispheres' );
eq( wt.readCoordinates( '{{Coord|51|30|N|0|7|W}}' ),
	{ lat: 51.5, lon: -( 7 / 60 ) }, 'degrees and minutes' );
eq( wt.readCoordinates( '{{Coord|51|N|0|W}}' ), { lat: 51, lon: -0 }, 'whole degrees' );
eq( wt.readCoordinates( '{{Location dec|-27.9|153.3|type:landmark_region:AU}}' ),
	{ lat: -27.9, lon: 153.3 }, 'a trailing type: argument ends the coordinate rather than confusing it' );
eq( wt.readCoordinates( '{{Location|-27.9|153.3|display=inline}}' ),
	{ lat: -27.9, lon: 153.3 }, 'named params are not positional' );
eq( wt.readCoordinates( '{{Information|park=X}}' ), null, 'a page with no coordinate template' );
eq( wt.readCoordinates( '{{Coord|999|999}}' ), null, 'a coordinate off the globe is a bad parse, not a place' );

/* -------------------------------------------------------- language wrapper */
battery( 'the {{en|1=}} wrapper is hidden, not lost' );
eq( wt.unwrapLanguage( '{{en|1=Sky Coaster at Wet\'n\'Wild Gold Coast in 2026}}' ),
	{ lang: 'en', numbered: true, inner: 'Sky Coaster at Wet\'n\'Wild Gold Coast in 2026' },
	'the UploadWizard shape' );
eq( wt.unwrapLanguage( '{{en|Entrance}}' ), { lang: 'en', numbered: false, inner: 'Entrance' },
	'the bare positional shape' );
eq( wt.unwrapLanguage( '{{pt-br|1=Montanha-russa}}' ).lang, 'pt-br', 'other language codes' );
eq( wt.unwrapLanguage( '{{en|1=[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]}}' ).inner,
	'[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
	'a piped link inside is one argument, not two' );

eq( wt.unwrapLanguage( 'Sky Coaster at Wet\'n\'Wild' ), null, 'plain prose is not a wrapper' );
eq( wt.unwrapLanguage( '{{en|1=Entrance}} — taken at dusk' ), null,
	'a wrapper followed by more prose is left alone; unwrapping it would change what the page says' );
eq( wt.unwrapLanguage( '{{own}}' ), null, 'a non-language template is not a wrapper' );
eq( wt.unwrapLanguage( '{{Location|-27.9|153.3}}' ), null, 'nor is one with two arguments' );

// Re-wrapping, including the reason UploadWizard wrote `1=` at all.
eq( wt.wrapLanguage( { lang: 'en', numbered: true }, 'Sky Coaster in 2026' ),
	'{{en|1=Sky Coaster in 2026}}', 'back into the numbered form it came from' );
eq( wt.wrapLanguage( { lang: 'en', numbered: false }, 'Entrance' ), '{{en|Entrance}}',
	'a bare wrapper stays bare' );
eq( wt.wrapLanguage( { lang: 'en', numbered: false }, 'Sign reading Open = Yes' ),
	'{{en|1=Sign reading Open = Yes}}',
	'until the text contains an "=", which a bare argument would silently eat' );
{
	// The full round-trip: unwrap, edit, wrap, and the codec still reads it back.
	const w = wt.unwrapLanguage( '{{en|1=Sky Coaster in 2026}}' );
	const rewritten = wt.wrapLanguage( w, 'Sky Coaster at night, 2026' );
	eq( wt.unwrapLanguage( rewritten ).inner, 'Sky Coaster at night, 2026', 'survives a round-trip' );
	const page = wt.writeParams( '{{Information\n|description=x\n|source=own\n}}', { description: rewritten } );
	eq( wt.readParams( page ).description, '{{en|1=Sky Coaster at night, 2026}}',
		'and writes into the template as one param' );
}

/* ------------------------------------------------------------ round-trips */
battery( 'subject <-> template params round-trip' );
const seeded = api.subjectFromParams( {
	attraction: 'Nemesis (Alton Towers)#Air (Alton Towers)',
	park: 'Alton Towers',
	type: 'Roller coaster'
}, [ 'Alton Towers' ] );
eq( seeded.types, [ 'coaster' ], 'the label maps back to the cascade type' );
eq( seeded.rides.map( ( r ) => r.page ), [ 'Nemesis (Alton Towers)', 'Air (Alton Towers)' ], 'the # list splits' );
eq( seeded.rides.map( ( r ) => r.type ), [ null, null ],
	'no ride is assigned a kind — the two params were never positionally paired' );
eq( seeded.park, { page: 'Alton Towers', name: 'Alton Towers' }, 'the park' );
eq( seeded.categories, [ 'Alton Towers' ], 'the page\'s categories ride along on the subject' );
eq( api.subjectParams( seeded ), {
	attraction: 'Nemesis (Alton Towers)#Air (Alton Towers)',
	park: 'Alton Towers', operator: '', type: 'Roller coaster'
}, 'and back out unchanged' );

eq( api.subjectFromParams( { type: 'roller coaster' } ).types, [ 'coaster' ],
	'the label match is case-insensitive — plenty of pages were hand-written' );

battery( 'the things subjectFromParams refuses to invent' );
eq( api.subjectFromParams( { park: 'Alton Towers', type: 'Roller coaster' } ).rideUnknown, false,
	'a missing attraction is NOT read as "unidentified" — the Save gate holds until a human says so' );
const travelling = api.subjectFromParams( { attraction: 'Twist', type: 'Ride' } );
eq( travelling.parkNone, true,
	'a named ride with no park reads as "no park", the one state that keeps the ride step open' );
eq( api.subjectFromParams( { park: 'Alton Towers', type: 'Park' } ).parkNone, false,
	'but a park photo with no ride is not given that answer' );

battery( 'an unrecognised type label survives a save' );
const logo = api.subjectFromParams( { attraction: 'Nemesis (Alton Towers)', park: 'Alton Towers', type: 'Roller coaster#Logo' } );
eq( logo.types, [ 'coaster' ], 'the kind the cascade knows' );
eq( logo.extraTypes, [ 'Logo' ], 'and the one it has no button for, kept aside' );
eq( api.subjectParams( logo ).type, 'Roller coaster#Logo',
	'written straight back out — the editor never offered to change it, so it must not delete it' );

/* ------------------------------------------------- the whole save, in one */
battery( 'a backfill save, end to end' );
{
	const params = api.subjectParams( api.subjectFromParams( {
		attraction: 'Nemesis (Alton Towers)', park: 'Alton Towers', type: 'Roller coaster'
	}, [] ) );
	let out = wt.writeParams( PAGE, {
		attraction: params.attraction, park: params.park,
		operator: params.operator, type: params.type,
		description: '[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]'
	} );
	out = wt.writeCategories( out, [ 'Alton Towers', 'Nemesis (Alton Towers)' ] );
	eq( out, [
		'{{Image documentation',
		'|description=[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
		'|attraction=Nemesis (Alton Towers)',
		'|park=Alton Towers',
		'|type=Roller coaster',
		'|date=2013-06-01',
		'|source=own',
		'|author=Alex',
		'|license=CC-BY-SA',
		'}}',
		'[[Category:Alton Towers]]',
		'[[Category:Nemesis (Alton Towers)| ]]'
	].join( '\n' ), 'three params added, the description round-tripped unchanged, everything else untouched' );
}

/* ------------------------------- adding and removing in the SAME patch --- */
// The travelling-ride correction: the photo turns out to be of a ride touring
// with a showman, so the park is cleared and the attraction named in one save.
// insertionPoint aims a new param at the pipe of the first later-ranked one —
// which here is `park`, the param being removed — so both edits land on the
// same offset. Applied in the wrong order the removal's range falls on the text
// just inserted and eats it.
battery( 'one patch that both adds and removes a param' );
{
	const src = '{{Image documentation|park=Alton Towers|date=2013}}';
	eq( wt.writeParams( src, { attraction: 'Waltzer', park: '' } ),
		'{{Image documentation|attraction=Waltzer|date=2013}}',
		'the new param lands and the cleared one goes — the template name is not eaten' );

	// Same shape, multi-line and with a description ahead of the park, which is
	// where this failed by silently dropping the attraction instead.
	const page = [
		'{{Image documentation',
		'|description=A ride at a fair',
		'|park=Alton Towers',
		'|type=Ride',
		'|date=2013-05-01',
		'}}'
	].join( '\n' );
	eq( wt.writeParams( page, {
		attraction: 'Waltzer', park: '', operator: 'John Wheatley',
		type: 'Ride', description: 'A ride at a fair'
	} ), [
		'{{Image documentation',
		'|description=A ride at a fair',
		'|attraction=Waltzer',
		'|operator=John Wheatley',
		'|type=Ride',
		'|date=2013-05-01',
		'}}'
	].join( '\n' ), 'attraction and operator added, park removed, nothing else disturbed' );

	// The reading back is the real check: a mangled template name reports as no
	// template at all, which is how this would have destroyed a page's Cargo row.
	eq( wt.readParams( wt.writeParams( src, { attraction: 'Waltzer', park: '' } ) ),
		{ attraction: 'Waltzer', date: '2013' },
		'and the result still parses as the same template' );
}

battery( 'several params added at one insertion point keep their order' );
eq( wt.writeParams( '{{Image documentation|date=2013}}',
	{ attraction: 'Nemesis (Alton Towers)', park: 'Alton Towers', type: 'Roller coaster' } ),
'{{Image documentation|attraction=Nemesis (Alton Towers)|park=Alton Towers|type=Roller coaster|date=2013}}',
'the tie-break that was already there is not disturbed by the new one' );

console.log( `\n${ pass } passed, ${ fail } failed` );
process.exit( fail ? 1 : 0 );
