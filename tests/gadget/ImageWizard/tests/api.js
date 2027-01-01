// Exercises the REAL image-wizard-api.js subject helpers: the file is loaded
// verbatim with an appended export line and a minimal `mw` shim, so what runs
// here is the shipping code, not a transcription of it.
const fs = require( 'fs' );
const path = require( 'path' );
const Module = require( 'module' );

const SRC = __dirname + '/../../ImageWizard/image-wizard-api.js';
const src = fs.readFileSync( SRC, 'utf8' ) +
	'\nmodule.exports.__test = { buildFilePageText, titleArgsFor, autoCategories, typesOf, ridesOf,' +
	' extForPhoto, escapeParamValue, keptNameFor, itemsFromAllocations,' +
	' uploadTags, buildFetchedSource, stashFile, publishOnce, publishItem,' +
	' awaitCargoRows, nudgeCargoStore, PUBLISH_CONCURRENCY,' +
	// The tag gate is normally filled by checkUploadAccess off a live list=tags;
	// this seeds it directly so the mapping can be tested without a network shim.
	' setAllowedTags: function ( names ) { allowedTags = names === null ? null : new Set( names ); } };\n';

// The gadget takes its mw.Api handle ONCE, at load (`const api = new mw.Api()`),
// so the publish tests need that handle to be an object they can still reach:
// `new` on a function returning an object yields that object, so `api === apiStub`.
// Methods are attached per-test; a call to one that isn't stubbed is a test bug
// and should throw loudly rather than resolve.
const apiStub = {};

global.window = global;
global.mw = {
	Api: function () { return apiStub; },
	config: { get: () => null },
	util: { getUrl: ( t ) => '/wiki/' + t },
	log: { warn: () => {} },
	msg: () => '',
	// deliberately no mw.loader: checkTitleBlacklist degrades to "allowed", which
	// is what we want everywhere except a blacklist test.
};

// callModule pulls Module:ImageSubjects' JSON out of the parsed HTML; the reads
// under test only ever need that one data div.
global.DOMParser = function () {};
global.DOMParser.prototype.parseFromString = function ( html ) {
	return { querySelector: function ( selector ) {
		const found = html.match( new RegExp( '<div class="' + selector.slice( 1 ) + '"[^>]*>([\\s\\S]*?)</div>' ) );
		return found ? { textContent: found[ 1 ] } : null;
	} };
};
// What action=parse returns for {{#invoke:ImageSubjects|api|…}}.
function moduleResponse( data ) {
	return { parse: { text: { '*': '<div class="imagesubjects-data" style="display:none">' +
		JSON.stringify( data ) + '</div>' } } };
}

const m = new Module( SRC, null );
m.filename = SRC;
m.paths = Module._nodeModulePaths( path.dirname( SRC ) );
m._compile( src, SRC );
const { suggestTitle, extractGeo } = m.exports;
const { buildFilePageText, titleArgsFor, autoCategories, typesOf,
	extForPhoto, escapeParamValue, keptNameFor, itemsFromAllocations,
	uploadTags, buildFetchedSource, setAllowedTags,
	stashFile, publishOnce, publishItem,
	awaitCargoRows, nudgeCargoStore, PUBLISH_CONCURRENCY } = m.exports.__test;

// The real source catalogue — plain CommonJS, no mw needed.
const { SOURCE_TAGS, buildSource, isSelectionComplete, needsLookup } = require( '../../ImageWizard/image-wizard-source.js' );
const { slugLabel } = require( '../../ImageWizard/image-wizard-licences.js' );

let pass = 0, fail = 0;
function eq( got, want, msg ) {
	if ( JSON.stringify( got ) === JSON.stringify( want ) ) { pass++; return; }
	fail++;
	console.log( `  FAIL: ${ msg }\n    expected: ${ JSON.stringify( want ) }\n    got:      ${ JSON.stringify( got ) }` );
}
function has( text, needle, msg ) { eq( text.indexOf( needle ) !== -1, true, msg + ' — looking for ' + needle ); }
function hasnt( text, needle, msg ) { eq( text.indexOf( needle ) !== -1, false, msg + ' — must not contain ' + needle ); }
function battery( name ) { console.log( '== ' + name ); }

const DRAYTON = { page: 'Drayton Manor', name: 'Drayton Manor' };

/* ---------------------------------------------------------------- typesOf */
battery( 'typesOf reads both shapes' );
eq( typesOf( { types: [ 'coaster', 'ride' ] } ), [ 'coaster', 'ride' ], 'list shape' );
eq( typesOf( { type: 'coaster' } ), [ 'coaster' ], 'legacy single shape (the in-place payload)' );
eq( typesOf( { types: [ 'coaster' ], type: 'coaster' } ), [ 'coaster' ], 'list wins when both present' );
eq( typesOf( {} ), [], 'unanswered' );
eq( typesOf( { types: [ 'coaster', null, '' ] } ), [ 'coaster' ], 'blanks filtered' );

/* -------------------------------------------------------- the type= param */
battery( 'the Cargo type= param' );
const mixed = {
	types: [ 'coaster', 'ride' ],
	park: DRAYTON,
	rides: [
		{ page: 'Shockwave (Drayton Manor)', name: 'Shockwave', type: 'coaster' },
		{ page: 'Buffalo Coaster', name: 'Buffalo Coaster', type: 'ride' },
	],
};
const mixedText = buildFilePageText( { subject: mixed, details: {}, source: {}, exif: {} } );
has( mixedText, '|type=Roller coaster#Ride', 'both kinds, "#"-joined like the attraction list' );
has( mixedText, '|attraction=Shockwave (Drayton Manor)#Buffalo Coaster', 'both attractions' );
has( mixedText, '|park=Drayton Manor', 'the park' );

const single = { types: [ 'coaster' ], park: DRAYTON, rides: [ { page: 'Shockwave', name: 'Shockwave' } ] };
has( buildFilePageText( { subject: single, details: {}, source: {}, exif: {} } ),
	'|type=Roller coaster', 'a one-kind photo is byte-identical to before' );

const legacy = { type: 'water slide', park: DRAYTON, rides: [ { page: 'Splash', name: 'Splash' } ] };
has( buildFilePageText( { subject: legacy, details: {}, source: {}, exif: {} } ),
	'|type=Water slide', 'the legacy single-type shape still emits' );

const noKind = { types: [], park: DRAYTON };
hasnt( buildFilePageText( { subject: noKind, details: {}, source: {}, exif: {} } ),
	'|type=', 'no kind emits no param at all (rather than an empty one)' );

/* ------------------------------------------------------- the source's link */

const otherText = buildFilePageText( { subject: single, details: {}, exif: {},
	source: { source: 'Other / not listed', author: 'Teuvo Kanerva', license: 'custom', url: 'https://example.org/a?b=c', cards: [ '{{Cc-by-4.0}}' ] } } );
has( otherText, '|url=https://example.org/a?b=c', 'a card-less source keeps its link' );
has( otherText, '|source=Other / not listed\n|url=', 'placed straight after source' );
has( buildFilePageText( { subject: single, details: {}, exif: {},
	source: { source: 'unknown', license: 'unsure', url: 'https://example.org/x', cards: [ '{{UnknownOrigin}}' ] } } ),
	'|url=https://example.org/x', 'so does "found, licence unsure"' );
hasnt( buildFilePageText( { subject: single, details: {}, exif: {},
	source: { source: 'Flickr', url: 'https://flickr.com/p/1', cards: [ '{{Flickr|https://flickr.com/p/1}}' ] } } ),
	'|url=', 'a card that already carries the link is not doubled' );
hasnt( buildFilePageText( { subject: single, details: {}, exif: {},
	source: { source: 'YouTube (CC BY)', url: 'https://youtube.com/watch?v=x', cards: [ '{{YouTube image creative commons|https://youtube.com/watch?v{{=}}x}}' ] } } ),
	'|url=', '…including one whose "=" the card escaped' );
hasnt( buildFilePageText( { subject: single, details: {}, source: {}, exif: {} } ),
	'|url=', 'no link, no param' );

/* ------------------------------------------------- reading the camera's own */
battery( 'what extractGeo will and will not call a capture date' );
{
	const meta = ( fields ) => ( {
		metadata: Object.keys( fields ).map( ( name ) => ( { name, value: fields[ name ] } ) )
	} );

	// The real thing, off the Lighthouse Boats photo.
	const real = extractGeo( meta( {
		DateTimeOriginal: '2024:08:03 07:11:41',
		GPSLatitude: 51.28574444444444, GPSLongitude: -3.0098416666666665,
		GPSLatitudeRef: 'N', GPSLongitudeRef: 'W',
		GPSImgDirection: '199689/632', GPSImgDirectionRef: 'T'
	} ) );
	eq( real.date, '2024-08-03', 'the capture date is read off DateTimeOriginal' );
	eq( real.gps, { lat: 51.28574444444444, lon: -3.0098416666666665 }, 'and the position, west staying negative' );
	eq( real.heading, 315.96, 'the heading is a rational, not its numerator' );

	// The trap: DateTime is EXIF ModifyDate. It only ever differs from the
	// capture date on a file that has been edited — which is the only kind of
	// file that reaches this branch at all, because losing DateTimeOriginal is
	// what editing software does. Guessing here would bake an edit date into the
	// published filename's year.
	eq( extractGeo( meta( { DateTime: '2026:01:15 09:00:00' } ) ).date, null,
		'a file with only a modify date gets no date at all' );
	eq( extractGeo( meta( {
		DateTimeOriginal: '2013:06:01 12:00:00', DateTime: '2026:01:15 09:00:00'
	} ) ).date, '2013-06-01', 'and where both exist, the shutter wins over the edit' );

	// GPSDateStamp is a capture-time signal too, but it is not trusted as a
	// stand-in: on the Lighthouse Boats photo its companion GPSTimeStamp reads
	// 14:11:41 against a local 07:11:41, a seven-hour disagreement that no UK
	// timezone explains. A source that unreliable must not set a date silently.
	eq( extractGeo( meta( { GPSDateStamp: '2024:08:03' } ) ).date, null,
		'the GPS date stamp does not stand in for the shutter either' );

	// Nothing to read is not an error.
	eq( extractGeo( meta( {} ) ), { gps: null, date: null, heading: null }, 'an EXIF-less file yields nothing' );
	eq( extractGeo( null ), { gps: null, date: null, heading: null }, 'and neither does a missing entry' );
}

/* ------------------------------------------- what the camera knows, emitted */
battery( 'date, coordinates and heading resolve the same way' );
{
	const SHOT = { types: [ 'ride' ], park: DRAYTON, rides: [ { page: 'Shockwave' } ] };
	const EXIF = { date: '2024-08-03', heading: 315.96, gps: { lat: 51.28574, lon: -3.00984 } };

	// A photo that never reached the Details stage: everything the camera
	// recorded is written. Date and heading used to be silently dropped here
	// while the coordinates beside them published fine.
	const untouched = buildFilePageText( { subject: SHOT, details: {}, source: {}, exif: EXIF } );
	has( untouched, '|date=2024-08-03', 'the capture date is written' );
	has( untouched, '|latitude=51.28574', 'as is the position…' );
	has( untouched, '|longitude=-3.00984', '…both halves of it' );
	has( untouched, '|heading=315.96', 'and the direction the camera was pointing' );

	// The contributor's answer beats the camera's.
	const edited = buildFilePageText( {
		subject: SHOT, source: {}, exif: EXIF,
		details: { date: '2024-08-04', lat: '51.5', lon: '-3.1', heading: '90' }
	} );
	has( edited, '|date=2024-08-04', 'a corrected date wins over EXIF' );
	has( edited, '|latitude=51.5', 'so does a corrected position' );
	has( edited, '|heading=90', 'and a corrected heading' );

	// An emptied field is an answer too — "there isn't one" — and must not be
	// refilled from the EXIF the contributor was overriding.
	const cleared = buildFilePageText( {
		subject: SHOT, source: {}, exif: EXIF,
		details: { date: null, lat: null, lon: null, heading: null }
	} );
	hasnt( cleared, '|date=', 'a date the contributor cleared stays cleared' );
	hasnt( cleared, '|latitude=', 'wrong coordinates, once deleted, do not come back' );
	hasnt( cleared, '|longitude=', 'neither half of them' );
	hasnt( cleared, '|heading=', 'nor the heading' );

	// Half a position is no position — the template joins the pair.
	const halfGps = buildFilePageText( {
		subject: SHOT, source: {}, exif: { gps: { lat: 51.28574 } }, details: {}
	} );
	hasnt( halfGps, '|latitude=', 'a latitude with no longitude is not emitted alone' );
}

/* ------------------------------------------- the coordinate readers can see */
battery( 'the position is written where a reader can see it' );
{
	const SHOT = { types: [ 'ride' ], park: DRAYTON, rides: [ { page: 'Shockwave' } ] };

	// {{Image documentation}} renders no location row, so without this the
	// position was stored for Cargo and shown to nobody.
	const fromExif = buildFilePageText( {
		subject: SHOT, details: {}, source: {},
		exif: { gps: { lat: 51.28574444444444, lon: -3.0098416666666665 } }
	} );
	has( fromExif, '{{Coord|51.285744|-3.009842}}',
		'a coordinate template carries the position, trimmed to honest precision' );
	has( fromExif, '|latitude=51.28574444444444',
		'while the param still feeds Cargo the value as recorded' );

	// {{Location}} is a redirect to {{Coord}} now; new pages name the target.
	hasnt( fromExif, '{{Location', 'the redirect is not what new pages point at' );

	// It has to sit where the imported pages keep it: after the documentation
	// block, before the licence cards.
	const placed = buildFilePageText( {
		subject: SHOT, details: {}, exif: { gps: { lat: 51.5, lon: -3.1 } },
		source: { cards: [ '{{CC-BY-SA|type=4.0}}' ] }
	} );
	const order = [ placed.indexOf( '}}\n{{Coord' ), placed.indexOf( '{{CC-BY-SA' ) ];
	eq( order[ 0 ] !== -1 && order[ 0 ] < order[ 1 ], true,
		'it follows the documentation block and precedes the licence card' );
	has( placed, '{{Coord|51.5|-3.1}}', 'a round number is not padded out with zeroes' );

	// The contributor's own answer is the one that gets displayed.
	has( buildFilePageText( {
		subject: SHOT, source: {}, exif: { gps: { lat: 51.28574, lon: -3.00984 } },
		details: { lat: '52.1', lon: '-1.2' }
	} ), '{{Coord|52.1|-1.2}}', 'a corrected position is what the page shows' );

	// …including when the answer is "there isn't one".
	hasnt( buildFilePageText( {
		subject: SHOT, source: {}, exif: { gps: { lat: 51.28574, lon: -3.00984 } },
		details: { lat: null, lon: null }
	} ), '{{Coord', 'a cleared position emits no template either' );

	// A value in some other notation is left to the params rather than guessed
	// at — Coord would read "51°N" as the number 51 and put the pin elsewhere.
	const odd = buildFilePageText( {
		subject: SHOT, source: {}, exif: {}, details: { lat: '51°N', lon: '3°W' }
	} );
	hasnt( odd, '{{Coord', 'an unparseable coordinate emits no template' );
	has( odd, '|latitude=51°N', 'but the contributor\'s value is still recorded' );

	// The real codec must be able to read back what we wrote — this is the check
	// that proves the file-page editor and the backfill will both find it.
	const wt = require( '../../ImageWizard/image-wizard-wikitext.js' );
	eq( wt.readCoordinates( fromExif ), { lat: 51.285744, lon: -3.009842 },
		'and the wikitext codec reads the emitted template straight back' );
}

/* --------------------------------------------------------- auto-categories */
battery( 'auto-categories' );
eq( autoCategories( mixed ), [ 'Category:Drayton Manor' ], 'a known park still wins outright' );
eq( autoCategories( { types: [ 'coaster', 'ride' ], rides: [ { page: 'Speed Buzz' } ] } ),
	[ 'Category:Speed Buzz' ], 'a park-less identified attraction files under itself' );
// The one branch that can now yield more than one: nothing named, several kinds.
eq( autoCategories( { types: [ 'coaster', 'ride' ], rideUnknown: true } ),
	[ 'Category:Pictures of unidentified coasters', 'Category:Pictures of unidentified rides' ],
	'unidentified + two kinds lands in both buckets' );
eq( autoCategories( { types: [ 'coaster', 'ride' ], rideUnknown: true, country: 'England' } ),
	[ 'Category:Pictures of unidentified coasters in England',
	  'Category:Pictures of unidentified rides in England' ],
	'the country suffix applies to each' );
eq( autoCategories( { type: 'coaster', rideUnknown: true } ),
	[ 'Category:Pictures of unidentified coasters' ], 'one kind is unchanged' );
eq( autoCategories( { types: [ 'other' ] } ), [], 'a kind with no bucket yields none' );

// Once the Details stage has SHOWN the auto categories as chips
// (marked by categoriesAuto), the list it hands over is the whole answer —
// including a category the user deleted. Recomputing the buckets here would put
// it straight back and make the chip's delete button a lie.
{
	const shown = buildFilePageText( {
		subject: {
			types: [ 'coaster' ], park: DRAYTON, rides: [ { page: 'Shockwave' } ],
			// The park's category was materialised, then removed.
			categories: [ 'Night photography' ], categoriesAuto: [ 'Drayton Manor' ]
		},
		details: {}, source: {}, exif: {}
	} );
	hasnt( shown, '[[Category:Drayton Manor]]', 'a removed auto category stays removed' );
	has( shown, '[[Category:Night photography]]', 'and the manual one is still written' );

	// A photo that never reached Details — an in-place drop, a bypassed
	// unsure-source photo — has no categoriesAuto, so the buckets are computed
	// as they always were.
	const unseen = buildFilePageText( {
		subject: { types: [ 'coaster' ], park: DRAYTON, rides: [ { page: 'Shockwave' } ] },
		details: {}, source: {}, exif: {}
	} );
	has( unseen, '[[Category:Drayton Manor]]', 'a photo whose categories were never shown still gets its bucket' );
}

const bothBuckets = buildFilePageText( {
	subject: { types: [ 'coaster', 'ride' ], rideUnknown: true }, details: {}, source: {}, exif: {},
} );
has( bothBuckets, '[[Category:Pictures of unidentified coasters]]', 'both emitted…' );
has( bothBuckets, '[[Category:Pictures of unidentified rides]]', '…as wikitext links' );

// A manual category must still not duplicate an auto bucket — the dedupe now
// tests membership of a list rather than equality with one string.
const dupe = buildFilePageText( {
	subject: {
		types: [ 'coaster', 'ride' ], rideUnknown: true,
		categories: [ 'Pictures of unidentified rides', 'Drayton Manor 2013' ],
	},
	details: {}, source: {}, exif: {},
} );
eq( ( dupe.match( /\[\[Category:Pictures of unidentified rides\]\]/g ) || [] ).length, 1,
	'a manual category matching an auto bucket is not emitted twice' );
has( dupe, '[[Category:Drayton Manor 2013]]', 'a genuinely manual one still lands' );

/* ---------------------------------------------------------------- titles */
battery( 'title args' );
eq( titleArgsFor( { subject: mixed, details: { date: '2013-07-14' }, exif: {} } ),
	{ name: 'Shockwave & Buffalo Coaster', park: 'Drayton Manor', year: '2013' },
	'both attractions in the title, as before for several rides' );
eq( titleArgsFor( { subject: { types: [ 'coaster' ], park: DRAYTON, rideUnknown: true }, details: {}, exif: {} } ),
	{ name: 'Unidentified Coaster', park: 'Drayton Manor', year: '' },
	'one kind, nothing named → "Unidentified <noun>"' );
eq( titleArgsFor( { subject: { types: [ 'coaster', 'ride' ], park: DRAYTON, rideUnknown: true }, details: {}, exif: {} } ),
	{ name: 'Drayton Manor', park: null, year: '' },
	'several kinds, nothing named → titles by park (no "Unidentified Coaster & Ride")' );
eq( titleArgsFor( { subject: { type: 'park', park: DRAYTON }, details: {}, exif: {} } ),
	{ name: 'Drayton Manor', park: null, year: '' },
	'a park photo is unchanged' );

battery( 'a ride disambiguated by its park must not name the park twice' );
{
	const WETNWILD = { page: 'Wet\'n\'Wild Gold Coast', name: 'Wet\'n\'Wild Gold Coast' };
	// A hand-added ride, and every ride the file-page editor rebuilds from the
	// `attraction=` param, carries the PAGE title — disambiguator and all.
	// titleStem appends the park itself, so leaving it on gave "Sky Coaster
	// (Wet'n'Wild Gold Coast) (Wet'n'Wild Gold Coast) 2026".
	eq( titleArgsFor( {
		subject: {
			types: [ 'coaster' ], park: WETNWILD,
			rides: [ { page: 'Sky Coaster (Wet\'n\'Wild Gold Coast)', name: 'Sky Coaster (Wet\'n\'Wild Gold Coast)' } ]
		}, details: { date: '2026-02-03' }, exif: {}
	} ), { name: 'Sky Coaster', park: 'Wet\'n\'Wild Gold Coast', year: '2026' },
		'the park disambiguator comes off; titleStem puts it back exactly once' );

	// A disambiguator that is NOT the park is part of how the ride is told
	// apart, and has to survive.
	eq( titleArgsFor( {
		subject: {
			types: [ 'coaster' ], park: DRAYTON,
			rides: [ { page: 'Wild Mouse (1958)', name: 'Wild Mouse (1958)' } ]
		}, details: {}, exif: {}
	} ).name, 'Wild Mouse (1958)', 'a year disambiguator stays' );

	// A roster pick already carries the plain display Name — unchanged.
	eq( titleArgsFor( {
		subject: {
			types: [ 'coaster' ], park: WETNWILD,
			rides: [ { page: 'Sky Coaster (Wet\'n\'Wild Gold Coast)', name: 'Sky Coaster' } ]
		}, details: {}, exif: {}
	} ).name, 'Sky Coaster', 'a roster pick is untouched' );

	// The park's own page may be disambiguated where its display name is not.
	eq( titleArgsFor( {
		subject: {
			types: [ 'coaster' ], park: { page: 'Peppa Pig Theme Park (USA-Texas)', name: 'Peppa Pig Theme Park' },
			rides: [ { page: 'Grampy Rabbit\'s Sailing Club (Peppa Pig Theme Park (USA-Texas))',
				name: 'Grampy Rabbit\'s Sailing Club (Peppa Pig Theme Park)' } ]
		}, details: {}, exif: {}
	} ).name, 'Grampy Rabbit\'s Sailing Club', 'matched against the display name too' );

	// Nothing to strip, and nothing to crash on.
	eq( titleArgsFor( {
		subject: { types: [ 'coaster' ], parkNone: true, rides: [ { page: 'Twist', name: 'Twist' } ] },
		details: {}, exif: {}
	} ).name, 'Twist', 'a park-less ride is left alone' );
}

/* ------------------------------------------------------------- change tags */
// Every tag the wizard can ever ask for, as if all of them exist at Special:Tags.
const ALL_TAGS = [ 'imagewizard', 'imagewizard-file', 'imagewizard-url', 'imagewizard-inplace' ]
	.concat( Object.keys( SOURCE_TAGS ).map( ( k ) => SOURCE_TAGS[ k ] ) );

battery( 'change tags: the wiki has to define them first' );
setAllowedTags( null );
eq( uploadTags( { kind: 'file', source: { sourceId: 'own' } } ), [],
	'an unread tag list sends NO tags (one undefined name would fail the upload)' );
setAllowedTags( [] );
eq( uploadTags( { kind: 'file', source: { sourceId: 'own' } } ), [],
	'nothing defined on the wiki sends no tags' );
setAllowedTags( [ 'imagewizard' ] );
eq( uploadTags( { kind: 'url', source: { sourceId: 'flickr' } } ), [ 'imagewizard' ],
	'a partly-created set is intersected, not sent whole' );

battery( 'change tags: transport + provenance' );
setAllowedTags( ALL_TAGS );
eq( uploadTags( { kind: 'file', source: { sourceId: 'own' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-own' ], 'a local pick I took myself' );
eq( uploadTags( { kind: 'url', source: { sourceId: 'flickr' } } ),
	[ 'imagewizard', 'imagewizard-url', 'imagewizard-flickr' ], 'a URL transfer from Flickr' );
// The whole point of the two facets being independent: same source, both transports.
eq( uploadTags( { kind: 'file', source: { sourceId: 'flickr' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-flickr' ],
	'a local file the user says came off Flickr is tagged Flickr too' );
eq( uploadTags( { kind: 'file', source: { sourceId: 'pa-community' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-pa' ],
	'pa-community maps to imagewizard-pa (the tag is NOT derivable from the id)' );
eq( uploadTags( { kind: 'url', source: { sourceId: 'unknown' } } ),
	[ 'imagewizard', 'imagewizard-url', 'imagewizard-unknown' ], 'unknown origin' );
eq( uploadTags( { kind: 'file', source: { sourceId: 'commons' }, original: { state: 'used' } } ),
	[ 'imagewizard', 'imagewizard-url', 'imagewizard-commons' ],
	'a picked file swapped for its full-size original is a URL transfer' );
eq( uploadTags( { kind: 'file', source: { sourceId: 'commons' }, original: { state: 'kept' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-commons' ],
	'and one where the uploader kept their copy is still a file' );
eq( uploadTags( { kind: 'url', source: { sourceId: null } } ),
	[ 'imagewizard', 'imagewizard-url' ], 'an unmapped source still gets the transport tag' );
eq( uploadTags( { kind: 'url' } ), [ 'imagewizard', 'imagewizard-url' ], 'no source object at all' );
eq( uploadTags( { source: { sourceId: 'own' } } ), [ 'imagewizard', 'imagewizard-own' ],
	'no transport marker still gets the provenance tag' );

battery( 'change tags: in-place is a third, independent facet' );
eq( uploadTags( { kind: 'file', inplace: true, source: { sourceId: 'own' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-own', 'imagewizard-inplace' ],
	'the ordinary in-place case — dropped on an article, own photo' );
eq( uploadTags( { kind: 'url', inplace: true, source: { sourceId: 'flickr' } } ),
	[ 'imagewizard', 'imagewizard-url', 'imagewizard-flickr', 'imagewizard-inplace' ],
	'in-place does not imply a transport or a source' );
eq( uploadTags( { kind: 'file', source: { sourceId: 'own' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-own' ],
	'the full wizard is the ABSENCE of the tag, not a tag of its own' );
setAllowedTags( ALL_TAGS.filter( ( t ) => t !== 'imagewizard-inplace' ) );
eq( uploadTags( { kind: 'file', inplace: true, source: { sourceId: 'own' } } ),
	[ 'imagewizard', 'imagewizard-file', 'imagewizard-own' ],
	'an uncreated imagewizard-inplace drops out without taking the others with it' );
setAllowedTags( ALL_TAGS );

battery( 'change tags: sourceId is set everywhere a source is resolved' );
eq( buildSource( { branch: 'mine', licenceId: 'cc-by-sa-4.0' }, 'Alex' ).sourceId, 'own', 'I took this myself' );
eq( buildSource( { branch: 'unsure' } ).sourceId, 'unknown', 'I don’t know where this is from' );
eq( buildSource( { branch: 'found', foundMode: 'unsure-lic', url: 'http://x/' } ).sourceId, 'unknown',
	'found, licence unsure → tagged as unknown origin' );
eq( buildSource( { branch: 'found', sourceId: 'geograph', author: 'A', url: 'http://x/' } ).sourceId,
	'geograph', 'a known found source keeps its own id' );
eq( buildSource( { branch: 'found', sourceId: 'other', author: 'A', url: 'http://x/', foundLicence: '{{X}}' } ).sourceId,
	'other', 'the custom-licence branch too' );

battery( 'own work credits the uploader with a link to their user page' );
( function () {
	const mine = function ( sel ) { return buildSource( Object.assign( { branch: 'mine', licenceId: 'cc-by-sa-4.0' }, sel ), 'Alex' ); };
	eq( mine( {} ).author, '[[User:Alex|Alex]]',
		'no credit typed: the account, piped so cleanName reads back "Alex" and not "User:Alex"' );
	eq( mine( { credit: 'Robin Example' } ).author, '[[User:Alex|Robin Example]]',
		'a publishing name shows, the account still carries the link' );
	eq( mine( { credit: '   ' } ).author, '[[User:Alex|Alex]]', 'whitespace is not a credit' );
	eq( mine( { credit: 'Alex | photos' } ).author, '[[User:Alex|Alex  photos]]',
		'a typed pipe would split the label, so the metacharacters go' );
	eq( buildSource( { branch: 'mine', licenceId: 'cc-by-sa-4.0', credit: 'Someone' }, '' ).author, 'Someone',
		'no account (never an upload) degrades to plain text rather than an empty link' );
	eq( mine( { credit: 'Robin' } ).sel.credit, 'Robin',
		'the credit rides on the built source, so Back into the stage restores it' );
	const text = buildFilePageText( {
		subject: { types: [ 'coaster' ], park: DRAYTON }, details: {}, exif: {},
		source: mine( { credit: 'Robin Example' } )
	} );
	has( text, '|author=[[User:Alex|Robin Example]]',
		'escapeParamValue leaves a wikilink alone — the pipe inside it is syntax, not a param break' );
}() );

battery( 'Geograph Deutschland is its own source, not a variant of Geograph' );
( function () {
	const de = buildSource( { branch: 'found', sourceId: 'geograph-de', author: 'H Lipp', url: 'https://geo-en.hlipp.de/photo/272349' } );
	eq( de.sourceId, 'geograph-de', 'its own catalogue key' );
	eq( de.source, 'Geograph Deutschland', 'the Source field says which Geograph' );
	eq( de.license, 'cc-by-sa-2.0', 'CC BY-SA 2.0, same as the British project' );
	// licenceFixed: the {{Geograph Deutschland}} card already states the licence,
	// so no second {{CC-BY-SA}} card goes out beside it.
	eq( de.cards, [ '{{Geograph Deutschland|https://geo-en.hlipp.de/photo/272349}}' ],
		'one card, carrying the link' );
	eq( isSelectionComplete( { branch: 'found', sourceId: 'geograph-de', url: 'https://geo-en.hlipp.de/photo/272349' } ), false,
		'a CC BY-SA photo cannot publish without its credit' );
	eq( isSelectionComplete( { branch: 'found', sourceId: 'geograph-de', author: 'H Lipp' } ), false,
		'nor without a link to the original' );
	eq( SOURCE_TAGS[ 'geograph-de' ], 'imagewizard-geograph-de', 'a tag of its own to triage by' );
}() );

battery( 'Flickr and Commons by hand: the licence is read from the link, never assumed' );
( function () {
	// File:Superman (Casey's Rides) 2018 01.jpg went up as CC BY-SA 4.0 on
	// 2026-10-27; Flickr says CC BY-NC-SA 2.0. Nothing may be published until
	// the link has been read.
	const FL = 'https://www.flickr.com/photos/sniegowski/50814179212/';
	const fetched = {
		url: FL, license: 'cc-by-nc-sa-2.0', author: 'Don Sniegowski', sourceUrl: FL,
		cards: [ '{{Flickr|' + FL + '}}', '{{CC-BY-NC-SA|type=2.0}}' ]
	};
	const sel = { branch: 'found', sourceId: 'flickr', author: 'Don Sniegowski', url: FL };
	eq( buildSource( sel ), null, 'no lookup yet: no source, so nothing to publish' );
	eq( isSelectionComplete( sel ), false, 'and the stage cannot continue' );
	eq( needsLookup( sel ), true, 'a link that still has to be read' );
	eq( needsLookup( Object.assign( {}, sel, { url: 'flickr photo' } ) ), false, 'not a link, so nothing to send' );

	const built = buildSource( Object.assign( {}, sel, { fetched } ) );
	eq( built.license, 'cc-by-nc-sa-2.0', 'the licence Flickr gave' );
	eq( built.cards, fetched.cards, 'with the cards a pasted link would have written' );
	eq( built.sourceId, 'flickr', 'still tagged as Flickr' );
	eq( isSelectionComplete( Object.assign( {}, sel, { fetched } ) ), true, 'complete once read' );
	eq( built.sel.fetched, fetched, 'the answer rides on the source, so Back keeps it' );

	const moved = Object.assign( {}, sel, { fetched, url: 'https://www.flickr.com/photos/someone/1/' } );
	eq( buildSource( moved ), null, 'an answer for another link is stale' );
	eq( needsLookup( moved ), true, 'so the new link is read' );
	eq( buildSource( Object.assign( {}, sel, { author: '', fetched } ) ).author, 'Don Sniegowski',
		'a blank credit falls back to the one the source gives' );

	const commons = { branch: 'found', sourceId: 'commons', author: 'A', url: 'https://commons.wikimedia.org/wiki/File:X.jpg' };
	eq( buildSource( commons ), null, 'Commons takes the same lookup' );
}() );

battery( 'YouTube: a still is never CC BY until its video has been read' );
( function () {
	const YT = 'https://youtu.be/5FD5DlFpvhM?si=abc';
	const WATCH = 'https://www.youtube.com/watch?v=5FD5DlFpvhM';
	const sel = { branch: 'found', sourceId: 'youtube', author: 'Canobie Coaster', url: YT };
	eq( buildSource( sel ), null, 'no answer yet: nothing to publish' );
	eq( isSelectionComplete( sel ), false, 'and the stage cannot continue' );
	eq( needsLookup( sel ), true, 'the link has to be read' );

	const fetched = { url: YT, license: 'cc-by-3.0', author: 'Canobie Coaster', sourceUrl: WATCH,
		cards: [ '{{YouTube image creative commons|https://www.youtube.com/watch?v{{=}}5FD5DlFpvhM}}' ] };
	const built = buildSource( Object.assign( {}, sel, { fetched } ) );
	eq( [ built.source, built.license, built.sourceId, built.url, built.cards ],
		[ 'YouTube (CC BY)', 'cc-by-3.0', 'youtube', WATCH, fetched.cards ],
		'a Creative Commons video publishes as it always has' );
	eq( buildFetchedSource( { source: 'YouTube (CC BY)' } ).sourceId, 'youtube', 'the label the service sends is recognised' );
}() );

battery( 'Pexels and PA-Community say which licence, exactly' );
( function () {
	const px = buildSource( { branch: 'found', sourceId: 'pexels', url: 'https://www.pexels.com/photo/1/' } );
	eq( px.license, 'pexels', 'Pexels has its own licence, not CC0' );
	eq( px.cards, [ '{{Pexels|https://www.pexels.com/photo/1/}}' ], 'and {{Pexels}} states it, so no second card' );
	const pa = buildSource( { branch: 'found', sourceId: 'pa-community', url: 'https://www.pa-community.com/x' } );
	eq( pa.license, 'cc-by-nc-nd-3.0', 'PA-Community is versioned, as {{PA-Community}} states' );
	eq( slugLabel( 'pexels' ), 'Pexels License', 'with a readable name' );
}() );

battery( 'licence labels for any slug' );
eq( slugLabel( 'cc-by-nc-sa-2.0' ), 'CC BY-NC-SA 2.0', 'a Flickr NC licence the presets don’t offer' );
eq( slugLabel( 'cc-by-sa-3.0-de' ), 'CC BY-SA 3.0 DE', 'a ported licence' );
eq( slugLabel( 'cc-by-sa-4.0' ), 'CC BY-SA 4.0', 'a preset uses its own label' );
eq( slugLabel( 'cc0' ), 'CC0 (public domain)', 'CC0 too' );
eq( slugLabel( 'pd-us' ), 'Public domain', 'public domain' );

battery( 'change tags: a fetched photo maps its backend LABEL back to an id' );
eq( buildFetchedSource( { source: 'Flickr' } ).sourceId, 'flickr', 'Flickr' );
eq( buildFetchedSource( { source: 'Wikimedia Commons' } ).sourceId, 'commons', 'the full Commons label' );
eq( buildFetchedSource( { source: 'Commons' } ).sourceId, 'commons', 'the short form' );
eq( buildFetchedSource( { source: 'geograph' } ).sourceId, 'geograph', 'case-insensitive' );
eq( buildFetchedSource( { source: ' Geograph ' } ).sourceId, 'geograph', 'whitespace-tolerant' );
eq( buildFetchedSource( { source: 'Geograph Deutschland' } ).sourceId, 'geograph-de', 'Geograph Deutschland is not read as Geograph' );
eq( buildFetchedSource( { source: 'YouTube' } ).sourceId, 'youtube', 'the label’s " (CC BY)" suffix is not required' );
eq( buildFetchedSource( { source: 'YouTube image creative commons' } ).sourceId, 'youtube', 'the card name maps too' );
eq( buildFetchedSource( {} ).sourceId, 'unknown', 'a missing label is the unknown sentinel' );
eq( buildFetchedSource( { source: 'Some New Site' } ).sourceId, null,
	'an unrecognised label is null, not a wrong guess' );
// The label the file page shows must be untouched by any of this.
eq( buildFetchedSource( { source: 'Some New Site' } ).source, 'Some New Site',
	'the human label passes through verbatim' );

/* ============================================================================
 * Publish — the warning paths
 *
 * These run against the real publishOnce/publishItem with a stubbed mw.Api, and
 * exist because of a bug that made every one of them unreachable: `ignorewarnings`
 * is a MediaWiki BOOLEAN param, so sending `0` turned warnings OFF, every upload
 * came back Success on the first try, and a title collision quietly uploaded a new
 * VERSION over somebody else's file instead of reallocating. Anything here that
 * asserts a second post is guarding that.
 * ==========================================================================*/

const PHOTO = { id: 'p1', kind: 'file', filekey: 'stash-key-1',
	subject: single, details: {}, source: {}, exif: {} };

// Any api.* call these tests didn't arrange for — a stub gap, checked at the end.
const unexpected = [];
function unstubbed( what, params ) {
	unexpected.push( what + ' ' + JSON.stringify( params ) );
	return Promise.reject( new Error( 'unstubbed ' + what ) );
}
// The two reads publishItem can make: the stem scan (allpages) and the
// did-it-land-anyway check (imageinfo). Neither is the subject here.
function reads( allpages ) {
	return function ( p ) {
		if ( p.list === 'allpages' ) {
			return Promise.resolve( { query: { allpages: allpages.map( ( t ) => ( { title: 'File:' + t } ) ) } } );
		}
		if ( p.prop === 'imageinfo' ) { return Promise.resolve( { query: { pages: [ { missing: true } ] } } ); }
		return unstubbed( 'get', p );
	};
}
/* Answer each publish POST from a list of upload results, in order — but model
 * the server rule that caused the bug, so these tests fail on behaviour and not
 * merely on a param value:
 *   • mw.Api drops a false/undefined param before it reaches the wire;
 *   • MediaWiki reads every param that DID reach it as true, value irrelevant.
 * So a request the wiki sees as ignorewarnings=true gets a warning-free Success,
 * exactly as the real API would — which is why `ignorewarnings: 0` turned the
 * whole warning apparatus into dead code.
 */
let posts = [];
function ignoringWarnings( p ) {
	const v = p.ignorewarnings;
	return Object.prototype.hasOwnProperty.call( p, 'ignorewarnings' ) && v !== false && v !== undefined;
}
function publishReplies( replies ) {
	posts = [];
	apiStub.postWithEditToken = function ( p ) {
		posts.push( p );
		if ( ignoringWarnings( p ) ) { return Promise.resolve( { upload: SUCCESS } ); }
		const r = replies[ Math.min( posts.length - 1, replies.length - 1 ) ];
		return Promise.resolve( { upload: typeof r === 'function' ? r( p ) : r } );
	};
}
// Guarded so a missing post is one reported failure, not a crash that hides the
// rest of the battery (the bug this file guards against makes posts[1] absent).
function post( n ) { return posts[ n ] || {}; }
const SUCCESS = { result: 'Success' };
function warned( warnings ) { return { result: 'Warning', warnings: warnings }; }
function item( filename ) { return { photo: PHOTO, filename: filename, stem: 'Shockwave', ext: 'jpg' }; }

( async function () {
	// Tags are their own battery above; keep them out of the params under test.
	setAllowedTags( [] );
	apiStub.get = reads( [] );

	battery( 'ignorewarnings: 0 would mean TRUE, so off must be `false`' );
	publishReplies( [ SUCCESS ] );
	await publishOnce( PHOTO, 'Shockwave 01.jpg', false );
	eq( post( 0 ).ignorewarnings, false,
		'off is sent as false (mw.Api drops it) — a 0 would be a present param, i.e. ON' );
	await publishOnce( PHOTO, 'Shockwave 01.jpg', true );
	eq( post( 1 ).ignorewarnings, 1, 'on is sent as a present value' );

	let stashed = null;
	apiStub.upload = function ( blob, p ) { stashed = p; return Promise.resolve( { upload: { filekey: 'k1' } } ); };
	const st = await stashFile( { size: 10 }, 'jpg' );
	eq( stashed.ignorewarnings, false,
		'the stash asks for warnings too — its duplicate check is the reason the stash exists' );
	eq( stashed.stash, 1, 'and it is still a stash' );
	eq( st.filekey, 'k1', 'filekey read back' );

	battery( 'publish: a title collision reallocates, never overwrites' );
	apiStub.get = reads( [ 'Shockwave 01.jpg', 'Shockwave 02.jpg' ] );
	publishReplies( [ warned( { exists: 'Shockwave 01.jpg' } ), SUCCESS ] );
	let row = await publishItem( item( 'Shockwave 01.jpg' ), {}, {} );
	eq( row.status, 'published', 'the photo still publishes' );
	eq( row.title, 'Shockwave 03.jpg', 'past both numbers the stem scan found taken' );
	eq( row.renamedFrom, 'Shockwave 01.jpg', 'Finish is told the number was bumped' );
	eq( posts.length, 2, 'a SECOND post under a new title — not a new version of the existing file' );
	eq( post( 1 ).filename, 'Shockwave 03.jpg', 'the retry carries the reallocated title' );
	eq( post( 1 ).ignorewarnings, false, 'and it is still not ignoring warnings' );

	// exists-normalized is a real collision only when the twin shares our extension.
	publishReplies( [ warned( { 'exists-normalized': 'Shockwave 01.JPG' } ), SUCCESS ] );
	row = await publishItem( item( 'Shockwave 01.jpg' ), {}, {} );
	eq( row.title, 'Shockwave 03.jpg', 'a same-extension normalized twin reallocates too' );

	battery( 'publish: warnings that are safe to proceed through' );
	publishReplies( [ warned( { 'exists-normalized': 'Shockwave 01.jpeg' } ), SUCCESS ] );
	row = await publishItem( item( 'Shockwave 01.jpg' ), {}, {} );
	eq( row.status, 'published', 'a .jpeg twin is a different destination' );
	eq( row.title, 'Shockwave 01.jpg', 'so the title is kept' );
	eq( row.renamedFrom, undefined, 'and nothing is reported as renamed' );
	eq( post( 1 ).ignorewarnings, 1, 'the retry is the deliberate ignore-warnings one' );

	publishReplies( [ warned( { 'was-deleted': 1 } ), SUCCESS ] );
	row = await publishItem( item( 'Shockwave 01.jpg' ), {}, {} );
	eq( row.status, 'published', 'recreating a deleted title is the intent' );
	eq( row.title, 'Shockwave 01.jpg', 'under the same title' );
	eq( post( 1 ).ignorewarnings, 1, 'ignored deliberately, on the second pass only' );

	battery( 'publish: warnings the user has to act on' );
	publishReplies( [ warned( { duplicate: [ 'Some Other Photo.jpg' ] } ) ] );
	row = await publishItem( item( 'Shockwave 01.jpg' ), {}, {} );
	eq( row.status, 'error', 'a byte-identical file is not re-uploaded' );
	eq( row.error, 'A byte-identical file is already on the wiki.', 'with a message that says why' );
	eq( posts.length, 1, 'and no second attempt is made' );

	// '' is a legal duplicate-archive value (a revision-deleted match) — presence,
	// not truthiness, is what decides.
	publishReplies( [ warned( { 'duplicate-archive': '' } ) ] );
	row = await publishItem( item( 'Shockwave 01.jpg' ), {}, {} );
	eq( row.error, 'This file matches one that was deleted, so it won’t be uploaded again.',
		'an empty duplicate-archive value still blocks' );

	battery( 'suggestTitle keeps quiet when there is nothing to name' );
	{
		// An untagged file page: the subject names neither a ride nor a park, so
		// titleStem would fall back to "Unidentified photo". Offering THAT as a
		// rename for a file already called "Sky Coaster, Wet'n'Wild (2026)" is
		// worse than offering nothing — so it resolves null without even asking
		// the module for a stem, which is why this needs no network stub.
		eq( await suggestTitle( { subject: {}, details: {} }, 'Sky Coaster, Wet\'n\'Wild (2026)' ),
			null, 'an unidentified subject suggests no rename' );
		eq( await suggestTitle( { subject: { types: [ 'coaster' ], rideUnknown: true }, details: {} }, 'Whatever' ),
			null, 'nor does a kind with no park and no ride' );
	}

	battery( 'publish: a spam-listed link in the credit is dropped, and the photo publishes' );
	{
		// mw.Api rejects jQuery-style, with ( code, result ) — a thenable models it.
		const refusal = ( matches ) => ( { then: ( ok, no ) => no( 'spamblacklist', { error: {
			code: 'spamblacklist', info: 'The text you wanted to save was blocked by the spam filter.',
			spamblacklist: matches === undefined ? undefined : { matches: matches } } } ) } );
		const listed = ( text ) => /linktr\.ee\/P/i.test( text );
		function spamPosts( matches ) {
			posts = [];
			apiStub.postWithEditToken = function ( p ) {
				posts.push( p );
				return listed( p.text ) ? refusal( matches ) : Promise.resolve( { upload: SUCCESS } );
			};
		}
		const credited = ( author, description, url ) => ( { photo: Object.assign( {}, PHOTO, {
			source: { kind: 'fetched', source: 'Wikimedia Commons', author: author, license: 'cc-by-sa-4.0', url: url || '' },
			details: { description: description } } ), filename: 'Shockwave 01.jpg', stem: 'Shockwave', ext: 'jpg' } );

		apiStub.get = reads( [] );
		spamPosts( [ 'linktr.ee/P' ] );
		const it = credited( 'Peter Example (https://linktr.ee/PeterEx)', 'From the queue line' );
		row = await publishItem( it, {}, {} );
		eq( row.status, 'published', 'the photo publishes' );
		eq( row.droppedLinks, 'linktr.ee', 'Finish is told which site was left out' );
		eq( posts.length, 2, 'one refused post, one without the link' );
		has( post( 1 ).text, '|author=Peter Example\n', 'the name stays and the empty brackets go' );
		hasnt( post( 1 ).text, 'linktr', 'no trace of the link' );
		has( post( 1 ).text, '|description=From the queue line', 'an untouched description is kept' );
		eq( PHOTO.source, {}, 'the queue photo itself is not changed, so a Retry starts clean' );

		spamPosts( [ 'linktr.ee/P' ] );
		row = await publishItem( credited( 'Peter, https://linktr.ee/Peter', '[https://linktr.ee/Peter my links] and more' ), {}, {} );
		has( post( 1 ).text, '|author=Peter\n', 'a trailing comma goes with the link' );
		has( post( 1 ).text, '|description=my links and more', 'a bracketed link keeps its label' );

		// A real Flickr display name (Realname), which FlickrFetcher sends as Author.
		spamPosts( [ 'linktr.ee/P' ] );
		row = await publishItem( credited( '( PercyGermany ᵀᴴᴱ ᴼᴿᴵᴳᴵᴺᴬᴸ ) - https://linktr.ee/PercyGermany', '' ), {}, {} );
		eq( row.status, 'published', 'a Flickr name carrying a linktr.ee publishes' );
		has( post( 1 ).text, '|author=( PercyGermany ᵀᴴᴱ ᴼᴿᴵᴳᴵᴺᴬᴸ )\n', 'with the dash before the link gone too' );

		// The refusal arrived without matches: the filter is asked about the links.
		spamPosts( undefined );
		let asked = null;
		apiStub.get = function ( p ) {
			if ( p.action === 'spamblacklist' ) {
				asked = p.url;
				return Promise.resolve( { spamblacklist: { result: 'blacklisted', matches: [ 'linktr.ee/P' ] } } );
			}
			return reads( [] )( p );
		};
		row = await publishItem( credited( 'https://linktr.ee/Peter', '' ), {}, {} );
		eq( row.status, 'published', 'matches looked up when the refusal had none' );
		has( asked || '', 'https://linktr.ee/Peter', 'by asking the filter about the page’s links' );
		hasnt( post( 1 ).text, '|author=', 'a credit that was only the link is left out' );

		// The listed link is the source itself: nothing to drop, so say so.
		apiStub.get = reads( [] );
		spamPosts( [ 'linktr.ee/P' ] );
		row = await publishItem( credited( 'Peter', '', 'https://linktr.ee/PeterEx' ), {}, {} );
		eq( row.status, 'error', 'a listed source link cannot be dropped' );
		has( row.error, 'its source link points to linktr.ee', 'and the message names the site' );
		hasnt( row.error, '[[', 'no raw MediaWiki text reaches the reader' );
		eq( posts.length, 1, 'with no pointless second post' );
	}

	battery( 'publish: no stub gaps' );
	eq( unexpected, [], 'every API call the publish path made was one the test arranged' );

	/* ------------------------------------------- the lost-Cargo-row repair */
	// Cargo 3.9.3 writes from PageSaveComplete, inline in the publish request, so
	// a row that hasn't appeared by the end of the poll is lost rather than late
	// — a lock collision ate it. awaitCargoRows re-fires the hook with a null
	// edit, which is what a human does by hand with a trailing blank line.
	// awaitCargoRows waits CARGO_POLL_TRIES × CARGO_POLL_MS before it gives up and
	// repairs — nine real seconds, which is right in the browser (the user is long
	// gone by then) and absurd in a test. Collapse the waiting only; the polling
	// itself, and the number of passes, stay exactly as they ship.
	async function withoutPollDelay( fn ) {
		const realSetTimeout = global.setTimeout;
		global.setTimeout = function ( cb ) { return realSetTimeout( cb, 0 ); };
		try { return await fn(); } finally { global.setTimeout = realSetTimeout; }
	}

	battery( 'a publish whose Cargo row went missing is repaired, not abandoned' );
	{
		const A = 'File:Shockwave 01.jpg';   // stored on the first look
		const B = 'File:Shockwave 02.jpg';   // never stored until it is nudged
		let nudged = false;
		const edits = [];

		apiStub.get = function ( params ) {
			// Each read asks only about the titles it still hasn't confirmed.
			const asked = String( params.text );
			const stored = [];
			if ( asked.indexOf( A ) !== -1 ) { stored.push( A ); }
			if ( nudged && asked.indexOf( B ) !== -1 ) { stored.push( B ); }
			return Promise.resolve( moduleResponse( { stored: stored } ) );
		};
		apiStub.postWithEditToken = function ( params ) {
			edits.push( params );
			nudged = true;
			return Promise.resolve( { edit: { result: 'Success', nochange: '' } } );
		};

		const confirmed = await withoutPollDelay( function () { return awaitCargoRows( [ A, B ] ); } );

		eq( edits.length, 1, 'only the page that was actually missing is touched' );
		eq( edits[ 0 ].title, B, 'and it is the missing one' );
		eq( edits[ 0 ].appendtext, '\n', 'a trailing newline — rtrimmed away, so no revision is created' );
		eq( edits[ 0 ].nocreate, true, 'never conjures a page that publishing failed to make' );
		eq( confirmed.has( A ), true, 'the row that landed normally is confirmed' );
		eq( confirmed.has( B ), true, 'and the repaired one is confirmed too, so its galleries get purged' );
	}

	battery( 'the repair never becomes the thing that breaks a finish' );
	{
		apiStub.get = function () { return Promise.resolve( moduleResponse( { stored: [] } ) ); };
		apiStub.postWithEditToken = function () { return Promise.reject( 'protectedpage' ); };
		const confirmed = await withoutPollDelay( function () { return awaitCargoRows( [ 'File:Locked.jpg' ] ); } );
		eq( confirmed.size, 0, 'an unrepairable page is left unconfirmed rather than throwing' );
	}

	// action=cargoquery is refused to anyone without runcargoqueries, which was
	// most uploaders: the read failed, nothing was confirmed, nothing purged.
	battery( 'the row check reads through Module:ImageSubjects, in chunks' );
	{
		const titles = [];
		for ( let i = 1; i <= 60; i++ ) { titles.push( "File:Ride's photo " + i + '.jpg' ); }
		const reads = [];
		apiStub.get = function ( params ) {
			reads.push( params );
			const list = ( String( params.text ).match( /\|titles=([^|}]*)/ ) || [] )[ 1 ] || '';
			return Promise.resolve( moduleResponse( { stored: list.split( '#' ) } ) );
		};
		apiStub.postWithEditToken = function () { throw new Error( 'nothing should need repairing' ); };
		const confirmed = await withoutPollDelay( function () { return awaitCargoRows( titles ); } );

		eq( reads.map( function ( p ) { return p.action; } ), [ 'parse', 'parse' ], 'two parse reads, no cargoquery' );
		has( reads[ 0 ].text, '{{#invoke:ImageSubjects|api|fn=storedImages|titles=', 'the module\'s storedImages read' );
		const sent = reads.map( function ( p ) { return p.text.match( /\|titles=([^|}]*)/ )[ 1 ].split( '#' ).length; } );
		eq( sent, [ 50, 10 ], 'fifty titles a read' );
		has( reads[ 0 ].text, "File:Ride's photo 1.jpg#File:Ride's photo 2.jpg", 'titles go unescaped; the module quotes them' );
		eq( confirmed.size, 60, 'every title the module reports is confirmed' );
	}

	battery( 'a failed read confirms nothing and repairs nothing' );
	{
		let edits = 0;
		apiStub.get = function () { return Promise.reject( 'http' ); };
		apiStub.postWithEditToken = function () { edits++; return Promise.resolve( {} ); };
		const confirmed = await withoutPollDelay( function () { return awaitCargoRows( [ 'File:Unknown.jpg' ] ); } );
		eq( confirmed.size, 0, 'nothing confirmed, so no article is purged' );
		eq( edits, 0, 'and a page is never re-saved because a read broke' );
	}

	battery( 'publishes are serialised' );
	eq( PUBLISH_CONCURRENCY, 1,
		'parallel publishes deadlock Cargo\'s MAX(_ID)+1 row lock and lose rows outright' );

	/* ------------------------------------------- the published extension --- */
	// A fetched photo's `name` is the SOURCE'S TITLE, which usually carries no
	// extension at all — so deriving one from it published every fetched .png as
	// a .jpg, and MediaWiki re-checks mime against extension when the stash is
	// unstashed. `stashExt` is the extension the bytes were actually stashed
	// under and has to win.
	battery( 'the extension a photo publishes under' );
	eq( extForPhoto( { name: 'DSC_0001.JPG' } ), 'jpg',
		'a local pick still reads its own file name, lower-cased' );
	eq( extForPhoto( { name: 'Shockwave at Drayton Manor' } ), 'jpg',
		'a name with no extension falls back to jpg, as before' );
	eq( extForPhoto( { name: 'Shockwave at Drayton Manor', stashExt: 'png' } ), 'png',
		'but a stashed extension wins — this is the fetched-photo case' );
	eq( extForPhoto( { name: 'looks-like.jpg', stashExt: 'webp' } ), 'webp',
		'even when the name claims otherwise: the bytes are what MediaWiki verifies' );
	eq( extForPhoto( { name: 'a.gif', stashExt: null } ), 'gif',
		'a null stashExt is "not known", not an answer' );

	/* --------------------------------------------- template-param escaping --- */
	// A value that ends its own parameter takes the rest of it with it; a '}}'
	// closes {{Image documentation}} outright and the page loses its Cargo row.
	battery( 'values are made safe for a template parameter' );
	eq( escapeParamValue( 'Nemesis | the queue line' ), 'Nemesis &#124; the queue line',
		'a bare pipe would have started a new parameter' );
	eq( escapeParamValue( '[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]' ),
		'[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
		'a pipe inside a wikilink is syntax the parser handles — untouched' );
	eq( escapeParamValue( '{{en|1=Nemesis}}' ), '{{en|1=Nemesis}}',
		'so is one inside a nested template' );
	eq( escapeParamValue( 'the ride }} was closed' ), 'the ride &#125;&#125; was closed',
		'a stray closer cannot end the documentation template' );
	eq( escapeParamValue( 'a {{tpl}} and | a pipe' ), 'a {{tpl}} and &#124; a pipe',
		'balanced braces are kept, the top-level pipe is not' );
	eq( escapeParamValue( 'unclosed {{ and | a pipe' ), 'unclosed &#123;&#123; and &#124; a pipe',
		'an unbalanced open means nothing can be read as structure — escape the lot' );
	eq( escapeParamValue( 'x = y = z' ), 'x = y = z',
		'"=" needs no escaping: the param name is always before the first one' );
	eq( escapeParamValue( null ), '', 'null is empty, not "null"' );

	{
		const text = buildFilePageText( {
			subject: { types: [ 'coaster' ], park: DRAYTON, rides: [] },
			details: { description: 'Queue | line, and a }} in the text' },
			source: {}, exif: {}
		} );
		has( text, '|description=Queue &#124; line, and a &#125;&#125; in the text',
			'a typed description reaches the page escaped' );
		has( text, '|park=Drayton Manor', 'and the params after it are still their own' );
		// The template's own closer, not the end of the page — the auto category
		// links follow it.
		has( text, '\n}}\n', 'the template still closes on its own line' );
		eq( ( text.match( /\}\}/g ) || [] ).length, 1,
			'and there is exactly one closer: the escaped one is no longer syntax' );
	}
	{
		// A description the uploader wrote with piped links keeps its pipes.
		const text = buildFilePageText( {
			subject: {
				types: [ 'coaster' ], park: DRAYTON,
				rides: [ { page: 'Shockwave (Drayton Manor)', name: 'Shockwave' } ]
			},
			details: { description: '[[Shockwave (Drayton Manor)|Shockwave]] at [[Drayton Manor]]' },
			source: {}, exif: {}
		} );
		has( text, '|description=[[Shockwave (Drayton Manor)|Shockwave]] at [[Drayton Manor]]',
			'the linked description is written exactly as typed' );
	}
	{
		// Nothing written means no description, not a generated caption.
		const text = buildFilePageText( {
			subject: {
				types: [ 'coaster' ], park: DRAYTON,
				rides: [ { page: 'Shockwave (Drayton Manor)', name: 'Shockwave' } ]
			},
			details: { description: '   ' }, source: {}, exif: {}
		} );
		hasnt( text, '|description=', 'a blank description is left out' );
	}

	battery( 'handover: reading ?iw-url= off a query string' );
	{
		const { readHandover, withoutHandover, handoverQuery, handoverRefusal } = m.exports;
		const A = 'https://commons.wikimedia.org/wiki/File:Walibi_Belgium_-_Kondaa_(A05).JPG';
		const B = 'https://www.flickr.com/photos/someone/123';

		// Exactly what the other site builds: one iw-url, links a newline apart.
		const qs = '?' + new URLSearchParams( { 'iw-url': A + '\n' + B } ).toString();
		eq( readHandover( qs ), [ A, B ], 'every link, decoded, in the order given' );
		eq( readHandover( '?' + new URLSearchParams( { 'iw-url': A + '\r\n' + B + '\n' } ) ), [ A, B ],
			'CRLF and a trailing newline are the same list' );
		// Direct links (no login hop) may still repeat the key.
		eq( readHandover( '?' + new URLSearchParams( [ [ 'iw-url', A ], [ 'iw-url', B ] ] ) ), [ A, B ],
			'a repeated key is read too' );

		// What LoginHelper actually does to returntoquery: wfCgiToArray() keeps the
		// LAST of a repeated key, then wfArrayToCgi() writes it back out. Mimicked
		// here so the reason for the one-value form stays under test.
		const phpRoundTrip = ( query ) => {
			const kept = {};
			new URLSearchParams( query ).forEach( ( v, k ) => { kept[ k ] = v; } );
			return new URLSearchParams( kept ).toString();
		};
		eq( readHandover( phpRoundTrip( qs.slice( 1 ) ) ), [ A, B ], 'the one-value form survives the login redirect' );
		eq( readHandover( phpRoundTrip( new URLSearchParams( [ [ 'iw-url', A ], [ 'iw-url', B ] ] ).toString() ) ), [ B ],
			'where a repeated key loses all but its last link — the bug this form avoids' );
		eq( readHandover( '' ), [], 'no query string is no handover' );
		eq( readHandover( '?title=Kondaa' ), [], 'nor is an unrelated one' );
		eq( readHandover( '?iw-url=' + encodeURIComponent( A ) + '&iw-url=' + encodeURIComponent( ' ' + A + ' ' ) + '&iw-url=' ),
			[ A ], 'repeats collapse after trimming, and empties are dropped' );

		eq( handoverQuery( [ A, B ] ), qs.slice( 1 ), 'writing it back out round-trips' );
		eq( readHandover( handoverQuery( [ A, B ] ) ), [ A, B ], 'and reads back the same' );

		// The login redirect lands on index.php?title=…&iw-url=…; title must survive.
		eq( withoutHandover( '?title=Kondaa&' + qs.slice( 1 ) ), '?title=Kondaa',
			'clearing keeps MediaWiki\'s own params' );
		eq( withoutHandover( qs ), '', 'and leaves nothing behind when nothing else was there' );

		eq( handoverRefusal( A ), '', 'a Commons file page is fetchable' );
		eq( handoverRefusal( 'http://example.org/x' ), '', 'plain http is let through to the fetch service' );
		eq( handoverRefusal( 'javascript:alert(1)' ) !== '', true, 'a script URL is refused' );
		eq( handoverRefusal( 'file:///etc/passwd' ) !== '', true, 'so is a local file' );
		eq( handoverRefusal( 'Kondaa.jpg' ), 'That isn’t a link.', 'and a bare name is not a link at all' );
	}

	battery( 'entry gate: only a sitewide block turns someone away' );
	{
		const { checkUploadAccess } = m.exports;
		const userinfo = ( extra ) => () => Promise.resolve( { query: {
			userinfo: Object.assign( { id: 1, name: 'Alex', rights: [ 'edit', 'upload' ] }, extra ),
			tags: []
		} } );

		apiStub.get = userinfo( {} );
		let a = await checkUploadAccess();
		eq( [ a.ok, a.block ], [ true, null ], 'an ordinary account passes' );

		apiStub.get = userinfo( { blockid: 9, blockreason: 'Vandalism', blockexpiry: 'infinite' } );
		a = await checkUploadAccess();
		eq( a.ok, false, 'a sitewide block is refused' );
		eq( a.block, { reason: 'Vandalism', expiry: 'infinite' }, 'with its own terms' );

		apiStub.get = userinfo( { blockid: 10, blockreason: 'Edit warring', blockexpiry: 'infinite', blockpartial: true } );
		a = await checkUploadAccess();
		eq( [ a.ok, a.block ], [ true, null ],
			'a partial block is let through — the upload API refuses it if it covers uploads' );

		apiStub.get = userinfo( { rights: [ 'edit' ] } );
		a = await checkUploadAccess();
		eq( [ a.ok, a.missing ], [ false, [ 'upload' ] ], 'a missing right still fails the backstop' );
		delete apiStub.get;
	}

	battery( 'logo: the Source answer' );
	{
		const src = buildSource( { branch: 'logo', url: ' https://www.loroparque.com/en/ ' } );
		eq( src.kind, 'logo', 'a logo source' );
		eq( src.cards, [ '{{Copyright logo}}' ], 'licensed as the wiki licenses every logo' );
		eq( src.source, 'https://www.loroparque.com/en/', 'the link goes in source=, trimmed' );
		eq( src.bypass, false, 'and it is tagged like any photo, not skipped' );
		eq( src.sourceId, 'logo', 'tagged imagewizard-logo' );
		eq( SOURCE_TAGS.logo, 'imagewizard-logo', '…which is lowercase' );
		eq( isSelectionComplete( { branch: 'logo' } ), true, 'the link is optional' );
	}

	const LOGO_SRC = buildSource( { branch: 'logo', url: 'https://www.buschgardens.com/' } );
	const BGT = { page: 'Busch Gardens Tampa', name: 'Busch Gardens Tampa' };
	const MONTU = { page: 'Montu', name: 'Montu', type: 'coaster' };

	battery( 'logo: an attraction\'s logo' );
	{
		const photo = {
			subject: { logo: true, types: [ 'coaster' ], park: BGT, rides: [ MONTU ] },
			source: LOGO_SRC,
			details: { date: '2026-10-17', lat: '27.9', lon: '-82.4', heading: '90' },
			exif: { date: '2019-01-01', gps: { lat: 1, lon: 2 }, heading: 3 }
		};
		const text = buildFilePageText( photo );
		has( text, '|attraction=Montu', 'attraction= names the ride, as the backfill does' );
		has( text, '|park=Busch Gardens Tampa', 'and park= its park' );
		has( text, '|subject=Montu', 'subject= says whose logo it is' );
		has( text, '|type=Logo\n', 'type is Logo alone' );
		hasnt( text, 'Roller coaster', 'never beside the ride kind, which photo counts would take in' );
		hasnt( text, '|description=', 'no generated caption' );
		has( text, '|source=https://www.buschgardens.com/', 'the link is the source' );
		has( text, '{{Copyright logo}}', 'the licence card' );
		has( text, '|license=copyright-logo', 'and the Cargo slug' );
		hasnt( text, '|date=', 'no date, whatever Details or the file said' );
		hasnt( text, 'latitude', 'no position' );
		hasnt( text, '{{Coord', 'and no coordinate template' );
		hasnt( text, '|heading=', 'no heading' );
		has( text, '[[Category:Coaster logos]]', 'filed in the coaster logo bucket' );
		has( text, '[[Category:Busch Gardens Tampa]]', 'and under its park, as its photos are' );
		eq( titleArgsFor( photo ), { name: 'Montu', park: 'Busch Gardens Tampa', year: '' },
			'titled by the ride and park, with no year' );
	}

	battery( 'logo: a park\'s logo' );
	{
		const s = { logo: true, types: [ 'park' ], park: { page: 'Loro Parque', name: 'Loro Parque' } };
		const text = buildFilePageText( { subject: s, source: LOGO_SRC } );
		has( text, '|subject=Loro Parque', 'subject= is the park' );
		hasnt( text, '|park=', 'park= stays empty: a park\'s logo is not a photo taken there' );
		eq( autoCategories( s ), [ 'Category:Park logos', 'Category:Loro Parque' ], 'bucket, then the park' );
		eq( titleArgsFor( { subject: s } ), { name: 'Loro Parque', park: null, year: '' }, 'titled by the park' );
	}

	battery( 'full-size original: when a found photo beats the uploader\'s copy' );
	{
		const { compareToOriginal } = m.exports;
		eq( compareToOriginal( { width: 960, height: 720 }, { width: 4000, height: 3000 } ), 'larger',
			'a Commons preview against its original' );
		eq( compareToOriginal( { width: 799, height: 533 }, { width: 6000, height: 4000 } ), 'larger',
			'Flickr rounds a side down a pixel; still the same shape' );
		eq( compareToOriginal( { width: 500, height: 667 }, { width: 3000, height: 4000 } ), 'larger', 'portrait too' );
		eq( compareToOriginal( { width: 720, height: 960 }, { width: 4000, height: 3000 } ), 'larger',
			'EXIF rotation can swap the sides, so orientation is ignored' );
		eq( compareToOriginal( { width: 960, height: 720 }, { width: 4000, height: 2000 } ), 'reshaped',
			'bigger but another shape: maybe a crop, so it is offered, never swapped' );
		eq( compareToOriginal( { width: 960, height: 720 }, { width: 1100, height: 825 } ), null,
			'too little gain to be worth swapping' );
		eq( compareToOriginal( { width: 4000, height: 3000 }, { width: 4000, height: 3000 } ), null,
			'the uploader already has the original' );
		eq( compareToOriginal( null, { width: 4000, height: 3000 } ), null, 'an unknown size decides nothing' );
	}

	battery( 'logo: a company\'s logo' );
	{
		const s = { logo: true, types: [ 'company' ], company: { page: 'Enchanted Parks', name: 'Enchanted Parks' } };
		const text = buildFilePageText( { subject: s, source: buildSource( { branch: 'logo' } ) } );
		has( text, '|subject=Enchanted Parks', 'subject= is the company' );
		hasnt( text, '|description=', 'no generated caption' );
		hasnt( text, '|source=', 'no link given writes no source, rather than "unknown"' );
		eq( autoCategories( s ), [ 'Category:Company logos' ], 'the bucket alone' );
		eq( titleArgsFor( { subject: s } ).name, 'Enchanted Parks', 'titled by the company' );
	}

	battery( 'logo: the file-page editor is unaffected' );
	{
		// subjectParams feeds the editor's write-back, which writes every key it
		// returns. A photo subject must not grow a subject= key, or the editor
		// would blank the one an existing logo page carries.
		const { subjectParams } = m.exports;
		eq( Object.keys( subjectParams( { types: [ 'coaster' ], park: BGT, rides: [ MONTU ] } ) ),
			[ 'attraction', 'park', 'operator', 'type' ], 'a photo still returns exactly four params' );
		eq( subjectParams( { extraTypes: [ 'Logo' ] } ).type, 'Logo',
			'an existing page\'s Logo still rides through as a label' );
		eq( subjectParams( { logo: true, types: [ 'park' ], park: BGT, extraTypes: [ 'Logo' ] } ).type, 'Logo',
			'and is never written twice' );
	}

	battery( '"Something else" keeps the photo\'s own name' );
	{
		const OTHER = { types: [ 'other' ], categories: [ 'Hotels' ] };
		const ph = ( id, name, extra ) => Object.assign( { id: id, kind: 'file', name: name,
			subject: OTHER, details: {}, exif: { date: '2019-05-01' } }, extra || {} );
		eq( keptNameFor( ph( 'a', 'Hotel slide, Benidorm.jpg' ) ), 'Hotel slide, Benidorm', 'extension dropped' );
		eq( keptNameFor( ph( 'a', 'Blackpool 1985', { kind: 'url', stashExt: 'jpg' } ) ), 'Blackpool 1985',
			'a fetched photo keeps its source title' );
		eq( keptNameFor( ph( 'a', 'Mr. Freeze' ) ), 'Mr. Freeze', 'only an image extension is taken off' );
		eq( keptNameFor( ph( 'a', 'a/b: c.png' ) ), 'a-b- c', 'File-namespace characters made safe' );
		eq( keptNameFor( ph( 'a', 'IMG_1234.jpg' ) ), null, 'a camera default MediaWiki refuses falls back' );
		eq( keptNameFor( ph( 'a', 'DSC_0001.JPG' ) ), null, 'DSC_ too' );
		eq( keptNameFor( ph( 'a', 'https://example.org/x', { kind: 'url' } ) ), null, 'a bare URL falls back' );
		eq( keptNameFor( ph( 'a', 'Splash.jpg', { subject: single } ) ), null, 'any other subject titles as before' );
		eq( keptNameFor( ph( 'a', 'Splash.jpg', { subject: { types: [ 'other' ], logo: true } } ) ), null,
			'a logo titles as before' );
		eq( keptNameFor( ph( 'a', 'x'.repeat( 400 ) + '.jpg' ) ).length, 150, 'a very long name is cut' );

		const { resolveBatch } = m.exports;
		const existing = [ 'File:Taken name.jpg' ];
		apiStub.get = function ( p ) {
			if ( p.list === 'allpages' ) {
				return Promise.resolve( { query: { allpages: p.apprefix === 'Taken name ' ?
					[ { title: 'File:Taken name 01.jpg' } ] : [] } } );
			}
			if ( p.prop === 'info' ) {
				return Promise.resolve( { query: { pages: p.titles.split( '|' ).map( ( t ) =>
					existing.indexOf( t ) !== -1 ? { title: t } : { title: t, missing: true } ) } } );
			}
			if ( p.action === 'parse' ) { return Promise.resolve( moduleResponse( { stem: 'Unidentified photo 2019' } ) ); }
			return unstubbed( 'get', p );
		};
		const batch = [
			ph( 'a', 'Hotel slide.jpg' ),
			ph( 'b', 'Hotel slide.jpg' ),
			ph( 'c', 'Taken name.jpg' ),
			ph( 'd', 'IMG_9999.jpg' )
		];
		const r = await resolveBatch( batch );
		eq( r.allocations.a.title, 'Hotel slide', 'a free name goes out as it is' );
		eq( r.allocations.b.title, 'Hotel slide 01', 'a batch twin is numbered' );
		eq( r.allocations.c.title, 'Taken name 02', 'an existing file is numbered past its own run' );
		eq( r.allocations.d.title, 'Unidentified photo 2019 01', 'a camera default titles as before' );
		eq( r.conflicts, [], 'none of it blocks the Details gate' );

		// Publish-time race: the bare name was taken after Details.
		batch[ 0 ].allocation = r.allocations.a;
		const it = itemsFromAllocations( [ batch[ 0 ] ] );
		eq( it.items[ 0 ].filename, 'Hotel slide.jpg', 'publishes the committed bare name' );
		apiStub.get = reads( [] );
		publishReplies( [ warned( { exists: 'Hotel_slide.jpg' } ), SUCCESS ] );
		const row = await publishItem( it.items[ 0 ], it.taken, {} );
		eq( row.title, 'Hotel slide 01.jpg', 'a collision at publish bumps to a number' );
		eq( row.renamedFrom, 'Hotel slide.jpg', 'and says so' );
		apiStub.get = reads( [] );
	}

	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
}() );

