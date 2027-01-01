/*
 * Offline checks for rename-wikitext.js, against real articles (fixtures/,
 * saved from the wiki on 2026-10-16): Sydney Action Park and its slides the
 * day the park reopened under its new name, plus three articles that were
 * already renamed by hand, as the shapes to match.
 *
 * Run:  node Gadgets/Rename-harness/wikitext_tests.js
 *
 * On the wiki relocate-wikitext.js is listed on this gadget's line, so
 * require( './relocate-wikitext.js' ) resolves; here it is redirected to
 * Relocate's copy. The new slide names are made up: the park hasn't
 * published them.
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
const wt = require( '../Rename/rename-wikitext.js' );

const F = ( name ) => fs.readFileSync( path.join( __dirname, 'fixtures', name + '.wikitext' ), 'utf8' );
const AQUA = F( 'Aqua_Tube_(Raging_Waters_Sydney)' );
const RUSH = F( '360_Rush' );
const BREAKERS = F( 'Breakers' );
const PARK = F( 'Sydney_Action_Park' );
const BERMUDA = F( 'Bermuda_Triangle_(Sea_World)' );
const BAKUNAWA = F( 'Bakunawa' );
const BARNYARD = F( 'Barnyard_Coaster' );

let passed = 0;
let failed = 0;
function check( name, fn ) {
	try {
		fn();
		passed++;
		console.log( 'ok   ' + name );
	} catch ( e ) {
		failed++;
		console.log( 'FAIL ' + name + '\n     ' + e.message.split( '\n' ).join( '\n     ' ) );
	}
}

// Every line of `a` that isn't in `b`, in order: what an edit added.
function added( before, after ) {
	const old = new Set( before.split( '\n' ) );
	return after.split( '\n' ).filter( ( l ) => !old.has( l ) );
}

const SOURCE = { url: 'https://www.ausleisure.com.au/news/rebranded-and-transformed-sydney-action-park-to-welcome-guests-from-tomorrow',
	title: 'Rebranded and transformed Sydney Action Park to welcome guests from tomorrow',
	website: 'Australasian Leisure Management', date: '2026-09-25', accessDate: '2026-10-16' };
const AT_PARK = { newName: 'Spiral Tube', date: '26 September 2026', reason: 'as part of the park’s rebrand',
	source: SOURCE, park: { from: 'Raging Waters Sydney', to: 'Sydney Action Park' } };

// ── reading ────────────────────────────────────────────────────────────────

check( 'reads the name, opening date and park link', () => {
	const a = wt.readAttraction( AQUA );
	assert.strictEqual( a.name, 'Aqua Tube' );
	assert.strictEqual( a.opened, '12 December 2013' );
	assert.deepStrictEqual( [ a.park.target, a.park.label ], [ 'Raging Waters Sydney', 'Raging Waters Sydney' ] );
	assert.strictEqual( a.placeholder, false );
} );

check( 'an article already renamed reads its newest name, not |name=', () => {
	assert.strictEqual( wt.readAttraction( BERMUDA ).name, 'Bermuda Triangle' );
	assert.strictEqual( wt.readAttraction( BAKUNAWA ).name, 'Bakunawa' );
} );

check( 'a {{Placeholder title}} article says so', () => {
	assert.strictEqual( wt.readAttraction( '{{Placeholder title}}\n' + AQUA ).placeholder, true );
} );

check( 'the park’s current name comes from its newest name slot', () => {
	assert.strictEqual( wt.readParkName( PARK, 'Sydney Action Park' ), 'Sydney Action Park' );
	assert.strictEqual( wt.readParkName( '', 'Zolotaya Bukhta (Gelendzhik)' ), 'Zolotaya Bukhta' );
} );

check( 'dates: the year for the infobox, the phrase for the sentence', () => {
	assert.deepStrictEqual( wt.readDate( '26 September 2026' ), { year: '2026', phrase: 'On 26 September 2026' } );
	assert.deepStrictEqual( wt.readDate( 'September 26, 2026' ), { year: '2026', phrase: 'On 26 September 2026' } );
	assert.deepStrictEqual( wt.readDate( 'september 2026' ), { year: '2026', phrase: 'In September 2026' } );
	assert.deepStrictEqual( wt.readDate( '2026-09-26' ), { year: '2026', phrase: 'On 26 September 2026' } );
	assert.deepStrictEqual( wt.readDate( '2026' ), { year: '2026', phrase: 'In 2026' } );
	assert.strictEqual( wt.readDate( 'last summer' ), null );
} );

// ── the infobox ────────────────────────────────────────────────────────────

check( 'a first rename: |name= stays as slot 1, dated from the opening year', () => {
	const r = wt.renameArticle( AQUA, AT_PARK );
	assert.ok( r.text.indexOf( [
		'|name         = Aqua Tube',
		'|name1From    = 2013',
		'|name1To      = 2026',
		'|name2        = Spiral Tube',
		'|name2From    = 2026',
		'|name2To      = present',
		'|park         = [[Sydney Action Park]]',
		'|location     = Prospect, New South Wales'
	].join( '\n' ) ) !== -1, r.text.slice( 0, 500 ) );
	assert.strictEqual( r.park, true );
} );

check( 'a second rename adds the next slot and leaves a To already written', () => {
	const r = wt.renameArticle( BERMUDA, { newName: 'Alien Escape', date: '2026' } );
	assert.deepStrictEqual( r.names, [ 'name3 = Alien Escape', 'name3From = 2026', 'name3To = present' ] );
	assert.ok( r.text.indexOf( '|name2To      = 2010\n|name3        = Alien Escape\n' ) !== -1 );
} );

check( 'a To of "present" is closed off', () => {
	const r = wt.renameArticle( BAKUNAWA, { newName: 'Purple Serpent', date: '2027' } );
	assert.deepStrictEqual( r.names, [ 'name2To = 2027', 'name3 = Purple Serpent', 'name3From = 2027', 'name3To = present' ] );
	assert.ok( r.text.indexOf( '|name2To      = 2027\n' ) !== -1 );
} );

check( 'nothing else in the infobox moves', () => {
	const r = wt.renameArticle( AQUA, Object.assign( {}, AT_PARK, { sentence: false } ) );
	const extra = added( AQUA, r.text );
	assert.deepStrictEqual( extra.filter( ( l ) => l[ 0 ] === '|' ), [
		'|name1From    = 2013', '|name1To      = 2026', '|name2        = Spiral Tube', '|name2From    = 2026',
		'|name2To      = present', '|park         = [[Sydney Action Park]]'
	] );
} );

check( 'the park link is left alone without the option', () => {
	const r = wt.renameArticle( AQUA, Object.assign( {}, AT_PARK, { park: null } ) );
	assert.ok( r.text.indexOf( '|park         = [[Raging Waters Sydney]]' ) !== -1 );
	assert.ok( r.text.indexOf( 'located at [[Raging Waters Sydney]] in Prospect' ) !== -1 );
	assert.strictEqual( r.park, false );
} );

check( 'refuses a page it can’t read, and a name that didn’t change', () => {
	assert.strictEqual( wt.renameArticle( 'Just prose.', AT_PARK ).error, 'noinfobox' );
	assert.strictEqual( wt.renameArticle( AQUA, Object.assign( {}, AT_PARK, { newName: 'aqua tube' } ) ).error, 'samename' );
	assert.strictEqual( wt.renameArticle( AQUA, Object.assign( {}, AT_PARK, { date: 'soon' } ) ).error, 'nodate' );
} );

// ── the first line ─────────────────────────────────────────────────────────

check( 'the first line: new name in bold, old one after it, park linked as it is now', () => {
	const r = wt.renameArticle( AQUA, AT_PARK );
	assert.ok( r.lead.after.indexOf( "'''Spiral Tube''' (formerly '''Aqua Tube''') is a [[WhiteWater West]]" ) === 0, r.lead.after );
	assert.ok( r.lead.after.indexOf( 'water slide located at [[Sydney Action Park]] in Prospect' ) !== -1 );
	// The second paragraph, about the slide tower, is not the lead.
	assert.ok( r.text.indexOf( 'The ride shares a slide tower with [[Typhoon (Raging Waters Sydney)|Typhoon]]' ) !== -1 );
} );

check( '"The Breakers" in the infobox finds "The Breakers" in bold', () => {
	const r = wt.renameArticle( BREAKERS, { newName: 'Breakers Rapids', date: '2026' } );
	assert.ok( r.lead.after.indexOf( "'''Breakers Rapids''' (formerly '''The Breakers''') are a set of 4" ) === 0, r.lead.after );
	assert.ok( r.paragraph.indexOf( 'In 2026, The Breakers were renamed Breakers Rapids.' ) === 0, r.paragraph );
} );

check( 'an earlier "formerly known as" gains the old name, newest first', () => {
	const r = wt.renameArticle( BERMUDA, { newName: 'Alien Escape', date: '2026' } );
	assert.ok( r.lead.after.indexOf( "'''Alien Escape''', formerly known as '''Bermuda Triangle''' and '''Lasseter's Lost Mine''', was a" ) === 0, r.lead.after );
	const twice = wt.renameLead( "'''C''' (formerly '''B''' and '''A''') is a ride.", 'C', 'D' );
	assert.strictEqual( twice.text, "'''D''' (formerly '''C''', '''B''' and '''A''') is a ride." );
} );

check( 'a lead that doesn’t bold the name is left as it is, and says so', () => {
	const text = AQUA.replace( "'''Aqua Tube''' is", 'This is' );
	const r = wt.renameArticle( text, Object.assign( {}, AT_PARK, { park: null } ) );
	assert.strictEqual( r.lead, null );
	assert.ok( r.text.indexOf( 'This is a [[WhiteWater West]]' ) !== -1 );
} );

check( 'a file line before the lead is skipped', () => {
	const r = wt.renameArticle( BAKUNAWA, { newName: 'Purple Serpent', date: '2027' } );
	assert.ok( r.lead.before.indexOf( "'''Bakunawa''' is a [[steel]]" ) === 0, r.lead.before );
	assert.ok( r.text.indexOf( "[[File:Bakunawa's spire.jpg|thumb|A view of Bakunawa's helix/spiral from the Safari]]\n'''Purple Serpent'''" ) !== -1 );
} );

check( 'an infobox past block before the lead is skipped too', () => {
	const r = wt.renameArticle( BARNYARD, { newName: 'Barn Coaster', date: '2021' } );
	assert.ok( r.lead.after.indexOf( "'''Barn Coaster''' (formerly '''Barnyard Coaster''') was a [[steel]]" ) === 0, r.lead.after );
	// The names it had at past parks stay in their own blocks.
	assert.ok( r.text.indexOf( '|closed       = 2018\n|name         = Renegade\n}}' ) !== -1 );
} );

// ── the sentence ───────────────────────────────────────────────────────────

check( 'the sentence: date, old name, new name, reason, and the source as a ref', () => {
	const r = wt.renameArticle( AQUA, AT_PARK );
	assert.strictEqual( r.paragraph, 'On 26 September 2026, Aqua Tube was renamed Spiral Tube as part of the park’s rebrand.' +
		'<ref>{{Cite web |date=2026-09-25 |title=Rebranded and transformed Sydney Action Park to welcome guests from tomorrow' +
		' |url=' + SOURCE.url + ' |access-date=2026-10-16 |website=Australasian Leisure Management}}</ref>' );
} );

check( 'a pair of slides "were" renamed', () => {
	const r = wt.renameArticle( RUSH, { newName: 'Loop Rush', date: '2026' } );
	assert.ok( r.paragraph.indexOf( 'In 2026, 360 Rush were renamed Loop Rush.' ) === 0, r.paragraph );
} );

check( 'with no History section it closes the opening text, before References', () => {
	const r = wt.renameArticle( AQUA, AT_PARK );
	assert.strictEqual( r.where, 'intro' );
	assert.ok( r.text.indexOf( 'which splash riders.\n\nOn 26 September 2026, Aqua Tube was renamed' ) !== -1 );
	assert.ok( r.text.indexOf( '</ref>\n\n==References==\n<references />{{Navplate park}}' ) !== -1 );
} );

check( 'with a History section it goes at the end of it', () => {
	const r = wt.renameArticle( BAKUNAWA, { newName: 'Purple Serpent', date: '2027' } );
	assert.strictEqual( r.where, 'history' );
	assert.ok( /archive-date=2026-10-13}}<\/ref> ?\n\nIn 2027, Bakunawa was renamed Purple Serpent\.\n\n== Etymology ==/.test( r.text ) );
} );

check( 'the sentence can be left out', () => {
	const r = wt.renameArticle( AQUA, Object.assign( {}, AT_PARK, { sentence: false } ) );
	assert.strictEqual( r.paragraph, '' );
	assert.ok( r.text.indexOf( 'renamed' ) === -1 );
} );

check( 'a source needs its address and title', () => {
	assert.strictEqual( wt.sourceProblem( { url: '', title: '' } ), '' );
	assert.strictEqual( wt.sourceProblem( { url: '', title: 'X' } ), 'Add the source’s address.' );
	assert.strictEqual( wt.sourceProblem( { url: 'example.com', title: 'X' } ), 'The address should start with https://.' );
	assert.strictEqual( wt.sourceProblem( { url: 'https://example.com/a', title: '' } ), 'Add the source’s title, as the page itself gives it.' );
} );

// ── titles and the park page ───────────────────────────────────────────────

check( 'titles: the bare name, then "Name (Park)"', () => {
	assert.deepStrictEqual( wt.suggestTitles( 'spiral tube', 'Sydney Action Park' ), [ 'Spiral tube', 'Spiral tube (Sydney Action Park)' ] );
	assert.deepStrictEqual( wt.suggestTitles( '', 'X' ), [] );
} );

check( 'the park table: rows relabelled and put back A–Z, other cells untouched', () => {
	const r = wt.renameRows( PARK, [
		{ from: 'Aqua Tube (Raging Waters Sydney)', to: 'Spiral Tube', name: 'Spiral Tube' },
		{ from: 'Typhoon (Raging Waters Sydney)', to: 'Abyss (Sydney Action Park)', name: 'Abyss' }
	] );
	// Listed in the order the page had them.
	assert.deepStrictEqual( r.changes.map( ( c ) => c.before + ' → ' + c.after ), [
		'[[Aqua Tube (Raging Waters Sydney)|Aqua Tube]] → [[Spiral Tube]]',
		'[[Typhoon (Raging Waters Sydney)|Typhoon]] → [[Abyss (Sydney Action Park)|Abyss]]'
	] );
	assert.strictEqual( r.resorted, true );
	// The Name cell is the line after each |-.
	const order = r.text.match( /^\|-\n(.*)$/gm ).map( ( l ) => l.slice( 3 ).replace( /^\| ?/, '' ) );
	assert.deepStrictEqual( order.slice( 0, 4 ), [ '[[360 Rush]]', '[[Abyss (Sydney Action Park)|Abyss]]',
		'[[Bombora (Raging Waters Sydney)|Bombora]]', '[[Breakers]]' ] );
	assert.strictEqual( order[ order.indexOf( '[[Spiral Tube]]' ) + 1 ], '[[T5]]' );
	// Each row moved whole, with its own spacing.
	assert.ok( r.text.indexOf( '|-\n| [[Spiral Tube]]\n| [[WhiteWater West]]\n|[[Tube]]\n| {{N/A}}\n| 2013\n|-\n|[[T5]]' ) !== -1 );
	assert.strictEqual( added( PARK, r.text ).length, 2 );
} );

check( 'a table that wasn’t A–Z keeps its order', () => {
	const table = '{| class="wikitable"\n! Name !! Opened\n|-\n| [[Zed]] || 2001\n|-\n| [[Alpha]] || 1999\n|}';
	const r = wt.renameRows( table, [ { from: 'Alpha', to: 'Aaron', name: 'Aaron' } ] );
	assert.strictEqual( r.text, '{| class="wikitable"\n! Name !! Opened\n|-\n| [[Zed]] || 2001\n|-\n| [[Aaron]] || 1999\n|}' );
	assert.strictEqual( r.resorted, false );
} );

check( 'only the Name cell changes: a link in another column stays', () => {
	const table = '{| class="wikitable"\n! Name !! Fate\n|-\n| [[Alpha]] || Replaced by [[Beta]]\n|-\n| [[Beta]]<ref>x</ref> || {{Unknown}}\n|}';
	const r = wt.renameRows( table, [ { from: 'Beta', to: 'Gamma', name: 'Gamma' } ] );
	assert.ok( r.text.indexOf( 'Replaced by [[Beta]]' ) !== -1 );
	assert.ok( r.text.indexOf( '| [[Gamma]]<ref>x</ref> || {{Unknown}}' ) !== -1, r.text );
} );

check( 'mentions: the links on a page still going to the old title', () => {
	assert.deepStrictEqual( wt.mentions( BREAKERS, 'Aqua Tube (Raging Waters Sydney)' ),
		[ '[[Aqua Tube (Raging Waters Sydney)|Aqua Tube]]' ] );
	assert.deepStrictEqual( wt.mentions( '<!-- [[Aqua Tube]] -->', 'Aqua Tube' ), [] );
} );

check( 'relabel: links showing the old name take the new one; other words stay', () => {
	const renames = [ { from: 'Typhoon (Raging Waters Sydney)', to: 'Tornado (Sydney Action Park)', oldName: 'Typhoon', name: 'Tornado' },
		{ from: 'Breakers', to: 'Breakers Rapids', oldName: 'The Breakers', name: 'Breakers Rapids' } ];
	const r = wt.relabel( 'With [[Typhoon (Raging Waters Sydney)|Typhoon]], [[Breakers]], ' +
		'[[Typhoon (Raging Waters Sydney)|the blue one]] and [[Breakers#Layout|Breakers]]. <!-- [[Breakers]] -->', renames );
	assert.strictEqual( r.text, 'With [[Tornado (Sydney Action Park)|Tornado]], [[Breakers Rapids]], ' +
		'[[Tornado (Sydney Action Park)|the blue one]] and [[Breakers Rapids#Layout|Breakers Rapids]]. <!-- [[Breakers]] -->' );
	assert.strictEqual( r.changes.length, 4 );
} );

// ── the park itself ────────────────────────────────────────────────────────
// RAGING is the park as it was before Beau moved it (rev 481867).

const RAGING = F( 'Raging_Waters_Sydney' );
const BOMBORA = F( 'Bombora_(Raging_Waters_Sydney)' );
const NEW_PARK = { newName: 'Sydney Action Park', date: '26 September 2026', reason: 'after its sale to the Eddy Group',
	source: SOURCE };

check( 'a park reads its name; an article without a park infobox says so', () => {
	assert.deepStrictEqual( wt.readPark( RAGING ), { name: 'Raging Waters Sydney', placeholder: false } );
	assert.strictEqual( wt.readPark( AQUA ).error, 'noinfobox' );
} );

check( 'renaming the park: next slot, |name= kept in step, lead, sentence in History', () => {
	const r = wt.renamePark( RAGING, NEW_PARK );
	assert.deepStrictEqual( r.names, [ 'name2To = 2026', 'name3 = Sydney Action Park', 'name3From = 2026',
		'name3To = present', 'name = Sydney Action Park' ] );
	assert.ok( r.text.indexOf( [
		'|name2        = Raging Waters Sydney',
		'|name2From    = 2019',
		'|name2To      = 2026',
		'|name3        = Sydney Action Park',
		'|name3From    = 2026',
		'|name3To      = present',
		'|logo         = Raging Waters Sydney Logo.png'
	].join( '\n' ) ) !== -1, r.text.slice( 0, 400 ) );
	assert.ok( r.text.indexOf( '|name         = Sydney Action Park\n' ) !== -1 );
	assert.ok( r.text.indexOf( "'''Sydney Action Park''' (formerly '''Raging Waters Sydney''') is a water park located in" ) !== -1 );
	assert.strictEqual( r.where, 'history' );
	assert.ok( r.paragraph.indexOf( 'On 26 September 2026, Raging Waters Sydney was renamed Sydney Action Park after its sale to the Eddy Group.<ref>' ) === 0 );
	const at = r.text.indexOf( r.paragraph );
	assert.ok( at > r.text.indexOf( 'managed directly by Parques Reunidos' ) && at < r.text.indexOf( '==Operating water slides==' ) );
	assert.strictEqual( r.park, false, 'a park has no park link of its own' );
} );

check( 'a park named only by |name= keeps it as slot 1, dated from the opening year', () => {
	const r = wt.renamePark( '{{Infobox amusement park\n|name = Old Park\n|opened = 1990\n}}\n\'\'\'Old Park\'\'\' is a park.',
		{ newName: 'New Park', date: '2026', sentence: false } );
	assert.deepStrictEqual( r.names, [ 'name1From = 1990', 'name1To = 2026', 'name2 = New Park', 'name2From = 2026', 'name2To = present' ] );
	assert.ok( /\|name = Old Park\n/.test( r.text ) );
} );

check( 'an attraction keeping its name: infobox and first line link the park as it is now, the rest stays', () => {
	const r = wt.relinkArticle( BOMBORA, { from: [ 'Raging Waters Sydney', 'Wet\'n\'Wild Sydney' ], to: 'Sydney Action Park' } );
	assert.strictEqual( r.park, true );
	assert.ok( r.text.indexOf( '|park         = [[Sydney Action Park]]\n' ) !== -1 );
	assert.ok( r.lead.after.indexOf( 'water slide located at [[Sydney Action Park]] in Prospect' ) !== -1 );
	assert.ok( r.text.indexOf( '|title=ProSlide - Raging Waters Sydney |' ) !== -1, 'a citation title is not a link' );
	assert.deepStrictEqual( added( BOMBORA, r.text ).length, 2 );
	const none = wt.relinkArticle( BOMBORA, { from: 'Elsewhere', to: 'Sydney Action Park' } );
	assert.strictEqual( none.text, BOMBORA );
	assert.strictEqual( none.lead, null );
} );

check( 'requalify: "Name (Old park)" takes the park’s new name; other titles don’t move', () => {
	const names = [ 'Raging Waters Sydney', 'Wet\'n\'Wild Sydney', 'Raging Waters Sydney' ];
	assert.strictEqual( wt.requalify( 'Bombora (Raging Waters Sydney)', names, 'Sydney Action Park' ), 'Bombora (Sydney Action Park)' );
	assert.strictEqual( wt.requalify( 'Bombora (raging waters sydney)', names, 'Sydney Action Park' ), 'Bombora (Sydney Action Park)' );
	assert.strictEqual( wt.requalify( 'Breakers', names, 'Sydney Action Park' ), '' );
	assert.strictEqual( wt.requalify( 'Mirabilandia (Italy)', names, 'Sydney Action Park' ), '' );
	// A park title's own qualifier isn't part of its name.
	assert.strictEqual( wt.requalify( 'Log Flume (Adventureland)', [ 'Adventureland (USA-Iowa)' ], 'Adventure Iowa' ),
		'Log Flume (Adventure Iowa)' );
} );

// ── a name that was wrong ────────────────────────────────────────────────

const REEF = '{{Infobox water slide\n|image        = Cyclone (The Wave Coventry).jpg\n|name         = The Reef\n' +
	'|park         = [[The Wave Coventry]]\n|opened       = 19 October 2019\n}}\n\n' +
	"'''The Reef''' is a [[Vortex Aquatic Structures]] [[water play structure]] located at [[The Wave Coventry]].\n";

check( 'correction: an article that already has the right name comes back unchanged (Reef, as saved on the wiki)', () => {
	const r = wt.renameArticle( REEF, { newName: 'The Reef', correction: true } );
	assert.strictEqual( r.text, REEF );
	assert.deepStrictEqual( r.names, [] );
	assert.strictEqual( r.lead, null );
	assert.strictEqual( r.leadSame, true );
	assert.strictEqual( r.paragraph, '' );
} );

check( 'correction: the name changes where it is, with no past name, date or sentence', () => {
	const old = REEF.replace( /The Reef/g, 'Reef' );
	const r = wt.renameArticle( old, { newName: 'The Reef', correction: true } );
	assert.strictEqual( r.text, REEF );
	assert.deepStrictEqual( r.names, [ 'name = The Reef' ] );
	assert.ok( !/name\d|formerly|renamed/.test( r.text ), r.text );
} );

check( 'correction: only the capitals can change, which a rename would refuse', () => {
	const r = wt.renameArticle( REEF, { newName: 'The REEF', correction: true } );
	assert.ok( r.text.indexOf( "'''The REEF''' is a" ) !== -1 );
	assert.ok( r.text.indexOf( '|name         = The REEF\n' ) !== -1 );
	assert.strictEqual( wt.renameArticle( REEF, { newName: 'The REEF', date: '2026' } ).error, 'samename' );
} );

check( 'correction: a lead that says "The" outside the bold doesn’t say it twice', () => {
	const old = "{{Infobox ride\n|name = Reef\n}}\n\nThe '''Reef''' is a ride.\n";
	const r = wt.renameArticle( old, { newName: 'The Reef', correction: true } );
	assert.ok( r.text.indexOf( "\n'''The Reef''' is a ride." ) !== -1, r.text );
} );

check( 'correction: a renamed article corrects its current slot, and earlier names stay', () => {
	const old = "{{Infobox ride\n|name = Aqua\n|name1From = 2013\n|name1To = 2026\n|name2 = Spirl\n|name2From = 2026\n|name2To = present\n}}\n\n" +
		"'''Spirl''' (formerly '''Aqua''') is a ride.\n";
	const r = wt.renameArticle( old, { newName: 'Spiral', correction: true } );
	assert.ok( /\|name2 = Spiral\n/.test( r.text ), r.text );
	assert.ok( /\|name = Aqua\n/.test( r.text ) );
	assert.ok( !/name3/.test( r.text ) );
	assert.ok( r.text.indexOf( "'''Spiral''' (formerly '''Aqua''') is a ride." ) !== -1, r.text );
} );

check( 'correction: a park article works the same way', () => {
	const old = "{{Infobox water park\n|name = Wave Coventry\n}}\n\n'''Wave Coventry''' is a water park.\n";
	const r = wt.renamePark( old, { newName: 'The Wave Coventry', correction: true } );
	assert.ok( r.text.indexOf( '|name = The Wave Coventry\n' ) !== -1 && r.text.indexOf( "'''The Wave Coventry''' is a water park." ) !== -1 );
} );

// ── products and manufacturers ──────────────────────────────────────────────
// Heinz Fähtz and its products as saved 2026-11-28, wound back to the
// "Heinz Fahtz" spelling the wiki had until 12 November 2026, and Nautilus
// wound back to the "Nautlius" title it had until 8 September 2026.

const FAHTZ = ( name ) => F( name ).replace( /Fähtz/g, 'Fahtz' );
const MAKER = FAHTZ( 'Heinz_Fähtz' );
const TWISTER = FAHTZ( 'Twister_(Heinz_Fähtz_product)' );
const BLUE = FAHTZ( 'Blue_Hawaii' );
const NAUTLIUS = F( 'Nautilus_(WhiteWater_West_product)' ).replace( /Nautilus/g, 'Nautlius' );
const MP = wt.PROFILES.manufacturer;

check( 'a product reads like an attraction whose park is its manufacturer', () => {
	const a = wt.readAttraction( TWISTER, MP );
	assert.strictEqual( a.name, 'Twister' );
	assert.strictEqual( a.park.target, 'Heinz Fahtz' );
	assert.ok( wt.readAttraction( TWISTER ).error, 'not an attraction infobox' );
	assert.strictEqual( wt.readPark( MAKER, MP ).name, 'Heinz Fahtz' );
	assert.strictEqual( wt.readParkName( MAKER, 'Heinz Fahtz', MP ), 'Heinz Fahtz' );
} );

check( 'correcting a product: its name, and its first line', () => {
	const r = wt.renameArticle( NAUTLIUS, { newName: 'Nautilus', correction: true, profile: MP } );
	assert.ok( !r.error, r.error );
	assert.ok( r.text.indexOf( '|name         = Nautilus\n' ) !== -1, r.text.slice( 0, 300 ) );
	assert.ok( r.text.indexOf( "'''Nautilus''' is a [[tube]]" ) !== -1 );
	assert.strictEqual( r.text.indexOf( 'Nautlius' ), -1 );
	assert.strictEqual( r.paragraph, '' );
} );

check( 'a product follows its manufacturer: infobox and first line, a second firm kept', () => {
	const park = { from: [ 'Heinz Fahtz' ], to: 'Heinz Fähtz' };
	const r = wt.relinkArticle( TWISTER, park, MP );
	assert.ok( r.park && r.lead );
	assert.ok( r.text.indexOf( '|manufacturer = [[Heinz Fähtz]]\n' ) !== -1 );
	assert.ok( r.text.indexOf( 'German firm [[Heinz Fähtz]].' ) !== -1 );
	const two = TWISTER.replace( '|manufacturer = [[Heinz Fahtz]]', '|manufacturer = [[Schwarzkopf]] / [[Heinz Fahtz|Fahtz]]' );
	assert.ok( wt.relinkArticle( two, park, MP ).text.indexOf( '|manufacturer = [[Schwarzkopf]] / [[Heinz Fähtz]]\n' ) !== -1 );
} );

check( 'a product title naming its manufacturer moves with it, written "(Maker product)"', () => {
	const names = [ 'Heinz Fahtz' ];
	assert.strictEqual( wt.requalify( 'Twister (Heinz Fahtz product)', names, 'Heinz Fähtz', MP ), 'Twister (Heinz Fähtz product)' );
	assert.strictEqual( wt.requalify( 'Matterhorn (Heinz Fahtz)', names, 'Heinz Fähtz', MP ), 'Matterhorn (Heinz Fähtz product)' );
	assert.strictEqual( wt.requalify( 'Multi Mover (ETF Product)', [ 'ETF' ], 'ETF Ride Systems', MP ), 'Multi Mover (ETF Ride Systems product)' );
	assert.strictEqual( wt.requalify( 'Crazy Mouse (Togo product)', [ 'Togo' ], 'TOGO', MP ), 'Crazy Mouse (TOGO product)', 'capitals only' );
	assert.strictEqual( wt.requalify( 'Twister (Schwarzkopf product)', names, 'Heinz Fähtz', MP ), '' );
	assert.strictEqual( wt.requalify( 'Fliegender Teppich', names, 'Heinz Fähtz', MP ), '' );
} );

check( 'a product keeps its qualifier; a bare one is offered bare, then qualified', () => {
	assert.deepStrictEqual( wt.suggestProductTitles( 'Nautilus', 'WhiteWater West', 'Nautlius (WhiteWater West product)', [ 'WhiteWater West' ] ),
		[ 'Nautilus (WhiteWater West product)' ] );
	assert.deepStrictEqual( wt.suggestProductTitles( 'Twister', 'Heinz Fähtz', 'Twister (Heinz Fahtz product)', [ 'Heinz Fahtz' ] ),
		[ 'Twister (Heinz Fähtz product)' ], 'the maker’s new name' );
	assert.deepStrictEqual( wt.suggestProductTitles( 'Kite Flyer', 'Zamperla', 'Kite Flyer', [ 'Zamperla' ] ),
		[ 'Kite Flyer', 'Kite Flyer (Zamperla product)' ] );
} );

check( 'the categories a manufacturer’s title names', () => {
	const c = wt.makerCategories( 'Heinz Fahtz', 'Heinz Fähtz' );
	const from = c.map( ( x ) => x.from );
	[ 'Category:Heinz Fahtz', 'Category:Rides manufactured by Heinz Fahtz', 'Category:Roller coasters manufactured by Heinz Fahtz',
		'Category:Water slides manufactured by Heinz Fahtz', 'Category:Products manufactured by Heinz Fahtz',
		'Category:Heinz Fahtz rides by product', 'Category:Heinz Fahtz roller coasters by product' ].forEach( ( t ) => {
		assert.ok( from.indexOf( t ) !== -1, t );
	} );
	assert.strictEqual( c[ 1 ].to, 'Category:Rides manufactured by Heinz Fähtz' );
} );

check( 'recategorise: tags keep their sort keys, {{product category}} names the new titles', () => {
	const ctx = {
		cats: wt.makerCategories( 'Heinz Fahtz', 'Heinz Fähtz' ).concat( [
			{ from: 'Category:Twister (Heinz Fahtz product)', to: 'Category:Twister (Heinz Fähtz product)' } ] ),
		articles: { 'Twister (Heinz Fahtz product)': 'Twister (Heinz Fähtz product)' },
		maker: { from: [ 'Heinz Fahtz' ], to: 'Heinz Fähtz' }
	};
	const r = wt.recategorise( BLUE, ctx );
	assert.ok( r.text.indexOf( '[[Category:Rides manufactured by Heinz Fähtz]]' ) !== -1 );
	assert.ok( r.text.indexOf( '[[Category:Twister (Heinz Fähtz product)]]' ) !== -1 );
	assert.ok( r.text.indexOf( '[[Category:Paratrooper]]' ) !== -1 );
	assert.strictEqual( r.changes.length, 2 );
	assert.ok( r.text.indexOf( '[[Heinz Fahtz]]' ) !== -1, 'links are relabel()’s' );
	const sorted = wt.recategorise( '[[Category:Heinz Fahtz|Twister]] [[:Category:Heinz Fahtz]] <!-- [[Category:Heinz Fahtz]] -->', ctx ).text;
	assert.strictEqual( sorted, '[[Category:Heinz Fähtz|Twister]] [[:Category:Heinz Fähtz]] <!-- [[Category:Heinz Fahtz]] -->' );
	const page = '{{product category|type=ride|manufacturer=Heinz Fahtz|article=Twister (Heinz Fahtz product)}}';
	assert.strictEqual( wt.recategorise( page, ctx ).text,
		'{{product category|type=ride|manufacturer=Heinz Fähtz|article=Twister (Heinz Fähtz product)}}' );
	assert.strictEqual( wt.recategorise( '{{product category|type=ride|manufacturer=Zierer}}', ctx ).changes.length, 0 );
} );

check( 'on the manufacturer’s page, every "(Old product)" link moves, red ones too, labels kept', () => {
	const r = wt.requalifyLinks( MAKER, [ 'Heinz Fahtz' ], 'Heinz Fähtz' );
	assert.ok( r.text.indexOf( '[[Autoscooter (Heinz Fähtz product)|Autoscooter]]' ) !== -1 );
	assert.ok( r.text.indexOf( '[[Matterhorn (Heinz Fähtz product)|Matterhorn]]' ) !== -1, '"(Heinz Fahtz)" too' );
	assert.ok( r.text.indexOf( '[[Fliegender Teppich]]' ) !== -1 );
	assert.ok( r.text.indexOf( '[[International Amusement Devices]]' ) !== -1 );
	assert.strictEqual( wt.requalifyLinks( '[[Category:Twister (Heinz Fahtz product)]] [[Twister (Heinz Fahtz product)]]',
		[ 'Heinz Fahtz' ], 'Heinz Fähtz' ).text,
	'[[Category:Twister (Heinz Fahtz product)]] [[Twister (Heinz Fähtz product)|Twister]]', 'categories are recategorise()’s' );
} );

check( 'correcting a manufacturer’s own article', () => {
	const r = wt.renamePark( MAKER, { newName: 'Heinz Fähtz', correction: true, profile: MP } );
	assert.ok( r.text.indexOf( '|name         = Heinz Fähtz\n' ) !== -1 );
	assert.ok( r.text.indexOf( "'''Heinz Fähtz''' was a ride manufacturer" ) !== -1 );
} );

console.log( `\n${ passed } passed, ${ failed } failed` );
if ( failed ) { process.exitCode = 1; }
