/*
 * Offline checks for patrol-core.js and needs-work-wikitext.js.
 *
 * Run:  node Gadgets/Patrol-harness/core_tests.js
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );

const core = require( path.join( __dirname, '..', 'Patrol', 'patrol-core.js' ) );
const nw = core.nw;

let pass = 0, fail = 0;
function t( name, fn ) {
	try {
		fn(); pass++;
	} catch ( e ) {
		fail++; console.log( 'FAIL ' + name + '\n  ' + e.message );
	}
}

// ── runs ────────────────────────────────────────────────────────────────────
const rc = [
	{ type: 'edit', pageid: 1, ns: 0, title: 'Kettingmolen', user: 'A', revid: 12, old_revid: 11, timestamp: '2026-09-21T15:32:44Z', oldlen: 100, newlen: 140 },
	{ type: 'edit', pageid: 1, ns: 0, title: 'Kettingmolen', user: 'A', revid: 11, old_revid: 10, timestamp: '2026-09-21T15:31:22Z', oldlen: 90, newlen: 100 },
	{ type: 'edit', pageid: 1, ns: 0, title: 'Kettingmolen', user: 'B', revid: 13, old_revid: 12, timestamp: '2026-09-21T16:00:00Z', oldlen: 140, newlen: 150 },
	{ type: 'edit', pageid: 1, ns: 0, title: 'Kettingmolen', user: 'A', revid: 20, old_revid: 13, timestamp: '2026-09-22T10:00:00Z', oldlen: 150, newlen: 160 },
	{ type: 'new', pageid: 2, ns: 0, title: 'Luge Métabief', user: 'C', revid: 15, old_revid: 0, timestamp: '2026-09-01T10:00:00Z', oldlen: 0, newlen: 2310 },
	{ type: 'log', pageid: 3, ns: 6, title: 'File:X.jpg', user: 'D', revid: 16, timestamp: '2026-09-01T10:00:00Z' }
];
const runs = core.groupRuns( rc );

t( 'consecutive edits by one user are one run', function () {
	const a = runs.filter( function ( r ) { return r.user === 'A'; } );
	assert.strictEqual( a.length, 2 );
	const first = a.filter( function ( r ) { return r.revs.length === 2; } )[ 0 ];
	assert.deepStrictEqual( first.revs.map( function ( r ) { return r.revid; } ), [ 11, 12 ] );
	assert.strictEqual( first.fromRev, 10 );
	assert.strictEqual( first.toRev, 12 );
	assert.strictEqual( first.bytes, 50 );
} );
t( 'another user in between splits the run', function () {
	assert.strictEqual( runs.length, 4 );
} );
t( 'log rows are not runs', function () {
	assert.ok( !runs.some( function ( r ) { return r.ns === 6; } ) );
} );
t( 'page creation is marked new', function () {
	const c = runs.filter( function ( r ) { return r.user === 'C'; } )[ 0 ];
	assert.ok( c.isNew );
	assert.strictEqual( c.fromRev, 0 );
} );
t( 'oldest first sorts by the run\'s first edit', function () {
	const s = core.sortRuns( runs, 'oldest' );
	assert.strictEqual( s[ 0 ].user, 'C' );
	assert.strictEqual( core.sortRuns( runs, 'newest' )[ 0 ].toRev, 20 );
} );

// ── expiry ──────────────────────────────────────────────────────────────────
const NOW = Date.parse( '2026-09-23T10:00:00Z' );
t( 'days left counts down from 90', function () {
	assert.strictEqual( core.daysLeft( '2026-06-29T10:00:00Z', NOW ), 4 );
	assert.ok( core.expiresSoon( '2026-06-29T10:00:00Z', NOW ) );
	assert.ok( !core.expiresSoon( '2026-09-01T10:00:00Z', NOW ) );
	assert.strictEqual( core.daysLeft( '2026-01-01T00:00:00Z', NOW ), 0 );
} );
t( 'age labels', function () {
	assert.strictEqual( core.ageLabel( '2026-09-23T08:00:00Z', NOW ), 'Today' );
	assert.strictEqual( core.ageLabel( '2026-09-22T08:00:00Z', NOW ), '1 day' );
	assert.strictEqual( core.ageLabel( '2026-09-01T08:00:00Z', NOW ), '22 days' );
	// Calendar days, not elapsed: 23:00 last night is yesterday at 10:00 today.
	assert.strictEqual( core.ageLabel( '2026-09-22T23:00:00Z', NOW ), '1 day' );
	assert.strictEqual( core.ageLabel( '2026-09-23T00:30:00Z', NOW ), 'Today' );
} );

// ── uploads ─────────────────────────────────────────────────────────────────
t( 'fetched needs both the url transport and a direct source', function () {
	assert.strictEqual( core.uploadLane( [ 'imagewizard', 'imagewizard-url', 'imagewizard-flickr' ] ), 'fetched' );
	assert.strictEqual( core.uploadLane( [ 'imagewizard', 'imagewizard-file', 'imagewizard-flickr' ] ), 'own' );
	assert.strictEqual( core.uploadLane( [ 'imagewizard', 'imagewizard-url', 'imagewizard-pexels' ] ), 'own' );
	assert.strictEqual( core.uploadLane( [] ), 'own' );
} );
t( 'every provenance tag has a label', function () {
	assert.strictEqual( core.sourceLabel( [ 'imagewizard', 'imagewizard-file', 'imagewizard-other' ] ), 'Other source' );
	assert.strictEqual( core.sourceLabel( [ 'imagewizard', 'imagewizard-pa' ] ), 'PA-Community' );
	assert.strictEqual( core.sourceLabel( [] ), 'Uploaded directly' );
} );
t( 'file page: a re-uploaded Finna photo is found, with its link, author and licence card', function () {
	// File:Lasten Autorata (Linnanmäki) 01.jpg, rev 467198.
	const d = core.fileDoc( '{{Image documentation\n|description=[[Lasten Autorata]] at [[Linnanmäki]]\n|attraction=Lasten Autorata\n|park=Linnanmäki\n|type=Ride\n' +
		'|source=Other / not listed\n|url=https://www.finna.fi/Record/hkm.1F552C1D-0BB8-4B56-B004-4AD831059047?sid=5538740719\n|author=Juhani Meronen\n|license=custom\n}}\n' +
		'{{Cc-by-4.0}}\n[[Category:Linnanmäki]]' );
	assert.strictEqual( d.claim, 'found' );
	assert.strictEqual( d.source, '' );
	assert.strictEqual( core.hostOf( d.sourceUrl ), 'finna.fi' );
	assert.strictEqual( d.author, 'Juhani Meronen' );
	assert.strictEqual( d.licence, 'Cc-by-4.0' );
	assert.deepStrictEqual( d.attractions, [ 'Lasten Autorata' ] );
	assert.strictEqual( d.caption, '', 'the default caption is not news' );
} );
t( 'file page: a card carries the link; own work and unknown origin', function () {
	let d = core.fileDoc( '{{Image documentation\n|attraction=Orion#Diamondback\n|park=Kings Island\n|source=Flickr\n|author=[[User:X|X]]\n|license=cc-by-sa-2.0\n' +
		'|description=From the queue, \'\'1975\'\'\n}}\n{{Flickr|https://www.flickr.com/photos/x/1}}\n{{CC-BY-SA|type=2.0}}' );
	assert.strictEqual( d.claim, 'found' );
	assert.strictEqual( d.source, 'Flickr' );
	assert.strictEqual( d.sourceUrl, 'https://www.flickr.com/photos/x/1' );
	assert.strictEqual( d.author, 'X' );
	assert.strictEqual( d.licence, 'CC BY-SA 2.0' );
	assert.deepStrictEqual( d.attractions, [ 'Orion', 'Diamondback' ] );
	assert.strictEqual( d.caption, 'From the queue, 1975' );
	d = core.fileDoc( '{{Image documentation\n|source=Own work\n|author=[[User:Y|Y]]\n|license=cc-by-sa-4.0\n}}\n{{CC-BY-SA|type=4.0}}' );
	assert.strictEqual( d.claim, 'own' );
	assert.strictEqual( d.sourceUrl, '' );
	d = core.fileDoc( '{{Image documentation\n|source=unknown\n|license=unsure\n}}\n{{UnknownOrigin}}' );
	assert.strictEqual( d.claim, 'unknown' );
	assert.strictEqual( d.licence, '' );
	assert.strictEqual( core.fileDoc( '' ).claim, 'own', 'no documentation: judged as own work' );
} );
t( 'file page: {{=}} and {{!}} in a link are read back', function () {
	let d = core.fileDoc( '{{Image documentation\n|source=YouTube (CC BY)\n|license=cc-by-3.0\n}}\n' +
		'{{YouTube image creative commons|https://www.youtube.com/watch?v{{=}}pDsUNpxltmQ}}' );
	assert.strictEqual( d.sourceUrl, 'https://www.youtube.com/watch?v=pDsUNpxltmQ' );
	d = core.fileDoc( '{{Image documentation\n|source=Elsewhere\n|url=https://example.org/a?b{{=}}c{{!}}d\n}}' );
	assert.strictEqual( d.sourceUrl, 'https://example.org/a?b=c%7Cd' );
} );
t( 'exif reads camera, date and gps', function () {
	const e = core.exif( [ { name: 'Make', value: 'Canon' }, { name: 'Model', value: 'Canon EOS 250D' },
		{ name: 'DateTimeOriginal', value: '2026:09:14 15:02:11' }, { name: 'GPSLatitude', value: 51 }, { name: 'GPSLongitude', value: 4 } ] );
	assert.strictEqual( e.camera, 'Canon EOS 250D' );
	assert.strictEqual( e.taken, '2026-09-14 15:02:11' );
	assert.ok( e.gps );
	assert.strictEqual( core.exif( [ { name: 'Make', value: 'Apple' }, { name: 'Model', value: 'iPhone 13' } ] ).camera, 'Apple iPhone 13' );
	assert.strictEqual( core.exif( [] ).camera, '' );
} );
t( 'the usual camera is the biggest matching group', function () {
	const files = [];
	for ( let i = 0; i < 7; i++ ) { files.push( { name: 'a' + i, camera: 'Canon EOS 250D', width: i % 2 ? 6000 : 4000, height: i % 2 ? 4000 : 6000 } ); }
	files.push( { name: 'odd', camera: '', width: 1080, height: 720 } );
	files.push( { name: 'phone', camera: 'iPhone 13', width: 4032, height: 3024 } );
	const u = core.usualCamera( files );
	assert.strictEqual( u.members.length, 7 );
	assert.ok( core.matchesCamera( files[ 0 ], u ) );
	assert.ok( !core.matchesCamera( files[ 7 ], u ) );
	assert.ok( !core.matchesCamera( files[ 8 ], u ) );
	assert.strictEqual( core.usualCamera( [ files[ 8 ] ] ), null );
} );
t( 'low resolution is the short edge', function () {
	assert.ok( core.isLowRes( 1080, 720 ) );
	assert.ok( !core.isLowRes( 6000, 4000 ) );
} );

// ── infobox compare ─────────────────────────────────────────────────────────
const NEWPAGE = '{{Infobox roller coaster\n|name = Luge Métabief\n|park = [[Station de Métabief]]\n|opened = 14 July 2022\n|length = 710\n|height = 103\n|image = \n}}\nText.';
const OLD = '{{Infobox roller coaster\n|name         = Luge des Cimes\n|park         = [[Station de Métabief]]\n|opened       = \n|length       = 710\n|height       = 130\n}}\n{{Infobox past\n|opened = 1990\n}}';
t( 'compare marks copyable, same and differing fields', function () {
	const rows = core.compareInfoboxes( core.readInfobox( NEWPAGE ), core.readInfobox( OLD ) );
	const by = {};
	rows.forEach( function ( r ) { by[ r.key ] = r.status; } );
	assert.strictEqual( by.opened, 'only' );
	assert.strictEqual( by.length, 'same' );
	assert.strictEqual( by.height, 'differs' );
	assert.strictEqual( by.name, 'differs' );
	assert.ok( !( 'image' in by ) );
} );
t( 'infobox past is not the infobox', function () {
	assert.strictEqual( core.readInfobox( '{{Infobox past|opened=1}}' ), null );
} );
t( 'setBlankParam fills a blank field and keeps alignment', function () {
	const out = core.setBlankParam( OLD, 'opened', '14 July 2022' );
	assert.ok( out.indexOf( '|opened       = 14 July 2022\n|length' ) !== -1, out );
	assert.ok( out.indexOf( '{{Infobox past\n|opened = 1990' ) !== -1 );
} );
t( 'setBlankParam never overwrites', function () {
	assert.strictEqual( core.setBlankParam( OLD, 'height', '103' ), null );
	assert.strictEqual( core.setBlankParam( OLD, 'nonexistent', 'x' ), null );
} );

// ── quick fix ───────────────────────────────────────────────────────────────
// Grand Huit (Mirapolis) as ExampleFir created it (rev 465474), and the one line
// ExampleAdmin changed in rev 465548.
const GRAND = '{{Infobox roller coaster\n|name         = Grand Huit\n|park         = [[Mirapolis]]\n|country      = France\n|manufacturer = [[SDC]]\n|layout       = \n|product      = \n|product_variant = \n|inversions   = 0\n|g-force      = \n}}\n\n\'\'\'Grand Huit\'\'\' was a [[steel]] [[roller coaster]].';
t( 'quick fix reproduces the real edit exactly', function () {
	const out = core.setParam( GRAND, 'product', core.linkTo( 'Galaxi (product)' ) );
	assert.strictEqual( out, GRAND.replace( '|product      = \n', '|product      = [[Galaxi (product)|Galaxi]]\n' ) );
} );
t( 'setParam replaces a filled value and can clear one', function () {
	const out = core.setParam( GRAND, 'country', 'Belgium' );
	assert.ok( out.indexOf( '|country      = Belgium\n' ) !== -1 );
	const cleared = core.setParam( GRAND, 'inversions', '' );
	assert.ok( cleared.indexOf( '|inversions   =\n' ) !== -1, cleared );
	assert.strictEqual( core.readInfobox( cleared ).params.inversions, '' );
} );
t( 'setParam leaves a link value intact when replacing', function () {
	const out = core.setParam( GRAND, 'park', '[[Parc Astérix|Astérix]]' );
	assert.ok( out.indexOf( '|park         = [[Parc Astérix|Astérix]]\n|country' ) !== -1, out );
} );
t( 'setParam refuses a multi-line value or a missing field', function () {
	const multi = '{{Infobox ride\n|name = A\n|history = one\ntwo\n|park = \n}}';
	assert.strictEqual( core.setParam( multi, 'history', 'x' ), null );
	assert.strictEqual( core.setParam( GRAND, 'nope', 'x' ), null );
	assert.ok( core.setParam( multi, 'park', 'P' ).indexOf( '|park = P\n' ) !== -1 );
} );
t( 'setParam on a one-line infobox', function () {
	assert.strictEqual( core.setParam( '{{Infobox ride|name=A|park=|x=1}}', 'park', '[[B]]' ), '{{Infobox ride|name=A|park= [[B]]|x=1}}' );
} );
t( 'linkTo pipes a parenthetical and nothing else', function () {
	assert.strictEqual( core.linkTo( 'Sizzler (PWS Rides product)' ), '[[Sizzler (PWS Rides product)|Sizzler]]' );
	assert.strictEqual( core.linkTo( 'SDC' ), '[[SDC]]' );
} );
t( 'fix summaries read like a person wrote them', function () {
	assert.strictEqual( core.fixSummary( [ { key: 'product', before: '', after: 'x' } ] ), 'Add product' );
	assert.strictEqual( core.fixSummary( [
		{ key: 'product', before: '', after: 'x' }, { key: 'opened', before: '', after: '1989' },
		{ key: 'country', before: 'France', after: 'Belgium' }
	] ), 'Add product and opening date; change country' );
	assert.strictEqual( core.fixSummary( [ { key: 'inversions', before: '0', after: '' } ] ), 'Remove inversions' );
} );

// ── names ───────────────────────────────────────────────────────────────────
t( 'name overlap ignores the parenthetical and accents', function () {
	assert.strictEqual( core.nameOverlap( 'Luge Métabief', 'Luge des Cimes (Métabief)' ), 0.5 );
	assert.strictEqual( core.nameOverlap( 'Big Dipper', 'The Big Dipper (Blackpool)' ), 1 );
	assert.strictEqual( core.nameOverlap( 'Nemesis', 'Oblivion' ), 0 );
} );

// ── messages ────────────────────────────────────────────────────────────────
t( 'history reads the tool\'s summaries and skips the owner', function () {
	const h = core.messageHistory( [
		{ user: 'ExampleAdmin', timestamp: '2026-09-14T00:00:00Z', comment: 'Patrol message: Parameter issue (Meteor Speedway)' },
		{ user: 'ExampleAlder', timestamp: '2026-09-10T00:00:00Z', comment: 'reply' },
		{ user: 'ExampleCedar', timestamp: '2026-05-01T00:00:00Z', comment: '/* Welcome */ new section' }
	], 'ExampleAlder' );
	assert.strictEqual( h.length, 2 );
	assert.deepStrictEqual( h[ 0 ].reasons, [ 'Parameter issue' ] );
	assert.strictEqual( h[ 0 ].page, 'Meteor Speedway' );
	assert.ok( core.sameReason( h[ 0 ], [ 'Parameter issue', 'Other' ] ) );
	assert.ok( !h[ 1 ].tool );
	assert.strictEqual( h[ 1 ].summary, 'Welcome new section' );
} );
t( 'summary round-trips through history', function () {
	const s = core.messageSummary( [ 'Citation formatting', 'Parameter issue' ], 'Kettingmolen' );
	const h = core.messageHistory( [ { user: 'L', comment: s } ], 'X' );
	assert.deepStrictEqual( h[ 0 ].reasons, [ 'Citation formatting', 'Parameter issue' ] );
} );

t( 'a welcome reads as a welcome in the history, by hand or from here', function () {
	const h = core.messageHistory( [ { user: 'ExampleAdmin', comment: '/* Welcome to Coasterpedia */ new section' } ], 'X' );
	assert.deepStrictEqual( h[ 0 ].reasons, [ 'Welcome' ] );
	assert.ok( h[ 0 ].tool );
} );
t( 'the welcome is offered to new people, once', function () {
	const now = Date.parse( '2026-12-28T12:00:00Z' );
	const need = function ( o ) { return core.needsWelcome( o, now ); };
	const recent = '2026-12-20T00:00:00Z', old = '2024-01-01T00:00:00Z';
	assert.ok( need( { registration: recent, exists: false, text: '' } ), 'no talk page' );
	assert.ok( need( { registration: recent, exists: true, text: '== Your upload x.jpg ==\nHi' } ), 'new, only messaged so far' );
	assert.ok( !need( { registration: recent, exists: true, text: '== Welcome to Coasterpedia ==\nAnything' } ), 'the heading' );
	assert.ok( !need( { registration: recent, exists: true, text: '== Hello ==\nHello and welcome to Coasterpedia, the' } ), 'the template under another heading' );
	assert.ok( !need( { registration: old, exists: true, text: '== Hi ==' } ), 'an old account with a talk page' );
	assert.ok( !need( { registration: null, exists: true, text: '== Hi ==' } ), 'an account too old to have a date' );
	assert.ok( !need( { anon: true, exists: false, text: '' } ), 'logged out' );
} );

// ── needs work notes ────────────────────────────────────────────────────────
const TALK = '== Opening year? ==\nIs it 1914? ~~~~\n\n== Needs work (22 September 2026) ==\n' +
	nw.buildNote( { reasons: [ 'citation', 'source' ], note: 'Uses a references group | fix it; see [[Help:Cite|help]]', user: 'ExampleBirch', revs: '450259-465427', by: 'ExampleAdmin', date: '2026-09-22' } ) +
	'\n\n== Old ==\n{{needs work|reason=wikitext|note=Table|by=ExampleCedar|date=2026-08-01|done=2026-08-02|doneby=ExampleAdmin}}\n';
t( 'buildNote escapes pipes but keeps links', function () {
	const n = nw.parseNotes( TALK )[ 0 ];
	assert.strictEqual( n.note, 'Uses a references group {{!}} fix it; see [[Help:Cite|help]]' );
	assert.deepStrictEqual( n.reasons, [ 'citation', 'source' ] );
	assert.strictEqual( n.revs, '450259-465427' );
	assert.ok( n.open );
} );
t( 'parseNotes finds open and done notes', function () {
	const all = nw.parseNotes( TALK );
	assert.strictEqual( all.length, 2 );
	assert.ok( !all[ 1 ].open );
	assert.strictEqual( all[ 1 ].doneby, 'ExampleAdmin' );
} );
t( 'markDone closes the right note and nothing else', function () {
	const out = nw.markDone( TALK, 0, '2026-09-30', 'ExampleCedar' );
	const all = nw.parseNotes( out );
	assert.ok( !all[ 0 ].open );
	assert.strictEqual( all[ 0 ].done, '2026-09-30' );
	assert.strictEqual( all[ 0 ].doneby, 'ExampleCedar' );
	assert.strictEqual( all[ 0 ].note, 'Uses a references group {{!}} fix it; see [[Help:Cite|help]]' );
	assert.strictEqual( out.replace( /\|done   = 2026-09-30\n\|doneby = ExampleCedar\n/, '' ), TALK );
} );
t( 'markDone refuses a done or missing note', function () {
	assert.strictEqual( nw.markDone( TALK, 1, '2026-09-30', 'X' ), null );
	assert.strictEqual( nw.markDone( TALK, 5, '2026-09-30', 'X' ), null );
} );
t( 'markDone on a one-line note', function () {
	const out = nw.markDone( '{{Needs work|reason=other|note=x}}', 0, '2026-09-30', 'A' );
	assert.strictEqual( out, '{{Needs work|reason=other|note=x|done=2026-09-30|doneby=A}}' );
} );
t( 'markFixed puts a note under review; clearFixed gives back the same bytes', function () {
	const out = nw.markFixed( TALK, 0, '2026-09-24', 'ExampleBirch' );
	assert.ok( /\|fixed  = 2026-09-24\n\|fixedby = ExampleBirch\n\}\}/.test( out ), out );
	const n = nw.parseNotes( out )[ 0 ];
	assert.ok( n.open && n.reviewing );
	assert.strictEqual( n.fixedby, 'ExampleBirch' );
	assert.strictEqual( nw.markFixed( out, 0, '2026-09-25', 'X' ), null, 'already waiting' );
	assert.strictEqual( nw.markFixed( TALK, 1, '2026-09-25', 'X' ), null, 'done' );
	assert.strictEqual( nw.clearFixed( out, 0 ), TALK );
	assert.strictEqual( nw.clearFixed( TALK, 0 ), null, 'nothing to send back' );
	const inline = '{{Needs work|reason=other|note=x}}';
	assert.strictEqual( nw.clearFixed( nw.markFixed( inline, 0, '2026-09-24', 'A' ), 0 ), inline );
} );
t( 'a done note that was under review is done, not reviewing', function () {
	const out = nw.markDone( nw.markFixed( TALK, 0, '2026-09-24', 'A' ), 0, '2026-09-25', 'ExampleAdmin' );
	const n = nw.parseNotes( out )[ 0 ];
	assert.ok( !n.open && !n.reviewing );
	assert.strictEqual( n.fixed, '2026-09-24' );
} );
t( 'appendReply lands at the end of the note\'s own section, indented', function () {
	const talk = '== Needs work (23 September 2026) ==\n\n{{Needs work|reason=source}}\nSIG-L\n\n== Later ==\nHi. SIG-X\n';
	assert.strictEqual( nw.appendReply( talk, 0, 'Fixed, ready for review. Added the park\'s press release. SIG-T' ),
		'== Needs work (23 September 2026) ==\n\n{{Needs work|reason=source}}\nSIG-L\n:Fixed, ready for review. Added the park\'s press release. SIG-T\n\n== Later ==\nHi. SIG-X\n' );
	assert.strictEqual( nw.appendReply( '== N ==\n{{Needs work|reason=source}}\nSIG-L\n', 0, 'Two\nlines SIG' ),
		'== N ==\n{{Needs work|reason=source}}\nSIG-L\n:Two lines SIG' );
} );
t( 'setNoteParams changes a note\'s reasons and text in place', function () {
	const out = nw.setNoteParams( TALK, 0, [ [ 'reason', 'source' ], [ 'note', nw.escapeParam( 'Needs a source for the [[Opening|opening]] date' ) ] ] );
	assert.strictEqual( out, TALK.replace( '|reason = citation, source\n', '|reason = source\n' )
		.replace( '|note   = Uses a references group {{!}} fix it; see [[Help:Cite|help]]\n', '|note   = Needs a source for the [[Opening|opening]] date\n' ) );
	const inline = '{{Needs work|reason=other|by=A}}';
	assert.strictEqual( nw.setNoteParams( inline, 0, [ [ 'reason', 'type' ], [ 'note', 'x' ] ] ), '{{Needs work|reason=type|by=A|note=x}}' );
	assert.strictEqual( nw.setNoteParams( inline, 3, [ [ 'note', 'x' ] ] ), null );
} );
t( 'a nested template in the note does not end it', function () {
	const n = nw.parseNotes( '{{Needs work|note=see {{tl|Cite web}} here|reason=citation}} after' )[ 0 ];
	assert.strictEqual( n.note, 'see {{tl|Cite web}} here' );
	assert.deepStrictEqual( n.reasons, [ 'citation' ] );
} );
t( 'vocabulary labels', function () {
	assert.strictEqual( core.reasonLabel( 'type' ), 'Type or product mismatch' );
	assert.strictEqual( core.reasonLabel( 'test' ), 'Test edit' );
	assert.strictEqual( core.reasonLabel( 'nope' ), 'nope' );
} );
t( 'fallback drafts name the user and page', function () {
	const d = core.fallbackDraft( { kind: 'needs-work', user: 'A', page: 'Kettingmolen', reasonLabel: 'Citation formatting', note: '' } );
	assert.ok( /^Hi A, .*\[\[Kettingmolen\]\].*citation formatting/.test( d ), d );
} );
const checks = require( path.join( __dirname, '..', 'Patrol', 'patrol-checks.js' ) );
const UK = '{{Infobox roller coaster\n|country = [[United Kingdom]]\n|image = Ride 21st September 2024.jpg\n}}\n';
const USA = '{{Infobox ride\n|country = USA\n}}\n';
t( 'dates: ordinals and "of" go, the country picks the order', function () {
	const fix = function ( box, s ) { return checks.fixDates( box + s ).slice( box.length ); };
	assert.strictEqual( fix( UK, 'Opened on the 21st of September 2024.' ), 'Opened on 21 September 2024.' );
	assert.strictEqual( fix( UK, 'On 2nd June it shut; by September 3, 2023 it was gone.' ), 'On 2 June it shut; by 3 September 2023 it was gone.' );
	assert.strictEqual( fix( UK, 'Opened 21 September 2024.' ), 'Opened 21 September 2024.' );
	assert.strictEqual( fix( USA, 'Opened 21 September 2024, closed October 31st, 2025, fine June 3, 2020.' ),
		'Opened September 21, 2024, closed October 31, 2025, fine June 3, 2020.' );
} );
t( 'dates: verbs, sources, links and file names are left alone', function () {
	const s = UK + 'In May 5 rides opened. It may 21st. <ref>{{cite web|title=Opens 21st of September|url=https://x.com/21st-of-September}}</ref> See [[21st September]]. [[File:Ride 21st June.jpg|thumb|x]]';
	assert.strictEqual( checks.fixDates( s ), s );
	assert.strictEqual( checks.dateHits( USA + '[[File:Ride 21 September 2024.jpg]]', true ).length, 0 );
} );
t( 'dates: a place or event named after a date is left alone', function () {
	const egypt = '{{Infobox ride\n|location = 6th of October City, Giza\n|country = Egypt\n}}\n';
	const s = egypt + 'It is in 6th of October City, near the [[6th of October City|6th October City]] road and May 1st Square.';
	assert.strictEqual( checks.fixDates( s ), s );
	assert.strictEqual( checks.fixAll( s, 2027 ).done.indexOf( 'date format' ), -1 );
	assert.strictEqual( checks.fixDates( USA + 'The 4th of July Weekend.' ), USA + 'The 4th of July Weekend.' );
	// With a year it is a date, whatever follows; so is one that ends a sentence or line.
	assert.strictEqual( checks.fixDates( UK + 'On 2nd June 2024 Merlin shut it.' ), UK + 'On 2 June 2024 Merlin shut it.' );
	assert.strictEqual( checks.fixDates( UK + 'It shut on 2nd June. Merlin sold it on the 3rd of June\nThen' ),
		UK + 'It shut on 2 June. Merlin sold it on 3 June\nThen' );
} );
t( 'dates: only what the edit brought in is marked as added', function () {
	const before = UK + 'Opened 2nd June 1999.';
	const r = checks.check( before, before + ' Closed the 21st of September 2024.' );
	assert.deepStrictEqual( r.dates.map( function ( d ) { return [ d.found, d.origin ]; } ),
		[ [ '2nd June 1999', 'page' ], [ 'the 21st of September 2024', 'edit' ] ] );
} );
t( 'checks read the page as it is now: a slip fixed since is not offered', function () {
	const before = UK + 'Opened 2nd June 1999.';
	const after = before + ' Closed the 21st of September 2024.<ref>a</ref>';
	// Someone fixed the closing date and the references; a third editor added an ordinal.
	const current = before + ' Closed 21 September 2024.<ref>a</ref> Rebuilt 3rd May 2025.\n==References==\n<references />';
	const r = checks.check( before, after, 2026, current );
	assert.deepStrictEqual( r.dates.map( function ( d ) { return [ d.found, d.origin ]; } ),
		[ [ '2nd June 1999', 'page' ], [ '3rd May 2025', 'since' ] ] );
	assert.strictEqual( r.refs, null );
	assert.strictEqual( r.fixable, 2 );
	// All of it fixed since: nothing to offer.
	assert.strictEqual( checks.check( before, after, 2026, checks.fixAll( current ).text ).count, 0 );
} );
t( 'lengths: Kamelen, and the unit the article is in', function () {
	// Kamelen rev 466875 → the fix in 467174.
	const box = '{{Infobox roller coaster\n|units        = metric <!-- change to "imperial" for American coasters only -->\n|country      = Denmark\n|length       = 120 m\n}}\n';
	const r = checks.check( box, box + 'Kamelen is 2 meters longer and uses 8 cars per train.', 2026 );
	assert.deepStrictEqual( r.lengths.map( function ( d ) { return [ d.found, d.fixed, d.origin, d.mismatch ]; } ),
		[ [ '2 meters', '{{metres|2}}', 'edit', false ] ] );
	assert.strictEqual( checks.fixAll( box + 'It is 2 meters longer.' ).text, box + 'It is {{metres|2}} longer.' );
	assert.deepStrictEqual( checks.fixAll( box + 'x' ).done, [] );
	const fixed = function ( s, imperial ) {
		return checks.lengthHits( s, imperial ).map( function ( h ) { return h.fixed + ( h.mismatch ? '!' : '' ); } );
	};
	assert.deepStrictEqual( fixed( 'a 15-foot drop and 1,200 feet of track, 4.5 ft, 100ft', true ), [ '{{foot|15}}', '{{feet|1200}}', '{{feet|4.5}}', '{{feet|100}}' ] );
	assert.deepStrictEqual( fixed( 'a 30m drop, 1 metre, 1,200 metres', false ), [ '{{metres|30}}', '{{metre|1}}', '{{metres|1,200}}' ] );
	assert.deepStrictEqual( fixed( 'It is 50 feet tall.', false ), [ '{{feet|50}}!' ], 'kept in feet, flagged' );
	// Not lengths, or not ours to wrap.
	assert.deepStrictEqual( fixed( '£5m, the A320m, 22 m/s, 10–15 metres, 2 × 3 m, a 3-m drop, 1 inch, 2 in the queue', false ), [] );
	assert.deepStrictEqual( fixed( 'The Bat is a 342m [[Suspended Family Coaster (Vekoma product)|Suspended Family Coaster]], a 689m SLC', true ), [], 'model names' );
	assert.deepStrictEqual( fixed( '80 km/h, 3 kph, 50 mph, 120cm, a 48-inch rule', false ), [ '{{km/h|80}}', '{{km/h|3}}', '{{mph|50}}!', '{{cm|120}}', '{{inches|48}}!' ] );
	assert.deepStrictEqual( fixed( '{{Infobox|height=30 m}} {{metres|4}} <ref>30 metres</ref> [[File:x 3m.jpg]]', false ), [] );
	// |units= wins over the country.
	assert.ok( checks.check( '', '{{Infobox ride\n|units = imperial\n|country = Canada\n}}\nx', 2026 ).imperial );
	assert.ok( checks.check( '', USA + 'x', 2026 ).imperial );
} );
t( 'bold: the lead keeps it, the body loses it, tables and templates are left alone', function () {
	const lead = UK + '{{For|the other one}}\n\'\'\'Kamelen\'\'\' (formerly \'\'Karavanen\'\') is a coaster.\nIt is \'\'\'small\'\'\'.\n\n==Layout==\n';
	const body = 'The layout is similar but \'\'\'Kamelen\'\'\' is longer. A \'\'\'\'\'bold italic\'\'\'\'\' and \'\'\'unclosed.\n' +
		'{| class="wikitable"\n|\'\'\'Name\'\'\'\n|}\n* \'\'\'Listed\'\'\'<ref>\'\'\'x\'\'\'</ref>\n==References==\n<references />';
	assert.strictEqual( checks.fixBold( lead + body ), lead +
		'The layout is similar but Kamelen is longer. A \'\'bold italic\'\' and \'\'\'unclosed.\n' +
		'{| class="wikitable"\n|\'\'\'Name\'\'\'\n|}\n* Listed<ref>\'\'\'x\'\'\'</ref>\n==References==\n<references />' );
	const r = checks.check( lead, lead + body, 2026 );
	assert.deepStrictEqual( r.bold.map( function ( b ) { return [ b.fixed, b.origin ]; } ),
		[ [ 'Kamelen', 'edit' ], [ '\'\'bold italic\'\'', 'edit' ], [ 'Listed', 'edit' ] ] );
	assert.strictEqual( r.fixable, 1, 'one row, one fix' );
	assert.deepStrictEqual( checks.fixAll( lead + body ).done, [ 'bold' ] );
} );
t( 'dates: ≤ and ≥ are spelled out', function () {
	assert.strictEqual( checks.fixDates( UK + '{{Infobox\n|opened = ≥2001\n|closed = ≤ 21 June 2013\n}}\nFrom ≥1990s.' ),
		UK + '{{Infobox\n|opened = 2001 or later\n|closed = 21 June 2013 or earlier\n}}\nFrom 1990s or later.' );
	assert.strictEqual( checks.dateHits( 'Riders ≤ 1.2 m tall', false ).length, 0 );
} );
t( 'headings: standard names in their own case, References before External links', function () {
	const page = 'Text.<ref>a</ref>\n\n== External Links ==\n{{RCDB|link=x}}\n\n==reference==\n<references />\n\n{{Navplate park}}\n[[Category:A]]';
	assert.deepStrictEqual( checks.headingHits( page ).map( function ( h ) { return h.fixed; } ), [ '== External links ==', '==References==' ] );
	assert.strictEqual( checks.fixAll( page ).text,
		'Text.<ref>a</ref>\n\n==References==\n<references />\n\n== External links ==\n{{RCDB|link=x}}\n\n{{Navplate park}}\n[[Category:A]]' );
	assert.deepStrictEqual( checks.fixAll( page ).done, [ 'heading names', 'section order' ] );
	// Already in order: nothing to do.
	const ok = 'x\n==References==\n<references />\n==External links==\ny';
	assert.strictEqual( checks.fixOrder( ok ), ok );
	assert.strictEqual( checks.fixSummary( [ 'a', 'b', 'c' ] ), 'Fix a, b and c' );
} );
t( 'headings: levels start at 2 and step one at a time; References and External links are level 2', function () {
	const lv = function ( s ) { return checks.fixLevels( s ); };
	// The case that prompted it: the closing sections written as subsections.
	assert.strictEqual( lv( '==History==\nx\n===References===\n<references />\n=== External links ===\ny' ),
		'==History==\nx\n==References==\n<references />\n== External links ==\ny' );
	// A page that starts at 3 moves up whole, keeping its nesting.
	assert.strictEqual( lv( '===History===\n====Early years====\n===Layout===\n===References===' ),
		'==History==\n===Early years===\n==Layout==\n==References==' );
	// A skipped level closes up; a later level-2 section stays level 2.
	assert.strictEqual( lv( '==History==\n====Early====\n===Late===\n==Gallery==' ), '==History==\n===Early===\n===Late===\n==Gallery==' );
	// Level 1 is the page title's.
	assert.strictEqual( lv( '=History=\n==Early==' ), '==History==\n===Early===' );
	// A subsection under References stays one, and what follows it at its level is back to 2.
	assert.strictEqual( lv( '==History==\n===References===\n====Notes====\n===Gallery===' ),
		'==History==\n==References==\n===Notes===\n==Gallery==' );
	// Trailing comment and space survive; a well-formed page is left alone.
	assert.strictEqual( lv( '===History=== <!-- x -->\ny' ), '==History== <!-- x -->\ny' );
	const ok = '==History==\n===Early===\n==References==\n<references />\n==External links==\n{{RCDB|link=x}}';
	assert.strictEqual( lv( ok ), ok );
	assert.strictEqual( checks.levelHits( ok ).length, 0 );
	// fixAll: levels first, so the name and order fixes see the closing sections.
	const page = 'Text.<ref>a</ref>\n\n==History==\nx\n\n===External Links===\n{{RCDB|link=x}}\n\n===refs===\n<references />';
	const out = checks.fixAll( page );
	assert.strictEqual( out.text, 'Text.<ref>a</ref>\n\n==History==\nx\n\n==References==\n<references />\n\n==External links==\n{{RCDB|link=x}}\n' );
	assert.deepStrictEqual( out.done, [ 'heading levels', 'heading names', 'section order' ] );
	const r = checks.check( '', page, 2026 );
	const row = r.items.filter( function ( i ) { return i.key === 'levels'; } )[ 0 ];
	assert.ok( row.fixable );
	assert.ok( /always level 2: “External Links” should be level 2, not 3, “refs” should be level 2, not 3\.$/.test( row.line ), row.line );
	assert.ok( r.items.some( function ( i ) { return i.key === 'headings'; } ), 'names row lists level-3 closing headings too' );
} );
t( 'citations: an RCDB citation gets {{RCDB}}, a wiki is flagged', function () {
	const box = '{{Infobox roller coaster\n|country = Denmark\n}}\n';
	const before = box + 'Kamelen is a coaster.\n\n==References==\n<references />\n\n==External links==\n{{Navplate park}}';
	const after = before.replace( 'coaster.', 'coaster.<ref>{{Cite web|url=https://rcdb.com/17032.htm|title=Kamelen}}</ref> It opened in 2019.<ref>[https://en.wikipedia.org/wiki/Tivoli_Gardens Tivoli]</ref>' );
	const r = checks.check( before, after, 2026 );
	const by = {};
	r.items.forEach( function ( i ) { by[ i.key ] = i; } );
	assert.ok( by.rcdb.fixable );
	assert.ok( /the fix adds \{\{RCDB\|link=https:\/\/rcdb\.com\/17032\.htm\}\}/.test( by.rcdb.line ), by.rcdb.line );
	assert.ok( !by.wiki.fixable );
	assert.ok( /“en\.wikipedia\.org”/.test( by.wiki.line ), by.wiki.line );
	assert.strictEqual( by.wiki.origin, 'edit' );
	const out = checks.fixAll( after );
	assert.ok( out.text.indexOf( '==External links==\n{{RCDB|link=https://rcdb.com/17032.htm}}\n{{Navplate park}}' ) !== -1, out.text );
	assert.deepStrictEqual( out.done, [ 'RCDB link' ] );
	// Already linked: flagged, no fix.
	assert.ok( !checks.check( before, out.text, 2026 ).items.filter( function ( i ) { return i.key === 'rcdb'; } )[ 0 ].fixable );
} );
t( 'flags only: trivia, "would be", italics and titles, when the run brought them in', function () {
	const lead = '\'\'\'Kamelen\'\'\' (formerly \'\'Karavanen\'\') is a coaster.\n\n';
	const old = lead + '==History==\nIt was built in \'\'1914\'\'.';
	const added = old + ' It would be moved in the \'\'film\'\' era.\n\n==Trivia==\n* Fun.';
	const keys = function ( r ) { return r.items.map( function ( i ) { return i.key; } ); };
	assert.deepStrictEqual( keys( checks.check( old, old, 2026 ) ), [], 'all old: nothing listed' );
	const r = checks.check( old, added, 2026 );
	assert.deepStrictEqual( keys( r ), [ 'section:Trivia', 'would', 'italics' ] );
	assert.strictEqual( r.fixable, 0 );
	assert.strictEqual( r.count, 3 );
	assert.deepStrictEqual( checks.italicsAfterLead( added ), [ '1914', 'film' ] );
	assert.deepStrictEqual( checks.titleIssues( 'TH13TEEN' ).length, 1 );
	assert.deepStrictEqual( checks.titleIssues( 'RMC Raptor (Cedar Point)' ), [] );
	assert.ok( /ends in “GmbH”/.test( checks.titleIssues( 'Zierer GmbH' )[ 0 ] ) );
	assert.deepStrictEqual( keys( checks.check( '', lead, 2026, lead, 'FLYING DUTCHMAN (Efteling)' ) ), [ 'title0' ] );
	assert.deepStrictEqual( keys( checks.check( lead, lead + 'x', 2026, lead + 'x', 'FLYING DUTCHMAN' ) ), [], 'titles are for new pages' );
} );
t( 'refs: the section goes before External links, in the page\'s own spacing', function () {
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n\n==External links==\n{{RCDB|link=x}}' ),
		'A.<ref>a</ref>\n\n==References==\n<references />\n\n==External links==\n{{RCDB|link=x}}' );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n==External links==\n' ),
		'A.<ref>a</ref>\n==References==\n<references />\n==External links==\n' );
} );
t( 'refs: before the navplates and categories when there are no external links', function () {
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n\n{{Navplate park}}\n[[Category:B]]' ),
		'A.<ref>a</ref>\n\n==References==\n<references />\n\n{{Navplate park}}\n[[Category:B]]' );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>' ), 'A.<ref>a</ref>\n\n==References==\n<references />\n' );
} );
t( 'refs: a section\'s own template stays under its heading (Space Shuttle, Chance Rides product)', function () {
	const tail = '==Completed Attractions==\n{{Attractions by product|Type=Ride}}\n\n[[Category:Products manufactured by Chance Rides]]\n[[Category:Pirate Ship products]]';
	assert.strictEqual( checks.fixRefs( 'It was introduced in 1981.<ref>a</ref>\n\n' + tail ),
		'It was introduced in 1981.<ref>a</ref>\n\n==Completed Attractions==\n{{Attractions by product|Type=Ride}}\n\n==References==\n<references />\n\n' +
		'[[Category:Products manufactured by Chance Rides]]\n[[Category:Pirate Ship products]]' );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n{{Park footer}}\n[[Category:B]]' ), 'A.<ref>a</ref>\n==References==\n<references />\n{{Park footer}}\n[[Category:B]]' );
} );
t( 'refs: a heading with no tag gets the tag under it, not a second heading (Sizzler, Albert Cassely no.2)', function () {
	assert.strictEqual( checks.fixRefs( 'Albert Cassely.<ref>a</ref>\n\n==References==' ), 'Albert Cassely.<ref>a</ref>\n\n==References==\n<references />' );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n== References ==\n\n==External links==\nx' ), 'A.<ref>a</ref>\n== References ==\n<references />\n\n==External links==\nx' );
	assert.strictEqual( checks.refIssue( checks.fixRefs( 'A.<ref>a</ref>\n==Notes==' ) ), null );
} );
t( 'refs: only the missing half is added, and a cited page with both is fine', function () {
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n<references />' ), 'A.<ref>a</ref>\n==References==\n<references />' );
	assert.strictEqual( checks.refIssue( 'A.<ref>a</ref>\n==References==\n{{Reflist}}' ), null );
	assert.strictEqual( checks.refIssue( 'No citations.' ), null );
	assert.strictEqual( checks.refIssue( 'A.<ref>a</ref>\n==References==\n' ).missing, 'tag' );
} );
t( 'refs: a bare tag among the categories or under External links moves up with its heading (Meow Wolf\'s Kaleidoscape)', function () {
	const ext = '==External links==\n{{DRDB|link=x}}\n{{Navplate park}}\n[[Category:A]]\n';
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n\n' + ext + '<references />\n[[Category:B]]' ),
		'A.<ref>a</ref>\n\n==References==\n<references />\n\n' + ext + '[[Category:B]]' );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n\n' + ext + '{{Reflist}}' ),
		'A.<ref>a</ref>\n\n==References==\n{{Reflist}}\n\n' + ext.replace( /\n$/, '' ) );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n\n{{Navplate park}}\n[[Category:A]]\n<references />' ),
		'A.<ref>a</ref>\n\n==References==\n<references />\n\n{{Navplate park}}\n[[Category:A]]' );
	// Already where the section goes: the heading lands on top of it.
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n\n<references />\n{{Navplate park}}' ), 'A.<ref>a</ref>\n\n==References==\n<references />\n{{Navplate park}}' );
	assert.strictEqual( checks.fixRefs( 'A.<ref>a</ref>\n<references />\n\n==External links==\nx' ), 'A.<ref>a</ref>\n==References==\n<references />\n\n==External links==\nx' );
} );
// Driller (Movieland Park) and Unknown (Tivoli Gardens Intamin Half Pipe), 2026-09-24.
const DRILLER = '{{Infobox ride\n|status       = operating\n|opened       = \n|closed       = \n|opening      = 2026\n|cost         = \n}}\nText.';
const TIVOLI = '{{Infobox roller coaster\n|status                = under construction\n|opened                = 2027\n|closed                = \n|replaced              = \n}}\nText.';
t( 'a planned date on an opened ride moves to opened', function () {
	const s = checks.slotIssue( DRILLER, 2026 );
	assert.deepStrictEqual( [ s.from, s.to, s.value, s.drop, s.stale ], [ 'opening', 'opened', '2026', false, false ] );
	assert.strictEqual( checks.fixSlot( DRILLER, 2026 ),
		'{{Infobox ride\n|status       = operating\n|opened       = 2026\n|closed       = \n|opening      =\n|cost         = \n}}\nText.' );
} );
t( 'an opened date on a ride under construction moves to opening', function () {
	// No |opening= line: the key is renamed, "=" kept in its column.
	assert.strictEqual( checks.fixSlot( TIVOLI, 2026 ),
		'{{Infobox roller coaster\n|status                = under construction\n|opening               = 2027\n|closed                = \n|replaced              = \n}}\nText.' );
	assert.strictEqual( core.renameParam( '{{Infobox ride\n|opening=2026\n}}', 'opening', 'opened' ), '{{Infobox ride\n|opened=2026\n}}' );
	assert.strictEqual( checks.slotIssue( TIVOLI.replace( 'under construction', '[[Planned]]' ), 2026 ).to, 'opening' );
} );
t( 'both dates set: the one the status rules out is cleared', function () {
	const both = DRILLER.replace( '|opened       = ', '|opened       = 12 May 2026' );
	assert.strictEqual( checks.slotIssue( both, 2026 ).drop, true );
	assert.ok( /\|opened {7}= 12 May 2026\n/.test( checks.fixSlot( both, 2026 ) ) );
	assert.ok( /\|opening {6}=\n/.test( checks.fixSlot( both, 2026 ) ) );
} );
t( 'a year that contradicts the status is flagged but not fixed', function () {
	const old = TIVOLI.replace( '2027', '2019' );
	assert.strictEqual( checks.slotIssue( old, 2026 ).stale, true );
	assert.strictEqual( checks.fixSlot( old, 2026 ), old );
	const r = checks.check( old, old, 2026 );
	assert.deepStrictEqual( [ r.count, r.fixable, r.slot.fixable, r.slot.origin ], [ 1, 0, false, 'page' ] );
	assert.strictEqual( checks.slotIssue( DRILLER.replace( '2026', 'TBA' ), 2026 ).stale, true );
	assert.strictEqual( checks.slotIssue( DRILLER.replace( '2026', '2030' ), 2026 ).stale, true );
} );
t( 'a status and date that agree are left alone', function () {
	assert.strictEqual( checks.slotIssue( DRILLER.replace( 'operating', 'under construction' ), 2026 ), null );
	assert.strictEqual( checks.slotIssue( TIVOLI.replace( 'under construction', 'operating' ), 2026 ), null );
	// Defunct before it opened is closed, not planned: nothing to move.
	assert.strictEqual( checks.slotIssue( TIVOLI.replace( '|closed                = ', '|closed                = 2028' ), 2026 ), null );
} );
t( 'check and fixAll carry the slot fix', function () {
	const r = checks.check( '', TIVOLI, 2026 );
	assert.deepStrictEqual( [ r.count, r.fixable, r.slot.origin ], [ 1, 1, 'edit' ] );
	const out = checks.fixAll( TIVOLI, 2026 );
	assert.deepStrictEqual( out.done, [ 'opening date field' ] );
	assert.strictEqual( checks.fixSummary( out.done ), 'Fix opening date field' );
} );
t( 'fixAll says what it did, for the summary', function () {
	const out = checks.fixAll( UK + 'On 2nd June.<ref>a</ref>' );
	assert.deepStrictEqual( out.done, [ 'date format', 'references section' ] );
	assert.strictEqual( checks.fixSummary( out.done ), 'Fix date format and references section' );
} );
t( 'a follow-up in the same section skips the greeting', function () {
	const o = { kind: 'revert', user: 'ExampleSpruce', page: 'Sweep\'s Flying Circus', reasonLabel: 'No source or poor-quality source', note: '' };
	assert.strictEqual( core.fallbackDraft( Object.assign( {}, o, { also: 'same' } ) ), 'I\'ve also undone your edit to [[Sweep\'s Flying Circus]], for the same reason.' );
	assert.strictEqual( core.fallbackDraft( Object.assign( {}, o, { also: 'yes' } ) ), 'I\'ve also undone your edit to [[Sweep\'s Flying Circus]] (no source or poor-quality source).' );
	assert.ok( /^Hi ExampleSpruce/.test( core.fallbackDraft( o ) ) );
	const r = { kind: 'redirect', user: 'A', page: 'Luge Métabief', target: 'Luge des Cimes (Métabief)', revision: 4321, reasonLabel: 'Duplicate of an existing article', note: '' };
	assert.ok( core.fallbackDraft( r ).indexOf( '[[Special:PermanentLink/4321|Your version]] is still in the page history' ) !== -1 );
	assert.ok( core.fallbackDraft( Object.assign( {}, r, { revision: 0 } ) ).indexOf( 'Your version is still' ) !== -1 );
	assert.strictEqual( core.fallbackDraft( Object.assign( {}, r, { also: 'yes' } ) ), 'I\'ve also made [[Luge Métabief]] a redirect to [[Luge des Cimes (Métabief)]].' );
} );
t( 'a joined section is named after every page in it', function () {
	assert.strictEqual( core.joinedHeading( [ 'Izzy Wizzy Let\'s Get Dizzy', 'Sweep\'s Flying Circus' ] ),
		'Your edits to Izzy Wizzy Let\'s Get Dizzy and Sweep\'s Flying Circus' );
	assert.strictEqual( core.joinedHeading( [ 'Izzy Wizzy Let\'s Get Dizzy', 'Sweep\'s Flying Circus', 'Soo\'s Sweet Balloon Ride' ] ),
		'Your edits to Izzy Wizzy Let\'s Get Dizzy and 2 other pages' );
	assert.strictEqual( core.joinedHeading( [ 'File:A.jpg', 'File:B.jpg' ] ), 'Your uploads A.jpg and B.jpg' );
} );
t( 'addedLinks lists the sources a run added, archives last', function () {
	const before = 'Poppis is a ride. See https://old.example/x.';
	const after = before + '<ref>{{Cite web |title=Party Dance |url=https://gosetto.com/other-products/party-dance/ |archive-url=http://web.archive.org/web/2026/https://gosetto.com/other-products/party-dance/}}</ref> [https://www.linnanmaki.fi/poppis Park page] https://gosetto.com/other-products/party-dance/';
	const l = checks.addedLinks( before, after );
	assert.deepStrictEqual( l.map( function ( x ) { return [ x.host, x.archive ]; } ),
		[ [ 'gosetto.com', false ], [ 'linnanmaki.fi', false ], [ 'web.archive.org', true ] ] );
	assert.strictEqual( l[ 0 ].url, 'https://gosetto.com/other-products/party-dance/' );
	assert.deepStrictEqual( checks.addedLinks( after, after ), [] );
} );
t( 'no gadget page holds a live subst (saving it would expand it)', function () {
	const fs = require( 'fs' );
	const full = path.join( __dirname, '..', 'Patrol' );
	fs.readdirSync( full ).filter( function ( f ) { return /\.(js|vue|json|css)$/.test( f ); } ).forEach( function ( f ) {
		assert.ok( !/\{\{\s*(safe)?subst:/i.test( fs.readFileSync( path.join( full, f ), 'utf8' ) ), f );
	} );
} );
t( 'no gadget page holds a run of tildes (saving it would sign it)', function () {
	const fs = require( 'fs' );
	[ 'Patrol', 'NeedsWork' ].forEach( function ( dir ) {
		const full = path.join( __dirname, '..', dir );
		fs.readdirSync( full ).filter( function ( f ) { return /\.(js|vue|json|css)$/.test( f ); } ).forEach( function ( f ) {
			const hit = /~{3,}/.exec( fs.readFileSync( path.join( full, f ), 'utf8' ) );
			assert.ok( !hit, dir + '/' + f + ' contains ' + ( hit && hit[ 0 ] ) );
		} );
	} );
} );

// Two patrollers at once, 2026-10-09.
t( 'conflicts: who got there first, and what a later edit means', function () {
	const now = Date.parse( '2026-10-09T12:00:00Z' );
	const at = function ( mins ) { return new Date( now - mins * 60000 ).toISOString(); };
	const run = { pageid: 9, title: 'Kaleidoscape', user: 'ExampleHolly', toRev: 102, firstTime: at( 30 ), lastTime: at( 20 ),
		revs: [ { revid: 101, timestamp: at( 30 ) }, { revid: 102, timestamp: at( 20 ) } ] };
	const waiting = { unpatrolled: { 101: true, 102: true }, patrols: {}, later: [] };
	assert.strictEqual( core.runConflict( run, waiting, 'Alex', now ), null );

	let c = core.runConflict( run, { unpatrolled: {}, patrols: { 101: { user: 'ExampleAdmin', timestamp: at( 3 ) }, 102: { user: 'ExampleAdmin', timestamp: at( 2 ) } } }, 'Alex', now );
	assert.strictEqual( c.kind, 'handled' );
	assert.strictEqual( core.conflictLine( c, run, now ), 'ExampleAdmin patrolled these 2 edits 2 minutes ago.' );
	assert.strictEqual( core.conflictTag( c, run ), 'Patrolled by ExampleAdmin' );
	assert.ok( core.isSettled( c ) );

	c = core.runConflict( run, { unpatrolled: { 102: true }, patrols: { 101: { user: 'ExampleAdmin', timestamp: at( 1 ) } } }, 'Alex', now );
	assert.strictEqual( c.kind, 'partial' );
	assert.strictEqual( core.conflictTag( c, run ), '1 of 2 patrolled by ExampleAdmin' );

	// A rollback patrols with no log entry.
	c = core.runConflict( run, { unpatrolled: {}, patrols: {} }, 'Alex', now );
	assert.strictEqual( c.kind, 'handled' );
	assert.ok( /usually a rollback/.test( core.conflictLine( c, run, now ) ) );
	assert.strictEqual( core.conflictTag( c, run ), 'Patrolled' );

	assert.strictEqual( core.runConflict( run, { missing: true, unpatrolled: {} }, 'Alex', now ).kind, 'deleted' );
	c = core.runConflict( run, { unpatrolled: {}, patrols: { 101: { user: 'Alex', timestamp: at( 5 ) } } }, 'Alex', now );
	assert.ok( c.mine );
	assert.strictEqual( core.conflictLine( c, run, now ), 'You patrolled these 2 edits 5 minutes ago.' );

	// Later edits: someone else's is news, the run's own editor carrying on is "again", yours is nothing.
	c = core.runConflict( run, Object.assign( {}, waiting, { later: [ { revid: 103, user: 'ExampleAdmin', timestamp: at( 1 ) } ] } ), 'Alex', now );
	assert.strictEqual( c.kind, 'edited' );
	assert.ok( !core.isSettled( c ) );
	assert.strictEqual( core.conflictTag( c, run ), '' );
	assert.strictEqual( core.conflictLine( c, run, now ), 'ExampleAdmin edited the page 1 minute ago, after this change.' );
	assert.strictEqual( core.runConflict( run, Object.assign( {}, waiting, { later: [ { revid: 103, user: 'ExampleHolly', timestamp: at( 0 ) } ] } ), 'Alex', now ).kind, 'again' );
	assert.strictEqual( core.runConflict( run, Object.assign( {}, waiting, { later: [ { revid: 103, user: 'Alex', timestamp: at( 0 ) } ] } ), 'Alex', now ), null );

	// Gone, unpatrolled by anyone, and past 90 days: it aged out.
	const old = { toRev: 5, revs: [ { revid: 5, timestamp: new Date( now - 91 * 86400000 ).toISOString() } ] };
	assert.strictEqual( core.runConflict( old, { unpatrolled: {}, patrols: {} }, 'Alex', now ).kind, 'expired' );

	assert.notStrictEqual( core.conflictKey( { kind: 'partial', count: 1, user: 'L', timestamp: 'a' } ), core.conflictKey( { kind: 'handled', count: 2, user: 'L', timestamp: 'b' } ) );
	assert.strictEqual( core.sinceLabel( at( 0.5 ), now ), 'just now' );
	assert.strictEqual( core.sinceLabel( at( 125 ), now ), '2 hours ago' );
} );

// ── coordinates ─────────────────────────────────────────────────────────────
t( 'coordinates: added, moved, unchanged, removed, and past locations by park', function () {
	const before = '{{Infobox roller coaster\n|park=[[Walibi Holland]]\n|coord_lat=52.4389\n|coord_long=5.7660\n}}\n' +
		'{{Infobox past\n|park=[[Six Flags Holland|Six Flags]]\n|coord_lat=52.43\n|coord_long=5.76\n}}\n' +
		'{{Infobox past\n|park=Dreamland\n|coord_lat=51.38\n|coord_long=1.38\n}}';
	const after = '{{Infobox roller coaster\n|park=[[Walibi Holland]]\n|coord_lat=52.4392\n|coord_long=5.7660\n}}\n' +
		'{{Infobox past\n|park=[[Six Flags Holland|Six Flags]]\n|coord_lat=52.430\n|coord_long=5.76\n}}\n' +
		'{{Infobox past\n|park=Dreamland\n}}\n' +
		'{{Infobox past\n|park=Battersea\n|coord_lat=51.48\n|coord_long=abc\n}}';
	const rows = core.coordChanges( before, after );
	assert.deepStrictEqual( rows.map( function ( r ) { return r.key + ' ' + r.kind; } ),
		[ 'main#1 moved', 'past:battersea#1 added', 'past:dreamland#1 removed' ] );
	assert.strictEqual( rows[ 0 ].type, 'coaster' );
	assert.strictEqual( rows[ 0 ].metres, 33 );
	assert.strictEqual( rows[ 1 ].after, null, 'an unreadable value has no point' );
	assert.strictEqual( rows[ 1 ].afterText, '51.48, abc' );
	assert.strictEqual( rows[ 1 ].type, 'coaster', 'a past location takes the main type' );
	assert.strictEqual( rows[ 2 ].park, 'Dreamland' );
	assert.deepStrictEqual( rows[ 2 ].before, { lat: 51.38, lon: 1.38 } );

	// A new page: every coordinate is added; a water slide gets the slide fill.
	const fresh = core.coordChanges( '', '{{Infobox water slide\n|coord_lat=-33.9\n|coord_long=151.2\n}}' );
	assert.strictEqual( fresh.length, 1 );
	assert.strictEqual( fresh[ 0 ].kind, 'added' );
	assert.strictEqual( fresh[ 0 ].type, 'slide' );
	assert.deepStrictEqual( core.coordChanges( '{{Infobox ride\n|name=A\n}}', '{{Infobox ride\n|name=B\n}}' ), [] );
	assert.strictEqual( core.coordChanges( '', '{{Infobox ride\n|coord_lat=95\n|coord_long=0\n}}' )[ 0 ].after, null, 'out of range' );

	assert.strictEqual( core.distanceLabel( 35 ), '35 m' );
	assert.strictEqual( core.distanceLabel( 1234 ), '1.2 km' );
	assert.strictEqual( core.distanceLabel( 152000 ), '152 km' );
} );

t( 'an Other reason uses the patroller\'s words in the fallback draft', function () {
	const o = { kind: 'revert', user: 'A', page: 'Kettingmolen', reasonLabel: 'Other', why: 'it repeats the History section', note: '' };
	assert.ok( core.fallbackDraft( o ).indexOf( '(it repeats the History section)' ) !== -1 );
	assert.strictEqual( core.fallbackDraft( Object.assign( {}, o, { also: 'yes' } ) ), 'I\'ve also undone your edit to [[Kettingmolen]] (it repeats the History section).' );
	assert.ok( core.fallbackDraft( Object.assign( {}, o, { why: '' } ) ).indexOf( '(other)' ) !== -1 );
	const d = { kind: 'delete', user: 'A', page: 'Luge', reasonLabel: 'Other', why: 'it copies the press release', note: '' };
	assert.ok( core.fallbackDraft( d ).indexOf( 'I\'ve deleted [[Luge]] (it copies the press release).' ) !== -1 );
	assert.strictEqual( core.fallbackDraft( Object.assign( {}, d, { also: 'yes' } ) ), 'I\'ve also removed [[Luge]] (it copies the press release).' );
	assert.strictEqual( core.fallbackDraft( Object.assign( {}, d, { also: 'yes', why: '' } ) ), 'I\'ve also removed [[Luge]].' );
} );

t( 'Rename runs gather into one batch per person, split by a 30-minute gap', () => {
	const rev = ( revid, page, user, t, comment, tags ) => ( { type: 'edit', revid, old_revid: revid - 1, pageid: page, ns: 0,
		title: 'P' + page, user, timestamp: t, comment, tags: tags || [], oldlen: 0, newlen: 1 } );
	const runs = core.groupRuns( [
		rev( 10, 1, 'Ann', '2026-11-28T10:00:00Z', 'Corrected the name from Heinz Fahtz to Heinz Fähtz, with Rename' ),
		rev( 11, 2, 'Ann', '2026-11-28T10:01:00Z', 'Corrected the manufacturer’s name to Heinz Fähtz, with Rename' ),
		rev( 12, 3, 'Ann', '2026-11-28T10:20:00Z', 'Links and categories use the corrected names', [ 'rename' ] ),
		rev( 13, 4, 'Ann', '2026-11-28T12:00:00Z', 'Renamed Aqua Tube to Spiral Tube, with Rename' ),
		rev( 14, 5, 'Ann', '2026-11-28T10:02:00Z', 'Fixed a typo' ),
		rev( 15, 6, 'Bob', '2026-11-28T10:03:00Z', 'Renamed A to B, with Rename' )
	] );
	const g = core.groupBatches( runs );
	assert.deepStrictEqual( g.runs.map( ( r ) => r.title ), [ 'P5' ] );
	const ann = g.batches.filter( ( b ) => b.user === 'Ann' ).sort( ( a, b ) => a.firstTime < b.firstTime ? -1 : 1 );
	assert.strictEqual( ann.length, 2 );
	assert.deepStrictEqual( ann[ 0 ].runs.map( ( r ) => r.title ), [ 'P1', 'P2', 'P3' ] );
	assert.strictEqual( ann[ 0 ].title, '3 pages' );
	assert.deepStrictEqual( ann[ 0 ].names, [ 'Heinz Fahtz → Heinz Fähtz' ] );
	assert.strictEqual( ann[ 0 ].revs.length, 3 );
	assert.strictEqual( ann[ 1 ].title, 'P4' );
	assert.ok( g.batches.some( ( b ) => b.user === 'Bob' ) );
} );

t( 'reverting a batch: edits newest first, then moves newest first, back to the old titles', () => {
	const batch = {
		runs: [
			{ key: 'a', title: 'Heinz Fähtz', lastTime: '2026-11-28T10:05:00Z' },
			{ key: 'b', title: 'Twister (Heinz Fähtz product)', lastTime: '2026-11-28T10:01:00Z' },
			{ key: 'c', title: 'Category:Twister (Heinz Fähtz product)', lastTime: '2026-11-28T10:03:00Z' },
			{ key: 'd', title: 'Blue Hawaii', lastTime: '2026-11-28T10:20:00Z' }
		]
	};
	const moves = [
		{ from: 'Heinz Fahtz', to: 'Heinz Fähtz' },
		{ from: 'Twister (Heinz Fahtz product)', to: 'Twister (Heinz Fähtz product)' },
		{ from: 'Category:Twister (Heinz Fahtz product)', to: 'Category:Twister (Heinz Fähtz product)' }
	];
	const p = core.revertPlan( batch, moves );
	assert.deepStrictEqual( p.undo.map( ( r ) => r.key ), [ 'd', 'a', 'c', 'b' ] );
	assert.deepStrictEqual( p.back.map( ( m ) => m.to ), [ 'Category:Twister (Heinz Fähtz product)', 'Twister (Heinz Fähtz product)', 'Heinz Fähtz' ] );
	assert.deepStrictEqual( p.categories, [ 'Category:Twister (Heinz Fähtz product)' ] );
	assert.deepStrictEqual( p.titles, [ 'Heinz Fahtz', 'Twister (Heinz Fahtz product)', 'Category:Twister (Heinz Fahtz product)', 'Blue Hawaii' ] );
} );

t( 'a move Rename made is recognised by its tag or its summary', () => {
	assert.ok( core.isRenameMove( { comment: 'Corrected the name from A to B, with Rename', tags: [] } ) );
	assert.ok( core.isRenameMove( { comment: 'Misspelled title', tags: [ 'rename' ] } ) );
	assert.ok( !core.isRenameMove( { comment: 'Misspelled title', tags: [] } ) );
} );

console.log( `\n${ pass } passed, ${ fail } failed` );
process.exit( fail ? 1 : 0 );
